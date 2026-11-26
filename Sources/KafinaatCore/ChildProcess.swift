// ChildProcess.swift — Kafinaat alt süreç yaşam döngüsü (Dalga 1 & Dalga 3, Hydrogen)
//
// Düşünülen kritik senaryolar ve alınan önlemler:
// 1. Zombi süreç önleme (I4): Başlatılan her alt süreç yalnızca tek bir NSLock
//    altında waitpid ile toplanır (EINTR yeniden denenir, ECHILD güvenli işlenir).
//    Foundation.Process yerine posix_spawn + DispatchSource.makeProcessSource(.exit)
//    kullanılarak waitpid sahipliği tamamen elde tutulur; böylece iç reaper ile
//    yarış oluşmaz ve hem stop() hem çıkış olayı aynı kilit altında koordine edilir.
// 2. PID yeniden kullanımı koruması ve güvenli durdurma (I5, B1, B4): `reaped`
//    bayrağı, `WNOHANG` kontrolleri ve `kill()` çağrıları aynı kilidin altındadır.
//    Her `kill` öncesinde `waitpid(pid, &status, WNOHANG) == 0` ile çocuğun hâlâ
//    canlı ve bize ait olduğu doğrulanır (yabancı reap / `SIGCHLD=SIG_IGN` koruması).
//    `SIGKILL` sonrası bekleme en fazla 500 ms ile sınırlıdır ve `EPERM` gibi kill
//    hatalarında engelleyici beklemeye girilmez; süre aşımında `reaped` işaretlenmez
//    ve arka plan `.exit` kaynağı toplamaya devam eder.
// 3. Doğum anında erken çıkış yarışı: DispatchSource resume() edildikten hemen
//    sonra kilit altında tek bir waitpid(..., WNOHANG) yoklaması yapılır; süreç
//    kqueue bağlanmadan öldüyse kaçırılmadan toplanır.
// 4. Parent sinyal mirası (SIG_IGN) ve FD sızıntısı: Ana süreç SIGTERM/SIGINT'i
//    SIG_IGN yaptığı için posix_spawnattr içinde POSIX_SPAWN_SETSIGDEF ile bu
//    sinyaller çocukta SIG_DFL'e sıfırlanır (aksi halde caffeinate SIGTERM'i
//    yok sayar ve her stop() 1 sn bekleyip SIGKILL'e düşerdi).
//    POSIX_SPAWN_CLOEXEC_DEFAULT ve file_actions ile yalnızca stdin/stdout/stderr
//    /dev/null'a bağlanır; başka FD sızmaz.
// 5. Polling/timer olmadan olay tabanlı bitiş ve `deinit` güvenliği (I7, B5, B8):
//    Boşta ve stop() içindeki beklemede yoklama/timer yoktur; bitiş DispatchSource
//    (.exit) tarafından `.userInteractive` arka plan kuyruğunda yakalanır. Kaynak
//    işleyicisi `ChildProcess` yerine iç `State` nesnesini tutar; böylece `deinit`
//    sırasında zayıf referans nil'e düşüp gereksiz 1 sn bekleme yaşanmaz.
// 6. Bilinen sınır (B6): `caffeinate` süreci dışarıdan `SIGSTOP` ile durdurulmuşken
//    ana uygulama `SIGKILL` ile öldürülürse (veya ani çökerse) durmuş süreç `-w`
//    olayını işleyemediği için yetim kalabilir. Açılışta sahipsiz süreç taraması
//    CONTRACTS.md sözleşmesinde değişiklik gerektirdiğinden dokunulmamıştır.

import Darwin
import Dispatch
import Foundation

/// Tek bir `/usr/bin/caffeinate` alt sürecinin spawn, sinyal, olay tabanlı bitiş
/// izleme ve reap yaşam döngüsünü yöneten iş parçacığı-güvenli sarmalayıcı.
final class ChildProcess: @unchecked Sendable {
    typealias TerminationHandler = @Sendable (Int32, Int32) -> Void

    let pid: Int32
    private let state: State

    private init(pid: Int32, terminationHandler: @escaping TerminationHandler) {
        self.pid = pid
        self.state = State(pid: pid, terminationHandler: terminationHandler)
    }

    deinit {
        state.terminateOnDeinitIfNeeded()
    }

    /// Belirtilen çalıştırılabilir dosyayı argümanlarla başlatır ve çıkış izlemeyi kurar.
    /// Başlatma başarısız olursa `CaffeinateError` fırlatır.
    static func spawn(
        executablePath: String,
        arguments: [String],
        terminationHandler: @escaping TerminationHandler
    ) throws(CaffeinateError) -> ChildProcess {
        guard FileManager.default.isExecutableFile(atPath: executablePath) else {
            throw CaffeinateError.executableMissing
        }

        var fileActions: posix_spawn_file_actions_t? = nil
        let faInit = posix_spawn_file_actions_init(&fileActions)
        guard faInit == 0 else {
            throw CaffeinateError.spawnFailed(errno: faInit)
        }
        defer { posix_spawn_file_actions_destroy(&fileActions) }

        for (fd, oflag) in [
            (STDIN_FILENO, O_RDONLY),
            (STDOUT_FILENO, O_WRONLY),
            (STDERR_FILENO, O_WRONLY),
        ] {
            let rc = posix_spawn_file_actions_addopen(&fileActions, fd, "/dev/null", oflag, 0)
            guard rc == 0 else {
                throw CaffeinateError.spawnFailed(errno: rc)
            }
        }

        var attrs: posix_spawnattr_t? = nil
        let attrInit = posix_spawnattr_init(&attrs)
        guard attrInit == 0 else {
            throw CaffeinateError.spawnFailed(errno: attrInit)
        }
        defer { posix_spawnattr_destroy(&attrs) }

        // Ana süreçte SIG_IGN yapılan SIGTERM/SIGINT'in çocukta SIG_DFL kalmasını sağla;
        // gereksiz FD'lerin mirasını kapat.
        let flags = Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK)
        let flagRC = posix_spawnattr_setflags(&attrs, flags)
        guard flagRC == 0 else {
            throw CaffeinateError.spawnFailed(errno: flagRC)
        }

        var defaultSignals: sigset_t = (sigset_t(1) << (SIGTERM - 1)) | (sigset_t(1) << (SIGINT - 1))
        let sigDefRC = posix_spawnattr_setsigdefault(&attrs, &defaultSignals)
        guard sigDefRC == 0 else {
            throw CaffeinateError.spawnFailed(errno: sigDefRC)
        }

        var emptyMask: sigset_t = 0
        let sigMaskRC = posix_spawnattr_setsigmask(&attrs, &emptyMask)
        guard sigMaskRC == 0 else {
            throw CaffeinateError.spawnFailed(errno: sigMaskRC)
        }

        let cArgs = try makeCStringArray([executablePath] + arguments)
        defer { freeCStringArray(cArgs) }

        let envStrings = ProcessInfo.processInfo.environment.map { "\($0.key)=\($0.value)" }
        let cEnv = try makeCStringArray(envStrings)
        defer { freeCStringArray(cEnv) }

        var spawnedPID: pid_t = 0
        let spawnRC = cArgs.withUnsafeBufferPointer { argsBuf in
            cEnv.withUnsafeBufferPointer { envBuf in
                posix_spawn(
                    &spawnedPID,
                    executablePath,
                    &fileActions,
                    &attrs,
                    argsBuf.baseAddress!,
                    envBuf.baseAddress!
                )
            }
        }
        guard spawnRC == 0 else {
            throw CaffeinateError.spawnFailed(errno: spawnRC)
        }

        let child = ChildProcess(pid: spawnedPID, terminationHandler: terminationHandler)
        child.state.startMonitoring()
        return child
    }

    /// Alt süreci SIGTERM → en fazla 1 sn olay tabanlı bekleme → SIGKILL → en fazla 500 ms
    /// olay tabanlı bekleme/reap sırasıyla sonlandırır. `skipSIGTERMGrace == true` iken
    /// (sinyal kapanışı yolu) doğrudan SIGKILL aşamasına geçilir.
    func terminateAndReap(skipSIGTERMGrace: Bool = false) {
        state.terminateAndReap(skipSIGTERMGrace: skipSIGTERMGrace)
    }

    // MARK: - Private State

    /// İzleme kaynağı ve bekleme durumunu `ChildProcess` örneğinden bağımsız tutan sınıf.
    /// `exitSource` bu nesneyi yakalar; böylece `ChildProcess.deinit` sırasında erken nil
    /// oluşmaz (B5) ve 500 ms zaman aşımı aşılırsa arka planda toplamaya devam edilebilir (B1).
    private final class State: @unchecked Sendable {
        private enum Liveness {
            case stillAlive
            case alreadyExitedOrGone
        }

        let pid: Int32
        private let lock = NSLock()
        private let monitorQueue = DispatchQueue(
            label: "com.kafinaat.core.child-process-monitor",
            qos: .userInteractive
        )
        private let terminationHandler: TerminationHandler

        private var exitSource: (any DispatchSourceProcess)?
        private var waiters: [UInt64: DispatchSemaphore] = [:]
        private var nextWaiterID: UInt64 = 0
        private var reaped = false
        private var stopping = false

        init(pid: Int32, terminationHandler: @escaping TerminationHandler) {
            self.pid = pid
            self.terminationHandler = terminationHandler
        }

        func startMonitoring() {
            let source = DispatchSource.makeProcessSource(
                identifier: pid,
                eventMask: .exit,
                queue: monitorQueue
            )
            source.setEventHandler {
                self.handleProcessExitEvent()
            }

            lock.lock()
            exitSource = source
            source.resume()

            // Yarış penceresi koruması: spawn ile resume arasında süreç ölmüşse WNOHANG yakalar.
            let waitResult = Self.waitNonBlockingNoEINTR(pid: pid)
            if waitResult.waited == pid || (waitResult.waited == -1 && waitResult.errno == ECHILD) {
                let handler = finishReapLocked(notify: true)
                lock.unlock()
                if let handler {
                    let exitedPID = pid
                    let exitStatus = waitResult.status
                    monitorQueue.async {
                        handler(exitedPID, exitStatus)
                    }
                }
                return
            }
            lock.unlock()
        }

        func terminateOnDeinitIfNeeded() {
            lock.lock()
            if reaped || stopping {
                lock.unlock()
                return
            }
            lock.unlock()
            terminateAndReap(skipSIGTERMGrace: false)
        }

        func terminateAndReap(skipSIGTERMGrace: Bool) {
            lock.lock()
            if reaped {
                lock.unlock()
                return
            }
            stopping = true

            if !skipSIGTERMGrace {
                switch checkLivenessAndReapIfExitedLocked(notify: false) {
                case .alreadyExitedOrGone:
                    lock.unlock()
                    return
                case .stillAlive:
                    if Darwin.kill(pid, SIGTERM) == -1 {
                        let err = Darwin.errno
                        if err == ESRCH {
                            _ = checkLivenessAndReapIfExitedLocked(notify: false)
                            lock.unlock()
                            return
                        }
                        // EPERM veya başka gönderim hatası: 1 sn beklemeden SIGKILL/kısıtlı yola düş.
                    } else {
                        let exited = waitForReapUnlocking(timeout: .seconds(1))
                        if exited {
                            return
                        }
                        lock.lock()
                        if reaped {
                            lock.unlock()
                            return
                        }
                    }
                }
            }

            // SIGKILL aşaması (her kill öncesi B4 WNOHANG == 0 doğrulaması).
            switch checkLivenessAndReapIfExitedLocked(notify: false) {
            case .alreadyExitedOrGone:
                lock.unlock()
                return
            case .stillAlive:
                if Darwin.kill(pid, SIGKILL) == -1 {
                    let err = Darwin.errno
                    if err == ESRCH {
                        _ = checkLivenessAndReapIfExitedLocked(notify: false)
                    }
                    // EPERM ve diğer hatalarda engelleyici beklemeye girme (B1);
                    // reaped yapma ki exitSource arka planda toplamaya devam edebilsin.
                    lock.unlock()
                    return
                }
            }

            // SIGKILL sonrası sınırlı bekleme (B1: en fazla 500 ms).
            if waitForReapUnlocking(timeout: .milliseconds(500)) {
                return
            }

            // Süre dolduysa son bir engellemeyen yoklama yap; hâlâ ölmediyse reaped yapma.
            lock.lock()
            if !reaped {
                _ = checkLivenessAndReapIfExitedLocked(notify: false)
            }
            lock.unlock()
        }

        private func handleProcessExitEvent() {
            lock.lock()
            if reaped {
                lock.unlock()
                return
            }
            let status = Self.waitBlockingNoEINTR(pid: pid)
            let handler = finishReapLocked(notify: true)
            lock.unlock()

            if let handler {
                handler(pid, status)
            }
        }

        /// Kilit altında `waitpid(WNOHANG)` ile çocuğun hâlâ bize ait ve canlı olduğunu doğrular (B4).
        private func checkLivenessAndReapIfExitedLocked(notify: Bool) -> Liveness {
            let waitResult = Self.waitNonBlockingNoEINTR(pid: pid)
            if waitResult.waited == 0 {
                return .stillAlive
            }
            if waitResult.waited == pid || (waitResult.waited == -1 && waitResult.errno == ECHILD) {
                _ = finishReapLocked(notify: notify)
                return .alreadyExitedOrGone
            }
            // Beklenmeyen hata (ör. EINVAL): sinyal gönderme ve bekleme sızıntısını önle.
            _ = finishReapLocked(notify: notify)
            return .alreadyExitedOrGone
        }

        /// Kilit tutularak çağrılır; dönüşte kilidi her zaman serbest bırakmış olur.
        private func waitForReapUnlocking(timeout: DispatchTimeInterval) -> Bool {
            if reaped {
                lock.unlock()
                return true
            }
            nextWaiterID &+= 1
            let waiterID = nextWaiterID
            let sem = DispatchSemaphore(value: 0)
            waiters[waiterID] = sem
            lock.unlock()

            _ = sem.wait(timeout: .now() + timeout)

            lock.lock()
            waiters.removeValue(forKey: waiterID)
            let isReaped = reaped
            lock.unlock()
            return isReaped
        }

        private func finishReapLocked(notify: Bool) -> TerminationHandler? {
            reaped = true
            exitSource?.cancel()
            exitSource = nil

            let pendingWaiters = Array(waiters.values)
            waiters.removeAll()
            for sem in pendingWaiters {
                sem.signal()
            }

            guard notify, !stopping else {
                return nil
            }
            return terminationHandler
        }

        private static func waitBlockingNoEINTR(pid: pid_t) -> Int32 {
            var status: Int32 = 0
            while true {
                let waited = waitpid(pid, &status, 0)
                if waited == pid {
                    return status
                }
                if waited == -1 && Darwin.errno == EINTR {
                    continue
                }
                return status
            }
        }

        private static func waitNonBlockingNoEINTR(pid: pid_t) -> (waited: pid_t, status: Int32, errno: Int32) {
            var status: Int32 = 0
            while true {
                let waited = waitpid(pid, &status, WNOHANG)
                if waited == -1 {
                    let err = Darwin.errno
                    if err == EINTR {
                        continue
                    }
                    return (-1, status, err)
                }
                return (waited, status, 0)
            }
        }
    }

    private static func makeCStringArray(_ strings: [String]) throws(CaffeinateError) -> [UnsafeMutablePointer<CChar>?] {
        var result: [UnsafeMutablePointer<CChar>?] = []
        result.reserveCapacity(strings.count + 1)
        for string in strings {
            guard let ptr = strdup(string) else {
                freeCStringArray(result)
                throw CaffeinateError.spawnFailed(errno: ENOMEM)
            }
            result.append(ptr)
        }
        result.append(nil)
        return result
    }

    private static func freeCStringArray(_ array: [UnsafeMutablePointer<CChar>?]) {
        for ptr in array {
            free(ptr)
        }
    }
}

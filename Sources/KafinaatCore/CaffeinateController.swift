// CaffeinateController.swift — Kafinaat alt süreç denetleyicisi (Dalga 1 & Dalga 3, Hydrogen)
//
// Düşünülen kritik senaryolar ve alınan önlemler:
// 1. Çift süreç engeli (I1): Aynı anda en fazla 1 ChildProcess tutulur. start(_:)
//    önce süreyi doğrular (geçersizse eski oturuma dokunmaz), sonra varsa eski
//    alt süreci ara `.idle` bildirimi yapmadan tamamen durdurup toplar (reap),
//    ancak ondan sonra yenisini başlatır.
// 2. Arka plan terminationHandler ↔ MainActor aktarımı (I8): ChildProcess çıkış
//    bildirimi arka plan DispatchQueue'sunda çalışır; Swift 6 uyumlu şekilde
//    Sendable değer tipleri (token: UInt64, pid: Int32) ile Task { @MainActor }
//    üzerinden ana aktöre aktarılır. Ana aktörde hem monotonik `token` hem de
//    `pid` doğrulanır; eskimiş geri çağrılar (arada stop/start olduysa ve hatta
//    OS aynı PID'i yeniden atadıysa bile) sessizce yok sayılır.
// 3. Süre dolması ve dış öldürme (I6, I7): `-t` süresi dolduğunda veya süreç
//    dışarıdan öldürüldüğünde timer/polling olmadan olay tabanlı bildirimle
//    durum `.idle`'a döner ve `onChange(.idle)` 1 kez çağrılır.
// 4. Yeniden giriş güvenliği (`onChange` Re-entrancy): `state`, `activeChild`
//    ve `activeToken` güncellemeleri her zaman `onChange` çağrısından önce
//    yapılır ve `onChange` döndükten sonra durum üzerine yazılmaz; böylece
//    `onChange` içinden start() veya stop() çağrılması güvenlidir.
// 5. Ana thread'den bağımsız sinyal sonlandırması (I3, I9, B2, B3): `init()` içinde
//    SIGTERM ve SIGINT için `signal(sig, SIG_IGN)` + ayrı arka plan seri
//    kuyruğunda `DispatchSource.makeSignalSource` kurulur. Kilit korumalı
//    `LockedChildBox` sayesinde sinyal yolu `@MainActor`'a girmez ve
//    `MainActor.assumeIsolated` kullanmaz; ana thread takılıyken bile aktif
//    çocuk doğrudan `SIGKILL` + sınırlı reap ile temizlenir ve `_exit(128 + sig)`
//    çağrılır. SIGKILL ve ani çökmeleri ise `-w <uygulamaPID>` bayrağı kapsar.
// 6. Bilinen sınır (B6): `caffeinate` süreci dışarıdan `SIGSTOP` ile durdurulmuşken
//    ana uygulama `SIGKILL` ile öldürülürse (veya ani çökerse) durmuş süreç `-w`
//    olayını işleyemediği için yetim kalabilir. Açılışta sahipsiz süreç taraması
//    CONTRACTS.md sözleşmesinde değişiklik gerektirdiğinden dokunulmamıştır.

import Darwin
import Dispatch
import Foundation

/// `/usr/bin/caffeinate` alt sürecinin tek sahibi. Tüm public API `@MainActor`
/// üzerinde çalışır; süreç başına en fazla 1 örnek oluşturulur.
@MainActor
public final class CaffeinateController: CaffeinateControlling {
    private static let caffeinatePath = "/usr/bin/caffeinate"

    public private(set) var state: SessionState = .idle

    public var childPID: Int32? {
        activeChild?.pid
    }

    public var onChange: (@MainActor (SessionState) -> Void)?

    private var activeChild: ChildProcess?
    private var activeToken: UInt64 = 0
    private var nextToken: UInt64 = 0
    private let childBox = LockedChildBox()
    private let signalMonitor = SignalMonitor()

    public init() {
        signalMonitor.install(signals: [SIGTERM, SIGINT], childBox: childBox)
    }

    public func start(_ duration: SessionDuration) throws(CaffeinateError) {
        // 1. Süre doğrulaması: geçersizse çalışan oturum bozulmaz ve durum değişmez.
        let seconds = try Self.validatedSeconds(for: duration)

        // 2. Çalışan süreç varsa stop() ile aynı yolla durdur ve reap et (ara .idle bildirimi yok).
        let hadRunningChild = stopActiveChildWithoutNotification()

        if childBox.isShuttingDown {
            state = .idle
            if hadRunningChild {
                onChange?(.idle)
            }
            throw CaffeinateError.spawnFailed(errno: ECANCELED)
        }

        // 3. Yeni alt süreci §6 argv biçimiyle başlat.
        nextToken &+= 1
        let token = nextToken
        let arguments = Self.makeArguments(pid: getpid(), seconds: seconds)

        let child: ChildProcess
        do {
            child = try ChildProcess.spawn(
                executablePath: Self.caffeinatePath,
                arguments: arguments
            ) { [weak self] exitedPID, _ in
                guard let controller = self else { return }
                Task { @MainActor [weak controller] in
                    guard let controller else { return }
                    controller.handleChildExited(token: token, pid: exitedPID)
                }
            }
        } catch {
            // 5. Spawn hatası: durum .idle olur; önceki oturum durdurulduysa 1 kez .idle bildirilir.
            activeChild = nil
            activeToken = 0
            state = .idle
            if hadRunningChild {
                onChange?(.idle)
            }
            throw error
        }

        guard childBox.setIfNotShuttingDown(child) else {
            child.terminateAndReap(skipSIGTERMGrace: true)
            activeChild = nil
            activeToken = 0
            state = .idle
            if hadRunningChild {
                onChange?(.idle)
            }
            throw CaffeinateError.spawnFailed(errno: ECANCELED)
        }

        // 4. Başarı: onChange öncesinde durumu güncelle (yeniden giriş koruması).
        let endsAt = seconds.map { Date().addingTimeInterval(TimeInterval($0)) }
        activeChild = child
        activeToken = token
        state = .running(endsAt: endsAt)
        onChange?(state)
    }

    public func stop() {
        guard stopActiveChildWithoutNotification() else {
            return
        }
        state = .idle
        onChange?(.idle)
    }

    // MARK: - Child Exit & Cleanup

    private func handleChildExited(token: UInt64, pid: Int32) {
        guard let currentChild = activeChild,
              activeToken == token,
              currentChild.pid == pid else {
            return
        }
        activeChild = nil
        activeToken = 0
        childBox.clearIfMatches(currentChild)
        state = .idle
        onChange?(.idle)
    }

    private func stopActiveChildWithoutNotification() -> Bool {
        guard let child = activeChild else {
            return false
        }
        activeChild = nil
        activeToken = 0
        child.terminateAndReap()
        childBox.clearIfMatches(child)
        return true
    }

    private static func validatedSeconds(for duration: SessionDuration) throws(CaffeinateError) -> Int? {
        switch duration {
        case .minutes30:
            return 1800
        case .hour1:
            return 3600
        case .hours2:
            return 7200
        case .hours4:
            return 14400
        case .indefinite:
            return nil
        case .custom(let minutes):
            guard SessionDuration.customMinutesRange.contains(minutes) else {
                throw CaffeinateError.invalidCustomMinutes(minutes)
            }
            return minutes * 60
        }
    }

    private static func makeArguments(pid: pid_t, seconds: Int?) -> [String] {
        var args = ["-d", "-w", "\(pid)"]
        if let seconds {
            args.append("-t")
            args.append("\(seconds)")
        }
        return args
    }
}

// MARK: - LockedChildBox

/// Ana aktörden bağımsız sinyal temizliği için aktif `ChildProcess` örneğine
/// kilit korumalı zayıf erişim sağlayan yardımcı kutu (B2, B3).
fileprivate final class LockedChildBox: @unchecked Sendable {
    private let lock = NSLock()
    private weak var child: ChildProcess?
    private var shuttingDown = false

    var isShuttingDown: Bool {
        lock.lock()
        defer { lock.unlock() }
        return shuttingDown
    }

    func setIfNotShuttingDown(_ newChild: ChildProcess) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !shuttingDown else {
            return false
        }
        child = newChild
        return true
    }

    func clearIfMatches(_ target: ChildProcess) {
        lock.lock()
        if child === target {
            child = nil
        }
        lock.unlock()
    }

    func takeForShutdown() -> ChildProcess? {
        lock.lock()
        shuttingDown = true
        let current = child
        child = nil
        lock.unlock()
        return current
    }
}

// MARK: - SignalDispositionRegistry

/// Sinyal bazlı `SIG_IGN` kurulumunu sayarak son izleyici serbest kalınca
/// `SIG_DFL`'ye döndüren dosya-içi kayıt defteri (B9).
fileprivate final class SignalDispositionRegistry: @unchecked Sendable {
    static let shared = SignalDispositionRegistry()

    private let lock = NSLock()
    private var counts: [Int32: Int] = [:]

    func acquire(_ sig: Int32) {
        lock.lock()
        let oldCount = counts[sig, default: 0]
        if oldCount == 0 {
            _ = Darwin.signal(sig, SIG_IGN)
        }
        counts[sig] = oldCount + 1
        lock.unlock()
    }

    func release(_ sig: Int32) {
        lock.lock()
        let oldCount = counts[sig, default: 0]
        guard oldCount > 0 else {
            lock.unlock()
            return
        }
        let newCount = oldCount - 1
        if newCount == 0 {
            counts.removeValue(forKey: sig)
            _ = Darwin.signal(sig, SIG_DFL)
        } else {
            counts[sig] = newCount
        }
        lock.unlock()
    }
}

// MARK: - SignalMonitor

/// `DispatchSourceSignal` kaynaklarını ayrı bir arka plan seri kuyruğunda kurarak
/// ana thread takılmalarından ve `MainActor.assumeIsolated`'dan bağımsız sinyal
/// temizliği sağlayan dosya-içi yardımcı (B2, B3).
fileprivate final class SignalMonitor: @unchecked Sendable {
    private let lock = NSLock()
    private let signalQueue = DispatchQueue(
        label: "com.kafinaat.core.signal-monitor",
        qos: .userInteractive
    )
    private var sources: [any DispatchSourceSignal] = []
    private var acquiredSignals: [Int32] = []

    deinit {
        lock.lock()
        let activeSources = sources
        let signals = acquiredSignals
        sources.removeAll()
        acquiredSignals.removeAll()
        lock.unlock()

        for sig in signals {
            SignalDispositionRegistry.shared.release(sig)
        }
        for source in activeSources {
            source.cancel()
        }
    }

    func install(signals: [Int32], childBox: LockedChildBox) {
        var created: [any DispatchSourceSignal] = []
        created.reserveCapacity(signals.count)

        for sig in signals {
            SignalDispositionRegistry.shared.acquire(sig)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: signalQueue)
            source.setEventHandler {
                let child = childBox.takeForShutdown()
                child?.terminateAndReap(skipSIGTERMGrace: true)
                Darwin._exit(128 + sig)
            }
            source.resume()
            created.append(source)
        }

        lock.lock()
        sources.append(contentsOf: created)
        acquiredSignals.append(contentsOf: signals)
        lock.unlock()
    }
}

// ProcHarness — KafinaatCore'un CaffeinateControlling arayüzünü komut satırıyla süren arayüzsüz test aracı.
// Sahip: Argon. Yalnızca CONTRACTS.md'ye göre yazıldı.
//
// stdin komutları (satır başına bir komut, her komut tam 1 yanıt satırı üretir: "OK ..." / "ERR ..."):
//   start <dk>     özel süre (1–1440), .custom(minutes:)
//   start inf      süresiz
//   start p30|p60|p120|p240   hazır seçenekler (.minutes30, .hour1, .hours2, .hours4)
//   stop           durdur
//   status         "OK STATE <idle|running endsAt=<epoch|inf>> CHILD <pid|none>"
//   pid            "OK PID <harnessPID> CHILD <pid|none>"
//   crash          fatalError ile çöker (yanıt yok)
//   quit           stop() + exit(0)
// Asenkron olaylar (onChange): "EVENT <durum>". Açılışta "PID <n>" ve "READY" yazılır.
// SIGTERM/SIGINT'i harness YAKALAMAZ; bunu CaffeinateController kendisi yapar (CONTRACTS §5 I9).

import Darwin
import Dispatch
import Foundation
import KafinaatCore

private func emit(_ line: String) {
    FileHandle.standardOutput.write(Data((line + "\n").utf8))
}

private func describe(_ state: SessionState) -> String {
    switch state {
    case .idle:
        return "idle"
    case .running(let endsAt):
        if let endsAt {
            return "running endsAt=\(Int(endsAt.timeIntervalSince1970))"
        }
        return "running endsAt=inf"
    }
}

@MainActor
private final class Harness {
    private let controller = CaffeinateController()
    private var pending = [UInt8]()
    private var readSource: DispatchSourceRead?

    init() {
        controller.onChange = { state in
            emit("EVENT \(describe(state))")
        }
    }

    func run() {
        emit("PID \(getpid())")
        let source = DispatchSource.makeReadSource(fileDescriptor: STDIN_FILENO, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.readable()
            }
        }
        readSource = source
        source.resume()
        emit("READY")
    }

    private func readable() {
        var buffer = [UInt8](repeating: 0, count: 4096)
        let n = read(STDIN_FILENO, &buffer, buffer.count)
        if n <= 0 {
            // EOF ya da hata: okumayı bırak, harness çalışmaya devam eder (sinyal testleri için).
            readSource?.cancel()
            readSource = nil
            emit("EVENT stdin-eof")
            return
        }
        pending.append(contentsOf: buffer[0..<n])
        while let newline = pending.firstIndex(of: 0x0A) {
            let lineBytes = Array(pending[0..<newline])
            pending.removeSubrange(0...newline)
            let line = String(decoding: lineBytes, as: UTF8.self)
            handle(line.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    private func childText() -> String {
        if let pid = controller.childPID { return String(pid) }
        return "none"
    }

    private func parseDuration(_ arg: String) -> SessionDuration? {
        switch arg {
        case "inf": return .indefinite
        case "p30": return .minutes30
        case "p60": return .hour1
        case "p120": return .hours2
        case "p240": return .hours4
        default:
            if let minutes = Int(arg) { return .custom(minutes: minutes) }
            return nil
        }
    }

    private func handle(_ line: String) {
        let parts = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard let command = parts.first else { return }
        switch command {
        case "start":
            guard parts.count == 2, let duration = parseDuration(parts[1]) else {
                emit("ERR usage: start <dk>|inf|p30|p60|p120|p240")
                return
            }
            do {
                try controller.start(duration)
                emit("OK started CHILD \(childText())")
            } catch {
                emit("ERR \(error)")
            }
        case "stop":
            controller.stop()
            emit("OK stopped CHILD \(childText())")
        case "status":
            emit("OK STATE \(describe(controller.state)) CHILD \(childText())")
        case "pid":
            emit("OK PID \(getpid()) CHILD \(childText())")
        case "crash":
            fatalError("ProcHarness: kasıtlı çökme testi")
        case "quit":
            controller.stop()
            emit("OK quitting")
            exit(0)
        default:
            emit("ERR unknown command: \(command)")
        }
    }
}

private let harness = Harness()
harness.run()
RunLoop.main.run()

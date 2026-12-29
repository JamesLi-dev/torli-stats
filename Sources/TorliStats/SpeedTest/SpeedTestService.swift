import AppKit
import Combine
import Foundation

/// The task outlives both views. Only this owner starts or stops the bundled helper.
@MainActor
public final class SpeedTestService: ObservableObject {
    static let shared = SpeedTestService(network: .shared)
    @Published public private(set) var phase: SpeedTestPhase?
    @Published private(set) var node: SpeedNode?
    @Published public private(set) var elapsedMS = 0
    @Published public private(set) var issue: SpeedTestIssue?
    @Published public private(set) var result: SpeedTestRecord?
    @Published public private(set) var records = [SpeedTestRecord]()
    @Published public private(set) var privacy = false
    @Published private(set) var historyWarning: String?
    @Published private(set) var stopping = false
    public var running: Bool { phase != nil }

    private let network: NetworkConnectionStore
    private let history: SpeedTestHistory
    private let executable: URL
    private let timeout: TimeInterval
    private var child: SpeedTestProcess?
    private var stopReason: SpeedTestIssue?
    private var deadline: DispatchWorkItem?
    private var subscriptions = Set<AnyCancellable>()

    init(network: NetworkConnectionStore, history: SpeedTestHistory = SpeedTestHistory(),
         executable: URL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/torli-blip"),
         timeout: TimeInterval = 30) {
        self.network = network
        self.history = history
        self.executable = executable
        self.timeout = timeout
        network.pathChanges.sink { [weak self] connection in
            self?.result = nil
            self?.issue = nil
            self?.stop(connection.kind == .offline ? .offline : .changed)
        }.store(in: &subscriptions)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)
            .sink { [weak self] _ in self?.stop(.sleep) }.store(in: &subscriptions)
        reload()
    }

    func setPrivacy(_ enabled: Bool) {
        privacy = enabled
        if enabled {
            stop(.privacy)
            result = nil
        } else if issue == .privacy {
            issue = nil
        }
    }

    public func startQuick() {
        guard child == nil else { return }
        guard !privacy else { issue = .privacy; return }
        guard let path = network.connection, path.kind != .offline else { issue = .offline; return }
        let job = SpeedTestProcess()
        issue = nil
        elapsedMS = 0
        result = nil
        stopReason = nil
        do {
            try job.start(executable: executable)
        } catch {
            issue = .unavailable
            return
        }
        child = job
        node = nil
        phase = .idle
        let timer = DispatchWorkItem { [weak self, weak job] in
            guard let self, let job, self.child === job else { return }
            self.stop(.timeout)
        }
        deadline = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: timer)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = job.read(connection: path.kind.rawValue) { phase, ms, node in
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.child === job, !self.stopping else { return }
                    self.node = node
                    self.phase = phase
                    self.elapsedMS = ms
                }
            }
            DispatchQueue.main.async { [weak self] in self?.finish(job, outcome: outcome) }
        }
    }

    public func cancel() { stop(.cancelled) }

    func stop(_ reason: SpeedTestIssue) {
        guard let child, !stopping else { return }
        stopping = true
        stopReason = reason
        child.cancel()
    }

    func shutdown() {
        guard let child else { return }
        stop(.cancelled)
        child.terminateAndWait()
    }

    private func finish(_ job: SpeedTestProcess, outcome: Result<SpeedTestRecord, SpeedTestIssue>) {
        guard child === job else { return }
        deadline?.cancel()
        deadline = nil
        child = nil
        node = nil
        phase = nil
        stopping = false
        if let stopReason {
            issue = stopReason == .cancelled || stopReason == .privacy ? nil : stopReason
            return
        }
        switch outcome {
        case .failure(let error): issue = error
        case .success(let record):
            result = record
            do {
                try history.save(record, existing: records)
                reload()
            } catch {
                reload()
                historyWarning = "speed.unsaved"
            }
        }
    }

    public func delete(_ id: UUID) {
        do {
            try history.delete(id)
            if result?.id == id { result = nil }
            reload()
        } catch { historyWarning = "speed.writeFailed" }
    }

    public func clearHistory() {
        do {
            try history.clear()
            result = nil
            reload()
        } catch {
            reload()
            historyWarning = "speed.writeFailed"
        }
    }

    private func reload() {
        do {
            let saved = try history.load()
            records = saved.records
            historyWarning = saved.damaged ? "speed.damaged" : nil
        } catch { historyWarning = "speed.readFailed" }
    }
}

/// Read a bounded JSONL stream off the main thread. A result is provisional
/// until EOF and a clean exit. All callbacks are tied to one process instance.
final class SpeedTestProcess: Sendable {
    let id = UUID()
    private let process = Process()
    private let output = Pipe()
    private let input = Pipe()

    func start(executable: URL) throws {
        process.executableURL = executable
        process.arguments = ["--id", id.speedArgument, "--quick"]
        process.environment = [:]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    func cancel() {
        try? input.fileHandleForWriting.close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [self] in
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }

    func terminateAndWait() {
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        process.waitUntilExit()
    }

    func read(connection: String, sample: (SpeedTestPhase, Int, SpeedNode?) -> Void) -> Result<SpeedTestRecord, SpeedTestIssue> {
        var pending = Data()
        var bytes = 0
        var lastMS = 0
        var terminal: SpeedEvent?
        do {
            while true {
                let data = output.fileHandleForReading.availableData
                if data.isEmpty { break }
                bytes += data.count
                guard bytes <= 256 * 1024 else { throw SpeedTestIssue.invalid }
                pending.append(data)
                while let end = pending.firstIndex(of: 10) {
                    let line = pending[..<end]
                    guard terminal == nil, line.count <= 16384 else { throw SpeedTestIssue.invalid }
                    let event = try SpeedEvent.decode(Data(line), job: id)
                    pending.removeSubrange(...end)
                    if let ms = event.elapsedMs {
                        guard ms >= lastMS else { throw SpeedTestIssue.invalid }
                        lastMS = ms
                    }
                    if event.event == .sample, let phase = event.phase {
                        sample(phase, lastMS, event.node)
                    } else {
                        terminal = event
                    }
                }
                guard pending.count <= 16384 else { throw SpeedTestIssue.invalid }
            }
            process.waitUntilExit()
            guard process.terminationReason == .exit else { return .failure(.engine) }
            guard pending.isEmpty, let event = terminal else { return .failure(.invalid) }
            if process.terminationStatus != 0 {
                return .failure(event.code.flatMap(SpeedTestIssue.init(rawValue:)) ?? .engine)
            }
            guard let result = event.result else { return .failure(.invalid) }
            return .success(try result.record(id: id, connection: connection, elapsed: lastMS))
        } catch {
            terminateAndWait()
            return .failure(.invalid)
        }
    }
}

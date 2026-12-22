import Darwin
import Foundation

enum ProcessReader {
    static func topProcesses(limit: Int, sort: ProcessSortOption) -> [ProcessRow] {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-axo", "pid=,pcpu=,comm="]
        // `ps` serializes non-ASCII command paths as `M-…` escapes when its
        // inherited locale is C. Force UTF-8 only for this child process so
        // application names such as 同花顺 remain readable in the Dashboard.
        var environment = ProcessInfo.processInfo.environment
        environment["LC_ALL"] = "C.UTF-8"
        process.environment = environment
        process.standardOutput = pipe

        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard let output = String(data: data, encoding: .utf8) else { return [] }

            let rows: [ProcessRow] = output.split(separator: "\n").compactMap { (line: Substring) -> ProcessRow? in
                let fields = line.split(
                    maxSplits: 2,
                    omittingEmptySubsequences: true,
                    whereSeparator: { character in character == " " || character == "\t" }
                )
                guard fields.count == 3 else { return nil }
                guard let pid = Int32(fields[0]),
                      let cpu = Double(fields[1]),
                      sort != .cpu || cpu > 0 else { return nil }
                let path = String(fields[2])
                let name = URL(fileURLWithPath: path).lastPathComponent
                return ProcessRow(id: pid, name: name, cpu: cpu, memory: physicalFootprint(pid: pid))
            }
            return Array(sortedProcesses(rows, sort: sort).prefix(limit))
        } catch {
            return []
        }
    }

    static func sortedProcesses(_ rows: [ProcessRow], sort: ProcessSortOption) -> [ProcessRow] {
        switch sort {
        case .cpu:
            return rows.sorted { $0.cpu > $1.cpu }
        case .memory:
            return rows.sorted {
                switch ($0.memory, $1.memory) {
                case let (left?, right?): return left > right
                case (_?, nil): return true
                default: return false
                }
            }
        case .combined:
            let maximumCPU = max(rows.lazy.filter { $0.memory != nil }.map(\.cpu).max() ?? 0, 0.01)
            let maximumMemory = max(rows.compactMap(\.memory).max() ?? 0, 1)
            return rows.sorted {
                switch ($0.memory, $1.memory) {
                case let (left?, right?):
                    return ($0.cpu / maximumCPU + left / maximumMemory)
                        > ($1.cpu / maximumCPU + right / maximumMemory)
                case (_?, nil): return true
                case (nil, _?): return false
                case (nil, nil): return $0.cpu > $1.cpu
                }
            }
        }
    }

    static func physicalFootprint(pid: Int32) -> Double? {
        var info = rusage_info_v0()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V0, $0)
            }
        }
        return result == 0 ? Double(info.ri_phys_footprint) : nil
    }
}

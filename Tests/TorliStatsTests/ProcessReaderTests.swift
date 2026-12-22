import Darwin
import XCTest
@testable import TorliStats

final class ProcessReaderTests: XCTestCase {
    func testPhysicalFootprintReadsCurrentProcessAndRejectsInvalidPID() throws {
        let footprint = try XCTUnwrap(ProcessReader.physicalFootprint(pid: getpid()))
        XCTAssertGreaterThan(footprint, 0)
        XCTAssertNil(ProcessReader.physicalFootprint(pid: -1))
    }

    func testUnavailableMemoryDisplaysDashInsteadOfZero() {
        XCTAssertEqual(ProcessListView.formatMemory(nil), "—")
        XCTAssertEqual(ProcessListView.formatMemory(0), "0 MB")
        XCTAssertEqual(ProcessListView.formatMemory(1_500_000_000), "1.5 GB")
    }

    func testSortingKeepsUnavailableMemoryDistinctFromMeasuredZero() {
        let rows = [
            ProcessRow(id: 1, name: "unavailable", cpu: 100, memory: nil),
            ProcessRow(id: 2, name: "zero", cpu: 1, memory: 0),
            ProcessRow(id: 3, name: "memory", cpu: 2, memory: 100),
            ProcessRow(id: 4, name: "cpu", cpu: 10, memory: 30),
            ProcessRow(id: 5, name: "unavailable idle", cpu: 0, memory: nil)
        ]

        XCTAssertEqual(ProcessReader.sortedProcesses(rows, sort: .cpu).map(\.id), [1, 4, 3, 2, 5])
        XCTAssertEqual(Array(ProcessReader.sortedProcesses(rows, sort: .memory).prefix(3).map(\.id)), [3, 4, 2])
        XCTAssertEqual(ProcessReader.sortedProcesses(rows, sort: .combined).map(\.id), [4, 3, 2, 1, 5])
    }
}

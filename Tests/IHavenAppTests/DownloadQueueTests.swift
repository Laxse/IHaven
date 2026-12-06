import Foundation
import XCTest
@testable import IHavenApp

private actor StubDownloader: ImageDownloading {
    enum Mode: Sendable {
        case succeed(URL)
        case fail(String)
        case hangUntilCancelled
    }

    private var mode: Mode
    private(set) var cancelledCount = 0

    init(mode: Mode) {
        self.mode = mode
    }

    func setMode(_ newMode: Mode) {
        mode = newMode
    }

    func download(_ remote: URL) async throws -> URL {
        switch mode {
        case .succeed(let fileURL):
            return fileURL
        case .fail(let message):
            throw NSError(domain: "StubDownloader", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: message])
        case .hangUntilCancelled:
            do {
                try await Task.sleep(for: .seconds(30))
                return remote
            } catch is CancellationError {
                cancelledCount += 1
                throw CancellationError()
            }
        }
    }
}

@MainActor
final class DownloadQueueTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ihaven-queue-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    func testFailureAndRetryWithLocalFile() async throws {
        let dir = try makeTempDir()
        let source = dir.appendingPathComponent("ihaven-test-\(UUID().uuidString).jpg")
        try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: source)

        let stub = StubDownloader(mode: .fail("network down"))
        let queue = DownloadQueue(downloader: stub, downloadsDirectory: dir)
        let fileName = "unit-retry-\(UUID().uuidString).jpg"

        await queue.enqueue(url: URL(string: "mock://wallhaven/fail.jpg")!, fileName: fileName)
        XCTAssertEqual(queue.tasks.first?.state, .failed)
        XCTAssertEqual(queue.tasks.first?.errorMessage, "network down")

        let taskID = try XCTUnwrap(queue.tasks.first?.id)
        await stub.setMode(.succeed(source))
        await queue.retry(id: taskID)

        XCTAssertEqual(queue.tasks.first?.state, .completed)
        XCTAssertEqual(queue.tasks.first?.progress, 1)
        XCTAssertNotNil(queue.tasks.first?.localPath)

        queue.clearCompleted()
        XCTAssertTrue(queue.tasks.isEmpty)
    }

    func testEnqueueDeduplicatesIdenticalFileNames() async throws {
        let dir = try makeTempDir()
        let source = dir.appendingPathComponent("ihaven-dedup-\(UUID().uuidString).jpg")
        try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: source)

        let stub = StubDownloader(mode: .succeed(source))
        let queue = DownloadQueue(downloader: stub, downloadsDirectory: dir)
        let baseName = "unit-dedup-\(UUID().uuidString).jpg"

        await queue.enqueue(url: URL(string: "mock://wallhaven/a.jpg")!, fileName: baseName)
        await queue.enqueue(url: URL(string: "mock://wallhaven/b.jpg")!, fileName: baseName)

        XCTAssertEqual(queue.tasks.count, 2)
        let firstPath = try XCTUnwrap(queue.tasks[0].localPath)
        let secondPath = try XCTUnwrap(queue.tasks[1].localPath)
        XCTAssertNotEqual(firstPath, secondPath)
    }

    func testCancelPropagatesCancellationToDownloader() async throws {
        let dir = try makeTempDir()
        let stub = StubDownloader(mode: .hangUntilCancelled)
        let queue = DownloadQueue(downloader: stub, downloadsDirectory: dir)
        let fileName = "unit-cancel-\(UUID().uuidString).jpg"

        let enqueueTask = Task {
            await queue.enqueue(url: URL(string: "mock://wallhaven/slow.jpg")!, fileName: fileName)
        }
        for _ in 0..<20 where queue.tasks.first?.state != .downloading {
            try? await Task.sleep(for: .milliseconds(10))
        }
        let taskID = try XCTUnwrap(queue.tasks.first?.id)
        queue.cancel(id: taskID)
        await enqueueTask.value

        XCTAssertEqual(queue.tasks.first?.state, .cancelled)
        XCTAssertNil(queue.tasks.first?.localPath)
        let cancelled = await stub.cancelledCount
        XCTAssertEqual(cancelled, 1)
    }
}

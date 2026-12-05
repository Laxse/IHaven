import XCTest
@testable import IHavenApp

final class RateLimiterTests: XCTestCase {
    func testUnlimitedAcquiresImmediately() async throws {
        let limiter = RateLimiter.unlimited
        for _ in 0..<10 {
            try await limiter.acquire()
        }
    }

    func testRetryBudgetAllowsThreeThenDenies() async {
        let limiter = RateLimiter(capacity: 10, windowSeconds: 60)
        let first = await limiter.consumeRetryBudget()
        let second = await limiter.consumeRetryBudget()
        let third = await limiter.consumeRetryBudget()
        let fourth = await limiter.consumeRetryBudget()
        XCTAssertTrue(first)
        XCTAssertTrue(second)
        XCTAssertTrue(third)
        XCTAssertFalse(fourth)
    }

    func testSyncZeroRemainingBlocksUntilCancelled() async {
        let limiter = RateLimiter(capacity: 5, windowSeconds: 60)
        let futureReset = Int(Date().timeIntervalSince1970) + 30
        await limiter.sync(remaining: 0, resetEpoch: futureReset)

        let task = Task {
            try await limiter.acquire()
        }
        try? await Task.sleep(for: .milliseconds(50))
        task.cancel()

        do {
            try await task.value
            XCTFail("Expected CancellationError when rate limiter is waiting on empty bucket")
        } catch is CancellationError {
            // Expected
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testTokenBucketRefillsWithinShortWindow() async throws {
        let limiter = RateLimiter(capacity: 2, windowSeconds: 0.2)
        try await limiter.acquire()
        try await limiter.acquire()
        // 第 3 次需短暂等待补充 1 枚令牌（约 0.1s），不应抛错。
        try await limiter.acquire()
    }
}

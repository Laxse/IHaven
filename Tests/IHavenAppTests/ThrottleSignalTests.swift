import XCTest
@testable import IHavenApp

@MainActor
final class ThrottleSignalTests: XCTestCase {
    func testSingleWaiterSetsAndClearsWaitingSeconds() {
        let signal = ThrottleSignal()
        let id = UUID()

        signal.beginWaiting(id: id, seconds: 4.2)
        XCTAssertEqual(signal.waitingSeconds, 5)

        signal.endWaiting(id: id)
        XCTAssertEqual(signal.waitingSeconds, 0)
    }

    func testConcurrentWaitersDoNotPrematurelyClearCountdown() {
        let signal = ThrottleSignal()
        let shortID = UUID()
        let longID = UUID()

        signal.beginWaiting(id: shortID, seconds: 2)
        signal.beginWaiting(id: longID, seconds: 10)
        XCTAssertGreaterThanOrEqual(signal.waitingSeconds, 9)

        // 先结束短退避时，长退避仍在等待，倒计时不应被清零。
        signal.endWaiting(id: shortID)
        XCTAssertGreaterThan(signal.waitingSeconds, 0)

        signal.endWaiting(id: longID)
        XCTAssertEqual(signal.waitingSeconds, 0)
    }
}

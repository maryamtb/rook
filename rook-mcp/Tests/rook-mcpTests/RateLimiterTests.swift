import XCTest
@testable import rook_mcp

final class RateLimiterTests: XCTestCase {
    // Exercise one continuous window. Release builds have no reset hook.
    func testAllowsOneHundredWritesThenStaysLimited() {
        for index in 1...100 {
            XCTAssertTrue(RateLimiter.check(), "Write \(index) should succeed")
        }
        XCTAssertFalse(RateLimiter.check(), "Write 101 should fail")
        XCTAssertFalse(RateLimiter.check(), "Further writes in the same window should fail")

        #if DEBUG
        RateLimiter.resetForTesting()
        XCTAssertTrue(RateLimiter.check(), "After reset, the limiter should accept new writes")
        RateLimiter.resetForTesting()
        #endif
    }
}

import XCTest
@testable import CapgoFilePickerPlugin

final class PickFailureSupportTests: XCTestCase {
    func testReasonTimeout() {
        XCTAssertEqual(PickFailureSupport.reason(for: PickLoadError.timeout), "timeout")
    }

    func testReasonGone() {
        let error = NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoSuchFileError, userInfo: nil)
        XCTAssertEqual(PickFailureSupport.reason(for: error), "gone")
    }

    func testReasonDenied() {
        let error = NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoPermissionError, userInfo: nil)
        XCTAssertEqual(PickFailureSupport.reason(for: error), "denied")
    }
}
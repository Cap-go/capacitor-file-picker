import XCTest
@testable import CapgoFilePickerPlugin

final class PickFailureReasonTests: XCTestCase {
    func testClassifyGone() {
        let error = NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoSuchFileError, userInfo: nil)
        XCTAssertEqual(PickFailureMapper.classify(error), .gone)
    }

    func testClassifyDenied() {
        let error = NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoPermissionError, userInfo: nil)
        XCTAssertEqual(PickFailureMapper.classify(error), .denied)
    }

    func testClassifyUrlErrorAsTransient() {
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet, userInfo: nil)
        XCTAssertEqual(PickFailureMapper.classify(error), .transient)
    }

    func testClassifyTimeoutReasonInPayload() {
        let payload = PickFailureMapper.failurePayload(
            index: 2,
            name: "photo.heic",
            reason: .timeout,
            message: "Timed out"
        )
        XCTAssertEqual(payload["index"] as? Int, 2)
        XCTAssertEqual(payload["reason"] as? String, "timeout")
        XCTAssertEqual(payload["name"] as? String, "photo.heic")
    }
}
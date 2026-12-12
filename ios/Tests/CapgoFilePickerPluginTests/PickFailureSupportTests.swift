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

    func testItemLoadQueueIsBounded() {
        let queue = PickFailureSupport.makeItemLoadQueue()
        XCTAssertEqual(queue.maxConcurrentOperationCount, PickFailureSupport.maxConcurrentItemLoads)
        XCTAssertEqual(PickFailureSupport.maxConcurrentItemLoads, 4)
    }

    func testItemLoadQueueNeverRunsMoreThanTheLimitAtOnce() {
        let queue = PickFailureSupport.makeItemLoadQueue()
        let lock = NSLock()
        var running = 0
        var peak = 0
        var finished = 0
        let done = expectation(description: "all items finished")
        let total = 16

        for _ in 0..<total {
            queue.addOperation {
                lock.lock()
                running += 1
                peak = max(peak, running)
                lock.unlock()

                // Stand in for a provider that blocks its thread while delivering a file.
                Thread.sleep(forTimeInterval: 0.05)

                lock.lock()
                running -= 1
                finished += 1
                let isLast = finished == total
                lock.unlock()
                if isLast {
                    done.fulfill()
                }
            }
        }

        wait(for: [done], timeout: 10)
        XCTAssertLessThanOrEqual(peak, PickFailureSupport.maxConcurrentItemLoads)
        XCTAssertGreaterThan(peak, 1)
    }

    func testFailurePayloadKeepsNameAndReason() {
        let payload = PickFailureSupport.failurePayload(index: 2, name: "IMG_1.jpeg", reason: "timeout", message: "late")
        XCTAssertEqual(payload["index"] as? Int, 2)
        XCTAssertEqual(payload["name"] as? String, "IMG_1.jpeg")
        XCTAssertEqual(payload["reason"] as? String, "timeout")
    }

    func testDeliveryRecordKeepsTheDeliveredFileName() throws {
        let record = ProviderDeliveryRecord()
        XCTAssertNil(record.url)
        record.record(URL(fileURLWithPath: "/tmp/IMG_1234.jpg"))
        XCTAssertEqual(
            PickedNameSupport.displayName(suggestedName: "IMG_1234", deliveredURL: try XCTUnwrap(record.url)),
            "IMG_1234.jpg"
        )
    }
}

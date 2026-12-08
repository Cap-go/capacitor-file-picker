import UniformTypeIdentifiers
import XCTest
@testable import CapgoFilePickerPlugin

final class PickedNameSupportTests: XCTestCase {
    private let stableURL = URL(fileURLWithPath: "/tmp/1B4E28BA-2FA1-11D2-883F-0016D3CCA427_IMG_1234.jpeg")

    func testSuggestedNameWithoutExtensionKeepsDeliveredExtension() {
        XCTAssertEqual(
            PickedNameSupport.displayName(suggestedName: "IMG_1234", deliveredURL: stableURL),
            "IMG_1234.jpeg"
        )
    }

    func testSuggestedNameWithSameExtensionIsUnchanged() {
        XCTAssertEqual(
            PickedNameSupport.displayName(suggestedName: "IMG_1234.JPEG", deliveredURL: stableURL),
            "IMG_1234.JPEG"
        )
    }

    func testSuggestedNameWithOtherKnownExtensionUsesDeliveredExtension() {
        XCTAssertEqual(
            PickedNameSupport.displayName(suggestedName: "IMG_1234.heic", deliveredURL: stableURL),
            "IMG_1234.jpeg"
        )
    }

    func testSuggestedNameWithDotsKeepsWholeNameAndAppendsExtension() {
        XCTAssertEqual(
            PickedNameSupport.displayName(suggestedName: "Trip v2.final", deliveredURL: stableURL),
            "Trip v2.final.jpeg"
        )
    }

    func testMissingSuggestedNameUsesProviderFileName() {
        XCTAssertEqual(
            PickedNameSupport.displayName(suggestedName: nil, deliveredURL: stableURL),
            "IMG_1234.jpeg"
        )
        XCTAssertEqual(
            PickedNameSupport.displayName(suggestedName: "  ", deliveredURL: stableURL),
            "IMG_1234.jpeg"
        )
    }

    func testMissingNamesFallBackToFileWithExtension() {
        let bare = URL(fileURLWithPath: "/tmp/1B4E28BA-2FA1-11D2-883F-0016D3CCA427_.mov")
        XCTAssertEqual(
            PickedNameSupport.displayName(suggestedName: nil, deliveredURL: bare),
            "file.mov"
        )
    }

    func testNoDeliveredExtensionKeepsSuggestedName() {
        let noExtension = URL(fileURLWithPath: "/tmp/1B4E28BA-2FA1-11D2-883F-0016D3CCA427_blob")
        XCTAssertEqual(
            PickedNameSupport.displayName(suggestedName: "IMG_1234", deliveredURL: noExtension),
            "IMG_1234"
        )
    }

    func testOriginalFileNameOnlyStripsUUIDPrefix() {
        let notUUID = "not-a-uuid-prefix-at-all-0000000000_a.png"
        XCTAssertEqual(PickedNameSupport.originalFileName(fromStableCopy: notUUID), notUUID)
        XCTAssertEqual(PickedNameSupport.originalFileName(fromStableCopy: "short.png"), "short.png")
    }

    func testFailureNameAppliesProviderExtensionToSuggestedName() {
        XCTAssertEqual(
            PickedNameSupport.failureName(
                suggestedName: "IMG_1234",
                loadTypeIdentifier: UTType.image.identifier,
                registeredTypeIdentifiers: [UTType.jpeg.identifier],
                deliveredURL: nil
            ),
            "IMG_1234.jpeg"
        )
    }

    func testFailureNameSwapsKnownDifferentExtension() {
        XCTAssertEqual(
            PickedNameSupport.failureName(
                suggestedName: "IMG_1234.heic",
                loadTypeIdentifier: UTType.image.identifier,
                registeredTypeIdentifiers: [UTType.jpeg.identifier],
                deliveredURL: nil
            ),
            "IMG_1234.jpeg"
        )
    }

    func testFailureNameWithoutSuggestedNameUsesFileAndExtension() {
        XCTAssertEqual(
            PickedNameSupport.failureName(
                suggestedName: nil,
                loadTypeIdentifier: UTType.movie.identifier,
                registeredTypeIdentifiers: [UTType.quickTimeMovie.identifier],
                deliveredURL: nil
            ),
            "file.mov"
        )
    }

    func testFailureNameWithoutKnownExtensionKeepsSuggestedName() {
        XCTAssertEqual(
            PickedNameSupport.failureName(
                suggestedName: "Scan",
                loadTypeIdentifier: UTType.data.identifier,
                registeredTypeIdentifiers: [],
                deliveredURL: nil
            ),
            "Scan"
        )
    }

    func testFailureNameUsesDeliveredFileWhenPresent() {
        XCTAssertEqual(
            PickedNameSupport.failureName(
                suggestedName: "IMG_1234",
                loadTypeIdentifier: UTType.image.identifier,
                registeredTypeIdentifiers: [UTType.png.identifier],
                deliveredURL: stableURL
            ),
            "IMG_1234.jpeg"
        )
    }
}

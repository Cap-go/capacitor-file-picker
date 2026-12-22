import Foundation
import UniformTypeIdentifiers

enum PickLoadError: Error {
    case timeout
    case missingFile
    case copyFailed(String)
}

/// Per-item copy budget measured with `systemUptime` so wall-clock adjustments cannot extend it.
struct ItemDeadline {
    private let startUptime = ProcessInfo.processInfo.systemUptime
    private let budget: TimeInterval

    init(budgetSeconds: TimeInterval) {
        budget = budgetSeconds
    }

    var isExpired: Bool {
        ProcessInfo.processInfo.systemUptime - startUptime > budget
    }

    var remaining: TimeInterval {
        max(0, budget - (ProcessInfo.processInfo.systemUptime - startUptime))
    }

    func assertNotExpired() throws {
        if isExpired {
            throw PickLoadError.timeout
        }
    }
}

/// Remembers the file a provider delivered, so a failure after delivery (copy error or deadline)
/// is named after the delivered file instead of a predicted one.
final class ProviderDeliveryRecord {
    private let lock = NSLock()
    private var deliveredURL: URL?

    var url: URL? {
        lock.lock()
        defer { lock.unlock() }
        return deliveredURL
    }

    func record(_ url: URL) {
        lock.lock()
        deliveredURL = url
        lock.unlock()
    }
}

enum PickFailureSupport {
    static let defaultCopyTimeoutMs = 180_000
    static let maxCopyTimeoutMs = 600_000
    /// Most picked items copied at the same time. Each in-flight item blocks one thread while the
    /// provider delivers its file, so this bounds the threads a large selection can occupy.
    static let maxConcurrentItemLoads = 4

    static func makeItemLoadQueue() -> OperationQueue {
        let queue = OperationQueue()
        queue.name = "app.capgo.filepicker.item-loads"
        queue.qualityOfService = .userInitiated
        queue.maxConcurrentOperationCount = maxConcurrentItemLoads
        return queue
    }

    static func normalizeCopyTimeout(_ value: Int?) -> Int {
        let raw = value ?? defaultCopyTimeoutMs
        if raw <= 0 {
            return defaultCopyTimeoutMs
        }
        return min(raw, maxCopyTimeoutMs)
    }

    static func failurePayload(index: Int, name: String, reason: String, message: String) -> [String: Any] {
        return [
            "index": index,
            "name": name,
            "reason": reason,
            "message": message
        ]
    }

    static func reason(for error: Error) -> String {
        if case PickLoadError.timeout = error {
            return "timeout"
        }

        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain {
            switch nsError.code {
            case NSFileReadNoSuchFileError, NSFileNoSuchFileError:
                return "gone"
            case NSFileReadNoPermissionError:
                return "denied"
            default:
                return "transient"
            }
        }

        return "transient"
    }

    static func message(for error: Error) -> String {
        if case PickLoadError.timeout = error {
            return "Timed out while loading the selected file"
        }
        if case PickLoadError.missingFile = error {
            return "The selected file could not be loaded"
        }
        if case PickLoadError.copyFailed(let detail) = error {
            return detail
        }
        let description = (error as NSError).localizedDescription
        return description.isEmpty ? "Failed to load the selected file" : description
    }
}
enum PickedNameSupport {
    /// Length of `UUID().uuidString` plus the `_` separator used by stable copies.
    private static let stableCopyPrefixLength = 37

    /// Name to return for a photo library item.
    ///
    /// Uses the provider's suggested name when it has one, and keeps the delivered
    /// file's extension so callers can use `name` as an upload or export filename.
    static func displayName(suggestedName: String?, deliveredURL: URL) -> String {
        let deliveredExtension = deliveredURL.pathExtension
        let trimmed = suggestedName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            let original = originalFileName(fromStableCopy: deliveredURL.lastPathComponent)
            if !original.isEmpty, !original.hasPrefix(".") {
                return original
            }
            return deliveredExtension.isEmpty ? "file" : "file.\(deliveredExtension)"
        }
        return applyingExtension(deliveredExtension, to: trimmed)
    }

    /// Keeps `name` when it already ends with `fileExtension`, swaps a known but different
    /// file type extension, and otherwise appends `fileExtension`.
    /// Name to report when a photo library item failed to load.
    ///
    /// When the provider already delivered a file, this matches `displayName`. Otherwise the
    /// extension comes from the first registered type that conforms to the type used for loading,
    /// so a failure is named like the file would have been.
    static func failureName(
        suggestedName: String?,
        loadTypeIdentifier: String,
        registeredTypeIdentifiers: [String],
        deliveredURL: URL?
    ) -> String {
        if let deliveredURL = deliveredURL {
            return displayName(suggestedName: suggestedName, deliveredURL: deliveredURL)
        }
        let fileExtension = expectedExtension(
            loadTypeIdentifier: loadTypeIdentifier,
            registeredTypeIdentifiers: registeredTypeIdentifiers
        )
        let trimmed = suggestedName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            return fileExtension.isEmpty ? "file" : "file.\(fileExtension)"
        }
        return applyingExtension(fileExtension, to: trimmed)
    }

    static func expectedExtension(loadTypeIdentifier: String, registeredTypeIdentifiers: [String]) -> String {
        let loadType = UTType(loadTypeIdentifier)
        for identifier in [loadTypeIdentifier] + registeredTypeIdentifiers {
            guard let type = UTType(identifier), type.isDynamic == false else { continue }
            let matchesLoadType = identifier == loadTypeIdentifier || (loadType.map { type.conforms(to: $0) } ?? true)
            if matchesLoadType, let fileExtension = type.preferredFilenameExtension, !fileExtension.isEmpty {
                return fileExtension
            }
        }
        return ""
    }

    static func applyingExtension(_ fileExtension: String, to name: String) -> String {
        if fileExtension.isEmpty {
            return name
        }
        let nameURL = URL(fileURLWithPath: name)
        let currentExtension = nameURL.pathExtension
        if currentExtension.caseInsensitiveCompare(fileExtension) == .orderedSame {
            return name
        }
        let base = nameURL.deletingPathExtension().lastPathComponent
        if !currentExtension.isEmpty, !base.isEmpty, isKnownFileExtension(currentExtension) {
            return "\(base).\(fileExtension)"
        }
        return "\(name).\(fileExtension)"
    }

    /// Strips the `UUID_` prefix that stable copies add in front of the provider file name.
    static func originalFileName(fromStableCopy fileName: String) -> String {
        guard fileName.count > stableCopyPrefixLength else {
            return fileName
        }
        let separatorIndex = fileName.index(fileName.startIndex, offsetBy: stableCopyPrefixLength - 1)
        guard fileName[separatorIndex] == "_",
              UUID(uuidString: String(fileName[..<separatorIndex])) != nil else {
            return fileName
        }
        return String(fileName[fileName.index(after: separatorIndex)...])
    }

    private static func isKnownFileExtension(_ fileExtension: String) -> Bool {
        guard let type = UTType(filenameExtension: fileExtension) else {
            return false
        }
        return !type.isDynamic
    }
}

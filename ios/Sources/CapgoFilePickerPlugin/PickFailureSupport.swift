import Foundation

enum PickLoadError: Error {
    case timeout
    case missingFile
    case copyFailed(String)
}

enum PickFailureSupport {
    static let defaultCopyTimeoutMs = 180_000
    static let maxCopyTimeoutMs = 600_000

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
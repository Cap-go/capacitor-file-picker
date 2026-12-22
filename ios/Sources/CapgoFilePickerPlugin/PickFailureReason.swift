import Foundation

enum PickFailureReason: String {
    case gone
    case denied
    case transient
    case timeout
}

enum PickFailureMapper {
    /// Per-item load timeout in seconds. Items still loading after this are reported as `timeout`.
    static let perItemTimeoutSeconds: TimeInterval = 120

    static func classify(_ error: Error) -> PickFailureReason {
        let nsError = error as NSError

        if nsError.domain == NSCocoaErrorDomain {
            switch nsError.code {
            case NSFileReadNoSuchFileError, NSFileNoSuchFileError:
                return .gone
            case NSFileReadNoPermissionError:
                return .denied
            default:
                break
            }
        }

        if nsError.domain == NSURLErrorDomain {
            return .transient
        }

        if nsError.domain == "CKErrorDomain" || nsError.domain == "PHPhotosErrorDomain" {
            return .transient
        }

        if error is CancellationError {
            return .timeout
        }

        return .transient
    }

    static func failurePayload(
        index: Int,
        name: String,
        reason: PickFailureReason,
        message: String
    ) -> [String: Any] {
        [
            "index": index,
            "name": name,
            "reason": reason.rawValue,
            "message": message,
        ]
    }

    static func failurePayload(index: Int, name: String, error: Error) -> [String: Any] {
        let reason = classify(error)
        let message = (error as NSError).localizedDescription
        return failurePayload(
            index: index,
            name: name,
            reason: reason,
            message: message.isEmpty ? String(describing: type(of: error)) : message
        )
    }
}
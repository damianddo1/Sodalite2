import Foundation

/// Why a request did not go through, in words that say what to do about it.
enum RequestFailure {
    static func text(for error: Error) -> String {
        switch error {
        case SeerrRequestError.noSeasonsAvailable:
            return String(localized: "request.error.alreadyRequested")
        case let error as APIError:
            switch error {
            case .httpError(409, _):
                return String(localized: "request.error.alreadyRequested")
            case .httpError(403, let data):
                // Seerr answers a used-up quota and a missing right with the same number, and only its
                // own words, which are always English, tell them apart.
                let reason = APIError.extractErrorMessage(from: data)?.lowercased() ?? ""
                return reason.contains("quota")
                    ? String(localized: "request.error.limitReached") : String(localized: "request.error.notAllowed")
            case .unauthorized:
                return String(localized: "request.error.signedOut")
            case .networkError, .serverUnreachable, .timeout, .httpError(500..., _):
                return String(localized: "request.error.notAnswering")
            default:
                return ErrorText.user(for: error)
            }
        case is URLError:
            return String(localized: "request.error.notAnswering")
        default:
            return ErrorText.user(for: error)
        }
    }
}

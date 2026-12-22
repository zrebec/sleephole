import Foundation

/// The app's own links (1.2.1, for an App Store In-App Event): `sleephole://town` and `sleephole://today`.
public enum DeepLink: String, Sendable, Equatable {
    case town, today

    /// nil for anything else: another scheme, another word, or something after the word.
    public init?(url: URL) {
        guard url.scheme?.lowercased() == "sleephole", url.path.isEmpty || url.path == "/",
              let host = url.host()?.lowercased() else { return nil }
        self.init(rawValue: host)
    }
}

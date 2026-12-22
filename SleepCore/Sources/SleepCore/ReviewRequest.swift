import Foundation

/// When to ask iOS for an App Store rating (1.2.1): only after "Continue" on the result of a complete night, never after a
/// nap or a test night. iOS itself decides whether its prompt really appears.
public enum ReviewRequest {
    /// Complete nights needed before the first request (inclusive).
    public static let minCompleteNights = 5
    /// Days between two requests (inclusive).
    public static let minDaysBetween = 120

    /// `lastAt` / `lastVersion` describe the previous request (nil = never asked). A clock moved back before it → false.
    public static func shouldAsk(outcome: Outcome?, isNap: Bool, isDebug: Bool, completeNights: Int, version: String,
                                 lastAt: Date?, lastVersion: String?, now: Date) -> Bool {
        guard outcome == .complete, !isNap, !isDebug, completeNights >= minCompleteNights,
              lastVersion != version else { return false }
        guard let lastAt else { return true }
        return now.timeIntervalSince(lastAt) >= TimeInterval(minDaysBetween) * 86_400
    }
}

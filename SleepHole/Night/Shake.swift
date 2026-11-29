import SwiftUI
import UIKit

extension Notification.Name {
    static let deviceDidShake = Notification.Name("SleepHole.deviceDidShake")
    #if DEBUG
    /// 14e1 (B48), recorder only – these never confirm anything: UIKit's own began / cancelled phases of a shake.
    static let deviceShakeBegan = Notification.Name("SleepHole.deviceShakeBegan")
    static let deviceShakeCancelled = Notification.Name("SleepHole.deviceShakeCancelled")
    #endif
}

extension UIWindow {
    #if DEBUG
    override open func motionBegan(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake { NotificationCenter.default.post(name: .deviceShakeBegan, object: nil) }
        super.motionBegan(motion, with: event)
    }

    override open func motionCancelled(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake { NotificationCenter.default.post(name: .deviceShakeCancelled, object: nil) }
        super.motionCancelled(motion, with: event)
    }
    #endif

    /// Shake → notification (used to confirm waking up, D15).
    override open func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake { NotificationCenter.default.post(name: .deviceDidShake, object: nil) }
        super.motionEnded(motion, with: event)
    }
}

extension View {
    func onShake(perform action: @escaping () -> Void) -> some View {
        onReceive(NotificationCenter.default.publisher(for: .deviceDidShake)) { _ in action() }
    }
}

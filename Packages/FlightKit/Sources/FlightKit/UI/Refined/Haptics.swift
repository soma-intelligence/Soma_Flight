import SwiftUI

// Contract
// - Name: `Haptics`, the one list of feedbacks the app plays (`.sensoryFeedback(Haptics.x, trigger:)`).
// - Use: pick by weight, never a raw `.impact(...)` in a view. Light for what happens often (a chip, a
//   toggle, a tab), stronger for what matters (a follow that went through, a removal, a failure).
// - Dosage: one feedback per user action, none for what the app does on its own (a refresh landing, a
//   push). Scrolling, typing and list updates stay silent.
// - A11y: the system already mutes them when the user turns System Haptics off.

/// The app's haptic vocabulary, from light to strong.
public enum Haptics {
    /// A choice among a few (a tab, a year chip, a segmented filter): the lightest tick.
    public static let select: SensoryFeedback = .selection
    /// A frequent tap that changes something small (a threshold crossed while dragging, a toggle).
    public static let tap: SensoryFeedback = .impact(weight: .light)
    /// A destructive gesture armed or done (swipe to delete past its point, a removal with Undo).
    public static let destructive: SensoryFeedback = .impact(weight: .medium)
    /// An important action that went through (a flight followed, a pass added, a sign-in link sent).
    public static let success: SensoryFeedback = .success
    /// Something the user asked for failed and says why.
    public static let error: SensoryFeedback = .error
}

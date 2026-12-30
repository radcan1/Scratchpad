import SwiftUI

extension View {
    /// The whole-table VoiceOver gestures, in the style of THETA Poker Pro.
    /// Applied to each element, not only the container, because the scroll view would
    /// otherwise take the three-finger swipe for itself.
    func tableGestures(_ model: GameModel) -> some View {
        accessibilityAction(.magicTap) { model.primaryGesture() }
            .accessibilityAction(.escape) { model.foldGesture() }
            .accessibilityScrollAction { edge in
                if edge == .top || edge == .bottom { model.raiseGesture() }
            }
    }
}

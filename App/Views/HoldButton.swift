import AppKit
import SwiftUI

/// Geri alınamayan işler için: tek tıklama yetmez, dolana kadar basılı tutmak gerekir.
struct HoldButton: View {
    static let duration = 1.2
    let title: LocalizedStringKey
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var isPressing = false

    var body: some View {
        Text(title)
            .fontWeight(.medium)
            .foregroundStyle(isEnabled ? AnyShapeStyle(.white) : AnyShapeStyle(.tertiary))
            .padding(.horizontal, 16)
            .frame(height: 30)
            .background {
                ZStack(alignment: .leading) {
                    Rectangle().fill(isEnabled ? AnyShapeStyle(.red) : AnyShapeStyle(.quaternary))
                    Rectangle().fill(.black.opacity(0.3)).scaleEffect(x: isPressing ? 1 : 0, anchor: .leading)
                }
            }
            .clipShape(.capsule)
            .contentShape(.capsule)
            .onLongPressGesture(minimumDuration: Self.duration, maximumDistance: 40) {
                guard isEnabled else { return }
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
                action()
            } onPressingChanged: { pressing in
                withAnimation(pressing ? .linear(duration: Self.duration) : .easeOut(duration: 0.2)) {
                    isPressing = pressing && isEnabled
                }
            }
            .accessibilityElement()
            .accessibilityLabel(title)
            .accessibilityAddTraits(.isButton)
            // VoiceOver kendi etkinleştirme hareketini kullanır, basılı tutamaz.
            .accessibilityAction { if isEnabled { action() } }
    }
}

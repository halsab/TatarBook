import SwiftUI

/// Use the same native bar strategy as the reader's LessonToolbar: the
/// scroll's last item gets its real safe-area clearance and the OS supplies
/// the translucent scroll-edge transition. No artificial glass or tab offset.
struct QuizBottomBar<Controls: View>: ViewModifier {
    var visible = true
    @ViewBuilder var controls: () -> Controls

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content
                .safeAreaBar(edge: .bottom, spacing: 0) { bar }
                .scrollEdgeEffectStyle(.soft, for: .bottom)
        } else {
            legacyBar(content)
        }
        #else
        legacyBar(content)
        #endif
    }

    @ViewBuilder private var bar: some View {
        if visible {
            controls()
                .font(.callout.weight(.semibold))
                .controlSize(.regular)
                .padding(.horizontal)
                .padding(.vertical, 4)
        }
    }

    private func legacyBar(_ content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            bar.background(.ultraThinMaterial)
        }
    }
}

// Shared neutral native action controls. Avoid the prominent glass variant
// and override the global accent with semantic primary, not a custom fill.
struct NeutralActionButtonStyle: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glass).tint(.primary)
        } else {
            content.buttonStyle(.bordered).tint(.primary)
        }
        #else
        content.buttonStyle(.bordered).tint(.primary)
        #endif
    }
}

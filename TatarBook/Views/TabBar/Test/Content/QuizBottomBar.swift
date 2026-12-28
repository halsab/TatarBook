import SwiftUI

/// Use the same native bar strategy as the reader's LessonToolbar: the
/// scroll's last item gets its real safe-area clearance and the OS supplies
/// the translucent scroll-edge transition. No artificial glass or tab offset.
struct QuizBottomBar<Controls: View>: ViewModifier {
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

    private var bar: some View {
        controls()
            .controlSize(.large)
            .padding(.horizontal)
            .padding(.vertical, 8)
    }

    private func legacyBar(_ content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            bar.background(.ultraThinMaterial)
        }
    }
}

struct QuizPrimaryButtonStyle: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glassProminent)
        } else {
            content.buttonStyle(.borderedProminent)
        }
        #else
        content.buttonStyle(.borderedProminent)
        #endif
    }
}

struct QuizSecondaryButtonStyle: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glass)
        } else {
            content.buttonStyle(.bordered)
        }
        #else
        content.buttonStyle(.bordered)
        #endif
    }
}


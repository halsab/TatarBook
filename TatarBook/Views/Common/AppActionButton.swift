import SwiftUI

/// The original course action controls used a 44-point minimum label height.
/// Keep that intrinsic sizing across native styles and allow long labels to wrap.
struct AppActionButton<Label: View>: View {
    @Environment(AppManager.self) private var app: AppManager?
    @Environment(\.isEnabled) private var isEnabled
    let action: () -> Void
    @ViewBuilder var label: () -> Label

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            // Neutral native glass, with the selected tint on the label only.
            button.buttonStyle(.glass).tint(.primary)
        } else {
            button.buttonStyle(.bordered)
        }
        #else
        button.buttonStyle(.bordered)
        #endif
    }

    private var button: some View {
        Button(action: action) {
            label()
                .font(.callout.weight(.semibold))
                .foregroundStyle(isEnabled ? (app?.tintColor ?? Color.accentColor) : Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: 44, minHeight: 44)
        }
    }
}

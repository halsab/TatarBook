import SwiftUI

struct LibraryReaderControls: View {
    let script: LibraryScript
    let percent: Int
    let showsProgress: Bool
    let hasOutline: Bool
    let onScript: () -> Void
    let onOutline: () -> Void
    let onSettings: () -> Void
    @Environment(AppManager.self) private var app
    @Namespace private var toolGroup

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            // One system container: the close right-hand pair can blend, while
            // the wider spacing keeps the script toggle and progress separate.
            GlassEffectContainer(spacing: 6) { controls }
        } else {
            controls
        }
        #else
        controls
        #endif
    }

    private var controls: some View {
        VStack(spacing: 8) {
            HStack {
                scriptButton
                Spacer(minLength: 12)
                groupedTools
            }
            .buttonBorderShape(.capsule)
            if showsProgress { progressPill }
        }
    }

    private var outlineButton: some View {
        toolbarButton(action: onOutline) { Image(systemName: "list.bullet") }
            .accessibilityLabel("Эчтәлек")
    }

    private var settingsButton: some View {
        toolbarButton(action: onSettings) { Image(systemName: "gearshape") }
            .accessibilityLabel("Көйләү")
    }

    @ViewBuilder private var groupedTools: some View {
        if hasOutline {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                HStack(spacing: 0) {
                    outlineButton.glassEffectUnion(id: "reader-tools", namespace: toolGroup)
                    settingsButton.glassEffectUnion(id: "reader-tools", namespace: toolGroup)
                }
            } else {
                HStack(spacing: 8) { outlineButton; settingsButton }
            }
            #else
            HStack(spacing: 8) { outlineButton; settingsButton }
            #endif
        } else {
            settingsButton.buttonBorderShape(.circle)
        }
    }

    private var scriptButton: some View {
        toolbarButton(action: onScript) {
            Text(verbatim: script == .arabic ? "A" : "ع")
        }
        .buttonBorderShape(.circle)
        .accessibilityLabel(script == .arabic ? "Кирилл язуы" : "Иске имля")
    }

    /// Toolbar controls are icon buttons, not full-width course actions.
    /// The system supplies its normal button padding and interaction area.
    @ViewBuilder private func toolbarButton<Label: View>(action: @escaping () -> Void,
                                                         @ViewBuilder label: () -> Label) -> some View {
        let button = Button(action: action) {
            label()
                .font(.title3.weight(.medium))
                .foregroundStyle(app.tintColor)
        }
        .controlSize(.regular)

        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            button.buttonStyle(.glass).tint(.primary)
        } else {
            button.buttonStyle(.bordered).tint(.primary)
        }
        #else
        button.buttonStyle(.bordered).tint(.primary)
        #endif
    }

    @ViewBuilder private var progressPill: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            progressContent.glassEffect(.regular, in: .capsule)
        } else {
            progressContent.background(.ultraThinMaterial, in: Capsule())
        }
        #else
        progressContent.background(.ultraThinMaterial, in: Capsule())
        #endif
    }

    private var progressContent: some View {
        HStack(spacing: 10) {
            ProgressView(value: Double(percent), total: 100)
                .progressViewStyle(.linear)
            Text("\(percent)%")
                .font(.callout.weight(.semibold).monospacedDigit())
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Уку барышы")
        .accessibilityValue(Text("\(percent)%"))
    }
}

struct LibraryFontSizeSheet: View {
    @Binding var arabicSize: Int
    @Binding var cyrillicSize: Int

    var body: some View {
        NavigationStack {
            List {
                sizeStepper("Иске имля", size: $arabicSize)
                sizeStepper("Кирилл язуы", size: $cyrillicSize)
            }
            .listStyle(.plain)
            .navigationTitle("Текст күләме")
            .navigationBarTitleDisplayMode(.inline)
            .modifier(BookNavigationBackground())
            .toolbar { ToolbarItem(placement: .topBarTrailing) { BookSheetCloseButton() } }
        }
        .presentationDetents([.fraction(1.0 / 3.0), .medium])
        .presentationDragIndicator(.visible)
    }

    private func sizeStepper(_ title: String, size: Binding<Int>) -> some View {
        Stepper(value: size, in: LibraryReadingPreferences.minimumSize...LibraryReadingPreferences.maximumSize, step: 2) {
            HStack {
                Text(title)
                Spacer(minLength: 8)
                Text(size.wrappedValue, format: .number)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }
}

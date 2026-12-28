import SwiftUI

struct LibraryReaderControls: View {
    let script: LibraryScript
    let percent: Int
    let hasOutline: Bool
    let onScript: () -> Void
    let onOutline: () -> Void
    let onSettings: () -> Void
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
            progressPill
        }
    }

    private var outlineButton: some View {
        AppActionButton(action: onOutline) { Image(systemName: "list.bullet") }
            .accessibilityLabel("Эчтәлек")
            .disabled(!hasOutline)
    }

    private var settingsButton: some View {
        AppActionButton(action: onSettings) { Image(systemName: "gearshape") }
            .accessibilityLabel("Көйләү")
    }

    @ViewBuilder private var groupedTools: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            HStack(spacing: 0) {
                outlineButton.glassEffectUnion(id: "reader-tools", namespace: toolGroup)
                settingsButton.glassEffectUnion(id: "reader-tools", namespace: toolGroup)
            }
        } else {
            HStack(spacing: 0) { outlineButton; settingsButton }
        }
        #else
        HStack(spacing: 0) { outlineButton; settingsButton }
        #endif
    }

    private var scriptButton: some View {
        AppActionButton(action: onScript) {
            Text(verbatim: script == .arabic ? "A" : "ع")
                .font(.headline.weight(.semibold))
        }
        .buttonBorderShape(.circle)
        .accessibilityLabel(script == .arabic ? "Кирилл язуы" : "Иске имля")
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
        .padding(.vertical, 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Уку барышы")
        .accessibilityValue(Text("\(percent)%"))
    }
}

struct LibraryFontSizeSheet: View {
    @Binding var size: Int

    var body: some View {
        NavigationStack {
            List {
                Stepper(value: $size, in: LibraryReadingPreferences.minimumSize...LibraryReadingPreferences.maximumSize, step: 2) {
                    HStack {
                        Text("Текст күләме")
                        Spacer(minLength: 8)
                        Text(size, format: .number).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle("Көйләү")
            .navigationBarTitleDisplayMode(.inline)
            .modifier(BookNavigationBackground())
            .toolbar { ToolbarItem(placement: .topBarTrailing) { BookSheetCloseButton() } }
        }
        .presentationDetents([.fraction(1.0 / 3.0)])
        .presentationDragIndicator(.visible)
    }
}

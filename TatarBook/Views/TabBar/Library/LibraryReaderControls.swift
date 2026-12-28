import SwiftUI

/// A single system button style and control size for all reader icons.
/// An overlay is necessary because showing or hiding a native toolbar changes
/// the scroll view's safe area and thus its rendered pages.
private struct ReaderIconButton<Icon: View>: View {
    @Environment(AppManager.self) private var app
    let title: String
    let accent: Bool
    let action: () -> Void
    @ViewBuilder var icon: () -> Icon

    var body: some View {
        let button = Button(action: action) {
            Label {
                Text(title)
            } icon: {
                // All controls share the same intrinsic icon area, derived
                // from the actual glyphs at the system text style. This also
                // equalizes Latin/Arabic text icons with SF Symbols without
                // inventing a fixed point-sized button or touch target.
                ZStack {
                    Image(systemName: "xmark").hidden()
                    Image(systemName: "list.bullet").hidden()
                    Image(systemName: "gearshape").hidden()
                    Text(verbatim: "A").hidden()
                    Text(verbatim: "ع").hidden()
                    icon()
                }
                .font(.title3.weight(.medium))
                .foregroundStyle(accent ? app.tintColor : .primary)
            }
        }
        .labelStyle(.iconOnly)
        .controlSize(.large)
        .buttonBorderShape(.circle)
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            button.buttonStyle(.glass).buttonSizing(.fitted).tint(.primary)
        } else {
            button.buttonStyle(.bordered).tint(.primary)
        }
        #else
        button.buttonStyle(.bordered).tint(.primary)
        #endif
    }
}

private struct ReaderGlassPill: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: .capsule)
        } else {
            content.background(.ultraThinMaterial, in: Capsule())
        }
        #else
        content.background(.ultraThinMaterial, in: Capsule())
        #endif
    }
}

struct LibraryReaderHeader: View {
    let title: String
    let onClose: () -> Void

    var body: some View {
        HStack {
            // Reserve equal intrinsic native icon space for a centered title.
            closeButton.hidden().accessibilityHidden(true)
            Spacer(minLength: 8)
            Text(verbatim: title)
                .font(.headline)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .modifier(ReaderGlassPill())
            Spacer(minLength: 8)
            closeButton
        }
    }

    private var closeButton: some View {
        ReaderIconButton(title: "Ябарга", accent: true, action: onClose) {
            Image(systemName: "xmark")
        }
    }
}

struct LibraryReaderControls: View {
    let script: LibraryScript
    let pages: LibraryPageCount?
    let hasOutline: Bool
    let onScript: () -> Void
    let onOutline: () -> Void
    let onSettings: () -> Void
    @Namespace private var toolGroup

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 6) { controls }
        } else {
            controls
        }
        #else
        controls
        #endif
    }

    private var controls: some View {
        HStack(spacing: 6) {
            scriptButton.frame(maxWidth: .infinity, alignment: .leading)
            if let pages {
                Text("\(pages.total) биттән \(pages.current)")
                    .font(.callout.weight(.medium).monospacedDigit())
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .modifier(ReaderGlassPill())
                    .accessibilityLabel("\(pages.total) биттән \(pages.current)")
            }
            groupedTools.frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private var scriptButton: some View {
        ReaderIconButton(title: script == .arabic ? "Кирилл язуы" : "Иске имля",
                         accent: true, action: onScript) {
            Text(verbatim: script == .arabic ? "A" : "ع")
        }
    }

    private var outlineButton: some View {
        ReaderIconButton(title: "Эчтәлек", accent: true, action: onOutline) {
            Image(systemName: "list.bullet")
        }
    }

    private var settingsButton: some View {
        ReaderIconButton(title: "Көйләү", accent: true, action: onSettings) {
            Image(systemName: "gearshape")
        }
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
                HStack(spacing: 6) { outlineButton; settingsButton }
            }
            #else
            HStack(spacing: 6) { outlineButton; settingsButton }
            #endif
        } else {
            settingsButton
        }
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

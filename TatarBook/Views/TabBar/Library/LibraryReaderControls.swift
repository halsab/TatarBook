import SwiftUI

/// Native toolbar content. No standalone button styles or control sizes:
/// SwiftUI gives these items exactly the same metrics and glass grouping
/// behavior as the close and outline items in the other app sections.
struct LibraryReaderToolbar: ToolbarContent {
    let script: LibraryScript
    let pages: LibraryPageCount?
    let hasOutline: Bool
    let onClose: () -> Void
    let onScript: () -> Void
    let onOutline: () -> Void
    let onSettings: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            BookSheetCloseButton(onClose: onClose)
        }
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            ToolbarItem(placement: .bottomBar) { scriptButton }
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItem(placement: .bottomBar) { pageLabel }
                .sharedBackgroundVisibility(.hidden)
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItemGroup(placement: .bottomBar) {
                if hasOutline { outlineButton }
                settingsButton
            }
        } else {
            standardBottomItems
        }
        #else
        standardBottomItems
        #endif
    }

    private var standardBottomItems: some ToolbarContent {
        ToolbarItemGroup(placement: .bottomBar) {
            scriptButton
            Spacer()
            pageLabel
            Spacer()
            if hasOutline { outlineButton }
            settingsButton
        }
    }

    private var scriptButton: some View {
        // A toolbar can promote a Label's title instead of its icon. Give the
        // native button only the intended visible glyph, with a separate
        // accessibility label rather than a second visible title.
        Button(action: onScript) {
            Text(verbatim: script == .arabic ? "A" : "ع")
                .font(.title3)
        }
        .accessibilityLabel(script == .arabic ? "Кирилл язуы" : "Иске имля")
    }

    @ViewBuilder private var pageLabel: some View {
        if let pages {
            let label = Text(verbatim: "\(pages.current)/\(pages.total)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .accessibilityLabel("\(pages.total) биттән \(pages.current)")
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                label.glassEffect(.regular, in: .capsule)
            } else {
                label.background(.ultraThinMaterial, in: Capsule())
            }
            #else
            label.background(.ultraThinMaterial, in: Capsule())
            #endif
        } else {
            Text(" ").font(.caption)
                .accessibilityHidden(true)
        }
    }

    private var outlineButton: some View {
        Button("Эчтәлек", systemImage: "list.bullet", action: onOutline)
    }

    private var settingsButton: some View {
        Button("Көйләү", systemImage: "gearshape", action: onSettings)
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

/// Literal Cyrillic counterpart of one authored source block. Same compact
/// native presentation as dictionary lookup and the book's answer sheets.
struct LibraryParagraphReadingSheet: View {
    let reading: String
    let size: Int
    @State private var detent: PresentationDetent = .fraction(1.0 / 3.0)

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(verbatim: reading)
                    .font(.system(size: CGFloat(size), design: .serif))
                    .lineSpacing(CGFloat(size) * 0.22)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .environment(\.layoutDirection, .leftToRight)
            .navigationTitle("Кирилл язуы")
            .navigationBarTitleDisplayMode(.inline)
            .modifier(BookNavigationBackground())
            .toolbar { ToolbarItem(placement: .topBarTrailing) { BookSheetCloseButton() } }
        }
        .presentationDetents([.fraction(1.0 / 3.0), .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .presentationContentInteraction(.scrolls)
    }
}

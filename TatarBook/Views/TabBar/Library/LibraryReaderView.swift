import SwiftUI
import Observation

private struct LibraryParagraphFrames: PreferenceKey {
    static let defaultValue: [String: LibraryParagraphExtent] = [:]
    static func reduce(value: inout [String: LibraryParagraphExtent], nextValue: () -> [String: LibraryParagraphExtent]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

/// Geometry changes stay local to the reader; only an integer progress value
/// and layout-height changes are observed by its controls. Never persist pixels.
@MainActor @Observable
private final class LibraryReaderTracking {
    let layout: LibraryWorkLayout
    private(set) var progressPercent: Int
    private(set) var visibleHeight: Double = 0
    @ObservationIgnored private(set) var position: LibraryReadingPosition?
    @ObservationIgnored var extents: [String: LibraryParagraphExtent] = [:]
    @ObservationIgnored var viewport = LibraryViewport()
    @ObservationIgnored var pending: LibraryReadingPosition?
    @ObservationIgnored var requestedY: Double?
    @ObservationIgnored var userScrolling = false
    @ObservationIgnored var restoreArmed = false
    @ObservationIgnored private var initialUnvisited: Bool

    init(work: LibraryWork, saved: LibraryReadingPosition?) {
        let resolved = LibraryWorkLayout(work)
        let address = resolved.restored(saved)
        layout = resolved
        position = address
        progressPercent = Int((resolved.progress(address) * 100).rounded(.down))
        pending = address
        initialUnvisited = saved == nil
    }

    func beginRestore(_ address: LibraryReadingPosition?) {
        position = layout.restored(address)
        progressPercent = Int((layout.progress(position) * 100).rounded(.down))
        pending = position
        requestedY = nil
        extents = [:]
        userScrolling = false
        restoreArmed = false
    }

    func setViewport(_ value: LibraryViewport) {
        viewport = value
        if abs(visibleHeight - value.visibleHeight) > 0.5 { visibleHeight = value.visibleHeight }
    }

    func updateAddress(revision: Int) {
        guard let address = viewport.address(in: extents, revision: revision) else { return }
        position = address
        progressPercent = Int((layout.progress(address) * 100).rounded(.down))
    }

    func finishRestore() {
        if initialUnvisited, viewport.maxTop <= 1, let position {
            // Every source paragraph fits in the visible area.
            self.position = LibraryReadingPosition(paragraphID: position.paragraphID, fraction: position.fraction,
                                                   atEnd: true, headingID: position.headingID)
            progressPercent = 100
        }
        initialUnvisited = false
        pending = nil
        requestedY = nil
        restoreArmed = false
    }

    func beginUserScroll() {
        // A genuine new gesture always wins over a programmatic restoration.
        initialUnvisited = false
        pending = nil
        requestedY = nil
        restoreArmed = false
        userScrolling = true
    }
}

struct LibraryReaderView: View {
    @Environment(AppManager.self) private var app
    @Environment(\.scenePhase) private var phase
    let destination: LibraryReaderDestination
    @State private var preferences: LibraryReadingPreferences
    @State private var tracking: LibraryReaderTracking
    @State private var scroll = ScrollPosition(idType: String.self)
    @State private var revision = 0
    @State private var controlsVisible = true
    @State private var activeSheet: ReaderSheet?
    @State private var pendingSection: String?
    @Namespace private var contentSpace
    private let words: InlineWordIndex
    private let pageMargin: CGFloat = 24

    private enum ReaderSheet: Identifiable {
        case outline, settings, word(WordLookupDestination)
        var id: String {
            switch self {
            case .outline: "outline"
            case .settings: "settings"
            case let .word(destination): destination.id.absoluteString
            }
        }
    }

    init(destination: LibraryReaderDestination) {
        self.destination = destination
        _preferences = State(initialValue: destination.state.preferences)
        _tracking = State(initialValue: LibraryReaderTracking(work: destination.work,
            saved: destination.state.positions[destination.work.id]))
        words = InlineWordIndex(destination.library.links)
    }

    var body: some View {
        NavigationStack {
            readingScroll
                .modifier(QuizBottomBar(visible: controlsVisible) {
                    LibraryReaderControls(script: preferences.script, percent: tracking.progressPercent,
                                          hasOutline: !tracking.layout.outline.isEmpty,
                                          onScript: switchScript,
                                          onOutline: { activeSheet = .outline },
                                          onSettings: { activeSheet = .settings })
                })
                .navigationBarTitleDisplayMode(.inline)
                .modifier(BookNavigationBackground())
                .toolbar(controlsVisible ? .visible : .hidden, for: .navigationBar)
                .toolbar {
                    if controlsVisible {
                        ToolbarItem(placement: .topBarTrailing) { BookSheetCloseButton(onClose: persist) }
                    }
                }
                .sheet(item: $activeSheet, onDismiss: jumpToSection) { sheet in
                    switch sheet {
                    case .outline:
                        BookOutline(current: tracking.position.flatMap { tracking.layout.sectionID(for: $0.paragraphID) },
                                    libraryOutline: tracking.layout.outline) { section in
                            pendingSection = section
                            activeSheet = nil
                        }
                        .presentationDetents([.medium, .large])
                        .presentationDragIndicator(.visible)
                    case .settings:
                        LibraryFontSizeSheet(size: Binding(get: { preferences.textSize }, set: changeTextSize))
                    case let .word(lookup):
                        WordLookupSheet(words: lookup.words)
                    }
                }
        }
        .onChange(of: phase) { _, value in if value != .active { persist() } }
        .onDisappear { persist() }
    }

    private var readingScroll: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: paragraphSpacing) {
                ForEach(tracking.layout.rows) { row in
                    sourceRow(row)
                        .id(row.id)
                        .background {
                            GeometryReader { geometry in
                                let frame = geometry.frame(in: .named(contentSpace))
                                Color.clear.preference(key: LibraryParagraphFrames.self,
                                    value: [row.id: LibraryParagraphExtent(top: Double(frame.minY), height: Double(frame.height),
                                                revision: revision, leadingParagraphID: row.leadingParagraphID)])
                            }
                        }
                }
            }
            .scrollTargetLayout()
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, pageMargin)
            .padding(.vertical, 16)
            .frame(minHeight: CGFloat(tracking.visibleHeight), alignment: .top)
            // A background hit region rather than a simultaneous ancestor tap.
            // Linked Text runs keep native openURL handling and cannot toggle chrome.
            .background {
                Color.clear.contentShape(Rectangle()).onTapGesture { toggleControls() }
            }
            // These dedicated hit regions occupy only the actual page margins,
            // so even one very long linked paragraph always leaves a way to
            // restore controls without intercepting a native dictionary link.
            .overlay(alignment: .leading) { marginHitArea }
            .overlay(alignment: .trailing) { marginHitArea }
            .coordinateSpace(name: contentSpace)
            .environment(\.openURL, OpenURLAction { openWordURL($0) })
        }
        .scrollPosition($scroll)
        .onPreferenceChange(LibraryParagraphFrames.self) { values in
            tracking.extents = values
            if let pending = tracking.pending, let target = tracking.requestedY,
               let extent = values[pending.rowID], extent.revision == revision,
               abs(tracking.viewport.target(pending, extent: extent) - target) > 1 {
                // A lazy stack can revise estimates when the target appears.
                tracking.requestedY = nil
            }
            applyRestore()
            if tracking.userScrolling { tracking.updateAddress(revision: revision) }
        }
        .onScrollGeometryChange(for: LibraryViewport.self) { geometry in
            let viewHeight = max(0, geometry.containerSize.height - geometry.contentInsets.top - geometry.contentInsets.bottom)
            return LibraryViewport(top: Double(max(0, geometry.contentOffset.y + geometry.contentInsets.top)),
                maxTop: Double(max(0, geometry.contentSize.height - viewHeight)), visibleHeight: Double(viewHeight))
        } action: { old, viewport in
            tracking.setViewport(viewport)
            if let target = tracking.requestedY {
                if abs(viewport.top - min(target, viewport.maxTop)) <= 2 {
                    tracking.finishRestore()
                } else if abs(old.maxTop - viewport.maxTop) > 1 || abs(old.visibleHeight - viewport.visibleHeight) > 1 {
                    // A safe-area or content-size change may have clamped the
                    // first request; retry the same logical target after layout.
                    scroll.scrollTo(y: CGFloat(target))
                }
            } else if tracking.pending != nil {
                applyRestore()
            } else if !tracking.userScrolling, old.visibleHeight > 0, abs(old.visibleHeight - viewport.visibleHeight) > 1 {
                // Rotation, window resizing or completion of a native safe-area
                // transition can change the viewport independently of content.
                // Re-anchor to the saved source position, not old screen pixels.
                tracking.beginRestore(tracking.position)
                revision += 1
            }
            if tracking.userScrolling { tracking.updateAddress(revision: revision) }
        }
        .onScrollPhaseChange { _, next in
            if next == .interacting || (next == .animating && tracking.pending == nil) {
                tracking.beginUserScroll()
            }
            if next == .idle, tracking.userScrolling {
                tracking.updateAddress(revision: revision)
                tracking.userScrolling = false
                persist()
            }
        }
        .task(id: revision) {
            guard let pending = tracking.pending else { return }
            // First locate the actual paragraph (including offscreen lazy rows),
            // then use its newly measured frame for within-paragraph restoration.
            await Task.yield()
            guard !Task.isCancelled, tracking.pending != nil else { return }
            tracking.restoreArmed = true
            if tracking.extents[pending.rowID]?.revision == revision {
                applyRestore()
            } else {
                scroll.scrollTo(id: pending.rowID, anchor: .top)
            }
        }
    }

    private var marginHitArea: some View {
        Color.clear.frame(width: pageMargin)
            .contentShape(Rectangle())
            .onTapGesture { toggleControls() }
    }

    private var paragraphSpacing: CGFloat {
        CGFloat(preferences.textSize) * (destination.work.kind == .poem ? 0.38 : 0.65)
    }

    @ViewBuilder private func sourceRow(_ row: LibraryWorkLayout.Row) -> some View {
        switch row {
        case let .heading(_, title, _):
            Text(verbatim: title)
                .font(.system(size: CGFloat(preferences.textSize), design: .serif).weight(.semibold))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .accessibilityAddTraits(.isHeader)
                .allowsHitTesting(false)
        case let .paragraph(paragraph):
            paragraphText(paragraph)
        }
    }

    private func paragraphText(_ paragraph: LibraryParagraph) -> some View {
        let arabic = preferences.script == .arabic
        let linked = arabic && !words.references(blockID: paragraph.id, paragraph: 0).isEmpty
        return BookMatchText(value: arabic ? paragraph.arabic : paragraph.readingTt,
                             verbatim: true, paragraph: arabic ? 0 : nil)
            .font(.system(size: CGFloat(preferences.textSize), design: .serif))
            .lineSpacing(CGFloat(preferences.textSize) * 0.20)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
            .environment(\.bookFieldNode, arabic ? paragraph.id : nil)
            .environment(\.inlineWordPresentation, linked ? InlineWordPresentation(index: words,
                color: app.tint == .monochrome ? .blue : app.tintColor) : nil)
            .allowsHitTesting(linked)
    }

    private func applyRestore() {
        guard tracking.restoreArmed, tracking.visibleHeight > 0,
              tracking.requestedY == nil, let pending = tracking.pending,
              let extent = tracking.extents[pending.rowID], extent.revision == revision,
              extent.height > 0 else { return }
        let target = tracking.viewport.target(pending, extent: extent)
        tracking.requestedY = target
        let clamped = min(target, tracking.viewport.maxTop)
        if abs(tracking.viewport.top - clamped) <= 2, tracking.visibleHeight > 0 {
            tracking.finishRestore()
        } else {
            scroll.scrollTo(y: CGFloat(target))
        }
    }

    private func preservePosition(then change: () -> Void) {
        if tracking.userScrolling { tracking.updateAddress(revision: revision) }
        let address = tracking.position
        tracking.beginRestore(address)
        change()
        revision += 1
    }

    private func toggleControls() {
        // Let system bars perform their native transition; do not animate the
        // content geometry ourselves while restoring a reading anchor.
        preservePosition { controlsVisible.toggle() }
    }

    private func switchScript() {
        preservePosition { preferences.script = preferences.script == .arabic ? .cyrillic : .arabic }
        persist()
    }

    private func changeTextSize(_ size: Int) {
        guard size != preferences.textSize else { return }
        preservePosition { preferences.setTextSize(size) }
        persist()
    }

    private func jumpToSection() {
        guard let id = pendingSection else { return }
        pendingSection = nil
        guard let position = tracking.layout.position(in: id) else { return }
        tracking.beginRestore(position)
        revision += 1
        persist()
    }

    private func openWordURL(_ url: URL) -> OpenURLAction.Result {
        guard url.scheme == InlineWordReference.scheme else { return .systemAction }
        guard preferences.script == .arabic, activeSheet == nil,
              let reference = words.reference(for: url),
              tracking.layout.paragraphs.contains(where: { $0.id == reference.blockID }),
              let entries = destination.course.words(for: reference) else { return .discarded }
        activeSheet = .word(WordLookupDestination(reference: reference, words: entries))
        return .handled
    }

    private func persist() {
        if tracking.userScrolling { tracking.updateAddress(revision: revision) }
        guard let position = tracking.position else { return }
        LibraryReadingState.persist(source: destination.source, workID: destination.work.id,
                                     position: position, progress: tracking.layout.progress(position), preferences: preferences)
    }
}

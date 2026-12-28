import SwiftUI
import Observation

private struct LibraryParagraphFrames: PreferenceKey {
    static let defaultValue: [String: LibraryParagraphExtent] = [:]
    static func reduce(value: inout [String: LibraryParagraphExtent], nextValue: () -> [String: LibraryParagraphExtent]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

/// Geometry changes stay local to the reader; only rendered page counts
/// and layout-height changes are observed by its controls. Never persist pixels.
@MainActor @Observable
private final class LibraryReaderTracking {
    let layout: LibraryWorkLayout
    private(set) var pages: LibraryPageCount?
    private(set) var visibleHeight: Double = 0
    @ObservationIgnored private(set) var position: LibraryReadingPosition?
    @ObservationIgnored var extents: [String: LibraryParagraphExtent] = [:]
    @ObservationIgnored var viewport = LibraryViewport()
    @ObservationIgnored var pending: LibraryReadingPosition?
    @ObservationIgnored var requestedY: Double?
    @ObservationIgnored var userScrolling = false
    @ObservationIgnored var restoreArmed = false

    init(work: LibraryWork, saved: LibraryReadingPosition?) {
        let resolved = LibraryWorkLayout(work)
        let address = resolved.restored(saved)
        layout = resolved
        position = address
        pending = address
    }

    func beginRestore(_ address: LibraryReadingPosition?) {
        position = layout.restored(address)
        pending = position
        pages = nil
        requestedY = nil
        extents = [:]
        userScrolling = false
        restoreArmed = false
    }

    func setViewport(_ value: LibraryViewport) {
        viewport = value
        if abs(visibleHeight - value.visibleHeight) > 0.5 { visibleHeight = value.visibleHeight }
    }

    func refreshPages(revision: Int) {
        guard viewport.visibleHeight > 0, let firstID = layout.rowIDs.first,
              let lastID = layout.rowIDs.last, let first = extents[firstID],
              let last = extents[lastID], first.revision == revision,
              last.revision == revision else { return }
        pages = viewport.pageCount(firstContentTop: first.top, lastContentBottom: last.top + last.height)
    }

    func updateAddress(revision: Int) {
        guard let lastRowID = layout.rows.last?.id,
              let address = viewport.address(in: extents, revision: revision, lastRowID: lastRowID) else { return }
        position = address
    }

    func reconcileMeasuredPosition(revision: Int) {
        let singlePage = viewport.fitsInViewport(in: extents, revision: revision, rowIDs: layout.rowIDs)
        let measuredEnd = layout.rows.last.map {
            viewport.reachedEnd(in: extents, revision: revision, lastRowID: $0.id)
        } ?? false
        // Geometry preferences can arrive just after the scroll phase becomes idle.
        if userScrolling || singlePage || measuredEnd { updateAddress(revision: revision) }
    }

    func finishRestore(revision: Int) {
        updateAddress(revision: revision)
        reconcileMeasuredPosition(revision: revision)
        pending = nil
        requestedY = nil
        restoreArmed = false
    }

    func beginUserScroll() {
        // A genuine new gesture always wins over a programmatic restoration.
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
    @State private var readingClearance = LibraryReadingClearance.zero
    @State private var measuredViewportSize: CGSize?
    @State private var activeSheet: ReaderSheet?
    @State private var pendingPageTap: Task<Void, Never>?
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
        words = InlineWordIndex(destination.work.links)
    }

    var body: some View {
        GeometryReader { viewport in
            let deviceFrame = viewport.frame(in: .global)
            NavigationStack {
                // Measure the native navigation content's *safe* frame
                // before creating our full-viewport reading host.
                GeometryReader { safeHost in
                    let measured = LibraryReadingClearance(
                        viewport: deviceFrame, safeHost: safeHost.frame(in: .global),
                        innerTop: safeHost.safeAreaInsets.top, innerBottom: safeHost.safeAreaInsets.bottom)
                    GeometryReader { host in
                        let placement = LibraryReaderPlacement(viewport: deviceFrame, host: host.frame(in: .global))
                        readingScroll(viewportSize: placement.size, clearance: readingClearance)
                            .ignoresSafeArea(.container, edges: .vertical)
                            .frame(width: placement.size.width, height: placement.size.height)
                            .position(placement.center)
                    }
                    // The reading host still ignores native bar insets. Only
                    // its content gets the fixed, measured reading clearance.
                    .ignoresSafeArea(.container, edges: .vertical)
                    .onChange(of: measured, initial: true) { _, value in
                        captureClearance(value, for: deviceFrame.size)
                    }
                    .onChange(of: deviceFrame.size) { _, size in
                        captureClearance(measured, for: size)
                    }
                }
                .navigationTitle(Text(verbatim: destination.work.title))
                .navigationBarTitleDisplayMode(.inline)
                .navigationBarBackButtonHidden(true)
                .modifier(BookNavigationBackground())
                .toolbarVisibility(controlsVisible ? .visible : .hidden, for: .navigationBar, .bottomBar)
                .toolbar {
                    LibraryReaderToolbar(script: preferences.script, pages: tracking.pages,
                                         hasOutline: !tracking.layout.outline.isEmpty,
                                         onClose: persist,
                                         onScript: switchScript,
                                         onOutline: { activeSheet = .outline },
                                         onSettings: { activeSheet = .settings })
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
                        LibraryFontSizeSheet(arabicSize: fontSizeBinding(for: .arabic),
                                             cyrillicSize: fontSizeBinding(for: .cyrillic))
                    case let .word(lookup):
                        WordLookupSheet(words: lookup.words)
                    }
                }
            }
        }
        .onChange(of: phase) { _, value in if value != .active { persist() } }
        .onDisappear { pendingPageTap?.cancel(); persist() }
    }

    private func captureClearance(_ value: LibraryReadingClearance, for size: CGSize) {
        // The visibility transition is never a measurement trigger. Keep the
        // previous reading band through hidden rotations until native bars
        // have laid out for the new physical viewport.
        guard controlsVisible, measuredViewportSize != size, value.hasBothBars,
              value.top + value.bottom < Double(size.height) else { return }
        measuredViewportSize = size
        guard readingClearance != value else { return }
        preservePosition { readingClearance = value }
    }

    private func readingScroll(viewportSize: CGSize, clearance: LibraryReadingClearance) -> some View {
        ScrollView {
            // Exact page totals require the actual rendered height; LazyVStack
            // estimates offscreen row heights. A fully laid out, downloaded work
            // keeps the count accurate even for short and mixed-length rows.
            VStack(alignment: .leading, spacing: paragraphSpacing) {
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
            .padding(.top, 16 + CGFloat(clearance.top))
            .padding(.bottom, 16 + CGFloat(clearance.bottom))
            .frame(minHeight: viewportSize.height, alignment: .top)
            // An ancestor simultaneous tap also sees plain areas of paragraphs
            // containing native links. A dictionary URL cancels that tap before
            // it can toggle the controls (regardless of callback order).
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded { queuePageTap() })
            .coordinateSpace(name: contentSpace)
            .environment(\.openURL, OpenURLAction { openWordURL($0) })
        }
        .contentMargins(.vertical, 0, for: .scrollContent)
        .scrollPosition($scroll)
        .onPreferenceChange(LibraryParagraphFrames.self) { values in
            tracking.extents = values
            tracking.refreshPages(revision: revision)
            if let pending = tracking.pending, let target = tracking.requestedY,
               let extent = values[pending.rowID], extent.revision == revision,
               abs(tracking.viewport.target(pending, extent: extent,
                   isFirstRow: pending.rowID == tracking.layout.rowIDs.first) - target) > 1 {
                // Reflow can revise the target frame while a restore is pending.
                tracking.requestedY = nil
            }
            applyRestore()
            if tracking.pending == nil { tracking.reconcileMeasuredPosition(revision: revision) }
        }
        .onScrollGeometryChange(for: LibraryViewport.self) { geometry in
            // The outside device frame is the reading viewport, not the
            // navigation host's transient adjusted content inset. Normalize
            // the offset to the actual scroll content origin.
            let viewHeight = Double(viewportSize.height)
            return LibraryViewport(top: Double(max(0, geometry.contentOffset.y + geometry.contentInsets.top)),
                maxTop: max(0, Double(geometry.contentSize.height) - viewHeight), visibleHeight: viewHeight,
                visibleWidth: Double(viewportSize.width), readingClearance: clearance)
        } action: { old, viewport in
            tracking.setViewport(viewport)
            tracking.refreshPages(revision: revision)
            if let target = tracking.requestedY {
                if abs(viewport.top - min(target, viewport.maxTop)) <= 2 {
                    tracking.finishRestore(revision: revision)
                } else if abs(old.maxTop - viewport.maxTop) > 1 || viewport.resized(from: old) {
                    // A safe-area or content-size change may have clamped the
                    // first request; retry the same logical target after layout.
                    scroll.scrollTo(y: CGFloat(target))
                }
            } else if tracking.pending != nil {
                applyRestore()
            } else if !tracking.userScrolling, viewport.resized(from: old) {
                // Rotation, window resizing or a real window safe-area
                // change can change the viewport independently of content.
                // Re-anchor to the saved source position, not old screen pixels.
                tracking.beginRestore(tracking.position)
                revision += 1
            }
            if tracking.pending == nil { tracking.reconcileMeasuredPosition(revision: revision) }
        }
        .onScrollPhaseChange { _, next in
            if next == .interacting {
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
            // First locate the actual paragraph (including offscreen rows),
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

    private var paragraphSpacing: CGFloat {
        // A full line of separation for stanzas; a quieter paragraph interval
        // for continuous prose. Both scale with the active script.
        CGFloat(preferences.textSize) * (destination.work.kind == .poem ? 0.9 : 0.65)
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
        case let .paragraph(paragraph):
            paragraphText(paragraph)
        }
    }

    private func paragraphText(_ paragraph: LibraryParagraph) -> some View {
        let arabic = preferences.script == .arabic
        let linked = arabic && !words.references(blockID: paragraph.id, paragraph: 0).isEmpty
        return BookMatchText(value: paragraph.displayText(script: preferences.script, kind: destination.work.kind),
                             verbatim: true, paragraph: arabic ? 0 : nil)
            .font(.system(size: CGFloat(preferences.textSize), design: .serif))
            .lineSpacing(CGFloat(preferences.textSize) * (arabic ? 0.32 : 0.22))
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
            .environment(\.bookFieldNode, arabic ? paragraph.id : nil)
            .environment(\.inlineWordPresentation, linked ? InlineWordPresentation(index: words,
                color: app.tint == .monochrome ? .blue : app.tintColor) : nil)
    }

    private func applyRestore() {
        guard tracking.restoreArmed, tracking.visibleHeight > 0,
              tracking.requestedY == nil, let pending = tracking.pending,
              let extent = tracking.extents[pending.rowID], extent.revision == revision,
              extent.height > 0 else { return }
        let target = tracking.viewport.target(pending, extent: extent,
                                              isFirstRow: pending.rowID == tracking.layout.rowIDs.first)
        tracking.requestedY = target
        let clamped = min(target, tracking.viewport.maxTop)
        if abs(tracking.viewport.top - clamped) <= 2, tracking.visibleHeight > 0 {
            tracking.finishRestore(revision: revision)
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

    private func queuePageTap() {
        pendingPageTap?.cancel()
        guard activeSheet == nil else { return }
        // Native openURL and a simultaneous tap can arrive in either order.
        // Leave one short event window for the link to claim this tap.
        pendingPageTap = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(65))
            guard !Task.isCancelled, activeSheet == nil else { return }
            toggleControls()
        }
    }

    private func toggleControls() {
        // The native toolbar transition leaves the reader's explicit window
        // frame unchanged. Never invalidate the source anchor on a chrome tap.
        withAnimation(AppMotion.change) { controlsVisible.toggle() }
    }

    private func switchScript() {
        preservePosition { preferences.script = preferences.script == .arabic ? .cyrillic : .arabic }
        persist()
    }

    private func fontSizeBinding(for script: LibraryScript) -> Binding<Int> {
        Binding(get: { preferences.size(for: script) }, set: { changeTextSize($0, for: script) })
    }

    private func changeTextSize(_ size: Int, for script: LibraryScript) {
        guard size != preferences.size(for: script) else { return }
        if script == preferences.script {
            preservePosition { preferences.setTextSize(size, for: script) }
        } else {
            preferences.setTextSize(size, for: script)
        }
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
        pendingPageTap?.cancel()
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

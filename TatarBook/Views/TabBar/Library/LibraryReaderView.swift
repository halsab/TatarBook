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
    private(set) var atEnd = false
    @ObservationIgnored private(set) var visibleHeight: Double = 0
    @ObservationIgnored private(set) var position: LibraryReadingPosition?
    @ObservationIgnored private(set) var extents: [String: LibraryParagraphExtent] = [:]
    @ObservationIgnored private var measuredRows: LibraryMeasuredRows?
    @ObservationIgnored var viewport = LibraryViewport()
    @ObservationIgnored var pending: LibraryReadingPosition?
    @ObservationIgnored var requestedY: Double?
    @ObservationIgnored var userScrolling = false
    @ObservationIgnored var restoreArmed = false

    init(layout: LibraryWorkLayout, saved: LibraryReadingPosition?) {
        self.layout = layout
        let address = layout.restored(saved)
        position = address
        pending = address
    }

    func beginRestore(_ address: LibraryReadingPosition?) {
        position = layout.restored(address)
        pending = position
        pages = nil
        atEnd = false
        requestedY = nil
        extents = [:]
        measuredRows = nil
        userScrolling = false
        restoreArmed = false
    }

    func setViewport(_ value: LibraryViewport) {
        viewport = value
        if abs(visibleHeight - value.visibleHeight) > 0.5 { visibleHeight = value.visibleHeight }
    }

    func setExtents(_ values: [String: LibraryParagraphExtent], revision: Int) {
        extents = values
        measuredRows = LibraryMeasuredRows(extents: values, revision: revision, rowIDs: layout.rowIDs)
    }

    func refreshPages(revision: Int) {
        guard viewport.visibleHeight > 0, let measuredRows, measuredRows.revision == revision,
              let firstID = layout.rowIDs.first, let lastID = layout.rowIDs.last,
              let first = measuredRows.extent(for: firstID), let last = measuredRows.extent(for: lastID) else { return }
        let next = viewport.pageCount(firstContentTop: first.top, lastContentBottom: last.top + last.height)
        if pages != next { pages = next }
    }

    func updateAddress(revision: Int) {
        guard let measuredRows, measuredRows.revision == revision,
              let lastRowID = layout.rowIDs.last,
              let address = viewport.address(in: measuredRows, lastRowID: lastRowID) else { return }
        position = address
        if atEnd != address.atEnd { atEnd = address.atEnd }
    }

    func reconcileMeasuredPosition(revision: Int) {
        guard let measuredRows, measuredRows.revision == revision, let lastRowID = layout.rowIDs.last else { return }
        let singlePage = viewport.fitsInViewport(in: measuredRows, lastRowID: lastRowID)
        let measuredEnd = viewport.reachedEnd(in: measuredRows, lastRowID: lastRowID)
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
    let onChapterSelection: ((String) -> Void)?
    let isCurrentChapter: (String) -> Bool
    @State private var preferences: LibraryReadingPreferences
    @State private var tracking: LibraryReaderTracking
    @State private var scroll = ScrollPosition(idType: String.self)
    @State private var revision = 0
    @State private var controlsVisible = true
    @State private var readingClearance = LibraryReadingClearance.zero
    @State private var measuredViewportSize: CGSize?
    @State private var nativeScrollTopInset = 0.0
    @State private var nativeScrollBottomInset = 0.0
    @State private var baselineBottomInset = 0.0
    @State private var measuredScrollViewportSize: CGSize?
    @State private var activeSheet: ReaderSheet?
    @State private var pendingPageTap: Task<Void, Never>?
    @State private var pendingPersistence: Task<Void, Never>?
    @State private var lastPersisted: PersistenceSnapshot?
    @State private var pendingSection: String?
    @Namespace private var contentSpace
    private let pageMargin: CGFloat = 24

    private struct PersistenceSnapshot: Equatable {
        let position: LibraryReadingPosition
        let progress: Double
        let preferences: LibraryReadingPreferences
    }

    private enum ReaderSheet: Identifiable {
        case outline, settings, word(WordLookupDestination)
        case paragraph(id: String, reading: String)
        var id: String {
            switch self {
            case .outline: "outline"
            case .settings: "settings"
            case let .word(destination): destination.id.absoluteString
            case let .paragraph(id, _): "paragraph:" + id
            }
        }
    }

    init(destination: LibraryReaderDestination, onChapterSelection: ((String) -> Void)? = nil,
         isCurrentChapter: @escaping (String) -> Bool = { _ in true }) {
        self.destination = destination
        self.onChapterSelection = onChapterSelection
        self.isCurrentChapter = isCurrentChapter
        _preferences = State(initialValue: destination.state.preferences)
        _tracking = State(initialValue: LibraryReaderTracking(layout: destination.prepared.layout,
            saved: destination.state.position(for: destination.work.id)))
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
                    let measurement = LibraryReadingMeasurement(viewportSize: deviceFrame.size, clearance: measured)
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
                    .onChange(of: measurement, initial: true) { _, value in
                        captureClearance(value.clearance, for: value.viewportSize)
                    }
                }
                .navigationTitle(Text(verbatim: destination.work.title))
                .navigationBarTitleDisplayMode(.inline)
                .navigationBarBackButtonHidden(true)
                .modifier(BookNavigationBackground(includesBottomBar: true))
                .toolbarVisibility(controlsVisible ? .visible : .hidden, for: .navigationBar, .bottomBar)
                .toolbar {
                    LibraryReaderToolbar(script: preferences.script, pages: tracking.pages,
                                         hasOutline: destination.collection != nil || !tracking.layout.outline.isEmpty,
                                         onClose: { persist(immediately: true) },
                                         onScript: switchScript,
                                         onOutline: { activeSheet = .outline },
                                         onSettings: { activeSheet = .settings })
                    // Native toolbar action only at the measured chapter end.
                    // It does not participate in text layout or page counting.
                    if tracking.atEnd, let next = nextReadyChapter {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Киләсе бүлек") {
                                persist(immediately: true)
                                onChapterSelection?(next.id)
                            }
                        }
                    }
                }
                .sheet(item: $activeSheet, onDismiss: jumpToSection) { sheet in
                    switch sheet {
                    case .outline:
                        readerOutline
                            .presentationDetents([.medium, .large])
                            .presentationDragIndicator(.visible)
                    case .settings:
                        LibraryFontSizeSheet(arabicSize: fontSizeBinding(for: .arabic),
                                             cyrillicSize: fontSizeBinding(for: .cyrillic))
                    case let .word(lookup):
                        WordLookupSheet(words: lookup.words)
                    case let .paragraph(_, reading):
                        LibraryParagraphReadingSheet(reading: reading, size: preferences.size(for: .cyrillic))
                    }
                }
            }
        }
        .onAppear {
            if let collectionID = destination.collection?.id, isCurrentChapter(destination.work.id) {
                LibraryReadingState.activate(source: destination.source, workID: destination.work.id, collectionID: collectionID)
            }
        }
        .onChange(of: phase) { _, value in if value != .active { persist(immediately: true) } }
        .onDisappear { pendingPageTap?.cancel(); persist(immediately: true) }
    }

    private var nextReadyChapter: LibraryWorkDescriptor? {
        guard let collection = destination.collection else { return nil }
        return destination.course.library?.nextReadyChapter(after: destination.work.id, in: collection)
    }

    @ViewBuilder private var readerOutline: some View {
        let currentSection = tracking.position.flatMap { tracking.layout.sectionID(for: $0.paragraphID) }
        if let collection = destination.collection, let library = destination.course.library {
            BookOutline(current: currentSection ?? destination.work.id, collection: collection,
                        readyIDs: Set(library.availableChapters(in: collection).map(\.id)),
                        currentChapter: destination.work.id, chapterOutline: tracking.layout.outline) { id in
                pendingSection = id
                activeSheet = nil
            }
        } else {
            BookOutline(current: currentSection, libraryOutline: tracking.layout.outline) { section in
                pendingSection = section
                activeSheet = nil
            }
        }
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
            LibraryReaderTextRows(prepared: destination.prepared, kind: destination.work.kind,
                                  script: preferences.script, size: preferences.textSize,
                                  linkColor: app.tint == .monochrome ? .blue : app.tintColor,
                                  revision: revision, contentSpace: contentSpace,
                                  onParagraphReading: openParagraphReading)
                .equatable()
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, pageMargin)
            .padding(.top, CGFloat(clearance.topPadding(nativeInset: nativeScrollTopInset)))
            .padding(.bottom, CGFloat(clearance.bottomPadding(nativeInset: nativeScrollBottomInset,
                                                               baselineInset: baselineBottomInset)))
            .frame(minHeight: max(0, viewportSize.height - CGFloat(nativeScrollTopInset + nativeScrollBottomInset)),
                   alignment: .top)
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
            tracking.setExtents(values, revision: revision)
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
            let topInset = Double(max(0, geometry.contentInsets.top))
            let bottomInset = Double(max(0, geometry.contentInsets.bottom))
            return LibraryViewport(top: Double(max(0, geometry.contentOffset.y + geometry.contentInsets.top)),
                maxTop: max(0, Double(geometry.contentSize.height) + topInset + bottomInset - viewHeight),
                visibleHeight: viewHeight, visibleWidth: Double(viewportSize.width),
                readingClearance: clearance, nativeTopInset: topInset, nativeBottomInset: bottomInset)
        } action: { old, viewport in
            tracking.setViewport(viewport)
            // Native insets are a contribution to, not an addition to, our
            // latched reading clearance. Compensate changing insets on both
            // edges, even during the native bar visibility animation.
            if controlsVisible, measuredViewportSize == viewportSize,
               measuredScrollViewportSize != viewportSize {
                measuredScrollViewportSize = viewportSize
                baselineBottomInset = viewport.nativeBottomInset
            }
            let topInsetChanged = abs(nativeScrollTopInset - viewport.nativeTopInset) > LibraryPageCount.layoutTolerance
            let bottomInsetChanged = abs(nativeScrollBottomInset - viewport.nativeBottomInset) > LibraryPageCount.layoutTolerance
            if topInsetChanged || bottomInsetChanged {
                nativeScrollTopInset = viewport.nativeTopInset
                nativeScrollBottomInset = viewport.nativeBottomInset
                if viewport.resized(from: old), !tracking.userScrolling {
                    tracking.beginRestore(tracking.position)
                    revision += 1
                    return
                }
                // The sum of explicit padding and native inset is unchanged.
                // Keep the same normalized offset if UIKit adjusted it; don't
                // invalidate text or restore a different paragraph on a chrome tap.
                if old.visibleHeight > 0, !tracking.userScrolling, tracking.pending == nil,
                   abs(viewport.top - old.top) > LibraryPageCount.layoutTolerance {
                    scroll.scrollTo(y: CGFloat(old.top))
                }
                // Only a changed top edge moves row coordinates. Bottom-only
                // updates must still refresh the range and pending restore.
                if topInsetChanged { return }
            }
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
        if let collection = destination.collection, collection.chapters.contains(where: { $0.id == id }) {
            if id != destination.work.id {
                persist(immediately: true)
                onChapterSelection?(id)
            } else if let start = tracking.layout.restored(nil) {
                onChapterSelection?(id)
                tracking.beginRestore(start)
                revision += 1
                persist()
            }
            return
        }
        guard let position = tracking.layout.position(in: id) else { return }
        tracking.beginRestore(position)
        revision += 1
        persist()
    }

    private func openParagraphReading(_ id: String) {
        // Long presses, page taps and native dictionary URLs share the same
        // sheet state. Claim the press before a delayed page tap can toggle
        // the chrome; never change the reading position or script.
        pendingPageTap?.cancel()
        guard activeSheet == nil,
              let reading = destination.prepared.paragraphReading(for: id, displayedScript: preferences.script) else { return }
        activeSheet = .paragraph(id: id, reading: reading)
    }

    private func openWordURL(_ url: URL) -> OpenURLAction.Result {
        guard url.scheme == InlineWordReference.scheme else { return .systemAction }
        pendingPageTap?.cancel()
        guard preferences.script == .arabic, activeSheet == nil,
              let reference = destination.prepared.words.reference(for: url),
              destination.prepared.paragraphs[reference.blockID] != nil,
              let entries = destination.course.words(for: reference) else { return .discarded }
        activeSheet = .word(WordLookupDestination(reference: reference, words: entries))
        return .handled
    }

    private func persist(immediately: Bool = false) {
        if tracking.userScrolling { tracking.updateAddress(revision: revision) }
        guard let position = tracking.position else { return }
        let snapshot = PersistenceSnapshot(position: position,
            progress: tracking.layout.progress(position), preferences: preferences)
        pendingPersistence?.cancel()
        guard snapshot != lastPersisted else { return }
        if immediately {
            write(snapshot)
        } else {
            // Rapid font changes or short scroll pauses coalesce to one write.
            pendingPersistence = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                write(snapshot)
            }
        }
    }

    private func write(_ snapshot: PersistenceSnapshot) {
        guard snapshot != lastPersisted else { return }
        LibraryReadingState.persist(source: destination.source, workID: destination.work.id,
            position: snapshot.position, progress: snapshot.progress, preferences: snapshot.preferences,
            collectionID: destination.collection?.id, makeCurrent: isCurrentChapter(destination.work.id))
        lastPersisted = snapshot
    }
}

/// Frozen text layout inputs are isolated from the changing page counter and
/// scroll-offset observation. A real script/font/accent/reflow still updates
/// the rows; a scroll event or chrome toggle does not rebuild their text.
private struct LibraryReaderTextRows: View, Equatable {
    let prepared: LibraryPreparedWork
    let kind: LibraryWork.Kind
    let script: LibraryScript
    let size: Int
    let linkColor: Color
    let revision: Int
    let contentSpace: Namespace.ID
    let onParagraphReading: (String) -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        // The presentation action targets the same reader state for the
        // lifetime of this frozen preparation; it is not a layout input.
        lhs.prepared === rhs.prepared && lhs.kind == rhs.kind && lhs.script == rhs.script &&
        lhs.size == rhs.size && lhs.linkColor == rhs.linkColor && lhs.revision == rhs.revision &&
        lhs.contentSpace == rhs.contentSpace
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat(size) * (kind == .poem ? 0.9 : 0.65)) {
            ForEach(prepared.layout.rows) { row in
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
    }

    @ViewBuilder private func sourceRow(_ row: LibraryWorkLayout.Row) -> some View {
        switch row {
        case let .heading(_, title, _):
            Text(verbatim: title)
                .font(.system(size: CGFloat(size), design: .serif).weight(.semibold))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .accessibilityAddTraits(.isHeader)
        case let .paragraph(paragraph):
            paragraphText(paragraph)
        }
    }

    private func paragraphText(_ paragraph: LibraryParagraph) -> some View {
        let cached = prepared.paragraphs[paragraph.id]
        let arabic = script == .arabic
        let text: Text
        if arabic, var linked = cached?.linkedArabic {
            // Exactly the same native link runs as BookMatchText; only
            // theme-dependent foreground color is applied at render time.
            let linkRanges = linked.runs.filter { $0.link != nil }.map(\.range)
            for range in linkRanges { linked[range].foregroundColor = linkColor }
            text = Text(linked).underline(false)
        } else {
            text = Text(verbatim: cached?.text(for: script) ?? paragraph.displayText(script: script, kind: kind))
        }
        return text
            .font(.system(size: CGFloat(size), design: .serif))
            .lineSpacing(CGFloat(size) * (arabic ? 0.32 : 0.22))
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
            .contentShape(Rectangle())
            // The native link tap and ScrollView keep their own recognizers.
            // A stationary long press alone requests this paragraph's reading.
            .simultaneousGesture(LongPressGesture().onEnded { _ in
                onParagraphReading(paragraph.id)
            }, including: arabic ? .all : .none)
    }
}

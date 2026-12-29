import SwiftUI

struct LibraryView: View {
    @Environment(AppManager.self) private var app

    var body: some View {
        if let course = app.course, let library = course.library {
            LibraryShelf(course: course, library: library, source: app.source)
                .id(app.source.rawValue)
        } else {
            NavigationStack {
                ContentUnavailableView("Әлегә китаплар юк", systemImage: "books.vertical")
                    .navigationTitle("Уку")
                    .navigationBarTitleDisplayMode(.inline)
                    .modifier(BookNavigationBackground())
            }
        }
    }
}

/// The modal receives the exact installed work, links and dictionary snapshot.
struct LibraryReaderDestination: Identifiable {
    let work: LibraryWork
    let prepared: LibraryPreparedWork
    let course: Course
    let source: String
    let state: LibraryReadingState
    var collection: LibraryCollection? = nil
    var id: String { collection?.id ?? work.id }
}

private struct LibraryShelf: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(AppManager.self) private var app
    let course: Course
    let library: LibraryModel
    let source: ReadingDataSource
    @State private var state = LibraryReadingState()
    @State private var stateData: Data?
    @State private var stateLoaded = false
    @State private var preparedCache: PreparedCache?
    @State private var reader: LibraryReaderDestination?
    @State private var requestedWork: LibraryWorkDescriptor?
    @State private var failedWorkID: String?

    // One bounded, source-local cache accelerates reopening the last work.
    // The verified immutable descriptor hash is the cache key.
    private struct PreparedCache {
        let hash: String
        let prepared: LibraryPreparedWork
    }

    init(course: Course, library: LibraryModel, source: ReadingDataSource) {
        self.course = course
        self.library = library
        self.source = source
    }

    private var columns: [GridItem] {
        if sizeClass == .compact {
            return [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        }
        return [GridItem(.adaptive(minimum: 175, maximum: 260), spacing: 14)]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if let id = state.lastWorkID, let last = library.shelfEntry(containing: id) {
                        continueReading(last)
                    }
                    ForEach(library.authorGroups) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(group.author)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .accessibilityAddTraits(.isHeader)
                            LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                                ForEach(group.entries) { work in
                                    let progress = shelfProgress(work)
                                    Button { open(work) } label: {
                                        cover(work, progress: progress)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(work.title + ", " + work.author)
                                    .accessibilityValue(progressLabel(work))
                                    .accessibilityHint(statusHint(for: work))
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: 1000)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding()
            }
            .navigationTitle("Уку")
            .navigationBarTitleDisplayMode(.inline)
            .modifier(BookNavigationBackground())
            .overlay {
                if library.works.isEmpty {
                    ContentUnavailableView("Әлегә китаплар юк", systemImage: "books.vertical")
                }
            }
        }
        .onAppear { reloadState() }
        .onDisappear { requestedWork = nil }
        .task(id: requestedWork) {
            guard !Task.isCancelled, let request = requestedWork else { return }
            await load(request)
        }
        .onChange(of: course.manifest) { _, _ in
            requestedWork = nil
            failedWorkID = nil
        }
        .fullScreenCover(item: $reader, onDismiss: reloadState) { destination in
            if destination.collection != nil {
                LibraryCollectionReader(destination: destination, source: source)
            } else {
                LibraryReaderView(destination: destination)
            }
        }
    }

    private func shelfProgress(_ entry: LibraryShelfEntry) -> Double? {
        switch entry {
        case let .work(work): state.progress(for: work.id)
        case .collection: nil
        }
    }

    private func progressLabel(_ entry: LibraryShelfEntry) -> Text {
        switch entry {
        case let .work(work): Text(state.progress(for: work.id), format: .percent.precision(.fractionLength(0)))
        case let .collection(collection):
            Text("\(state.completedChapters(in: collection, available: library.availableChapters(in: collection)))/\(collection.chapters.count) бүлек укылган")
        }
    }

    private func continueReading(_ work: LibraryShelfEntry) -> some View {
        let progress = shelfProgress(work)
        return Button { open(work) } label: {
            HStack(spacing: 12) {
                cover(work, progress: nil)
                    .frame(width: 72)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 10) {
                    Text("Укуны дәвам итәргә")
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    if let progress {
                        HStack(spacing: 8) {
                            ProgressView(value: progress)
                                .progressViewStyle(.linear)
                            Text(progress, format: .percent.precision(.fractionLength(0)))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        progressLabel(work)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10)
            .background(.quaternary.opacity(0.65), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Укуны дәвам итәргә: " + work.title)
        .accessibilityValue(progressLabel(work))
        .accessibilityHint(statusHint(for: work))
    }

    private func reloadState() {
        let data = LibraryReadingState.storedData(source: source.rawValue)
        guard !stateLoaded || data != stateData else { return }
        state = LibraryReadingState.decode(data)
        stateData = data
        stateLoaded = true
    }

    private func cover(_ work: LibraryShelfEntry, progress: Double?) -> some View {
        LibraryCover(work: work, progress: progress)
            .overlay {
                if entryID(for: requestedWork?.id) == work.id {
                    ProgressView()
                        .controlSize(.regular)
                        .padding(12)
                        .background(.regularMaterial, in: Circle())
                } else if entryID(for: failedWorkID) == work.id {
                    Image(systemName: "arrow.clockwise")
                        .font(.headline)
                        .padding(12)
                        .background(.regularMaterial, in: Circle())
                }
            }
    }

    private func statusHint(for work: LibraryShelfEntry) -> String {
        if entryID(for: requestedWork?.id) == work.id { return "Йөкләнә" }
        if entryID(for: failedWorkID) == work.id { return "Йөкләп булмады. Кабатларга" }
        return ""
    }

    private func entryID(for chapterID: String?) -> String? {
        chapterID.flatMap { library.shelfEntry(containing: $0)?.id }
    }

    private func open(_ work: LibraryShelfEntry) {
        reloadState()
        guard reader == nil,
              let current = library.resumeDescriptor(for: work, chapterID: state.lastChapter(for: work.id)),
              current != requestedWork else { return }
        failedWorkID = nil
        requestedWork = current
    }

    private func load(_ request: LibraryWorkDescriptor) async {
        do {
            let work = try await app.loadLibraryWork(descriptor: request, course: course, source: source)
            guard !Task.isCancelled, requestedWork == request,
                  app.source == source, app.course?.manifest == course.manifest else { return }
            let prepared: LibraryPreparedWork
            if let cached = preparedCache, cached.hash == request.sha256 {
                prepared = cached.prepared
                AppLog.library.debug("reader preparation cache hit")
            } else {
                let started = AppLog.startTime()
                prepared = try await LibraryPreparedWork.prepareAsync(work)
                AppLog.library.info("reader preparation elapsed=\(AppLog.elapsed(since: started)) paragraphs=\(prepared.layout.paragraphs.count)")
            }
            guard !Task.isCancelled, requestedWork == request,
                  app.source == source, app.course?.manifest == course.manifest else { return }
            preparedCache = PreparedCache(hash: request.sha256, prepared: prepared)
            reloadState()
            requestedWork = nil
            reader = LibraryReaderDestination(work: work, prepared: prepared, course: course,
                                              source: source.rawValue, state: state,
                                              collection: library.collection(containing: work.id))
            AppLog.library.info("reader opened; paragraphs=\(prepared.layout.paragraphs.count)")
        } catch {
            guard !Task.isCancelled, requestedWork == request, app.source == source else { return }
            requestedWork = nil
            failedWorkID = request.id
        }
    }
}

/// Owns the chapter transition while the single book cover remains presented.
/// The previous reader stays intact until a new verified body is ready.
private struct LibraryCollectionReader: View {
    @Environment(AppManager.self) private var app
    let source: ReadingDataSource
    @State private var destination: LibraryReaderDestination
    @State private var request: LibraryWorkDescriptor?
    @State private var failed: LibraryWorkDescriptor?

    init(destination: LibraryReaderDestination, source: ReadingDataSource) {
        self.source = source
        _destination = State(initialValue: destination)
    }

    var body: some View {
        LibraryReaderView(destination: destination, onChapterSelection: select,
                          isCurrentChapter: { destination.work.id == $0 })
            .id(destination.work.id)
            .overlay {
                if request != nil {
                    ProgressView()
                        .padding()
                        .background(.regularMaterial, in: Circle())
                        .allowsHitTesting(false)
                }
            }
            .task(id: request) {
                guard let request else { return }
                await load(request)
            }
            .alert("Йөкләп булмады", isPresented: Binding(get: { failed != nil }, set: {
                if !$0 { failed = nil }
            }), presenting: failed) { chapter in
                Button("Кабатларга") {
                    failed = nil
                    request = chapter
                }
                Button("Ябарга", role: .cancel) { failed = nil }
            } message: { chapter in
                Text(verbatim: chapter.title)
            }
    }

    private func select(_ id: String) {
        if id == destination.work.id {
            request = nil
            failed = nil
            return
        }
        guard let collection = destination.collection, let library = destination.course.library,
              let chapter = library.availableChapters(in: collection).first(where: { $0.id == id }),
              chapter != request else { return }
        failed = nil
        request = chapter
    }

    private func load(_ chapter: LibraryWorkDescriptor) async {
        let installedCourse = destination.course
        do {
            let work = try await app.loadLibraryWork(descriptor: chapter, course: installedCourse, source: source)
            let prepared = try await LibraryPreparedWork.prepareAsync(work)
            guard !Task.isCancelled, request == chapter else { return }
            // The book retains the same immutable catalogue/dictionary as the
            // open reader even if a background package refresh completes.
            guard app.source == source else {
                request = nil
                failed = chapter
                return
            }
            destination = LibraryReaderDestination(work: work, prepared: prepared, course: installedCourse,
                source: source.rawValue, state: LibraryReadingState.load(source: source.rawValue),
                collection: destination.collection)
            request = nil
        } catch {
            guard !Task.isCancelled, request == chapter else { return }
            request = nil
            failed = chapter
        }
    }
}

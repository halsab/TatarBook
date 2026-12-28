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
                    .modifier(BookNavigationBackground())
            }
        }
    }
}

/// The modal receives the exact installed work, links and dictionary snapshot.
struct LibraryReaderDestination: Identifiable {
    let work: LibraryWork
    let course: Course
    let source: String
    let state: LibraryReadingState
    var id: String { work.id }
}

private struct LibraryShelf: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(AppManager.self) private var app
    let course: Course
    let library: LibraryModel
    let source: ReadingDataSource
    @State private var state: LibraryReadingState
    @State private var reader: LibraryReaderDestination?
    @State private var searchPresented = false
    @State private var pendingWork: LibraryWorkDescriptor?
    @State private var requestedWork: LibraryWorkDescriptor?
    @State private var failedWorkID: String?

    init(course: Course, library: LibraryModel, source: ReadingDataSource) {
        self.course = course
        self.library = library
        self.source = source
        _state = State(initialValue: LibraryReadingState.load(source: source.rawValue))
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
                    if let id = state.lastWorkID, let last = library.works.first(where: { $0.id == id }) {
                        continueReading(last)
                    }
                    ForEach(LibraryWork.Level.allCases, id: \.self) { level in
                        let works = library.works.filter { $0.level == level }
                        if !works.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(level.shelfTitle)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .accessibilityAddTraits(.isHeader)
                                LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                                    ForEach(works) { work in
                                        let progress = state.progress(for: work.id)
                                        Button { open(work) } label: {
                                            cover(work, progress: progress)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel(work.title + ", " + work.author)
                                        .accessibilityValue(Text(progress, format: .percent.precision(.fractionLength(0))))
                                        .accessibilityHint(statusHint(for: work))
                                    }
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
            .navigationBarTitleDisplayMode(.large)
            .modifier(BookNavigationBackground())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Эзләү", systemImage: "magnifyingglass") {
                        requestedWork = nil
                        searchPresented = true
                    }
                        .labelStyle(.iconOnly)
                }
            }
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
        .sheet(isPresented: $searchPresented, onDismiss: openPending) {
            LibrarySearchSheet(works: library.works) { work in
                pendingWork = work
                searchPresented = false
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .fullScreenCover(item: $reader, onDismiss: reloadState) { destination in
            LibraryReaderView(destination: destination)
        }
    }

    private func continueReading(_ work: LibraryWorkDescriptor) -> some View {
        let progress = state.progress(for: work.id)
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
                    HStack(spacing: 8) {
                        ProgressView(value: progress)
                            .progressViewStyle(.linear)
                        Text(progress, format: .percent.precision(.fractionLength(0)))
                            .font(.caption.monospacedDigit())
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
        .accessibilityValue(Text(progress, format: .percent.precision(.fractionLength(0))))
        .accessibilityHint(statusHint(for: work))
    }

    private func reloadState() { state = LibraryReadingState.load(source: source.rawValue) }

    private func openPending() {
        guard let work = pendingWork else { return }
        pendingWork = nil
        open(work)
    }

    private func cover(_ work: LibraryWorkDescriptor, progress: Double?) -> some View {
        LibraryCover(work: work, progress: progress)
            .overlay {
                if requestedWork?.id == work.id {
                    ProgressView()
                        .controlSize(.regular)
                        .padding(12)
                        .background(.regularMaterial, in: Circle())
                } else if failedWorkID == work.id {
                    Image(systemName: "arrow.clockwise")
                        .font(.headline)
                        .padding(12)
                        .background(.regularMaterial, in: Circle())
                }
            }
    }

    private func statusHint(for work: LibraryWorkDescriptor) -> String {
        if requestedWork?.id == work.id { return "Йөкләнә" }
        if failedWorkID == work.id { return "Йөкләп булмады. Кабатларга" }
        return ""
    }

    private func open(_ work: LibraryWorkDescriptor) {
        guard reader == nil,
              let current = library.works.first(where: { $0.id == work.id }),
              current != requestedWork else { return }
        failedWorkID = nil
        requestedWork = current
    }

    private func load(_ request: LibraryWorkDescriptor) async {
        do {
            let work = try await app.loadLibraryWork(descriptor: request, course: course, source: source)
            guard !Task.isCancelled, requestedWork == request, !searchPresented,
                  app.source == source, app.course?.manifest == course.manifest else { return }
            reloadState()
            requestedWork = nil
            reader = LibraryReaderDestination(work: work, course: course, source: source.rawValue, state: state)
            #if DEBUG
            AppDebugLog.event("library", "reader opened; paragraphs=\(LibraryWorkLayout(work).paragraphs.count)")
            #endif
        } catch {
            guard !Task.isCancelled, requestedWork == request, app.source == source else { return }
            requestedWork = nil
            failedWorkID = request.id
        }
    }
}

private extension LibraryWork.Level {
    var shelfTitle: String {
        switch self {
        case .beginner: "Җиңел"
        case .intermediate: "Уртача"
        case .advanced: "Катлаулы"
        }
    }
}

private struct LibrarySearchSheet: View {
    let works: [LibraryWorkDescriptor]
    let select: (LibraryWorkDescriptor) -> Void
    @State private var query = ""

    private var filtered: [LibraryWorkDescriptor] {
        let terms = SearchNormalization.key(query).split(separator: " ")
        guard !terms.isEmpty else { return works }
        return works.filter { work in
            let key = SearchNormalization.key(work.title + " " + work.author)
            return terms.allSatisfy { key.contains($0) }
        }
    }

    var body: some View {
        NavigationStack {
            List(filtered) { work in
                Button { select(work) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: work.title)
                            .font(.system(.headline, design: .serif))
                            .foregroundStyle(.primary)
                        Text(verbatim: work.author)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .overlay {
                if filtered.isEmpty { ContentUnavailableView.search }
            }
            .searchable(text: $query, prompt: "Исем яки автор")
            .navigationTitle("Эзләү")
            .navigationBarTitleDisplayMode(.inline)
            .modifier(BookNavigationBackground())
            .toolbar { ToolbarItem(placement: .topBarTrailing) { BookSheetCloseButton() } }
        }
    }
}

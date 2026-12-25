import Observation
import Foundation

@MainActor
@Observable
final class DictionaryViewModel {
    private(set) var filteredWords: [Word] = []
    private(set) var isSearching = false
    var searchQuery = "" {
        didSet {
            if searchQuery != oldValue { filter() }
        }
    }

    @ObservationIgnored private var index: DictionarySearchIndex?
    @ObservationIgnored private var indexTask: Task<Void, Never>?
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var indexGeneration = UUID()
    @ObservationIgnored private var searchGeneration = UUID()
    @ObservationIgnored private var lastRequestedQuery: DictionarySearchQuery?

    deinit {
        indexTask?.cancel()
        searchTask?.cancel()
    }

    func setWords(_ content: [Word]) {
        indexTask?.cancel()
        searchTask?.cancel()
        let generation = UUID()
        indexGeneration = generation
        searchGeneration = UUID()
        lastRequestedQuery = nil
        index = nil
        isSearching = !content.isEmpty
        filteredWords = []
        guard !content.isEmpty else { return }

        indexTask = Task.detached(priority: .userInitiated) { [weak self] in
            guard let prepared = DictionarySearchIndex.prepare(content, isCancelled: { Task.isCancelled }),
                  !Task.isCancelled else { return }
            await self?.install(prepared, generation: generation)
        }
    }

    private func install(_ prepared: DictionarySearchIndex, generation: UUID) {
        guard generation == indexGeneration else { return }
        index = prepared
        filter()
    }

    private func filter() {
        guard let index else { return }
        let query = DictionarySearchQuery(searchQuery)
        guard query != lastRequestedQuery else { return }
        lastRequestedQuery = query
        searchTask?.cancel()
        let generation = UUID()
        searchGeneration = generation

        if query == .all {
            filteredWords = index.words
            isSearching = false
            return
        }

        isSearching = true
        filteredWords = []
        searchTask = Task.detached(priority: .userInitiated) { [weak self] in
            guard let matches = index.matches(query: query, isCancelled: { Task.isCancelled }),
                  !Task.isCancelled else { return }
            await self?.publish(matches, generation: generation)
        }
    }

    private func publish(_ matches: [Word], generation: UUID) {
        guard generation == searchGeneration else { return }
        filteredWords = matches
        isSearching = false
    }
}

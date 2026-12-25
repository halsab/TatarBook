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
        index = nil
        filteredWords = []
        isSearching = !content.isEmpty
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
        searchTask?.cancel()
        let generation = UUID()
        searchGeneration = generation
        guard let index else { return }

        if searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            filteredWords = index.words
            isSearching = false
            return
        }

        let query = searchQuery
        filteredWords = []
        isSearching = true
        searchTask = Task.detached(priority: .userInitiated) { [weak self] in
            guard let matches = index.matches(query, isCancelled: { Task.isCancelled }),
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

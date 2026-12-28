import Foundation
import Observation
#if canImport(SwiftUI)
import SwiftUI
#endif

@MainActor
@Observable
final class AppManager {
    private(set) var course: Course?
    private(set) var source: ReadingDataSource
    private(set) var isLoading = false
    private(set) var updateFailure: UpdateFailure?
    var tint: TintColor {
        didSet { defaults.set(tint.rawValue, forKey: "storedTintColor") }
    }
    var scheme: AppColorScheme {
        didSet { defaults.set(scheme.rawValue, forKey: "storedColorScheme") }
    }

    #if canImport(SwiftUI)
    var tintColor: Color { tint.color }
    var colorScheme: ColorScheme? { scheme.mode }
    #endif
    var updateFailed: Bool { updateFailure != nil }

    private let defaults: UserDefaults
    private let makeLoader: (ReadingDataSource) -> CourseLoader
    @ObservationIgnored private var started = false
    @ObservationIgnored private var settingsWindows: Set<UUID> = []
    @ObservationIgnored private var request: Task<Void, Never>?
    @ObservationIgnored private var continuesOutsideSettings = false
    @ObservationIgnored private var loaders: [ReadingDataSource: CourseLoader] = [:]
    @ObservationIgnored private var generation = UUID()

    init(defaults: UserDefaults = .standard,
         makeLoader: @escaping (ReadingDataSource) -> CourseLoader = { CourseLoader(source: $0) }) {
        self.defaults = defaults
        self.makeLoader = makeLoader
        #if DEBUG
        source = defaults.string(forKey: "course.source").flatMap(ReadingDataSource.init(rawValue:)) ?? .dev
        #else
        source = .prod
        #endif
        tint = defaults.string(forKey: "storedTintColor").flatMap(TintColor.init(rawValue:)) ?? .blue
        scheme = defaults.string(forKey: "storedColorScheme").flatMap(AppColorScheme.init(rawValue:)) ?? .system
        AppLog.app.debug("initialized source=\(source.rawValue) sourceStored=\(defaults.string(forKey: "course.source") != nil)")
    }

    func readingVersion(for type: FileType) -> String {
        course?.manifest.file(type)?.version ?? ""
    }

    func loadLibraryWork(descriptor: LibraryWorkDescriptor, course: Course, source: ReadingDataSource) async throws -> LibraryWork {
        try Task.checkCancellation()
        guard self.source == source else { throw CourseError.staleVersion }
        let loader = loaders[source] ?? makeLoader(source)
        loaders[source] = loader
        let work = try await loader.loadLibraryWork(descriptor, course: course)
        try Task.checkCancellation()
        guard self.source == source else { throw CourseError.staleVersion }
        return work
    }

    // App lifetime, not scene lifetime: returning from the background cannot
    // initiate a network refresh.
    func startOnce() {
        guard !started else { return }
        started = true
        AppLog.app.notice("cold launch source=\(source.rawValue)")
        beginUpdate(continuesOutsideSettings: true)
    }

    func setSettingsVisible(_ id: UUID, _ visible: Bool) {
        if visible {
            guard settingsWindows.insert(id).inserted else { return }
            AppLog.app.info("Settings opened; update requested")
            beginUpdate(continuesOutsideSettings: false)
        } else {
            guard settingsWindows.remove(id) != nil else { return }
            AppLog.app.debug("Settings closed")
            if settingsWindows.isEmpty && !continuesOutsideSettings { cancelUpdate() }
        }
    }

    func updateConfig() {
        // Explicit retry is available on the initial loading screen or in Settings.
        guard course == nil || !settingsWindows.isEmpty else { return }
        AppLog.app.info("manual update requested; hasCourse=\(course != nil)")
        beginUpdate(continuesOutsideSettings: course == nil)
    }

    private func cancelUpdate() {
        request?.cancel()
        AppLog.app.info("update cancelled")
        generation = UUID()
        request = nil
        continuesOutsideSettings = false
        isLoading = false
    }

    private func beginUpdate(continuesOutsideSettings: Bool) {
        guard !isLoading else { return }
        AppLog.app.info("begin update source=\(source.rawValue) hasCourse=\(course != nil) cold=\(continuesOutsideSettings)")
        self.continuesOutsideSettings = continuesOutsideSettings
        isLoading = true
        updateFailure = nil
        let token = generation
        let loader = loaders[source] ?? makeLoader(source)
        loaders[source] = loader
        request = Task { [weak self] in
            let cached = await loader.cachedCourse()
            guard let self, self.generation == token, !Task.isCancelled else { return }
            if let cached, self.course?.manifest != cached.manifest {
                self.course = cached
                AppLog.app.notice("present cached package=\(cached.manifest.version)")
            }
            do {
                let next = try await loader.update()
                guard self.generation == token, !Task.isCancelled else { return }
                // A cold-start update may finish after reading has begun.
                // Keep the installed package on disk without replacing the visible
                // course until the next Settings visit or cold launch.
                if (self.course == nil || !self.settingsWindows.isEmpty),
                   self.course?.manifest != next.manifest {
                    self.course = next
                    AppLog.app.notice("present installed package=\(next.manifest.version)")
                } else {
                    AppLog.app.notice("installed package=\(next.manifest.version); visible snapshot unchanged")
                }
            } catch {
                guard self.generation == token, !Task.isCancelled else { return }
                if self.course == nil {
                    let recovered = await loader.cachedCourse()
                    guard self.generation == token, !Task.isCancelled else { return }
                    if let recovered { self.course = recovered }
                }
                let failure = UpdateFailure(error)
                self.updateFailure = failure
                AppLog.app.error("update failed source=\(self.source.rawValue) category=\(failure.rawValue) hasCourse=\(self.course != nil)", error: error)
            }
            self.continuesOutsideSettings = false
            self.isLoading = false
            self.request = nil
            AppLog.app.debug("update finished hasCourse=\(self.course != nil) failed=\(self.updateFailed)")
        }
    }

    #if DEBUG
    func selectReadingSource(_ next: ReadingDataSource) {
        guard next != source else { return }
        started = true
        cancelUpdate()
        course = nil
        source = next
        AppLog.app.notice("source changed to \(next.rawValue)")
        defaults.set(next.rawValue, forKey: "course.source")
        beginUpdate(continuesOutsideSettings: true)
    }
    #endif

    enum UpdateFailure: String {
        case network, notPublished, server, publication, storage

        init(_ error: Error) {
            if let error = error as? CourseHTTPError {
                self = error.status == 404 || error.status == 410 ? .notPublished : .server
            } else if let error = error as? CourseError {
                switch error {
                case .storage: self = .storage
                default: self = .publication
                }
            } else {
                self = error is URLError ? .network : .publication
            }
        }
    }

    enum TintColor: String, CaseIterable, Identifiable {
        case cyan, blue, indigo, red, monochrome
        var id: Self { self }

        var title: String {
            switch self {
            case .cyan: return "Күк зәңгәр"
            case .blue: return "Зәңгәр"
            case .indigo: return "Шәмәхә"
            case .red: return "Кызыл"
            case .monochrome: return "Монохром"
            }
        }

        #if canImport(SwiftUI)
        var color: Color {
            switch self {
            case .cyan: return .cyan
            case .blue: return .blue
            case .indigo: return .indigo
            case .red: return .red
            case .monochrome: return .primary
            }
        }
        #endif
    }

    enum AppColorScheme: String, CaseIterable, Identifiable {
        case dark, light, system
        var id: Self { self }

        var title: String {
            switch self {
            case .dark: return "Караңгы"
            case .light: return "Якты"
            case .system: return "Системаның"
            }
        }

        #if canImport(SwiftUI)
        var mode: ColorScheme? {
            switch self {
            case .dark: return .dark
            case .light: return .light
            case .system: return nil
            }
        }
        #endif
    }
}

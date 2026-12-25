import Observation
import OSLog
import SwiftUI

@MainActor
@Observable
final class AppManager {
    private(set) var course: Course?
    private(set) var source: ReadingDataSource
    private(set) var isLoading = false
    private(set) var isOpening = true
    private(set) var updateFailure: UpdateFailure?
    private(set) var lastSuccess: Date?
    var tint: TintColor {
        didSet { defaults.set(tint.rawValue, forKey: "storedTintColor") }
    }
    var scheme: AppColorScheme {
        didSet { defaults.set(scheme.rawValue, forKey: "storedColorScheme") }
    }

    var tintColor: Color { tint.color }
    var colorScheme: ColorScheme? { scheme.mode }
    var updateFailed: Bool { updateFailure != nil }

    private let defaults: UserDefaults
    private let makeLoader: (ReadingDataSource) -> CourseLoader
    @ObservationIgnored private var started = false
    @ObservationIgnored private var settingsWindows: Set<UUID> = []
    @ObservationIgnored private var request: Task<Void, Never>?
    @ObservationIgnored private var loaders: [ReadingDataSource: CourseLoader] = [:]
    @ObservationIgnored private var generation = UUID()
    private static let log = Logger(subsystem: "com.tatar.imlyakitap", category: "course")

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
    }

    func readingVersion(for type: FileType) -> String {
        course?.manifest.file(type)?.version ?? ""
    }

    private var successKey: String { "course." + source.rawValue + ".lastSuccess" }

    // App lifetime, not scene lifetime: returning from the background cannot
    // initiate a network refresh.
    func startOnce() {
        guard !started else { return }
        started = true
        beginUpdate(opening: true)
    }

    func setSettingsVisible(_ id: UUID, _ visible: Bool) {
        if visible {
            guard settingsWindows.insert(id).inserted else { return }
            if !isOpening { beginUpdate(opening: false) }
        } else {
            guard settingsWindows.remove(id) != nil else { return }
            if settingsWindows.isEmpty && !isOpening { cancelUpdate() }
        }
    }

    func updateConfig() {
        // Explicit retry is available on the initial loading screen or in Settings.
        guard course == nil || !settingsWindows.isEmpty else { return }
        beginUpdate(opening: course == nil)
    }

    func openSavedCourse() {
        guard isOpening, course != nil else { return }
        cancelUpdate()
        isOpening = false
    }

    private func cancelUpdate() {
        request?.cancel()
        generation = UUID()
        request = nil
        isLoading = false
    }

    private func beginUpdate(opening: Bool) {
        guard !isLoading else { return }
        isOpening = opening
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
                self.lastSuccess = self.defaults.object(forKey: self.successKey) as? Date
            }
            do {
                let next = try await loader.update()
                guard self.generation == token, !Task.isCancelled else { return }
                if self.course?.manifest != next.manifest { self.course = next }
                let now = Date()
                self.lastSuccess = now
                self.defaults.set(now, forKey: self.successKey)
            } catch {
                guard self.generation == token, !Task.isCancelled else { return }
                if self.course == nil {
                    let recovered = await loader.cachedCourse()
                    guard self.generation == token, !Task.isCancelled else { return }
                    if let recovered {
                        self.course = recovered
                        self.lastSuccess = self.defaults.object(forKey: self.successKey) as? Date
                    }
                }
                let failure = UpdateFailure(error)
                self.updateFailure = failure
                Self.log.error("Course update failed: \(failure.rawValue, privacy: .public)")
            }
            self.isOpening = false
            self.isLoading = false
            self.request = nil
        }
    }

    #if DEBUG
    func selectReadingSource(_ next: ReadingDataSource) {
        guard next != source else { return }
        started = true
        cancelUpdate()
        lastSuccess = nil
        course = nil
        source = next
        defaults.set(next.rawValue, forKey: "course.source")
        beginUpdate(opening: true)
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

        var message: String {
            switch self {
            case .network: return "Сервер белән элемтә урнаштырып булмады. Интернетка тоташуны тикшерегез."
            case .notPublished: return "Мәгълүмат серверда әле бастырылмаган яки бетерелгән."
            case .server: return "Сервер вакытлыча җавап бирә алмый. Соңрак кабатлап карагыз."
            case .publication: return "Яңа мәгълүмат дөрес түгел яки әлегә әзер түгел."
            case .storage: return "Мәгълүматны җайланмада саклап булмады. Буш урынны тикшерегез."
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

        var color: Color {
            switch self {
            case .cyan: return .cyan
            case .blue: return .blue
            case .indigo: return .indigo
            case .red: return .red
            case .monochrome: return .primary
            }
        }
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

        var mode: ColorScheme? {
            switch self {
            case .dark: return .dark
            case .light: return .light
            case .system: return nil
            }
        }
    }
}

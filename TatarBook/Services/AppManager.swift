import OSLog
import SwiftUI

@MainActor
final class AppManager: ObservableObject {
    @Published private(set) var course: Course?
    @Published private(set) var source: ReadingDataSource
    @Published private(set) var isLoading = false
    @Published private(set) var updateFailure: UpdateFailure?
    @Published private(set) var lastSuccess: Date?
    @Published var tint: TintColor {
        didSet { defaults.set(tint.rawValue, forKey: "storedTintColor") }
    }
    @Published var scheme: AppColorScheme {
        didSet { defaults.set(scheme.rawValue, forKey: "storedColorScheme") }
    }

    var tintColor: Color { tint.color }
    var colorScheme: ColorScheme? { scheme.mode }
    var updateFailed: Bool { updateFailure != nil }

    private let defaults: UserDefaults
    private var request: Task<Void, Never>?
    private var loaders: [ReadingDataSource: CourseLoader] = [:]
    private var generation = UUID()
    private static let log = Logger(subsystem: "com.tatar.imlyakitap", category: "course")

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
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

    private var fresh: Bool {
        #if DEBUG
        if source == .dev { return false }
        #endif
        guard let lastSuccess else { return false }
        let age = Date().timeIntervalSince(lastSuccess)
        return age >= 0 && age < 86400
    }

    func refreshIfNeeded() {
        guard course == nil || updateFailed || !fresh else { return }
        updateConfig(force: false)
    }

    func updateConfig(force: Bool = true) {
        guard !isLoading else { return }
        isLoading = true
        // A failed manual refresh remains eligible for an automatic retry even
        // if the previous successful check was recent.
        let retrying = updateFailed
        updateFailure = nil
        let token = generation
        let loader = loaders[source] ?? CourseLoader(source: source)
        loaders[source] = loader
        request = Task { [weak self] in
            let cached = await loader.cachedCourse()
            guard let self, self.generation == token, !Task.isCancelled else { return }
            if let cached, self.course == nil {
                self.course = cached
                self.lastSuccess = self.defaults.object(forKey: self.successKey) as? Date
            }
            if !force && !retrying && self.course != nil && self.fresh {
                self.isLoading = false
                self.request = nil
                return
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
                // The cache may have become readable while the request was in flight.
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
            self.isLoading = false
            self.request = nil
        }
    }

    #if DEBUG
    func selectReadingSource(_ next: ReadingDataSource) {
        guard next != source else { return }
        request?.cancel()
        generation = UUID()
        isLoading = false
        lastSuccess = nil
        course = nil
        source = next
        defaults.set(next.rawValue, forKey: "course.source")
        updateFailure = nil
        updateConfig(force: false)
    }
    #endif

    enum UpdateFailure: String {
        case network, publication, storage

        init(_ error: Error) {
            if let error = error as? CourseError {
                switch error {
                case .storage: self = .storage
                case .networkStatus: self = .network
                default: self = .publication
                }
            } else {
                self = error is URLError ? .network : .publication
            }
        }

        var message: String {
            switch self {
            case .network: return "Сервер белән элемтә урнаштырып булмады. Интернетка тоташуны тикшерегез."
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

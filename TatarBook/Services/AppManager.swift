import SwiftUI

@MainActor
final class AppManager: ObservableObject {
    @Published private(set) var course: Course?
    @Published private(set) var source: ReadingDataSource
    @Published private(set) var isLoading = false
    @Published private(set) var updateFailed = false
    @Published var tintColor: Color {
        didSet {
            if let value = TintColor.allCases.first(where: { $0.color == tintColor }) {
                UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: "storedTintColor")
            }
        }
    }
    @Published var colorScheme: ColorScheme? {
        didSet {
            if let value = AppColorScheme.allCases.first(where: { $0.mode == colorScheme }) {
                UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: "storedColorScheme")
            }
        }
    }

    private var request: Task<Void, Never>?
    private var loaders: [ReadingDataSource: CourseLoader] = [:]
    private var generation = UUID()
    @Published private(set) var lastSuccess: Date?
    var isNeedLoad: Bool { course == nil }

    init() {
        let defaults = UserDefaults.standard
        #if DEBUG
        let initial = defaults.string(forKey: "course.source").flatMap(ReadingDataSource.init(rawValue:)) ?? .dev
        #else
        let initial = ReadingDataSource.prod
        #endif
        source = initial
        let tint = defaults.data(forKey: "storedTintColor").flatMap { try? JSONDecoder().decode(TintColor.self, from: $0) }
        let scheme = defaults.data(forKey: "storedColorScheme").flatMap { try? JSONDecoder().decode(AppColorScheme.self, from: $0) }
        tintColor = (tint ?? .blue).color
        colorScheme = (scheme ?? .system).mode
    }

    func readingVersion(for type: FileType) -> String {
        course?.manifest.file(type)?.version ?? ""
    }

    func refreshIfNeeded() {
        #if DEBUG
        if source == .dev { updateConfig(); return }
        #endif
        if lastSuccess.map({ Date().timeIntervalSince($0) < 86400 }) != true { updateConfig() }
    }

    func updateConfig() {
        guard !isLoading else { return }
        isLoading = true
        updateFailed = false
        let token = generation
        let loader = loaders[source] ?? CourseLoader(source: source)
        loaders[source] = loader
        request = Task { [weak self] in
            if let cached = await loader.cachedCourse(),
               let self, self.generation == token, self.course == nil {
                self.course = cached
            }
            do {
                try Task.checkCancellation()
                let next = try await loader.update()
                guard let self, self.generation == token else { return }
                if self.course?.manifest != next.manifest { self.course = next }
                self.lastSuccess = Date()
                self.isLoading = false
            } catch {
                guard let self, self.generation == token else { return }
                self.isLoading = false
                self.updateFailed = true
                Logger.log(.error, "Course update failed: \(error)")
            }
        }
    }

    #if DEBUG
    func selectReadingSource(_ next: ReadingDataSource) {
        guard next != source else { return }
        request?.cancel()
        generation = UUID()
        isLoading = false
        lastSuccess = nil
        source = next
        UserDefaults.standard.set(next.rawValue, forKey: "course.source")
        course = nil
        updateFailed = false
        updateConfig()
    }
    #endif
}

// MARK: Tint Color

extension AppManager {
    enum TintColor: String, CaseIterable, Identifiable, Codable {
        case cyan = "Күк зәңгәр"
        case blue = "Зәңгәр"
        case indigo = "Шәмәхә"
        case red = "Кызыл"
        case monochrome = "Монохром"
        
        var id: Self { self }
        
        var color: Color {
            switch self {
            case .cyan:
                return .cyan
            case .blue:
                return .blue
            case .indigo:
                return .indigo
            case .red:
                return .red
            case .monochrome:
                return .primary
            }
        }
    }
}

extension AppManager {
    enum AppColorScheme: String, CaseIterable, Identifiable, Codable {
        case dark = "Караңгы"
        case light = "Якты"
        case system = "Системаның"
        
        var id: Self { self }
        
        var mode: ColorScheme? {
            switch self {
            case .dark:
                return .dark
            case .light:
                return .light
            case .system:
                return .none
            }
        }
    }
}

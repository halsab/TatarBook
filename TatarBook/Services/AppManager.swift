//
//  AppManager.swift
//  TatarBook
//
//  Created by halsab on 25.05.2022.
//

import SwiftUI
import Combine

class AppManager: ObservableObject {
    
    @Published var config: Config
    @Published private(set) var readingSession: ReadingDataSession
    #if DEBUG
    @Published private(set) var devReadingConfig: Config?
    @Published private(set) var devConfigFailed = false
    @Published private(set) var isLoadingDevConfig = false
    private static let readingSourceKey = "debugBookAndTestSource"
    #endif
    @Published var isNeedLoad = true
    @Published var tintColor: Color = .blue
    @Published var colorScheme: ColorScheme? = .none
    
    private var cancellabels: Set<AnyCancellable> = []
    
    private let UD = UserDefaults.standard
    private let configUpdateTimeInterval: TimeInterval = 86400 // 24 hours in seconds
    
    var isNeedUpdateConfig: Bool {
        Date.now > lastConfigUpdateDate.addingTimeInterval(configUpdateTimeInterval)
    }
    
    init() {
        let productionConfig = DataManager.shared.getLocalFile(type: .config) ?? Config(files: [])
        #if DEBUG
        let storedSource = UserDefaults.standard.string(forKey: Self.readingSourceKey)
            .flatMap(ReadingDataSource.init(rawValue:)) ?? .prod
        readingSession = ReadingDataSession(source: storedSource)
        devReadingConfig = storedSource == .dev
            ? DataManager.shared.getLocalFile(type: .config, source: .dev) : nil
        #else
        readingSession = ReadingDataSession(source: .prod)
        #endif
        config = productionConfig
        tintColor = storedTintColor.color
        colorScheme = storedColorScheme.mode
        $tintColor
            .sink(receiveValue: { [unowned self] sinkTintColor in
                for storedTintColor in TintColor.allCases {
                    if storedTintColor.color == sinkTintColor {
                        self.storedTintColor = storedTintColor
                    }
                }
            })
            .store(in: &cancellabels)
        $colorScheme
            .sink(receiveValue: { [unowned self] sinkColorScheme in
                for storedColorScheme in AppColorScheme.allCases {
                    if storedColorScheme.mode == sinkColorScheme {
                        self.storedColorScheme = storedColorScheme
                    }
                }
            })
            .store(in: &cancellabels)
        isNeedLoad = isFirstLoad
    }
}

// MARK: - User Defaults

extension AppManager {
    enum UDKey: String {
        case lastConfigUpdateDate
        case isFirstLoad
        case storedTintColor
        case storedColorScheme
    }
    
    var lastConfigUpdateDate: Date {
        get {
            return (UD.object(forKey: UDKey.lastConfigUpdateDate.rawValue) as? Date) ?? Date.now
        }
        set {
            UD.set(newValue, forKey: UDKey.lastConfigUpdateDate.rawValue)
        }
    }
    
    var isFirstLoad: Bool {
        get {
            return (UD.object(forKey: UDKey.isFirstLoad.rawValue) as? Bool) ?? true
        }
        set {
            UD.set(newValue, forKey: UDKey.isFirstLoad.rawValue)
        }
    }
    
    var storedTintColor: TintColor {
        get {
            if let data = UD.data(forKey: UDKey.storedTintColor.rawValue),
               let tintColor = try? JSONDecoder().decode(TintColor.self, from: data) {
             	return tintColor
            } else {
                return .blue
            }
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                UD.set(data, forKey: UDKey.storedTintColor.rawValue)
            }
        }
    }
    
    var storedColorScheme: AppColorScheme {
        get {
            if let data = UD.data(forKey: UDKey.storedColorScheme.rawValue),
               let colorScheme = try? JSONDecoder().decode(AppColorScheme.self, from: data) {
                return colorScheme
            } else {
                return .system
            }
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                UD.set(data, forKey: UDKey.storedColorScheme.rawValue)
            }
        }
    }
}

// MARK: - Networking

extension AppManager {
    func loadAndSaveAllFiles(completion: @escaping (Bool) -> Void) {
        let dispatchGroup = DispatchGroup()
        var answers: [Bool] = []
        for fileType in FileType.allCases {
            dispatchGroup.enter()
            switch fileType {
            case .config:
                NetworkManager.shared.getModel(of: fileType) { (model: Config?) in
                    answers.append(model != nil)
                    dispatchGroup.leave()
                }
            case .book:
                NetworkManager.shared.getModel(of: fileType) { (model: BookModel?) in
                    answers.append(model != nil)
                    dispatchGroup.leave()
                }
            case .test:
                NetworkManager.shared.getModel(of: fileType) { (model: TestModel?) in
                    answers.append(model != nil)
                    dispatchGroup.leave()
                }
            case .dictionary:
                NetworkManager.shared.getModel(of: fileType) { (model: DictionaryModel?) in
                    answers.append(model != nil)
                    dispatchGroup.leave()
                }
            }
        }
        dispatchGroup.notify(queue: .main) {
            completion(answers.allSatisfy { $0 })
        }
    }
    
    func updateConfig() {
        NetworkManager.shared.getModel(of: .config) { [unowned self] (config: Config?) in
            guard let config = config else { return }
            lastConfigUpdateDate = Date.now
            DispatchQueue.main.async {
                self.config = config
            }
        }
    }
    
    func readingVersion(for type: FileType) -> String {
        #if DEBUG
        if readingSession.source == .dev, (type == .book || type == .test) {
            return devReadingConfig?.getFileVersion(of: type) ?? ""
        }
        #endif
        return config.getFileVersion(of: type)
    }

    func updateReadingFileIfNeed(_ type: FileType, session: ReadingDataSession,
                                 currentVersion: String, isNoInfo: Bool,
                                 completion: (String?) -> Void) {
        guard session === readingSession, session.isActive else { return }
        #if DEBUG
        if session.source == .dev {
            let expected = readingVersion(for: type)
            guard !expected.isEmpty else {
                refreshDevReadingConfig()
                return
            }
            if currentVersion != expected || isNoInfo { completion(expected) }
            return
        }
        #endif
        updateFileIfNeed(type, currentVersion, isNoInfo: isNoInfo) { completion(nil) }
    }

    #if DEBUG
    func selectReadingSource(_ source: ReadingDataSource) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard readingSession.source != source else { return }
        readingSession.invalidate()
        isLoadingDevConfig = false
        devConfigFailed = false
        devReadingConfig = source == .dev
            ? DataManager.shared.getLocalFile(type: .config, source: .dev) : nil
        readingSession = ReadingDataSession(source: source)
        UD.set(source.rawValue, forKey: Self.readingSourceKey)
        if source == .dev { refreshDevReadingConfig() }
    }

    func refreshDevReadingConfig() {
        let session = readingSession
        guard session.source == .dev, !isLoadingDevConfig else { return }
        isLoadingDevConfig = true
        NetworkManager.shared.getModel(of: .config, in: session, validate: { (candidate: Config) in
            [.book, .test].allSatisfy { !candidate.getFileVersion(of: $0).isEmpty }
        }) { [weak self] (model: Config?) in
            guard let self, self.readingSession === session else { return }
            self.isLoadingDevConfig = false
            self.devConfigFailed = model == nil
            if let model { self.devReadingConfig = model }
        }
    }
    #endif

    func updateFileIfNeed(_ fileType: FileType, _ currentVersion: String, isNoInfo: Bool, completion: () -> Void) {
        let configFileVersion = config.getFileVersion(of: fileType)
        if currentVersion < configFileVersion || isNoInfo {
            completion()
        }
    }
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

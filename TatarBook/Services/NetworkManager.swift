//
//  NetworkManager.swift
//  TatarBook
//
//  Created by halsab on 25.05.2022.
//

import Foundation

enum ReadingDataSource: String, Hashable {
    case prod = "Prod"
    #if DEBUG
    case dev = "Dev"
    #endif

    fileprivate var endpoint: URL {
        switch self {
        case .prod:
            return URL(string: "https://raw.githubusercontent.com/halsab/Database/main/TatarBook/")!
        #if DEBUG
        case .dev:
            return URL(string: "https://raw.githubusercontent.com/halsab/Database/dev/TatarBook/")!
        #endif
        }
    }

    func supports(_ fileType: FileType) -> Bool {
        #if DEBUG
        if self == .dev { return fileType != .dictionary }
        #endif
        return true
    }
}

// Created, invalidated and checked on the main queue. A new selection gets a new identity
// even when returning to the same source, so old requests cannot win a switch-back race.
final class ReadingDataSession {
    let source: ReadingDataSource
    let id = UUID()
    private(set) var isActive = true

    init(source: ReadingDataSource) { self.source = source }

    #if DEBUG
    func invalidate() {
        dispatchPrecondition(condition: .onQueue(.main))
        isActive = false
    }
    #endif
}

protocol NetworkManagerProtocol {
    func getModel<T: Decodable>(of fileType: FileType, in session: ReadingDataSession?,
                                validate: @escaping (T) -> Bool, completion: @escaping (T?) -> Void)
}

extension NetworkManagerProtocol {
    // Bootstrap, production config and dictionary deliberately do not use the reading session.
    func getModel<T: Decodable>(of fileType: FileType, completion: @escaping (T?) -> Void) {
        getModel(of: fileType, in: nil, validate: { _ in true }, completion: completion)
    }
}

final class NetworkManager: NetworkManagerProtocol {
    static let shared: NetworkManagerProtocol = NetworkManager()
    private init() {}

    func getModel<T: Decodable>(of fileType: FileType, in session: ReadingDataSession?,
                                validate: @escaping (T) -> Bool, completion: @escaping (T?) -> Void) {
        let source = session?.source ?? .prod
        guard source.supports(fileType) else {
            DispatchQueue.main.async {
                guard session?.isActive != false else { return }
                completion(nil)
            }
            return
        }
        let url = source.endpoint.appendingPathComponent(fileType.rawValue).appendingPathExtension("json")
        var request = URLRequest(url: url)
        #if DEBUG
        if source == .dev { request.cachePolicy = .reloadIgnoringLocalCacheData }
        #endif

        URLSession.shared.dataTask(with: request) { data, response, error in
            let model: T?
            if error == nil, (response as? HTTPURLResponse)?.statusCode == 200,
               let data, let decoded: T = DataManager.shared.getObject(from: data) {
                model = decoded
            } else {
                Logger.log(.error, "Can't get data type '\(fileType)' from \(source.rawValue)")
                model = nil
            }

            DispatchQueue.main.async {
                // Invalidation, the write and delivery are serialized with a source switch.
                guard session?.isActive != false else { return }
                guard let data, let model, validate(model),
                      DataManager.shared.saveObject(data: data, to: fileType, source: source) else {
                    completion(nil)
                    return
                }
                completion(model)
            }
        }.resume()
    }
}

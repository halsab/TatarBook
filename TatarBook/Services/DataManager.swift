//
//  DataManager.swift
//  TatarBook
//
//  Created by halsab on 25.05.2022.
//

import Foundation

protocol DataManagerProtocol {
    func getLocalFile<Model: Decodable>(type: FileType, source: ReadingDataSource) -> Model?
    func getObject<Model: Decodable>(from data: Data) -> Model?
    func saveObject(data: Data, to file: FileType, source: ReadingDataSource) -> Bool
}

extension DataManagerProtocol {
    func getLocalFile<Model: Decodable>(type: FileType) -> Model? {
        getLocalFile(type: type, source: .prod)
    }
}

class DataManager: DataManagerProtocol {
    
    static let shared: DataManagerProtocol = DataManager()
    private init() {}
    
    func getObject<Model: Decodable>(from data: Data) -> Model? {
        do {
            let model: Model = try JSONDecoder().decode(Model.self, from: data)
            return model
        } catch {
            Logger.log(.error, "Can't decode data to object type '\(Model.Type.self)'. " + error.localizedDescription)
            return nil
        }
    }
    
    func getLocalFile<Model: Decodable>(type: FileType, source: ReadingDataSource) -> Model? {
        guard let fileURL = try? location(of: type, source: source, create: false) else { return nil }
        do {
            let data = try Data(contentsOf: fileURL)
            return getObject(from: data)
        } catch {
            Logger.log(.error, "Can't find data of file '\(type)'. " + error.localizedDescription)
            return nil
        }
    }
    
    func saveObject(data: Data, to file: FileType, source: ReadingDataSource) -> Bool {
        do {
            let fileURL = try location(of: file, source: source, create: true)
            try data.write(to: fileURL, options: .atomic)
            return true
        } catch {
            Logger.log(.error, "Can't save data of file '\(file)'. " + error.localizedDescription)
            return false
        }
    }
    private func location(of type: FileType, source: ReadingDataSource, create: Bool) throws -> URL {
        guard source.supports(type) else { throw CocoaError(.fileNoSuchFile) }
        let manager = FileManager.default
        var root = try manager.url(for: .documentDirectory, in: .userDomainMask,
                                   appropriateFor: nil, create: false)
        #if DEBUG
        if source == .dev {
            root = root.appendingPathComponent("TatarBook-Dev", isDirectory: true)
            if create { try manager.createDirectory(at: root, withIntermediateDirectories: true) }
        }
        #endif
        return root.appendingPathComponent(type.rawValue).appendingPathExtension("json")
    }
}

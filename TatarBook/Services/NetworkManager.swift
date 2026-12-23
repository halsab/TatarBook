import Foundation

enum ReadingDataSource: String, Hashable {
    case prod = "Prod"
    #if DEBUG
    case dev = "Dev"
    #endif

    var endpoint: URL {
        switch self {
        case .prod:
            return URL(string: "https://raw.githubusercontent.com/halsab/Database/main/TatarBook/")!
        #if DEBUG
        case .dev:
            return URL(string: "https://raw.githubusercontent.com/halsab/Database/dev/TatarBook/")!
        #endif
        }
    }
}

struct CourseLoader {
    let source: ReadingDataSource
    let store: CourseStore

    init(source: ReadingDataSource, directory: URL = .applicationSupportDirectory) {
        self.source = source
        store = CourseStore(source: source, directory: directory)
    }

    private func download(_ path: String) async throws -> Data {
        let url = source.endpoint.appendingPathComponent(path)
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw CourseError.invalidDownload }
        return data
    }

    func update() async throws -> Course {
        try await update(fetch: download)
    }

    func update(fetch: (String) async throws -> Data) async throws -> Course {
        let metadata = try await fetch("manifest.json")
        let manifest = try JSONDecoder().decode(Manifest.self, from: metadata)
        try manifest.validate()
        let cached = try? store.read()
        if let old = cached, let course = try? old.validated() {
            if old.manifest == manifest { return course }
            guard manifest.revision > old.manifest.revision else { throw CourseError.staleRevision }
            for entry in manifest.files {
                if let prior = old.manifest.file(entry.name), prior != entry, entry.revision <= prior.revision {
                    throw CourseError.staleRevision
                }
            }
        }

        var files: [String: Data] = [:]
        for entry in manifest.files {
            if let bytes = cached?.files[entry.path], CourseArchive.checksum(bytes) == entry.sha256 {
                files[entry.path] = bytes
            } else {
                let data = try await fetch(entry.path)
                guard CourseArchive.checksum(data) == entry.sha256 else { throw CourseError.invalidDownload }
                files[entry.path] = data
            }
        }
        try Task.checkCancellation()
        return try store.install(CourseArchive(manifest: manifest, files: files))
    }
}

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

struct CourseHTTPError: Error {
    let status: Int
}

// Disk reads, validation and package installation are isolated from the UI.
actor CourseLoader {
    let source: ReadingDataSource
    nonisolated let store: CourseStore
    private let session: URLSession
    private let fetchOverride: (@Sendable (String) async throws -> Data)?

    private struct Snapshot {
        let archive: CourseArchive
        let course: Course
    }

    private var snapshot: Snapshot?

    init(source: ReadingDataSource, directory: URL = .applicationSupportDirectory,
         fetch: (@Sendable (String) async throws -> Data)? = nil) {
        self.source = source
        store = CourseStore(source: source, directory: directory)
        fetchOverride = fetch
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 20
        session = URLSession(configuration: config)
    }

    func cachedCourse() -> Course? {
        readCacheIfNeeded()
        return snapshot?.course
    }

    private func readCacheIfNeeded() {
        guard snapshot == nil else { return }
        if let archive = try? store.read(), let course = try? archive.validated() {
            snapshot = Snapshot(archive: archive, course: course)
        }
    }

    private func download(_ path: String) async throws -> Data {
        let url = source.endpoint.appendingPathComponent(path)
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        let (data, response) = try await session.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw URLError(.badServerResponse) }
        guard status == 200 else { throw CourseHTTPError(status: status) }
        return data
    }

    func update() async throws -> Course {
        if let fetchOverride { return try await update(fetch: fetchOverride) }
        return try await update(fetch: download)
    }

    func update(fetch: (String) async throws -> Data) async throws -> Course {
        try Task.checkCancellation()
        readCacheIfNeeded()
        let manifest = try await fetchManifest(fetch)
        do {
            return try await install(manifest, fetch: fetch)
        } catch CourseError.invalidDownload {
            // A branch publication can move between requests. Retry once only
            // if the manifest actually changed; unchanged bad bytes are rejected.
            let latest = try await fetchManifest(fetch)
            guard latest != manifest else { throw CourseError.invalidDownload }
            return try await install(latest, fetch: fetch)
        }
    }

    private func fetchManifest(_ fetch: (String) async throws -> Data) async throws -> Manifest {
        try Task.checkCancellation()
        let metadata = try await fetch("manifest.json")
        let manifest = try JSONDecoder().decode(Manifest.self, from: metadata)
        try manifest.validate()
        try Task.checkCancellation()
        return manifest
    }

    private func install(_ manifest: Manifest, fetch: (String) async throws -> Data) async throws -> Course {
        let cached = snapshot
        if let old = cached {
            if old.archive.manifest == manifest { return old.course }
            guard let nextVersion = CourseVersion(manifest.version),
                  let oldVersion = CourseVersion(old.archive.manifest.version),
                  nextVersion > oldVersion else { throw CourseError.staleVersion }
            for entry in manifest.files {
                if let prior = old.archive.manifest.file(entry.name), prior != entry {
                    guard let next = CourseVersion(entry.version), let previous = CourseVersion(prior.version),
                          next > previous else { throw CourseError.staleVersion }
                }
            }
        }

        var files: [String: Data] = [:]
        for entry in manifest.files {
            if let bytes = cached?.archive.files[entry.path],
               cached?.archive.manifest.file(entry.name)?.sha256 == entry.sha256 {
                files[entry.path] = bytes
            } else {
                try Task.checkCancellation()
                let data = try await fetch(entry.path)
                guard CourseArchive.checksum(data) == entry.sha256 else { throw CourseError.invalidDownload }
                files[entry.path] = data
            }
        }
        try Task.checkCancellation()
        // The atomic store install and snapshot publication execute on the actor.
        // Another update that finished downloading first must not be overwritten.
        guard snapshot?.archive.manifest == cached?.archive.manifest
        else { throw CourseError.staleVersion }
        let archive = CourseArchive(manifest: manifest, files: files)
        let course = try store.install(archive)
        snapshot = Snapshot(archive: archive, course: course)
        return course
    }
}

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

// Disk reads, validation and package installation are isolated from the UI.
actor CourseLoader {
    let source: ReadingDataSource
    nonisolated let store: CourseStore

    private struct Snapshot {
        let archive: CourseArchive
        let course: Course
    }

    private var snapshot: Snapshot?
    private var loadedCache = false

    init(source: ReadingDataSource, directory: URL = .applicationSupportDirectory) {
        self.source = source
        store = CourseStore(source: source, directory: directory)
    }

    func cachedCourse() -> Course? {
        readCacheIfNeeded()
        return snapshot?.course
    }

    private func readCacheIfNeeded() {
        guard !loadedCache else { return }
        loadedCache = true
        if let archive = try? store.read(), let course = try? archive.validated() {
            snapshot = Snapshot(archive: archive, course: course)
        }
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
        readCacheIfNeeded()
        let metadata = try await fetch("manifest.json")
        let manifest = try JSONDecoder().decode(Manifest.self, from: metadata)
        try manifest.validate()
        try Task.checkCancellation()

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

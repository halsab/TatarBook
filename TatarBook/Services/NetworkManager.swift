import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if DEBUG && canImport(OSLog)
import OSLog
#endif

#if DEBUG
// Diagnostics contain fixed operation names, versions, counts, timings and
// error codes only. No lesson text, search terms, answers, paths or user IDs.
enum AppDebugLog {
    static func event(_ category: String, _ message: String) {
        #if canImport(OSLog)
        Logger(subsystem: "com.tatar.imlyakitap", category: category).debug("\(message, privacy: .public)")
        #else
        print("[\(category)] \(message)")
        #endif
    }

    static func error(_ error: Error) -> String {
        if let http = error as? CourseHTTPError { return "HTTP \(http.status)" }
        if let url = error as? URLError { return "URLError \(url.code.rawValue)" }
        if let course = error as? CourseError { return "CourseError.\(course)" }
        if error is CancellationError { return "cancelled" }
        // DecodingError's debugDescription may embed source text. Do not log it.
        if let decoding = error as? DecodingError {
            let kind: String
            let path: [any CodingKey]
            switch decoding {
            case let .typeMismatch(_, context): kind = "typeMismatch"; path = context.codingPath
            case let .valueNotFound(_, context): kind = "valueNotFound"; path = context.codingPath
            case let .keyNotFound(key, context): kind = "keyNotFound"; path = context.codingPath + [key]
            case let .dataCorrupted(context): kind = "dataCorrupted"; path = context.codingPath
            @unknown default: return "DecodingError"
            }
            // Field names are from our wire model; arbitrary dynamic keys are
            // redacted, while collection indices help find the failed record.
            let safeKeys: Set<String> = ["manifest", "files", "schemaVersion", "version", "name", "path", "sha256", "content", "links", "id", "kind", "role", "title", "texts", "text", "list", "rule", "hTable", "vTable", "contents", "reveal", "revealFor", "from", "to", "surface", "anchor", "paragraph", "token", "questions", "options", "isCorrect", "context", "prompt", "explanation", "category", "topic", "level", "oldTatar", "tatar", "ru", "readingTt", "explanationTt", "library", "works", "author", "sections", "paragraphs", "original"]
            let fields = path.map { $0.intValue.map(String.init) ?? (safeKeys.contains($0.stringValue) ? $0.stringValue : "<key>") }
            return "DecodingError.\(kind) at \(fields.joined(separator: "."))"
        }
        let ns = error as NSError
        return "\(ns.domain) code=\(ns.code)"
    }
}
#endif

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
    private let libraryStore: LibraryWorkStore
    private let fetchOverride: (@Sendable (String) async throws -> Data)?
    private typealias Fetch = (String, Bool, ContinuousClock.Instant) async throws -> Data
    private static let maxAttempts = 3
    private static let maxUpdateDuration: Duration = .seconds(45)

    private struct Snapshot {
        let archive: CourseArchive
        let course: Course
    }

    private var snapshot: Snapshot?

    private struct WorkFlight {
        let id: UUID
        let task: Task<Void, Never>
        var waiters: [UUID: CheckedContinuation<Data, Error>]
    }
    private var workFlights: [String: WorkFlight] = [:]

    init(source: ReadingDataSource, directory: URL = .applicationSupportDirectory,
         fetch: (@Sendable (String) async throws -> Data)? = nil) {
        self.source = source
        store = CourseStore(source: source, directory: directory)
        libraryStore = LibraryWorkStore(source: source, directory: directory)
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
        if let snapshot {
            #if DEBUG
            AppDebugLog.event("cache", "source=\(source.rawValue) memory hit package=\(snapshot.archive.manifest.version)")
            #endif
            return
        }
        do {
            let archive = try store.read()
            let course = try archive.validated()
            snapshot = Snapshot(archive: archive, course: course)
            #if DEBUG
            AppDebugLog.event("cache", "source=\(source.rawValue) disk hit package=\(archive.manifest.version)")
            #endif
        } catch {
            #if DEBUG
            AppDebugLog.event("cache", "source=\(source.rawValue) no usable disk package: \(AppDebugLog.error(error))")
            #endif
        }
    }

    private func download(_ path: String, fresh: Bool, deadline: ContinuousClock.Instant) async throws -> Data {
        var url = path.split(separator: "/").reduce(source.endpoint) { $0.appendingPathComponent(String($1)) }
        if fresh, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            // CDN branch caches can briefly disagree. Only recovery requests
            // bypass them; the manifest's exact SHA-256 remains authoritative.
            components.queryItems = [URLQueryItem(name: "retry", value: UUID().uuidString)]
            if let freshURL = components.url { url = freshURL }
        }
        let remaining = (deadline - ContinuousClock.now).components
        let seconds = Double(remaining.seconds) + Double(remaining.attoseconds) / 1e18
        guard seconds > 0 else { throw URLError(.timedOut) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: min(10, seconds))
        if fresh { request.setValue("no-cache", forHTTPHeaderField: "Cache-Control") }
        let (data, response) = try await session.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw URLError(.badServerResponse) }
        #if DEBUG
        AppDebugLog.event("network", "source=\(source.rawValue) file=\(path) HTTP=\(status) bytes=\(data.count) fresh=\(fresh)")
        #endif
        guard status == 200 else { throw CourseHTTPError(status: status) }
        return data
    }

    private static func transient(_ error: Error) -> Bool {
        // Avoid hammering a rate-limited endpoint (429). Permanent status
        // codes need an explicit later retry, not an automatic loop.
        if let http = error as? CourseHTTPError { return http.status == 408 || (500...599).contains(http.status) }
        if let url = error as? URLError {
            switch url.code {
            case .timedOut, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost, .dnsLookupFailed, .resourceUnavailable:
                return true
            default: return false
            }
        }
        return false
    }

    private func fetchFile(_ path: String, fresh: Bool, deadline: ContinuousClock.Instant,
                           fetch: Fetch) async throws -> Data {
        for attempt in 1...Self.maxAttempts {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
            #if DEBUG
            let started = ContinuousClock.now
            AppDebugLog.event("network", "source=\(source.rawValue) file=\(path) attempt=\(attempt)/\(Self.maxAttempts) fresh=\(fresh || attempt > 1)")
            #endif
            do {
                let data = try await fetch(path, fresh || attempt > 1, deadline)
                try Task.checkCancellation()
                guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
                #if DEBUG
                AppDebugLog.event("network", "file=\(path) attempt=\(attempt) received=\(data.count) elapsed=\(ContinuousClock.now - started)")
                #endif
                return data
            } catch {
                try Task.checkCancellation()
                let delay: Duration = attempt == 1 ? .milliseconds(300) : .milliseconds(900)
                let retry = attempt < Self.maxAttempts && Self.transient(error) && ContinuousClock.now + delay < deadline
                #if DEBUG
                AppDebugLog.event("network", "file=\(path) attempt=\(attempt) error=\(AppDebugLog.error(error)) elapsed=\(ContinuousClock.now - started) retry=\(retry)")
                #endif
                guard retry else { throw error }
                try await Task.sleep(for: delay)
            }
        }
        throw URLError(.timedOut)
    }

    /// The caller passes the exact visible course snapshot, which may be older
    /// than a background-installed catalogue. Never fetch a different work body.
    func loadLibraryWork(_ descriptor: LibraryWorkDescriptor, course: Course) async throws -> LibraryWork {
        #if DEBUG
        AppDebugLog.event("library", "source=\(source.rawValue) work=\(descriptor.id) version=\(descriptor.version) open requested")
        #endif
        do {
            try Task.checkCancellation()
            try descriptor.validate()
            guard course.containsLibraryDescriptor(descriptor) else { throw CourseError.invalidContent }
            func resolve(_ data: Data) throws -> LibraryWork {
                guard CourseArchive.checksum(data) == descriptor.sha256 else { throw CourseError.invalidDownload }
                let payload = try JSONDecoder().decode(LibraryWorkPayload.self, from: data)
                let work = try course.resolveLibraryWork(payload, descriptor: descriptor)
                #if DEBUG
                AppDebugLog.event("library", "work=\(descriptor.id) validated bytes=\(data.count) sections=\(work.sections.count) links=\(work.links.count)")
                #endif
                return work
            }
            if let bytes = try? libraryStore.read(descriptor), CourseArchive.checksum(bytes) == descriptor.sha256 {
                #if DEBUG
                AppDebugLog.event("library", "work=\(descriptor.id) cache hit bytes=\(bytes.count)")
                #endif
                try Task.checkCancellation()
                return try resolve(bytes)
            }
            #if DEBUG
            AppDebugLog.event("library", "work=\(descriptor.id) cache miss or checksum mismatch; fetching")
            #endif
            let bytes = try await sharedLibraryBytes(descriptor)
            try Task.checkCancellation()
            let work = try resolve(bytes)
            try Task.checkCancellation()
            try libraryStore.install(bytes, descriptor: descriptor)
            #if DEBUG
            AppDebugLog.event("library", "work=\(descriptor.id) cache installed bytes=\(bytes.count)")
            #endif
            return work
        } catch {
            #if DEBUG
            AppDebugLog.event("library", "work=\(descriptor.id) open \(Task.isCancelled || error is CancellationError ? "cancelled" : "rejected") error=\(AppDebugLog.error(error))")
            #endif
            throw error
        }
    }

    private func sharedLibraryBytes(_ descriptor: LibraryWorkDescriptor) async throws -> Data {
        let key = descriptor.sha256
        let waiter = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
                guard !Task.isCancelled else { continuation.resume(throwing: CancellationError()); return }
                if var flight = workFlights[key] {
                    flight.waiters[waiter] = continuation
                    workFlights[key] = flight
                } else {
                    let flightID = UUID()
                    let task = Task { [self] in
                        do {
                            let data = try await downloadLibraryBytes(descriptor)
                            finishWorkFlight(key, id: flightID, result: .success(data))
                        } catch { finishWorkFlight(key, id: flightID, result: .failure(error)) }
                    }
                    workFlights[key] = WorkFlight(id: flightID, task: task, waiters: [waiter: continuation])
                }
            }
        } onCancel: {
            Task { await self.cancelWorkWaiter(key, waiter: waiter) }
        }
    }

    private func finishWorkFlight(_ key: String, id: UUID, result: Result<Data, Error>) {
        guard let flight = workFlights[key], flight.id == id else { return }
        workFlights.removeValue(forKey: key)
        for continuation in flight.waiters.values { continuation.resume(with: result) }
    }

    private func cancelWorkWaiter(_ key: String, waiter: UUID) {
        guard var flight = workFlights[key], let continuation = flight.waiters.removeValue(forKey: waiter) else { return }
        if flight.waiters.isEmpty {
            flight.task.cancel()
            workFlights.removeValue(forKey: key)
        } else { workFlights[key] = flight }
        continuation.resume(throwing: CancellationError())
    }

    private func downloadLibraryBytes(_ descriptor: LibraryWorkDescriptor) async throws -> Data {
        let deadline = ContinuousClock.now + Self.maxUpdateDuration
        let fetch: Fetch
        if let fetchOverride { fetch = { path, _, _ in try await fetchOverride(path) } }
        else { fetch = download }
        let bytes = try await fetchFile(descriptor.path, fresh: false, deadline: deadline, fetch: fetch)
        if CourseArchive.checksum(bytes) == descriptor.sha256 { return bytes }
        let retry = try await fetchFile(descriptor.path, fresh: true, deadline: deadline, fetch: fetch)
        guard CourseArchive.checksum(retry) == descriptor.sha256 else { throw CourseError.invalidDownload }
        return retry
    }

    func update() async throws -> Course {
        if let fetchOverride { return try await update(fetch: fetchOverride) }
        return try await update(fetching: download)
    }

    func update(fetch: (String) async throws -> Data) async throws -> Course {
        try await update(fetching: { path, _, _ in try await fetch(path) })
    }

    private func update(fetching fetch: Fetch) async throws -> Course {
        try Task.checkCancellation()
        let deadline = ContinuousClock.now + Self.maxUpdateDuration
        #if DEBUG
        let start = ContinuousClock.now
        AppDebugLog.event("course", "source=\(source.rawValue) update begin deadline=\(Self.maxUpdateDuration)")
        defer { AppDebugLog.event("course", "source=\(source.rawValue) update ended elapsed=\(ContinuousClock.now - start)") }
        #endif
        readCacheIfNeeded()
        let manifest = try await fetchManifest(fetch, fresh: false, deadline: deadline)
        // Keep only verified bytes across one publication-coherence recovery.
        // Successfully fetched unchanged files are never downloaded twice.
        var staged: [String: Data] = [:]
        do {
            return try await install(manifest, fetch: fetch, fresh: false, deadline: deadline, staged: &staged)
        } catch CourseError.invalidDownload {
            #if DEBUG
            AppDebugLog.event("course", "checksum mismatch, refetch manifest and retry once without CDN cache")
            #endif
            let latest = try await fetchManifest(fetch, fresh: true, deadline: deadline)
            return try await install(latest, fetch: fetch, fresh: true, deadline: deadline, staged: &staged)
        }
    }

    private func fetchManifest(_ fetch: Fetch, fresh: Bool, deadline: ContinuousClock.Instant) async throws -> Manifest {
        let metadata = try await fetchFile("manifest.json", fresh: fresh, deadline: deadline, fetch: fetch)
        do {
            let manifest = try JSONDecoder().decode(Manifest.self, from: metadata)
            try manifest.validate()
            try Task.checkCancellation()
            #if DEBUG
            AppDebugLog.event("course", "manifest validated package=\(manifest.version) files=\(manifest.files.count) versions=\(manifest.files.map { "\($0.path):\($0.version)" }.joined(separator: ","))")
            #endif
            return manifest
        } catch {
            #if DEBUG
            AppDebugLog.event("course", "manifest rejected: \(AppDebugLog.error(error))")
            #endif
            throw error
        }
    }

    private func install(_ manifest: Manifest, fetch: Fetch, fresh: Bool, deadline: ContinuousClock.Instant,
                         staged: inout [String: Data]) async throws -> Course {
        let cached = snapshot
        if let old = cached {
            if old.archive.manifest == manifest {
                #if DEBUG
                AppDebugLog.event("course", "package=\(manifest.version) unchanged; all files reused")
                #endif
                return old.course
            }
            guard let nextVersion = CourseVersion(manifest.version),
                  let oldVersion = CourseVersion(old.archive.manifest.version),
                  nextVersion > oldVersion,
                  old.archive.manifest.file(.library) == nil || manifest.file(.library) != nil
            else { throw CourseError.staleVersion }
            for entry in manifest.files {
                if let prior = old.archive.manifest.file(entry.name), prior != entry {
                    guard let next = CourseVersion(entry.version), let previous = CourseVersion(prior.version),
                          next > previous else { throw CourseError.staleVersion }
                }
            }
        }

        var files: [String: Data] = [:]
        for entry in manifest.files {
            try Task.checkCancellation()
            if let bytes = cached?.archive.files[entry.path],
               cached?.archive.manifest.file(entry.name)?.sha256 == entry.sha256 {
                files[entry.path] = bytes
                #if DEBUG
                AppDebugLog.event("cache", "file=\(entry.path) version=\(entry.version) reuse installed bytes=\(bytes.count)")
                #endif
            } else if let bytes = staged[entry.sha256] {
                files[entry.path] = bytes
                #if DEBUG
                AppDebugLog.event("cache", "file=\(entry.path) version=\(entry.version) reuse verified download bytes=\(bytes.count)")
                #endif
            } else {
                let data = try await fetchFile(entry.path, fresh: fresh, deadline: deadline, fetch: fetch)
                let hash = CourseArchive.checksum(data)
                guard hash == entry.sha256 else {
                    #if DEBUG
                    AppDebugLog.event("course", "file=\(entry.path) version=\(entry.version) SHA256 mismatch expected=\(entry.sha256) got=\(hash)")
                    #endif
                    throw CourseError.invalidDownload
                }
                staged[entry.sha256] = data
                files[entry.path] = data
                #if DEBUG
                AppDebugLog.event("course", "file=\(entry.path) version=\(entry.version) SHA256 OK bytes=\(data.count)")
                #endif
            }
        }
        try Task.checkCancellation()
        guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
        // The atomic store install and snapshot publication execute on the actor.
        // Another update that finished downloading first must not be overwritten.
        guard snapshot?.archive.manifest == cached?.archive.manifest
        else { throw CourseError.staleVersion }
        let archive = CourseArchive(manifest: manifest, files: files)
        let course = try store.install(archive)
        snapshot = Snapshot(archive: archive, course: course)
        #if DEBUG
        AppDebugLog.event("course", "installed package=\(manifest.version) roots=\(course.book.content.count) tests=\(course.tests.content.count) words=\(course.dictionary.content.count)")
        #endif
        return course
    }
}

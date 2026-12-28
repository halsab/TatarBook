import Foundation
#if DEBUG && canImport(OSLog)
import OSLog
#endif

/// Debug-only unified diagnostics. Public log messages must contain fixed
/// operation names, validated package metadata, counts, timings and error codes
/// only: never reader content, queries, answers, identifiers or filesystem URLs.
enum AppLog: String, CaseIterable {
    case app, navigation, reader, library, dictionary, quiz
    case network, course, cache, decode, validate

    enum Level: String { case debug, info, notice, warning, error, fault }

    @inline(__always) func debug(_ message: @autoclosure () -> String, error: @autoclosure () -> Error? = nil) {
        log(.debug, message(), error: error())
    }

    @inline(__always) func info(_ message: @autoclosure () -> String, error: @autoclosure () -> Error? = nil) {
        log(.info, message(), error: error())
    }

    @inline(__always) func notice(_ message: @autoclosure () -> String, when condition: @autoclosure () -> Bool = true) {
        log(.notice, message(), when: condition())
    }

    @inline(__always) func warning(_ message: @autoclosure () -> String, error: @autoclosure () -> Error? = nil) {
        log(.warning, message(), error: error())
    }

    @inline(__always) func error(_ message: @autoclosure () -> String, error: @autoclosure () -> Error? = nil) {
        log(.error, message(), error: error())
    }

    @inline(__always) func fault(_ message: @autoclosure () -> String, error: @autoclosure () -> Error? = nil) {
        log(.fault, message(), error: error())
    }

    /// The level, condition, message and error are evaluated only in Debug.
    @inline(__always) func log(_ level: @autoclosure () -> Level, _ message: @autoclosure () -> String,
                               error: @autoclosure () -> Error? = nil, when condition: @autoclosure () -> Bool = true) {
        #if DEBUG
        guard condition() else { return }
        let severity = level()
        let output = message() + (error().map { " error=\(Self.sanitizedError($0))" } ?? "")
        #if canImport(OSLog)
        guard let logger = Self.loggers[self] else { return }
        switch severity {
        case .debug: logger.debug("\(output, privacy: .public)")
        case .info: logger.info("\(output, privacy: .public)")
        case .notice: logger.notice("\(output, privacy: .public)")
        // OSLog has five native levels; Logger.warning is an error-level alias.
        case .warning: logger.warning("[warning] \(output, privacy: .public)")
        case .error: logger.error("\(output, privacy: .public)")
        case .fault: logger.fault("\(output, privacy: .public)")
        }
        #elseif os(Linux)
        // Linux regression tools have no OSLog; retain machine-readable prefixes.
        print("[\(rawValue)] [\(severity.rawValue)] \(output)")
        #endif
        #endif
    }

    #if DEBUG && canImport(OSLog)
    private static let loggers = Dictionary(uniqueKeysWithValues: allCases.map {
        ($0, Logger(subsystem: "com.tatar.imlyakitap", category: $0.rawValue))
    })
    #endif

    /// Native interval tokens stay empty in non-OSLog or Release builds.
    struct Interval {
        #if DEBUG && canImport(OSLog)
        fileprivate let name: StaticString
        fileprivate let signposter: OSSignposter
        fileprivate let state: OSSignpostIntervalState
        #endif
    }

    @inline(__always) func beginInterval(_ name: StaticString) -> Interval {
        #if DEBUG && canImport(OSLog)
        let signposter = OSSignposter(logger: Self.loggers[self]!)
        let state = signposter.beginInterval(name, id: signposter.makeSignpostID())
        return Interval(name: name, signposter: signposter, state: state)
        #else
        return Interval()
        #endif
    }

    @inline(__always) func endInterval(_ interval: Interval) {
        #if DEBUG && canImport(OSLog)
        interval.signposter.endInterval(interval.name, interval.state)
        #endif
    }

    /// Do not read the clock for diagnostics in Release.
    @inline(__always) static func startTime() -> ContinuousClock.Instant? {
        #if DEBUG
        return ContinuousClock.now
        #else
        return nil
        #endif
    }

    static func elapsed(since start: ContinuousClock.Instant?) -> String {
        start.map { String(describing: ContinuousClock.now - $0) } ?? "unknown"
    }

    /// A library body path carries the chosen work ID; report the file kind,
    /// instead. Unknown/unvalidated paths must never be copied into logs.
    static func fileName(_ path: String) -> String {
        if path == "manifest.json" || FileType.allCases.contains(where: { path == $0.rawValue + ".json" }) {
            return path
        }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        if parts.count == 3, parts[0] == "content",
           let type = FileType(rawValue: String(parts[1])),
           parts[2].hasSuffix(".json") {
            let hash = parts[2].dropLast(5)
            if hash.utf8.count == 64 && hash.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) {
                return type.rawValue + ".json"
            }
        }
        return path.hasPrefix("library/works/") ? "library work" : "<file>"
    }

    #if DEBUG
    static func sanitizedError(_ error: Error) -> String {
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
        // NSError domains can be application-supplied strings, too.
        let safeDomains: Set<String> = ["NSCocoaErrorDomain", "NSURLErrorDomain", "NSPOSIXErrorDomain", "NSOSStatusErrorDomain", "NSMachErrorDomain"]
        let domain = safeDomains.contains(ns.domain) ? ns.domain : "NSError"
        return "\(domain) code=\(ns.code)"
    }
    #endif
}

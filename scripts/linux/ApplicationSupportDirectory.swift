// Linux CI only: Foundation lacks the Apple convenience property. Tests pass
// their own temporary directories; this preserves compilation of the identical
// production initializers without changing the app's native default path.
import Foundation

extension URL {
    static var applicationSupportDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
    }
}

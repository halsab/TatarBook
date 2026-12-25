import SwiftUI

// Shared, brief motion for user-initiated control feedback. System navigation,
// scrolling and sheet transitions keep their own native behavior.
enum AppMotion {
    static let disclosure = Animation.snappy(duration: 0.24, extraBounce: 0)
    static let change = Animation.smooth(duration: 0.22, extraBounce: 0)
    static let fade = Animation.easeInOut(duration: 0.16)
    static let searchHighlight = Animation.easeInOut(duration: 0.30)
}

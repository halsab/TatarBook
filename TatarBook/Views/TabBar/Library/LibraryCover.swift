import SwiftUI

/// Restrained editorial cover palette, stable for a work across launches and
/// grouping. Typography is native and fits both the grid and the mini-cover.
private enum LibraryCoverPalette {
    static let hues: [Color] = [.green, .orange, .teal, .pink, .yellow, .indigo]

    static func paper(for id: String) -> Color {
        let slot = id.utf8.reduce(0) { ($0 * 31 + Int($1)) % hues.count }
        return Color(uiColor: .secondarySystemBackground).mix(with: hues[slot], by: 0.20)
    }

}

struct LibraryCover: View {
    let work: LibraryWorkDescriptor
    var progress: Double? = nil

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let inset = max(4, width * 0.085)
            let shape = RoundedRectangle(cornerRadius: max(4, width * 0.045))
            VStack(spacing: max(2, width * 0.035)) {
                Text(verbatim: work.author)
                    .font(.system(size: max(8, min(15, width * 0.095))))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity)
                Spacer(minLength: 0)
                Text(verbatim: work.title)
                    .font(.system(size: max(11, min(29, width * 0.16)), design: .serif))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
                    .minimumScaleFactor(0.4)
                    .layoutPriority(1)
                    .frame(maxWidth: .infinity)
                Spacer(minLength: 0)
            }
            .padding(inset)
            .padding(.leading, width * 0.035)
            .frame(width: proxy.size.width, height: proxy.size.height)
            .background(LibraryCoverPalette.paper(for: work.id), in: shape)
            .overlay(alignment: .bottom) {
                if let progress, progress > 0 {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                        .tint(.primary)
                        .padding(.horizontal, inset)
                        .padding(.bottom, inset * 0.45)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(Color(uiColor: .separator))
                    .frame(width: 1)
                    .padding(.leading, width * 0.06)
                    .padding(.vertical, width * 0.05)
                    .allowsHitTesting(false)
            }
            .overlay { shape.strokeBorder(Color(uiColor: .separator).opacity(0.5), lineWidth: 1) }
            .contentShape(shape)
        }
        .aspectRatio(0.82, contentMode: .fit)
    }
}

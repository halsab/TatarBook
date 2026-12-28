import SwiftUI

/// Restrained editorial cover palette, stable for a work across launches and
/// grouping. Typography is native and fits both the grid and the mini-cover.
private enum LibraryCoverPalette {
    static let papers: [Color] = [
        Color(red: 0.77, green: 0.80, blue: 0.71),
        Color(red: 0.89, green: 0.82, blue: 0.73),
        Color(red: 0.71, green: 0.78, blue: 0.79),
        Color(red: 0.83, green: 0.76, blue: 0.79),
        Color(red: 0.84, green: 0.83, blue: 0.71),
        Color(red: 0.74, green: 0.77, blue: 0.83)
    ]
    static let ink = Color(red: 0.16, green: 0.16, blue: 0.18)

    static func paper(for id: String) -> Color {
        let slot = id.utf8.reduce(0) { ($0 * 31 + Int($1)) % papers.count }
        return papers[slot]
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
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity)
                Spacer(minLength: 0)
                Text(verbatim: work.title)
                    .font(.system(size: max(11, min(29, width * 0.16)), design: .serif))
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
                    .minimumScaleFactor(0.4)
                    .layoutPriority(1)
                    .frame(maxWidth: .infinity)
                Spacer(minLength: 0)
                if let progress, progress > 0 {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                        .accessibilityHidden(true)
                } else {
                    Rectangle()
                        .fill(.white.opacity(0.75))
                        .frame(width: width * 0.16, height: 1)
                        .padding(.bottom, width * 0.09)
                }
            }
            .foregroundStyle(LibraryCoverPalette.ink)
            .padding(inset)
            .padding(.leading, width * 0.035)
            .frame(width: proxy.size.width, height: proxy.size.height)
            .background(LibraryCoverPalette.paper(for: work.id), in: shape)
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(.white.opacity(0.8))
                    .frame(width: 1)
                    .padding(.leading, width * 0.06)
                    .padding(.vertical, width * 0.05)
                    .allowsHitTesting(false)
            }
            .overlay { shape.strokeBorder(.primary.opacity(0.06), lineWidth: 1) }
            .contentShape(shape)
        }
        .aspectRatio(0.82, contentMode: .fit)
    }
}

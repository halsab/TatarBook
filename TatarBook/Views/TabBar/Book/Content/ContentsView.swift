import SwiftUI

private struct BlockFrames: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

struct ContentsView: View {
    @EnvironmentObject private var reader: BookViewModel
    @Environment(\.scenePhase) private var phase
    let place: ReadingPlace
    let highlight: Bool
    @State private var scroll = ScrollPosition(edge: .top)
    @State private var frames: [String: CGRect] = [:]
    @State private var top: CGFloat = 0
    @State private var restored = false
    @State private var moved = false
    @State private var flash = false
    @State private var visited = false
    @Namespace private var space

    var body: some View {
        if let page = reader.index.nodes[place.chapter] {
            ScrollView {
                VStack(spacing: 16) {
                    BookTitle(text: page.title ?? "")
                        .background(highlightColor(page.id), in: RoundedRectangle(cornerRadius: 12))
                    ForEach(page.contents ?? []) { item in
                        if item.kind == .chapter {
                            NavigationLinkView(node: item)
                        } else {
                            BookBlock(item: item)
                                .background(highlightColor(item.id), in: RoundedRectangle(cornerRadius: 10))
                                .background {
                                    GeometryReader { geo in
                                        Color.clear.preference(key: BlockFrames.self,
                                            value: [item.id: geo.frame(in: .named(space))])
                                    }
                                }
                        }
                    }
                    if page.inSequence {
                        LessonLinks(chapter: page.id)
                    }
                }
                .padding()
                .coordinateSpace(name: space)
            }
            .scrollPosition($scroll)
            .onPreferenceChange(BlockFrames.self) { values in
                frames = values
                guard !restored, let id = place.block, let rect = values[id], rect.height > 0 else { return }
                restored = true
                scroll.scrollTo(y: place.offset(in: rect))
            }
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                max(0, geometry.contentOffset.y + geometry.contentInsets.top)
            } action: { _, offset in
                top = offset
            }
            .onScrollPhaseChange { _, next in
                if next == .interacting { moved = true }
                if next == .idle { save() }
            }
            .onChange(of: phase) { _, value in
                if value != .active { save() }
            }
            .onAppear {
                if !visited {
                    visited = true
                    flash = highlight
                }
                save()
            }
            .onDisappear { save() }
            .task(id: flash) {
                guard flash else { return }
                try? await Task.sleep(for: .milliseconds(1650))
                withAnimation(.easeOut(duration: 0.25)) { flash = false }
            }
        }
    }

    private func highlightColor(_ id: String) -> Color {
        flash && id == (place.block ?? place.chapter) ? .yellow.opacity(0.26) : .clear
    }

    private func save() {
        guard reader.path.last == .page(place, highlight: highlight) || reader.path.isEmpty else { return }
        guard reader.index.nodes[place.chapter]?.contents?.contains(where: { $0.kind == .block }) == true else { return }
        guard moved, !frames.isEmpty else { reader.remember(place); return }
        if let visible = reader.index.visiblePlace(chapter: place.chapter, top: top, frames: frames) {
            reader.remember(visible)
        }
    }
}

private struct BookBlock: View {
    @EnvironmentObject private var reader: BookViewModel
    let item: ContentModel

    var body: some View {
        let saved = reader.saved.contains(item.id)
        let label = saved ? "Кыстыргычны бетерергә" : "Кыстыргыч өстәргә"
        let symbol = saved ? "bookmark.fill" : "bookmark"
        ContentView(title: item.blockLabel, content: item)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 4)
            .padding(.top, saved && item.heading == nil ? 44 : 4)
            .padding(.bottom, 6)
            .contentShape(Rectangle())
            .contextMenu {
                Button {
                    reader.toggle(item.id)
                } label: { Label(label, systemImage: symbol) }
            }
            .accessibilityAction(named: Text(label)) { reader.toggle(item.id) }
            .overlay(alignment: .topTrailing) {
                if saved {
                    Button { reader.toggle(item.id) } label: {
                        Image(systemName: "bookmark.fill")
                            .foregroundStyle(.tint)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(label)
                }
            }
    }
}

private struct LessonLinks: View {
    @EnvironmentObject private var reader: BookViewModel
    let chapter: String

    var body: some View {
        let previous = reader.index.neighbor(chapter, step: -1)
        let next = reader.index.neighbor(chapter, step: 1)
        Divider()
        HStack {
            Button {
                if let previous { reader.open(previous.id) }
            } label: {
                HStack {
                    Image(systemName: "chevron.backward")
                    Text("Алдагы дәрес")
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .disabled(previous == nil)

            Button {
                if let next { reader.open(next.id) }
            } label: {
                HStack {
                    Text("Киләсе дәрес")
                    Image(systemName: "chevron.forward")
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .disabled(next == nil)
        }
        .buttonStyle(.bordered)
    }
}

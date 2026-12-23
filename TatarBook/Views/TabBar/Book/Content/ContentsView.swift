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
                scroll.scrollTo(y: max(0, rect.minY + rect.height * CGFloat(place.fraction) - 8))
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
        let line = top + 8
        let ordered = frames.sorted { $0.value.minY < $1.value.minY }
        guard let entry = ordered.first(where: { $0.value.maxY > line }) ?? ordered.last,
              var target = reader.index.place(entry.key) else { return }
        if top <= 1 {
            target.block = nil
        } else {
            target.fraction = Double(max(0, min(1, (line - entry.value.minY) / max(entry.value.height, 1))))
        }
        reader.remember(target)
    }
}

private struct BookBlock: View {
    @EnvironmentObject private var reader: BookViewModel
    let item: ContentModel

    var body: some View {
        let saved = reader.saved.contains(item.id)
        let label = saved ? "Кыстыргычны бетерергә" : "Кыстыргыч өстәргә"
        let symbol = saved ? "bookmark.fill" : "bookmark"
        let visible = saved || item.heading != nil
        ContentView(title: item.blockLabel, content: item)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 4)
            .padding(.top, visible && item.heading == nil ? 44 : 4)
            .padding(.bottom, 6)
            .contentShape(Rectangle())
            .contextMenu {
                Button {
                    reader.toggle(item.id)
                } label: { Label(label, systemImage: symbol) }
            }
            .accessibilityAction(named: Text(label)) { reader.toggle(item.id) }
            .overlay(alignment: .topTrailing) {
                if visible {
                    Button { reader.toggle(item.id) } label: {
                        Image(systemName: symbol)
                            .foregroundStyle(saved ? Color.accentColor : Color.secondary)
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
        if previous != nil || next != nil {
            Divider()
            VStack(spacing: 10) {
                if let next {
                    Button { reader.open(next.id) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 5) {
                                Text("Киләсе дәрес").font(.caption)
                                Text(verbatim: next.title ?? "").font(.system(.headline, design: .serif))
                            }
                            .multilineTextAlignment(.leading)
                            Spacer()
                            Image(systemName: "chevron.forward")
                        }
                        .padding(8)
                    }
                    .buttonStyle(.bordered)
                }
                if let previous {
                    Button { reader.open(previous.id) } label: {
                        Label("Алдагы дәрес", systemImage: "chevron.backward")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .accessibilityHint(previous.title ?? "")
                }
            }
        }
    }
}

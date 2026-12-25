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
    @State private var answerDestination: AnswerDestination?
    @Namespace private var space

    var body: some View {
        if let page = reader.index.nodes[place.chapter] {
            ScrollView {
                VStack(spacing: 16) {
                    BookTitle(text: page.title ?? "")
                        .background(highlightColor(page.id), in: RoundedRectangle(cornerRadius: 12))
                    ForEach(reader.index.children(of: page.id)) { item in
                        if item.kind == .chapter {
                            NavigationLinkView(node: item)
                        } else {
                            VStack(spacing: 8) {
                                BookBlock(item: item)
                                    .background(highlightColor(item.id), in: RoundedRectangle(cornerRadius: 10))
                                    .background {
                                        GeometryReader { geo in
                                            Color.clear.preference(key: BlockFrames.self,
                                                value: [item.id: geo.frame(in: .named(space))])
                                        }
                                    }
                                answerButtons(at: item.id)
                            }
                        }
                    }
                    answerButtons(at: page.id)
                }
                .padding()
                .coordinateSpace(name: space)
            }
            .modifier(LessonToolbar(chapter: page))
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
                    if let id = place.answer {
                        answerDestination = AnswerDestination(id: id, block: place.answerBlock)
                    }
                }
                save()
            }
            .onDisappear { save() }
            .sheet(item: $answerDestination) { destination in
                BookAnswerSheet(destination: destination)
            }
            .task(id: flash) {
                guard flash else { return }
                try? await Task.sleep(for: .milliseconds(1650))
                withAnimation(.easeOut(duration: 0.25)) { flash = false }
            }
        }
    }

    @ViewBuilder
    private func answerButtons(at anchor: String) -> some View {
        ForEach(reader.index.answers(at: anchor)) { answer in
            Button {
                answerDestination = AnswerDestination(id: answer.id, block: nil)
            } label: {
                Label(answer.title ?? "Җавапны чагыштыр", systemImage: "checkmark.circle")
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .modifier(BookActionButtonStyle())
        }
    }

    private func highlightColor(_ id: String) -> Color {
        flash && id == (place.block ?? place.chapter) ? .yellow.opacity(0.26) : .clear
    }

    private func save() {
        guard reader.path.last == .page(place, highlight: highlight) || reader.path.isEmpty else { return }
        guard reader.index.children(of: place.chapter).contains(where: { $0.kind == .block }) else { return }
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

private struct LessonToolbar: ViewModifier {
    @EnvironmentObject private var reader: BookViewModel
    let chapter: ContentModel

    func body(content: Content) -> some View {
        if chapter.inSequence {
            content
                .toolbar {
                    ToolbarItemGroup(placement: .bottomBar) {
                        previousButton
                        Spacer()
                        nextButton
                    }
                }
                .modifier(LessonToolbarBackground())
        } else {
            content
        }
    }

    private var previousButton: some View {
        let previous = reader.index.neighbor(chapter.id, step: -1)
        return Button {
            if let previous { reader.open(previous.id) }
        } label: {
            Label("Артка", systemImage: "chevron.backward")
        }
        .disabled(previous == nil)
        .accessibilityLabel("Алдагы дәрес")
    }

    private var nextButton: some View {
        let next = reader.index.neighbor(chapter.id, step: 1)
        return Button {
            if let next { reader.open(next.id) }
        } label: {
            HStack(spacing: 6) {
                Text("Алга")
                Image(systemName: "chevron.forward")
            }
        }
        .disabled(next == nil)
        .accessibilityLabel("Киләсе дәрес")
    }
}

private struct LessonToolbarBackground: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            // Let the system provide Liquid Glass for native toolbar items.
            content.toolbarBackground(.hidden, for: .bottomBar)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

private struct AnswerDestination: Identifiable {
    let id: String
    let block: String?
}

private struct BookAnswerSheet: View {
    @EnvironmentObject private var reader: BookViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    let destination: AnswerDestination

    var body: some View {
        if let answer = reader.index.nodes[destination.id] {
            NavigationStack {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 16) {
                            ForEach(answer.contents ?? []) { item in
                                BookBlock(item: item)
                                    .id(item.id)
                            }
                        }
                        .padding()
                    }
                    .task {
                        if let block = destination.block {
                            await Task.yield()
                            proxy.scrollTo(block, anchor: .top)
                        }
                    }
                }
                .navigationTitle(answer.title ?? "Җавапны чагыштыр")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Ябарга", systemImage: "xmark") { dismiss() }
                            .labelStyle(.iconOnly)
                    }
                }
            }
            .modifier(AnswerSheetSizing(regular: sizeClass == .regular))
        }
    }
}

private struct AnswerSheetSizing: ViewModifier {
    let regular: Bool

    func body(content: Content) -> some View {
        // Fit on regular-width presentations. On iPhone the native sheet starts at
        // half-height and can be expanded if the explanation or table needs room.
        if regular {
            content.presentationSizing(.fitted)
        } else {
            content.presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }
}

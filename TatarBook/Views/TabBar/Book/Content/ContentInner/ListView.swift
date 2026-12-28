//
//  ListView.swift
//  TatarBook
//
//  Created by Ha Sab on 24.03.2022.
//

import SwiftUI

private struct PlainAnswerListsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var plainAnswerLists: Bool {
        get { self[PlainAnswerListsKey.self] }
        set { self[PlainAnswerListsKey.self] = newValue }
    }
}

struct ListView: View {
    @Environment(\.plainAnswerLists) private var plainAnswerLists
    let textContent: TextContent

    private var isPlainAnswerList: Bool {
        plainAnswerLists && textContent.usesOrderedList
    }
    var body: some View {
        VStack(alignment: .leading) {
            if let title = textContent.title {
                BookMatchText(value: title)
                    .bookField(.listTitle)
                    .font(.system(.headline, design: .serif))
                    .padding(.horizontal, 40)
                    .frame(minHeight: 40)
            }
            
            if let texts = textContent.texts {
                Group {
                    if textContent.usesOrderedList {
                        orderedRows(texts)
                    } else {
                        bulletRows(texts)
                    }
                }
                .padding(.all, isPlainAnswerList ? 0 : nil)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay {
                    if !isPlainAnswerList {
                        Rectangle().strokeBorder(.tint, lineWidth: 1)
                    }
                }
            }
            
            if let footer = textContent.footer {
                BookMatchText(value: footer)
                    .bookField(.listFooter)
                    .font(.system(.callout, design: .serif))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func orderedRows(_ texts: [String]) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(texts.indices, id: \.self) { index in
                GridRow(alignment: .firstTextBaseline) {
                    Text(verbatim: "\(index + 1).")
                        .font(.system(.body, design: .serif).weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(isPlainAnswerList ? AnyShapeStyle(Color.primary) : AnyShapeStyle(.tint))
                        .gridColumnAlignment(.trailing)
                    item(texts[index], index: index)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if !isPlainAnswerList && index != texts.count - 1 {
                    Divider()
                        .gridCellUnsizedAxes(.horizontal)
                }
            }
        }
        // List markers and the paragraph layout stay left-to-right even when
        // an item contains a right-to-left quotation.
        .environment(\.layoutDirection, .leftToRight)
    }

    private func bulletRows(_ texts: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(texts.indices, id: \.self) { index in
                HStack {
                    VStack {
                        Circle()
                            .frame(width: 8, height: 8)
                            .foregroundStyle(.tint)
                            .padding(.top)
                        Spacer()
                    }
                    item(texts[index], index: index)
                    Spacer()
                }
                if index != texts.count - 1 {
                    Divider()
                }
            }
        }
    }

    private func item(_ value: String, index: Int) -> some View {
        BookMatchText(value: value)
            .bookField(.listItem(index))
            .font(.system(.body, design: .serif))
            .fixedSize(horizontal: false, vertical: true)
    }
}

#Preview {
    ListView(textContent: TextContent(
        title: "Исемлек",
        texts: ["Беренче", "Озынрак мисал", "Беренче"],
        footer: "Искәрмә"
    ))
    .preferredColorScheme(.dark)
    .padding()
}

#Preview("Ordered questions, narrow width") {
    ListView(textContent: TextContent(
        title: "Үзең тикшер",
        texts: ["Каф хәрефе нинди сүзләрдә языла? Мисаллар күрсәт.", "Кәф хәрефе ничә төрле була?"],
        footer: nil, style: "ordered"
    ))
    .tint(.indigo)
    .padding()
    .frame(width: 320)
}

#Preview("Plain self-check answers") {
    ListView(textContent: TextContent(
        title: nil,
        texts: ["Беренче җавап.", "Икенче җавап: аңлатма һәм мисал."],
        footer: nil, style: "ordered"
    ))
    .environment(\.plainAnswerLists, true)
    .tint(.indigo)
    .padding()
}

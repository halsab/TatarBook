import SwiftUI

struct VTableView: View {
    let vTableContent: [TableSimpleCellContent]

    var body: some View {
        BookTableView(
            rows: vTableContent.map { cell in
                [Optional(cell.head)] + (cell.rows ?? []).map { Optional($0) }
            },
            headerAxis: .vertical
        )
    }
}

#Preview("Vertical table, narrow window") {
    VTableView(vTableContent: [
        TableSimpleCellContent(head: "Хәреф", rows: ["ب", "ت", "ث"]),
        TableSimpleCellContent(head: "Укылышы", rows: ["ба", "та"]),
        TableSimpleCellContent(head: "Мисал", rows: ["Озынрак аңлатма бер баганада юлларга бүленә."])
    ])
    .frame(width: 320)
    .environment(\.dynamicTypeSize, .accessibility2)
    .padding()
    .tint(.indigo)
}

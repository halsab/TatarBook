import SwiftUI

struct HTableView: View {
    let hTableContent: [TableSimpleCellContent]

    var body: some View {
        let rowCount = hTableContent.map { $0.rows?.count ?? 0 }.max() ?? 0
        let rows: [[String?]] = [hTableContent.map { Optional($0.head) }] + (0..<rowCount).map { row in
            hTableContent.map { cell in
                guard let values = cell.rows, values.indices.contains(row) else { return nil }
                return values[row]
            }
        }
        BookTableView(rows: rows, headerAxis: .horizontal)
    }
}

// One grid measures the columns and rows together. Keep the table in a single
// horizontal viewport so the column relationships survive scrolling and resizing.
struct BookTableView: View {
    let rows: [[String?]]
    let headerAxis: Axis

    var body: some View {
        let columnCount = rows.map(\.count).max() ?? 0
        if columnCount > 0 {
            ScrollView(.horizontal) {
                Grid(alignment: .center, horizontalSpacing: 0, verticalSpacing: 0) {
                    ForEach(rows.indices, id: \.self) { row in
                        GridRow {
                            ForEach(0..<columnCount, id: \.self) { column in
                                let header = headerAxis == .horizontal ? row == 0 : column == 0
                                if rows[row].indices.contains(column), let value = rows[row][column] {
                                    BookMatchText(value: value)
                                        .font(.system(header ? .headline : .body, design: .serif))
                                        .multilineTextAlignment(.center)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: 220)
                                        .padding(8)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                        .background {
                                            if header {
                                                Rectangle().fill(.tint.opacity(0.15))
                                            }
                                        }
                                        .overlay {
                                            Rectangle().strokeBorder(.tint.opacity(0.4), lineWidth: 0.5)
                                        }
                                        .accessibilityAddTraits(header ? .isHeader : [])
                                } else {
                                    Color.clear
                                        .gridCellUnsizedAxes([.horizontal, .vertical])
                                        .accessibilityHidden(true)
                                }
                            }
                        }
                    }
                }
                .overlay { Rectangle().strokeBorder(.tint, lineWidth: 1) }
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .defaultScrollAnchor(.center, for: .alignment)
        }
    }
}

#Preview("Horizontal table") {
    HTableView(hTableContent: [
        TableSimpleCellContent(head: "ب", rows: ["ба", "бә"]),
        TableSimpleCellContent(head: "ت", rows: ["та"]),
        TableSimpleCellContent(head: "ب", rows: ["ба", "бә"])
    ])
    .padding()
    .tint(.indigo)
}

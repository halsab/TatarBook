//
//  ContentView.swift
//  TatarBook
//
//  Created by Ha Sab on 23.03.2022.
//

import SwiftUI

struct ContentView: View {
    let title: String
    let content: ContentModel
    var navigationHeading: String? = nil

    private func display(_ value: TextContent) -> TextContent {
        guard let title = navigationHeading, title == value.title else { return value }
        return TextContent(title: nil, texts: value.texts, footer: value.footer, style: value.style)
    }

    var body: some View {
        VStack(spacing: 16) {
            if let textContent = content.text {
                TextView(textContent: display(textContent))
            }
            if let textContent = content.list {
                ListView(textContent: display(textContent))
            }
            if let vTableContent = content.vTable {
                VTableView(vTableContent: vTableContent)
            }
            if let hTableContent = content.hTable {
                HTableView(hTableContent: hTableContent)
            }
            if let rule = content.rule {
                RuleView(rule: rule)
            }
        }
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        BookView()
            .preferredColorScheme(.dark)
    }
}

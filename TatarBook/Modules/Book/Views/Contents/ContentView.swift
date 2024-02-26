//
//  ContentView.swift
//  TatarBook
//
//  Created by Khalil Sabirov on 10.02.2024.
//

import SwiftUI

struct ContentView: View {

    @EnvironmentObject private var navigation: NavigationStore<Route>
    
    private let content: BookContent

    init(_ content: BookContent) {
        self.content = content
    }

    var body: some View {
        Group {
            switch content {
            case .title(let text):
                TextView(text, style: .title)
            case .title2(let text):
                TextView(text, style: .title2, color: .text.secondary)
            case .title3(let text):
                TextView(text, style: .title3)
            case .body(let text):
                TextView(text, style: .body)
            case .callout(let text):
                TextView(text, style: .callout, color: .text.secondary)
            case .list(let rows):
                ListView(rows)
            case .vTable(let contents):
                VTableView(contents)
            case .hTable(let contents):
                HTableView(contents)
            case .image(let url):
                ImageView(url: url)
            case .divider:
                Divider()
            case .spacer:
                Spacer().frame(height: 16)
            case let .contents(title, contents):
                NavigationLink(title, value: Route.bookPage(contents))
            }
        }
    }
}

#Preview {
    ContentView(.body(text: "Body text"))
        .environmentObject(NavigationStore<Route>())
}

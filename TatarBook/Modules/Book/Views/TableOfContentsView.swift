//
//  TableOfContentsView.swift
//  TatarBook
//
//  Created by Khalil Sabirov on 27.02.2024.
//

import SwiftUI

struct TableOfContentsView: View {

    private enum NavigationType {
        case dissmiss, popToRoot
        case push([Route])
    }

    @EnvironmentObject var navigation: NavigationStore<Route>
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading) {
                    Button {
                        navigate(.push([
                            .bookPage([
                                .body(text: "Body 0")
                            ]),
                            .bookPage([
                                .body(text: "Body 1")
                            ])
                        ]))
                    } label: {
                        Text("Go to")
                    }
                }
                .padding()
            }
            .navigationTitle("Table of contents")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        navigate(.popToRoot)
                    } label: {
                        Image(systemName: "book")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        navigate(.dissmiss)
                    } label: {
                        Image(systemName: "xmark.circle")
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func navigate(_ type: NavigationType) {
        switch type {
        case .dissmiss:
            dismiss()
        case .popToRoot:
            dismiss()
            navigation.popToRoot()
        case .push(let path):
            dismiss()
            navigation.path = path
        }
    }
}

#Preview {
    TableOfContentsView()
        .environmentObject(NavigationStore<Route>())
}

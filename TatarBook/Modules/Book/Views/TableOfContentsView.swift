//
//  TableOfContentsView.swift
//  TatarBook
//
//  Created by Khalil Sabirov on 27.02.2024.
//

import SwiftUI

struct TableOfContentsView: View {

    @EnvironmentObject var navigation: NavigationStore<Route>
    @Environment(\.dismiss) var dismiss

    var body: some View {
        Button {
            dismiss()
            navigation.popToRoot()
        } label: {
            Text("Pop to root")
        }
        .presentationDetents([.medium, .large])
    }
}

#Preview {
    TableOfContentsView()
        .environmentObject(NavigationStore<Route>())
}

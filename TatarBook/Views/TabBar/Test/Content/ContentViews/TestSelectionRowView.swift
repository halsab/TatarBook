//
//  TestSelectionRowView.swift
//  TatarBook
//
//  Created by halsab on 01.06.2022.
//

import SwiftUI

struct TestSelectionRowView: View {

    let test: Test
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 0) {
                Image(systemName: isSelected ? "checkmark.circle" : "circle")
                    .padding()
                    .accessibilityHidden(true)
                Text(verbatim: test.name)
                    .font(.system(.body, design: .serif))
                    .foregroundColor(.primary)
                    .padding([.top, .bottom, .trailing])
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
            }
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 12).fill(.tint.opacity(0.3))
            } else {
                RoundedRectangle(cornerRadius: 12).fill(.secondary.opacity(0.15))
            }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

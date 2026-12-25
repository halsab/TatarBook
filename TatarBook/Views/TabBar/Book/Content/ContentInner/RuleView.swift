//
//  RuleView.swift
//  TatarBook
//
//  Created by halsab on 04.06.2022.
//

import SwiftUI

struct RuleView: View {
    let rule: [String]
    var body: some View {
        VStack(spacing: 8) {
            BookMatchText(value: "Кагыйдә")
                .bookField(.ruleTitle)
                .font(.system(.headline, design: .serif))
                .padding(.horizontal, 40)
                .frame(minHeight: 40)
            VStack(alignment: .leading) {
                ForEach(rule.indices, id: \.self) { index in
                    BookMatchText(value: rule[index])
                        .bookField(.rule(index))
                        .font(.system(.body, design: .serif))
                        .fixedSize(horizontal: false, vertical: true)
                    if index != rule.count - 1 {
                        Divider()
                    }
                }
            }
            .padding()
            .frame(maxWidth: .infinity)
            .overlay { Rectangle().strokeBorder(.tint, lineWidth: 1) }
            .padding(5)
            .overlay { Rectangle().strokeBorder(.tint, lineWidth: 2) }
        }
    }
}

#Preview {
    RuleView(rule: [
        "Әйтелгәндә сузылмый торган хәрефләр тавыш хәрефләре (тартыклар) дип атала, ә әйткәндә теләгән хәтле сузыла ала торган хәрефләрне мәд хәрефләре (сузыклар) дип атыйлар."
    ])
    .padding()
}

import SwiftUI

struct TintColorPicker: View {
    @Binding var tint: AppManager.TintColor

    var body: some View {
        Picker(selection: $tint) {
            ForEach(AppManager.TintColor.allCases) { choice in
                Text(choice.title)
                    .foregroundColor(choice.color)
                    .font(.system(.body, design: .rounded))
                    .bold()
                    .tag(choice)
            }
        } label: {
            Text("Кушымтаның төп төсе")
                .font(.system(.body, design: .rounded))
        }
    }
}

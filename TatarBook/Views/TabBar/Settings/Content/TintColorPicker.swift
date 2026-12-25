import SwiftUI

struct TintColorPicker: View {
    @Binding var tint: AppManager.TintColor

    var body: some View {
        Picker("Кушымтаның төп төсе", selection: $tint) {
            ForEach(AppManager.TintColor.allCases) { choice in
                Label {
                    Text(choice.title)
                } icon: {
                    Image(systemName: "circle.fill").foregroundStyle(choice.color)
                }
                .tag(choice)
            }
        }
    }
}

import SwiftUI

struct ColorSchemePicker: View {
    @Binding var scheme: AppManager.AppColorScheme

    var body: some View {
        Picker("Кушымтаның төс схемасы", selection: $scheme) {
            ForEach(AppManager.AppColorScheme.allCases) { choice in
                Text(choice.title).tag(choice)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }
}

import SwiftUI
import Foundation

@main struct ProbeApp: App {
    var body: some Scene {
        WindowGroup {
            ProbeRoot()
        }
    }
}

struct ProbeRoot: View {
    @State private var show = false
    let variant = ProcessInfo.processInfo.arguments.last ?? "original"
    var long: Bool { variant.contains("long") }

    var body: some View {
        Color.blue.ignoresSafeArea()
            .task { try? await Task.sleep(for: .milliseconds(500)); show = true }
            .sheet(isPresented: $show) {
                switch variant.components(separatedBy: "-").first {
                case "fixednav":
                    nav.fixedSize(horizontal: false, vertical: true)
                        .presentationSizing(.form.fitted(horizontal: false, vertical: true))
                        .background(report)
                case "plain":
                    plain.presentationSizing(.form.fitted(horizontal: false, vertical: true))
                        .background(report)
                case "fixedplain":
                    plain.fixedSize(horizontal: false, vertical: true)
                        .presentationSizing(.form.fitted(horizontal: false, vertical: true))
                        .background(report)
                case "purefitted":
                    plain.fixedSize(horizontal: false, vertical: true)
                        .presentationSizing(.fitted)
                        .background(report)
                default:
                    nav.presentationSizing(.form.fitted(horizontal: false, vertical: true))
                        .background(report)
                }
            }
    }
    var nav: some View {
        NavigationStack {
            candidate.navigationTitle("Translation").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Close", systemImage: "xmark") { show = false }.labelStyle(.iconOnly) } }
        }
    }
    var plain: some View {
        VStack(spacing: 0) {
            HStack { Spacer(); Text("Translation").font(.headline); Spacer(); Button("Close", systemImage: "xmark") { show = false }.labelStyle(.iconOnly) }
                .padding()
            candidate
        }
    }
    var candidate: some View {
        ViewThatFits(in: .vertical) {
            blocks.fixedSize(horizontal: false, vertical: true)
            ScrollView { blocks }
        }
    }
    var blocks: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(0..<(long ? 45 : 2), id: \.self) { _ in
                Text("This is an explanatory line, short or long according to the test.").frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding()
    }
    var report: some View {
        GeometryReader { geo in
            Color.clear.onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { rect in
                let screen = UIScreen.main.bounds
                let data = "variant=\(variant) root=\(rect) screen=\(screen)"
                let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                try? data.write(to: dir.appendingPathComponent("measurement.txt"), atomically: true, encoding: .utf8)
            }
        }
    }
}

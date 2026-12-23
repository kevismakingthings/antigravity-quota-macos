import AntigravityQuotaCore
import AntigravityQuotaUI
import SwiftUI

/// `AntigravityQuota --render-previews DIR` writes PNGs of every demo state (used for the README).
@MainActor
enum PreviewRenderer {
    static func render(to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let now = Date()
        for scheme in [ColorScheme.dark, .light] {
            let suffix = scheme == .dark ? "dark" : "light"
            for demo in DemoScenario.allCases {
                let vm = ViewModel.build(state: demo.state(now: now), jobs: demo.jobs(now: now), now: now)
                save(QuotaCardView(vm: vm, showDetails: true), scheme, directory, "card-\(demo.rawValue)-\(suffix)")
                for (large, size) in [(false, CGSize(width: 338, height: 158)), (true, CGSize(width: 338, height: 354))] {
                    let widget = WidgetCard(vm: vm, isLarge: large, now: now) { Image(systemName: "arrow.clockwise") }
                    save(widget.padding(16).frame(width: size.width, height: size.height).background(Theme(scheme).surface), scheme, directory,
                         "widget-\(large ? "large" : "medium")-\(demo.rawValue)-\(suffix)")
                }
            }
        }
    }

    private static func save(_ view: some View, _ scheme: ColorScheme, _ directory: URL, _ name: String) {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, scheme))
        renderer.scale = 2
        guard let image = renderer.cgImage else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("\(name).png"))
    }
}

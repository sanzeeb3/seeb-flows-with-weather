import SwiftUI

@main
struct SeebFlowsWithWeatherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var state = AppState.shared

    var body: some Scene {
        MenuBarExtra {
            MenuView(state: state)
        } label: {
            Image(systemName: state.effectiveCondition.symbol(isDay: state.isDay))
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Dev aid: `SeebFlowsWithWeather --render-previews <dir>` writes every wallpaper and exits.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--render-previews"), i + 1 < args.count {
            renderPreviews(to: URL(fileURLWithPath: args[i + 1]))
            exit(0)
        }

        // Menu-bar only: no Dock icon (also set via LSUIElement in Info.plist).
        NSApp.setActivationPolicy(.accessory)
        AppState.shared.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppState.shared.shutdown()
    }
}

private func renderPreviews(to dir: URL) {
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for phase in DayPhase.allCases {
        for condition in WeatherCondition.allCases {
            let theme = WeatherTheme(condition: condition, phase: phase)
            if let image = WallpaperRenderer.render(theme.palette, width: 1440, height: 900) {
                _ = WallpaperRenderer.writePNG(image, to: dir.appendingPathComponent("\(phase.rawValue)-\(condition.rawValue).png"))
            }
        }
    }
}

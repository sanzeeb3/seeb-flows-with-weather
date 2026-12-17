import AppKit

/// Applies the system-wide parts of a theme (wallpaper, dark mode, accent colour)
/// and remembers the user's originals so it can put everything back.
@MainActor
final class ThemeManager {
    struct Options: Equatable {
        var wallpaper: Bool
        var darkMode: Bool
        var accent: Bool
    }

    /// Short, user-facing problems (e.g. missing Automation permission).
    var onNotice: ((String?) -> Void)?

    private let defaults = UserDefaults.standard
    private let renderQueue = DispatchQueue(label: "seeb.flows.wallpaper", qos: .utility)
    private let scriptQueue = DispatchQueue(label: "seeb.flows.appearance")

    private var wallpaperKeys: [CGDirectDisplayID: String] = [:]
    private var lastDark: Bool?
    private var lastAccent: AccentColor?

    private enum Keys {
        static let wallpapers = "originalWallpapers"
        static let dark = "originalDarkMode"
        static let accent = "originalAccentColor"
        static let highlight = "originalHighlightColor"
        static let accentSaved = "originalAccentSaved"
    }

    private static let noValue = "__none__"

    static let wallpaperDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Seeb Flows With Weather/Wallpapers", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    // MARK: Apply

    func apply(_ theme: WeatherTheme, condition: WeatherCondition, phase: DayPhase, options: Options) {
        restoreDisabled(options)
        if options.wallpaper { applyWallpaper(theme, condition: condition, phase: phase) }
        if options.darkMode { applyDarkMode(theme.prefersDark) }
        if options.accent { applyAccent(theme.accent) }
    }

    func restoreDisabled(_ options: Options) {
        if !options.wallpaper { restoreWallpapers() }
        if !options.darkMode { restoreDarkMode() }
        if !options.accent { restoreAccent() }
    }

    /// Puts back everything we changed. Synchronous so it completes during quit.
    func restoreAll() {
        restoreWallpapers()
        restoreDarkMode(synchronously: true)
        restoreAccent()
    }

    /// Re-renders wallpapers on the next apply (e.g. after display changes).
    func invalidateWallpapers() { wallpaperKeys.removeAll() }

    // MARK: Wallpaper

    private func applyWallpaper(_ theme: WeatherTheme, condition: WeatherCondition, phase: DayPhase) {
        for screen in NSScreen.screens {
            guard let id = screen.displayID else { continue }
            let scale = screen.backingScaleFactor
            let native = (Int(screen.frame.width * scale), Int(screen.frame.height * scale))
            // Keep files sane on huge displays.
            let width = min(native.0, 6016)
            let height = native.1 * width / max(native.0, 1)

            let key = "v\(WeatherTheme.renderVersion)-\(condition.rawValue)-\(phase.rawValue)-\(width)x\(height)"
            guard wallpaperKeys[id] != key else { continue }
            wallpaperKeys[id] = key
            rememberOriginalWallpaper(for: screen, id: id)

            let url = Self.wallpaperDirectory.appendingPathComponent("\(key).png")
            if FileManager.default.fileExists(atPath: url.path) {
                setWallpaper(url, screen: screen)
                continue
            }

            let palette = theme.palette
            renderQueue.async { [weak self] in
                guard let image = WallpaperRenderer.render(palette, width: width, height: height),
                      WallpaperRenderer.writePNG(image, to: url) else { return }
                DispatchQueue.main.async {
                    guard let self, self.wallpaperKeys[id] == key,
                          let screen = NSScreen.screens.first(where: { $0.displayID == id }) else { return }
                    self.setWallpaper(url, screen: screen)
                }
            }
        }
    }

    private func setWallpaper(_ url: URL, screen: NSScreen) {
        do {
            try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [
                .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                .allowClipping: true,
            ])
        } catch {
            NSLog("Seeb Flows With Weather: couldn't set wallpaper: \(error)")
        }
    }

    private func isOurs(_ url: URL?) -> Bool {
        url?.path.hasPrefix(Self.wallpaperDirectory.path) == true
    }

    /// Saves the current wallpaper as the one to restore, unless it's one of ours.
    /// This also picks up a wallpaper the user chose by hand while we were running.
    private func rememberOriginalWallpaper(for screen: NSScreen, id: CGDirectDisplayID) {
        guard let current = NSWorkspace.shared.desktopImageURL(for: screen), !isOurs(current) else { return }
        var saved = defaults.dictionary(forKey: Keys.wallpapers) as? [String: String] ?? [:]
        saved[String(id)] = current.absoluteString
        defaults.set(saved, forKey: Keys.wallpapers)
    }

    private func restoreWallpapers() {
        wallpaperKeys.removeAll()
        guard var saved = defaults.dictionary(forKey: Keys.wallpapers) as? [String: String], !saved.isEmpty else { return }

        for screen in NSScreen.screens {
            guard let id = screen.displayID, let string = saved[String(id)], let url = URL(string: string) else { continue }
            // Only restore if we're still the ones showing; respect a manual change.
            if isOurs(NSWorkspace.shared.desktopImageURL(for: screen)) {
                try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
            }
            saved[String(id)] = nil
        }
        defaults.set(saved, forKey: Keys.wallpapers)
    }

    // MARK: Dark mode

    private var systemIsDark: Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    /// Dark at night and in storms; otherwise the user's own preference (never forces light).
    private func applyDarkMode(_ wantsDark: Bool) {
        if defaults.object(forKey: Keys.dark) == nil {
            defaults.set(systemIsDark, forKey: Keys.dark)
        }
        let dark = wantsDark || defaults.bool(forKey: Keys.dark)
        // Only act on transitions, so a manual toggle by the user sticks until the weather changes.
        guard dark != lastDark else { return }
        lastDark = dark
        if dark != systemIsDark { setDarkMode(dark) }
    }

    private func restoreDarkMode(synchronously: Bool = false) {
        lastDark = nil
        guard let original = defaults.object(forKey: Keys.dark) as? Bool else { return }
        defaults.removeObject(forKey: Keys.dark)
        if original != systemIsDark { setDarkMode(original, synchronously: synchronously) }
    }

    private func setDarkMode(_ dark: Bool, synchronously: Bool = false) {
        let source = "tell application \"System Events\" to tell appearance preferences to set dark mode to \(dark)"
        let work: @Sendable () -> Void = { [weak self] in
            var error: NSDictionary?
            NSAppleScript(source: source)?.executeAndReturnError(&error)
            let notice: String? = error.map { err in
                (err[NSAppleScript.errorNumber] as? Int) == -1743
                    ? "Allow “System Events” under System Settings → Privacy & Security → Automation to switch dark mode."
                    : "Couldn't switch dark mode."
            }
            DispatchQueue.main.async { self?.onNotice?(notice) }
        }
        if synchronously { scriptQueue.sync(execute: work) } else { scriptQueue.async(execute: work) }
    }

    // MARK: Accent colour

    private func applyAccent(_ accent: AccentColor) {
        if !defaults.bool(forKey: Keys.accentSaved) {
            let currentAccent = Self.readGlobal("AppleAccentColor") as? Int
            let currentHighlight = Self.readGlobal("AppleHighlightColor") as? String
            defaults.set(currentAccent.map(String.init) ?? Self.noValue, forKey: Keys.accent)
            defaults.set(currentHighlight ?? Self.noValue, forKey: Keys.highlight)
            defaults.set(true, forKey: Keys.accentSaved)
        }
        guard accent != lastAccent else { return }
        lastAccent = accent
        Self.writeGlobal("AppleAccentColor", accent.rawValue as CFNumber)
        Self.writeGlobal("AppleHighlightColor", accent.highlight as CFString)
        Self.announceColorChange()
    }

    private func restoreAccent() {
        lastAccent = nil
        guard defaults.bool(forKey: Keys.accentSaved) else { return }
        let accent = defaults.string(forKey: Keys.accent) ?? Self.noValue
        let highlight = defaults.string(forKey: Keys.highlight) ?? Self.noValue
        Self.writeGlobal("AppleAccentColor", accent == Self.noValue ? nil : (Int(accent) ?? 4) as CFNumber)
        Self.writeGlobal("AppleHighlightColor", highlight == Self.noValue ? nil : highlight as CFString)
        Self.announceColorChange()
        defaults.removeObject(forKey: Keys.accent)
        defaults.removeObject(forKey: Keys.highlight)
        defaults.removeObject(forKey: Keys.accentSaved)
    }

    private static func readGlobal(_ key: String) -> Any? {
        CFPreferencesCopyValue(key as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }

    private static func writeGlobal(_ key: String, _ value: CFPropertyList?) {
        CFPreferencesSetValue(key as CFString, value, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }

    private static func announceColorChange() {
        let center = DistributedNotificationCenter.default()
        center.postNotificationName(.init("AppleColorPreferencesChangedNotification"), object: nil, userInfo: nil, deliverImmediately: true)
        center.postNotificationName(.init("AppleAquaColorVariantChanged"), object: nil, userInfo: nil, deliverImmediately: true)
    }
}

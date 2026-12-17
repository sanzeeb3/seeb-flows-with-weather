import AppKit
import SpriteKit

/// Keeps one transparent, click-through window per display at desktop level —
/// above the wallpaper, below the desktop icons — on every Space.
@MainActor
final class DesktopWindowController {
    var onLightning: (() -> Void)?
    var onScreensChanged: (() -> Void)?

    private var windows: [CGDirectDisplayID: DesktopWindow] = [:]
    private var parameters = SceneParameters()
    private var running = true
    private var lightningTimer: Timer?

    func start() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor [weak self] in
                self?.rebuild()
                self?.onScreensChanged?()
            }
        }
        rebuild()
    }

    func update(_ params: SceneParameters, running: Bool) {
        parameters = params
        self.running = running
        for window in windows.values {
            window.weatherScene.apply(params)
            window.setRunning(running)
        }
        updateLightning()
    }

    private func rebuild() {
        var seen = Set<CGDirectDisplayID>()
        for screen in NSScreen.screens {
            guard let id = screen.displayID else { continue }
            seen.insert(id)
            if let window = windows[id] {
                window.setFrame(screen.frame, display: true)
            } else {
                let window = DesktopWindow(screen: screen)
                window.weatherScene.apply(parameters, animated: false)
                window.setRunning(running)
                windows[id] = window
            }
        }
        for (id, window) in windows where !seen.contains(id) {
            window.orderOut(nil)
            windows[id] = nil
        }
    }

    /// One shared storm clock so every screen flashes together and thunder plays once.
    private func updateLightning() {
        let wanted = running && parameters.condition == .thunderstorm
        if !wanted {
            lightningTimer?.invalidate()
            lightningTimer = nil
        } else if lightningTimer == nil {
            scheduleStrike()
        }
    }

    private func scheduleStrike() {
        lightningTimer = Timer.scheduledTimer(withTimeInterval: .random(in: 7...20), repeats: false) { _ in
            Task { @MainActor [weak self] in
                guard let self, self.lightningTimer != nil else { return }
                self.windows.values.forEach { $0.weatherScene.strikeLightning() }
                self.onLightning?()
                self.scheduleStrike()
            }
        }
    }
}

final class DesktopWindow: NSWindow {
    let weatherScene: WeatherScene
    private let skView: SKView
    private var running = true

    init(screen: NSScreen) {
        skView = SKView(frame: NSRect(origin: .zero, size: screen.frame.size))
        weatherScene = WeatherScene(size: screen.frame.size)

        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)

        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        ignoresMouseEvents = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false

        skView.allowsTransparency = true
        skView.preferredFramesPerSecond = 30
        skView.ignoresSiblingOrder = true
        skView.autoresizingMask = [.width, .height]
        skView.presentScene(weatherScene)
        contentView = skView

        setFrame(screen.frame, display: true)
        orderFrontRegardless()

        NotificationCenter.default.addObserver(
            self, selector: #selector(occlusionChanged),
            name: NSWindow.didChangeOcclusionStateNotification, object: self
        )
    }

    func setRunning(_ running: Bool) {
        self.running = running
        if running {
            orderFrontRegardless()
        } else {
            orderOut(nil)
        }
        updatePaused()
    }

    @objc private func occlusionChanged() { updatePaused() }

    /// Stop rendering when paused or when other windows fully cover the desktop.
    private func updatePaused() {
        skView.isPaused = !running || !occlusionState.contains(.visible)
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}

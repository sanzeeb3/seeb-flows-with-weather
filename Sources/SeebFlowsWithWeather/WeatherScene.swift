import SpriteKit

struct SceneParameters: Equatable {
    var condition: WeatherCondition = .clear
    var windSpeed: Double = 5        // km/h
    var windDirection: Double = 270  // degrees, wind comes FROM
    var phase: DayPhase = .day
    var temperature: Double = 15

    var isDay: Bool { phase.isDaylight }

    /// Horizontal drift in -1...1: positive means blowing toward screen-right (east).
    var windDrift: Double {
        let strength = min(windSpeed / 60, 1)
        return -sin(windDirection * .pi / 180) * strength
    }

    /// Rain tilt in radians.
    var rainTilt: CGFloat { CGFloat(windDrift * 0.45) }
}

/// A transparent scene drawn over the wallpaper and under the desktop icons.
final class WeatherScene: SKScene {
    private(set) var parameters = SceneParameters()

    private let tint = SKSpriteNode(color: .black, size: .zero)
    private let flash = SKSpriteNode(color: .white, size: .zero)
    private let sunGlow = SKSpriteNode(texture: Textures.sunGlow)
    private let starLayer = SKNode()
    private let cloudLayer = SKNode()
    private let fogLayer = SKNode()
    private let rain = SKEmitterNode()
    private let snow = SKEmitterNode()

    private var configured = false
    private var lastUpdate: TimeInterval = 0
    private var builtFor: (condition: WeatherCondition, isDay: Bool, size: CGSize)?

    override init(size: CGSize) {
        super.init(size: size)
        backgroundColor = .clear
        scaleMode = .resizeFill
        anchorPoint = .zero
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func didMove(to view: SKView) {
        guard !configured else { return }
        configured = true

        tint.alpha = 0; tint.zPosition = 0
        sunGlow.alpha = 0; sunGlow.zPosition = 1; sunGlow.blendMode = .add
        starLayer.alpha = 0; starLayer.zPosition = 2
        cloudLayer.zPosition = 3
        fogLayer.zPosition = 4
        rain.zPosition = 5; rain.particleBirthRate = 0; rain.particleTexture = Textures.raindrop
        snow.zPosition = 6; snow.particleBirthRate = 0; snow.particleTexture = Textures.softDot
        flash.alpha = 0; flash.zPosition = 10

        [tint, sunGlow, starLayer, cloudLayer, fogLayer, rain, snow, flash].forEach(addChild)

        layoutNodes()
        apply(parameters, animated: false)
    }

    override func didChangeSize(_ oldSize: CGSize) {
        guard configured, size != oldSize else { return }
        layoutNodes()
        apply(parameters, animated: false)
    }

    private func layoutNodes() {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        for node in [tint, flash] {
            node.size = size
            node.position = center
        }
        let glow = max(size.width, size.height) * 0.7
        sunGlow.size = CGSize(width: glow, height: glow)
        sunGlow.position = CGPoint(x: size.width * 0.85, y: size.height * 0.95)
        buildStars()
    }

    // MARK: Applying weather

    func apply(_ params: SceneParameters, animated: Bool = true) {
        parameters = params
        guard configured, size.width > 0 else { return }

        let duration = animated ? 3.0 : 0
        let c = params.condition

        let (color, alpha) = tintFor(c, phase: params.phase)
        tint.color = color
        tint.run(.fadeAlpha(to: alpha, duration: duration))

        var glow: CGFloat = !params.isDay ? 0 : (c == .clear ? 0.3 : c == .partlyCloudy ? 0.15 : 0)
        if params.phase == .golden { glow *= 1.6 }
        sunGlow.run(.fadeAlpha(to: glow, duration: duration))
        sunGlow.run(.move(to: CGPoint(x: size.width * 0.85,
                                      y: size.height * (params.phase == .golden ? 0.45 : 0.95)),
                          duration: duration))

        let stars: CGFloat = params.isDay ? 0 : (c == .clear ? 1 : c == .partlyCloudy ? 0.5 : 0)
        starLayer.run(.fadeAlpha(to: stars, duration: duration))

        if builtFor?.condition != c || builtFor?.isDay != params.isDay || builtFor?.size != size {
            rebuildClouds(animated: animated)
            rebuildFog(animated: animated)
            builtFor = (c, params.isDay, size)
        }
        updateDriftSpeeds()

        configureRain(animated: animated)
        configureSnow(animated: animated)
    }

    private func tintFor(_ c: WeatherCondition, phase: DayPhase) -> (NSColor, CGFloat) {
        var rgb: (CGFloat, CGFloat, CGFloat)
        var alpha: CGFloat
        switch c {
        case .clear: rgb = (0, 0, 0); alpha = 0
        case .partlyCloudy: rgb = (0.3, 0.32, 0.35); alpha = 0.06
        case .cloudy: rgb = (0.25, 0.27, 0.30); alpha = 0.22
        case .fog: rgb = (0.78, 0.80, 0.82); alpha = 0.30
        case .drizzle: rgb = (0.20, 0.23, 0.28); alpha = 0.25
        case .rain: rgb = (0.12, 0.15, 0.20); alpha = 0.35
        case .heavyRain: rgb = (0.08, 0.10, 0.14); alpha = 0.45
        case .snow: rgb = (0.80, 0.85, 0.92); alpha = 0.18
        case .thunderstorm: rgb = (0.06, 0.06, 0.10); alpha = 0.50
        }
        switch phase {
        case .golden:
            // Warm wash, strongest when the sky is open.
            let warmth: CGFloat = (c == .clear || c == .partlyCloudy) ? 0.7 : 0.35
            rgb = (rgb.0 + (1.0 - rgb.0) * warmth, rgb.1 + (0.55 - rgb.1) * warmth, rgb.2 + (0.25 - rgb.2) * warmth)
            alpha = max(alpha, 0.12)
        case .night:
            // Pull toward deep navy and darken.
            rgb = (rgb.0 * 0.4 + 0.01, rgb.1 * 0.4 + 0.02, rgb.2 * 0.4 + 0.08)
            alpha = min(alpha + 0.25, 0.65)
        case .day:
            break
        }
        return (NSColor(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1), alpha)
    }

    // MARK: Clouds, fog, stars

    private func rebuildClouds(animated: Bool) {
        let spec: (count: Int, gray: CGFloat, alpha: CGFloat)
        switch parameters.condition {
        case .clear, .fog: spec = (0, 1, 0)
        case .partlyCloudy: spec = (5, 1.0, 0.55)
        case .cloudy: spec = (9, 0.80, 0.65)
        case .drizzle: spec = (9, 0.70, 0.65)
        case .rain: spec = (10, 0.55, 0.70)
        case .heavyRain: spec = (12, 0.40, 0.75)
        case .snow: spec = (9, 0.85, 0.60)
        case .thunderstorm: spec = (12, 0.28, 0.80)
        }
        let gray = parameters.isDay ? spec.gray : spec.gray * 0.45

        replaceChildren(of: cloudLayer, animated: animated) {
            (0..<spec.count).map { _ in
                let width = size.width * .random(in: 0.35...0.7)
                let cloud = DriftingSprite(texture: Textures.cloud, size: CGSize(width: width, height: width * 0.5))
                cloud.color = NSColor(white: gray, alpha: 1)
                cloud.colorBlendFactor = 1
                cloud.xScale = Bool.random() ? 1 : -1
                cloud.position = CGPoint(x: .random(in: -width * 0.3...(size.width + width * 0.3)),
                                         y: size.height * .random(in: 0.72...1.02))
                cloud.baseSpeed = .random(in: 6...18)
                return (cloud, spec.alpha * .random(in: 0.75...1))
            }
        }
    }

    private func rebuildFog(animated: Bool) {
        let isFog = parameters.condition == .fog
        replaceChildren(of: fogLayer, animated: animated) {
            guard isFog else { return [] }
            return (0..<6).map { i in
                let width = size.width * 1.3
                let bank = DriftingSprite(texture: Textures.cloud, size: CGSize(width: width, height: size.height * 0.5))
                bank.color = NSColor(white: parameters.isDay ? 0.95 : 0.5, alpha: 1)
                bank.colorBlendFactor = 1
                bank.position = CGPoint(x: .random(in: 0...size.width),
                                        y: size.height * (0.1 + CGFloat(i) * 0.12))
                bank.baseSpeed = .random(in: 3...7)
                return (bank, .random(in: 0.35...0.55))
            }
        }
    }

    private func replaceChildren(of layer: SKNode, animated: Bool,
                                 make: () -> [(SKSpriteNode, CGFloat)]) {
        let duration = animated ? 3.0 : 0
        for old in layer.children {
            old.run(.sequence([.fadeOut(withDuration: duration), .removeFromParent()]))
        }
        for (node, alpha) in make() {
            node.alpha = 0
            layer.addChild(node)
            node.run(.fadeAlpha(to: alpha, duration: duration))
        }
    }

    private func updateDriftSpeeds() {
        let drift = parameters.windDrift
        let direction: CGFloat = drift < -0.05 ? -1 : 1
        let multiplier = CGFloat(1 + parameters.windSpeed / 20)
        for layer in [cloudLayer, fogLayer] {
            for case let sprite as DriftingSprite in layer.children {
                sprite.drift = sprite.baseSpeed * multiplier * direction
            }
        }
    }

    private func buildStars() {
        starLayer.removeAllChildren()
        guard size.width > 0 else { return }
        for _ in 0..<90 {
            let star = SKSpriteNode(texture: Textures.softDot)
            let s = CGFloat.random(in: 2...5)
            star.size = CGSize(width: s, height: s)
            star.position = CGPoint(x: .random(in: 0...size.width), y: size.height * .random(in: 0.35...1))
            star.alpha = .random(in: 0.3...0.9)
            let twinkle = SKAction.sequence([
                .fadeAlpha(to: .random(in: 0.15...0.4), duration: .random(in: 1.5...4)),
                .fadeAlpha(to: .random(in: 0.6...1), duration: .random(in: 1.5...4)),
            ])
            star.run(.repeatForever(twinkle))
            starLayer.addChild(star)
        }
    }

    // MARK: Precipitation

    private func configureRain(animated: Bool) {
        let spec: (birth: CGFloat, alpha: CGFloat, scale: CGFloat, speed: CGFloat)?
        switch parameters.condition {
        case .drizzle: spec = (160, 0.25, 0.55, 800)
        case .rain: spec = (480, 0.33, 0.8, 1100)
        case .heavyRain: spec = (950, 0.38, 1.0, 1350)
        case .thunderstorm: spec = (800, 0.38, 1.0, 1300)
        default: spec = nil
        }
        guard let spec else { rain.particleBirthRate = 0; return }

        let wasOff = rain.particleBirthRate == 0
        let tilt = parameters.rainTilt
        let fallSpeed = spec.speed * 0.8 * cos(tilt)
        let lifetime = (size.height + 120) / fallSpeed + 0.2
        let horizontalTravel = size.height * tan(tilt)

        rain.position = CGPoint(x: size.width / 2 - horizontalTravel / 2, y: size.height + 60)
        rain.particlePositionRange = CGVector(dx: size.width + abs(horizontalTravel) + 200, dy: 0)
        rain.emissionAngle = -.pi / 2 + tilt
        rain.emissionAngleRange = 0.03
        rain.particleRotation = tilt
        rain.particleSpeed = spec.speed
        rain.particleSpeedRange = spec.speed * 0.2
        rain.particleLifetime = lifetime
        rain.particleAlpha = spec.alpha
        rain.particleAlphaRange = 0.1
        rain.particleScale = spec.scale
        rain.particleScaleRange = 0.3
        rain.particleBirthRate = spec.birth

        if wasOff && !animated {
            rain.resetSimulation()
            rain.advanceSimulationTime(TimeInterval(lifetime))
        }
    }

    private func configureSnow(animated: Bool) {
        guard parameters.condition == .snow else { snow.particleBirthRate = 0; return }

        let wasOff = snow.particleBirthRate == 0
        let lifetime = (size.height + 80) / 40

        snow.position = CGPoint(x: size.width / 2, y: size.height + 20)
        snow.particlePositionRange = CGVector(dx: size.width * 1.4, dy: 0)
        snow.emissionAngle = -.pi / 2
        snow.emissionAngleRange = 0.35
        snow.particleSpeed = 60
        snow.particleSpeedRange = 30
        snow.xAcceleration = CGFloat(parameters.windDrift * 40)
        snow.yAcceleration = -5
        snow.particleLifetime = lifetime
        snow.particleAlpha = 0.85
        snow.particleAlphaRange = 0.15
        snow.particleScale = 0.35
        snow.particleScaleRange = 0.3
        snow.particleAction = .repeatForever(.sequence([
            .moveBy(x: 18, y: 0, duration: 1.6),
            .moveBy(x: -18, y: 0, duration: 1.6),
        ]))
        snow.particleBirthRate = 70

        if wasOff && !animated {
            snow.resetSimulation()
            snow.advanceSimulationTime(TimeInterval(lifetime))
        }
    }

    // MARK: Lightning

    func strikeLightning() {
        flash.removeAllActions()
        flash.alpha = 0
        flash.run(.sequence([
            .fadeAlpha(to: 0.55, duration: 0.05),
            .fadeAlpha(to: 0.05, duration: 0.08),
            .fadeAlpha(to: 0.4, duration: 0.05),
            .fadeOut(withDuration: 0.6),
        ]))
    }

    // MARK: Frame loop

    override func update(_ currentTime: TimeInterval) {
        let dt = lastUpdate == 0 ? 0 : CGFloat(min(currentTime - lastUpdate, 0.1))
        lastUpdate = currentTime

        for layer in [cloudLayer, fogLayer] {
            for case let sprite as DriftingSprite in layer.children {
                sprite.position.x += sprite.drift * dt
                let half = sprite.size.width / 2
                if sprite.drift > 0, sprite.position.x - half > size.width {
                    sprite.position.x = -half
                } else if sprite.drift < 0, sprite.position.x + half < 0 {
                    sprite.position.x = size.width + half
                }
            }
        }
    }
}

final class DriftingSprite: SKSpriteNode {
    var baseSpeed: CGFloat = 10
    var drift: CGFloat = 10
}

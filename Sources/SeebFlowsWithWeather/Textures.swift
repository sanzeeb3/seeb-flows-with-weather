import SpriteKit

/// Procedurally drawn textures, so the app ships without image assets.
enum Textures {
    static let raindrop: SKTexture = make(width: 3, height: 56) { ctx, size in
        let colors = [CGColor(gray: 1, alpha: 0), CGColor(gray: 1, alpha: 0.9)] as CFArray
        let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
        // CoreGraphics origin is bottom-left: fade in toward the bottom (leading edge).
        ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: size.height), end: .zero, options: [])
    }

    static let softDot: SKTexture = make(width: 24, height: 24) { ctx, size in
        radial(ctx, center: CGPoint(x: size.width / 2, y: size.height / 2), radius: size.width / 2,
               inner: CGColor(gray: 1, alpha: 1), outer: CGColor(gray: 1, alpha: 0))
    }

    static let cloud: SKTexture = make(width: 512, height: 256) { ctx, size in
        // (x, y, radius) relative to the texture; overlapping puffs make a fluffy shape.
        let puffs: [(CGFloat, CGFloat, CGFloat)] = [
            (0.22, 0.40, 0.30), (0.36, 0.52, 0.40), (0.52, 0.58, 0.44),
            (0.66, 0.50, 0.38), (0.80, 0.40, 0.28), (0.45, 0.36, 0.34), (0.62, 0.34, 0.30),
        ]
        for (x, y, r) in puffs {
            radial(ctx, center: CGPoint(x: x * size.width, y: y * size.height), radius: r * size.height,
                   inner: CGColor(gray: 1, alpha: 0.55), outer: CGColor(gray: 1, alpha: 0))
        }
    }

    static let sunGlow: SKTexture = make(width: 512, height: 512) { ctx, size in
        radial(ctx, center: CGPoint(x: size.width / 2, y: size.height / 2), radius: size.width / 2,
               inner: CGColor(red: 1, green: 0.85, blue: 0.55, alpha: 0.9),
               outer: CGColor(red: 1, green: 0.75, blue: 0.4, alpha: 0))
    }

    private static func radial(_ ctx: CGContext, center: CGPoint, radius: CGFloat, inner: CGColor, outer: CGColor) {
        let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: [inner, outer] as CFArray, locations: [0, 1])!
        ctx.drawRadialGradient(gradient, startCenter: center, startRadius: 0,
                               endCenter: center, endRadius: radius, options: [])
    }

    private static func make(width: Int, height: Int, draw: (CGContext, CGSize) -> Void) -> SKTexture {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        draw(ctx, CGSize(width: width, height: height))
        return SKTexture(cgImage: ctx.makeImage()!)
    }
}

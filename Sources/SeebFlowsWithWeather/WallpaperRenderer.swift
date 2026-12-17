import CoreGraphics
import Foundation
import ImageIO

/// Draws a layered mountain landscape for a palette. Pure CoreGraphics, safe off the main thread.
enum WallpaperRenderer {
    static func render(_ p: WallpaperPalette, width: Int, height: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }

        let w = CGFloat(width), h = CGFloat(height)
        let space = CGColorSpaceCreateDeviceRGB()

        // Sky (CoreGraphics origin is bottom-left).
        if let sky = CGGradient(colorsSpace: space, colors: [p.sky[2], p.sky[1], p.sky[0]] as CFArray,
                                locations: [0.25, 0.55, 1]) {
            ctx.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 0, y: h), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }

        if p.stars { drawStars(ctx, w: w, h: h) }

        switch p.body {
        case .sun:
            drawGlowDisc(ctx, center: CGPoint(x: w * 0.72, y: h * (p.lowSun ? 0.42 : 0.74)), radius: h * 0.045,
                         core: CGColor(red: 1, green: 0.97, blue: 0.85, alpha: 1),
                         glow: CGColor(red: 1, green: 0.85, blue: 0.55, alpha: 0.45))
        case .moon:
            drawGlowDisc(ctx, center: CGPoint(x: w * 0.76, y: h * 0.78), radius: h * 0.032,
                         core: CGColor(red: 0.96, green: 0.95, blue: 0.9, alpha: 1),
                         glow: CGColor(red: 0.7, green: 0.78, blue: 1, alpha: 0.25))
        case .none:
            break
        }

        // Three mountain ranges, far to near, with haze between them.
        let ranges: [(base: CGFloat, amp: CGFloat, seed: Double, sharp: Double, detail: Double)] = [
            (0.30, 0.30, 1.7, 0.85, 0.025), (0.20, 0.15, 4.2, 0.5, 0.035), (0.08, 0.10, 7.9, 0.15, 0.03),
        ]
        for (i, range) in ranges.enumerated() {
            let path = ridgePath(w: w, h: h, base: range.base, amp: range.amp, seed: range.seed,
                                 sharpness: range.sharp, detail: range.detail)
            ctx.addPath(path)
            ctx.setFillColor(p.mountains[i])
            ctx.fillPath()

            if i == 0 || p.snowCaps {
                drawSnowCaps(ctx, path: path, h: h, base: range.base, amp: range.amp,
                             strength: p.snowCaps ? 0.9 : 0.55, tint: p.sky[2])
            }

            if i < ranges.count - 1, p.haze > 0 {
                let top = h * (range.base + range.amp)
                let hazeColor = p.sky[2].copy(alpha: 0.35 * p.haze) ?? p.sky[2]
                if let g = CGGradient(colorsSpace: space, colors: [hazeColor, hazeColor.copy(alpha: 0)!] as CFArray,
                                      locations: [0, 1]) {
                    ctx.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: top), options: [])
                }
            }
        }

        return ctx.makeImage()
    }

    static func writePNG(_ image: CGImage, to url: URL) -> Bool {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest)
    }

    // MARK: Pieces

    private static func ridgeHeight(_ x: Double, seed: Double, sharpness: Double, detail: Double) -> Double {
        // A few big massifs, with sharp ridgelines (1 - |sin|) and finer crags on top.
        let massif = 0.55 * sin(x * 1.1 + seed) + 0.45 * sin(x * 2.3 + seed * 1.9)
        let peaks = (1 - abs(sin(x * 1.9 + seed * 1.3)) * 0.65 - abs(sin(x * 4.7 + seed * 0.6)) * 0.35)
            * (0.7 + 0.3 * sin(x * 0.83 + seed * 2.2))  // vary peak heights so they don't repeat
        let crags = sin(x * 17 + seed * 3.1) * 0.5 + sin(x * 41 + seed) * 0.5
        let base = (massif * 0.5 + 0.5) * (1 - sharpness) + peaks * sharpness
        return max(0, base + crags * detail)
    }

    private static func ridgePath(w: CGFloat, h: CGFloat, base: CGFloat, amp: CGFloat, seed: Double,
                                  sharpness: Double, detail: Double) -> CGPath {
        let path = CGMutablePath()
        path.move(to: .zero)
        let step = max(w / 600, 2)
        var x: CGFloat = 0
        while x <= w + step {
            let u = Double(x / w) * 2 * .pi
            let y = h * base + h * amp * CGFloat(ridgeHeight(u, seed: seed, sharpness: sharpness, detail: detail))
            path.addLine(to: CGPoint(x: x, y: y))
            x += step
        }
        path.addLine(to: CGPoint(x: w + step, y: 0))
        path.closeSubpath()
        return path
    }

    private static func drawSnowCaps(_ ctx: CGContext, path: CGPath, h: CGFloat, base: CGFloat, amp: CGFloat,
                                     strength: CGFloat, tint: CGColor) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        let line = h * (base + amp * 0.62)
        let snow = WeatherTheme.mix(CGColor(red: 1, green: 1, blue: 1, alpha: 1), tint, 0.25)
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [snow.copy(alpha: 0)!, snow.copy(alpha: strength)!] as CFArray,
                              locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: line - h * amp * 0.12),
                                   end: CGPoint(x: 0, y: h * (base + amp)), options: [.drawsAfterEndLocation])
        }
        ctx.restoreGState()
    }

    private static func drawGlowDisc(_ ctx: CGContext, center: CGPoint, radius: CGFloat, core: CGColor, glow: CGColor) {
        let space = CGColorSpaceCreateDeviceRGB()
        if let g = CGGradient(colorsSpace: space, colors: [glow, glow.copy(alpha: 0)!] as CFArray, locations: [0, 1]) {
            ctx.drawRadialGradient(g, startCenter: center, startRadius: radius, endCenter: center,
                                   endRadius: radius * 7, options: [])
        }
        ctx.setFillColor(core)
        ctx.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    private static func drawStars(_ ctx: CGContext, w: CGFloat, h: CGFloat) {
        var rng = SeededRandom(seed: 42)
        for _ in 0..<Int(w * h / 9000) {
            let x = CGFloat(rng.next()) * w
            let y = h * (0.45 + CGFloat(rng.next()) * 0.55)
            let r = 0.4 + CGFloat(rng.next()) * 1.4 * (h / 1100)
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.3 + CGFloat(rng.next()) * 0.6))
            ctx.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
        }
    }
}

/// Deterministic so the same wallpaper always gets the same stars.
struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }
    mutating func next() -> Double {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return Double(state % 1_000_000) / 1_000_000
    }
}

import Foundation

// Shade ramp generation, ported from Oklchroma's computeScaleOklch /
// autoFitPatternToGamut (src/components/color-pattern-generator/utils/color.ts).

public enum ChromaCurve: Equatable, Sendable, Codable {
    case linear
    case easeOut
    /// Points in 0...1 × 0...1, sorted by x. First and last are pinned to x = 0 and x = 1.
    case custom([CurvePoint])

    public static let linearBezier: (Double, Double, Double, Double) = (0.33, 0.33, 0.67, 0.67)
    public static let easeOutBezier: (Double, Double, Double, Double) = (0.0, 0.0, 0.58, 1.0)

    public func y(at x: Double) -> Double {
        switch self {
        case .linear: return Curves.cubicBezierY(at: x, Self.linearBezier)
        case .easeOut: return Curves.cubicBezierY(at: x, Self.easeOutBezier)
        case .custom(let points): return Curves.monotoneY(at: x, points: points)
        }
    }

    /// Four points sampled from this curve; used to seed the custom editor.
    public func sampledPoints() -> [CurvePoint] {
        [0, 1.0 / 3, 2.0 / 3, 1].map { CurvePoint(x: $0, y: y(at: $0)) }
    }
}

public struct CurvePoint: Equatable, Sendable, Codable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public enum Curves {
    static func clamp01(_ v: Double) -> Double { min(1, max(0, v)) }

    /// y on a CSS-style cubic-bezier(p1x, p1y, p2x, p2y) at a given x.
    public static func cubicBezierY(at x: Double, _ c: (Double, Double, Double, Double)) -> Double {
        let x = clamp01(x)
        func bx(_ t: Double) -> Double { 3 * (1 - t) * (1 - t) * t * c.0 + 3 * (1 - t) * t * t * c.2 + t * t * t }
        func by(_ t: Double) -> Double { 3 * (1 - t) * (1 - t) * t * c.1 + 3 * (1 - t) * t * t * c.3 + t * t * t }
        var lo = 0.0, hi = 1.0, t = x
        for _ in 0..<40 {
            t = (lo + hi) / 2
            if bx(t) < x { lo = t } else { hi = t }
        }
        return clamp01(by(t))
    }

    /// Monotone cubic (Fritsch–Carlson) interpolation through the points,
    /// so a custom curve never overshoots between the points you place.
    public static func monotoneY(at x: Double, points: [CurvePoint]) -> Double {
        let p = points
        let n = p.count
        guard n >= 2 else { return p.first.map { clamp01($0.y) } ?? clamp01(x) }
        if x <= p[0].x { return clamp01(p[0].y) }
        if x >= p[n - 1].x { return clamp01(p[n - 1].y) }

        var d = [Double](repeating: 0, count: n - 1)
        for k in 0..<(n - 1) {
            let dx = p[k + 1].x - p[k].x
            d[k] = dx > 0 ? (p[k + 1].y - p[k].y) / dx : 0
        }
        var m = [Double](repeating: 0, count: n)
        m[0] = d[0]
        m[n - 1] = d[n - 2]
        if n > 2 {
            for k in 1..<(n - 1) {
                m[k] = d[k - 1] * d[k] <= 0 ? 0 : (d[k - 1] + d[k]) / 2
            }
        }
        for k in 0..<(n - 1) {
            if d[k] == 0 {
                m[k] = 0
                m[k + 1] = 0
                continue
            }
            let a = m[k] / d[k], b = m[k + 1] / d[k]
            let s = a * a + b * b
            if s > 9 {
                let t = 3 / s.squareRoot()
                m[k] = t * a * d[k]
                m[k + 1] = t * b * d[k]
            }
        }
        var k = 0
        while x > p[k + 1].x { k += 1 }
        let h = p[k + 1].x - p[k].x
        let t = (x - p[k].x) / h
        let t2 = t * t, t3 = t2 * t
        let y = (2 * t3 - 3 * t2 + 1) * p[k].y
            + (t3 - 2 * t2 + t) * h * m[k]
            + (-2 * t3 + 3 * t2) * p[k + 1].y
            + (t3 - t2) * h * m[k + 1]
        return clamp01(y)
    }
}

public enum GamutFit: String, Sendable, Codable, CaseIterable {
    case none
    case sRGB
    case displayP3
}

public struct RampSettings: Equatable, Sendable, Codable {
    /// Degrees of hue rotation from the lightest to the darkest shade (-90...90).
    public var hueShift: Double
    /// Oklchroma's "base chroma floor" (0...0.1).
    public var chromaFloor: Double
    public var curve: ChromaCurve
    /// Remembered custom points, kept when switching to a preset and back.
    public var customPoints: [CurvePoint]?

    public static let defaults = RampSettings(hueShift: 20, chromaFloor: 0.015, curve: .linear, customPoints: nil)

    public init(hueShift: Double, chromaFloor: Double, curve: ChromaCurve, customPoints: [CurvePoint]?) {
        self.hueShift = hueShift
        self.chromaFloor = chromaFloor
        self.curve = curve
        self.customPoints = customPoints
    }

    public var isDefault: Bool {
        hueShift == Self.defaults.hueShift && chromaFloor == Self.defaults.chromaFloor && curve == .linear
    }
}

public enum Ramp {
    public static let steps: [Int] = [10, 20, 30, 40, 50, 60, 70, 80, 90, 100]

    /// 1% shades are shown ten at a time, within 1...100.
    public static let fineRange: ClosedRange<Int> = 1...100

    /// First step of the ten 1% shades centered on `step` (which lands fifth,
    /// where 50 sits among the 10% shades), kept inside `fineRange`.
    public static func fineStart(centeredOn step: Int) -> Int { clampedFineStart(step - 4) }

    public static func clampedFineStart(_ start: Int) -> Int {
        min(fineRange.upperBound - 9, max(fineRange.lowerBound, start))
    }

    /// The 10% step closest to a 1% step (halves round up).
    public static func coarseStep(nearest step: Int) -> Int {
        min(100, max(10, (step + 5) / 10 * 10))
    }

    /// x position on the chroma curve for a shade step (Oklchroma's getCurveMultiplier).
    public static func curveX(forStep step: Int) -> Double {
        Curves.clamp01((11 - Double(step) / 10) * 0.1)
    }

    public static func shade(base: OKLCH, step: Int, settings: RampSettings) -> OKLCH {
        return shade(base: base, step: step, settings: settings, chromaFloor: settings.chromaFloor)
    }

    static func shade(base: OKLCH, step: Int, settings: RampSettings, chromaFloor: Double) -> OKLCH {
        let p = Double(step)
        var lightness: Double
        if step == 50 {
            lightness = base.l
        } else if p < 50 {
            lightness = base.l * (p / 50)
        } else {
            lightness = base.l + (1 - base.l) * ((p - 50) / 50)
        }
        lightness = Curves.clamp01(lightness)

        let multiplier = settings.curve.y(at: curveX(forStep: step))
        let rawChroma = max(0, chromaFloor + multiplier * base.c)
        let taper = 4 * lightness * (1 - lightness)
        let chroma = rawChroma * taper

        var hue = (base.h + settings.hueShift * (1 - lightness)).truncatingRemainder(dividingBy: 360)
        if hue < 0 { hue += 360 }
        return OKLCH(l: lightness, c: chroma, h: hue)
    }

    /// All ten shades. With a gamut fit, the base chroma and the chroma floor
    /// are scaled down together until every shade fits, exactly like
    /// Oklchroma's non-destructive gamut adjustment; the source color itself
    /// is never changed.
    ///
    /// `wanted` picks other steps (the 1% shades). The fit is always worked
    /// out from the ten 10% shades, so a step has the same color either way;
    /// a step in between that still falls outside loses just enough chroma.
    public static func shades(base: OKLCH, settings: RampSettings, fit: GamutFit, steps wanted: [Int] = steps) -> [OKLCH] {
        func make(_ b: OKLCH, floor: Double, _ s: RampSettings, _ steps: [Int] = steps) -> [OKLCH] {
            steps.map { shade(base: b, step: $0, settings: s, chromaFloor: floor) }
        }
        let space: RGBSpace
        switch fit {
        case .none: return make(base, floor: settings.chromaFloor, settings, wanted)
        case .sRGB: space = .sRGB
        case .displayP3: space = .displayP3
        }
        let fits: ([OKLCH]) -> Bool = { $0.allSatisfy { ColorMath.isInGamut($0, space) } }
        func result(_ b: OKLCH, floor: Double, _ s: RampSettings) -> [OKLCH] {
            zip(wanted, make(b, floor: floor, s, wanted)).map { step, c in
                steps.contains(step) ? c : reduced(c, into: space)
            }
        }
        if fits(make(base, floor: settings.chromaFloor, settings)) {
            return result(base, floor: settings.chromaFloor, settings)
        }

        var factor = 0.98
        while factor >= 0 {
            var scaled = base
            scaled.c = base.c * factor
            let floor = max(0, settings.chromaFloor * factor)
            if fits(make(scaled, floor: floor, settings)) { return result(scaled, floor: floor, settings) }
            factor -= 0.02
        }
        // Nothing fit: Oklchroma's last resort drops the floor and the hue shift.
        var fallback = base
        fallback.c = base.c * 0.2
        var flat = settings
        flat.hueShift = 0
        return result(fallback, floor: 0, flat)
    }

    /// The color with its chroma lowered just until it fits the gamut.
    private static func reduced(_ color: OKLCH, into space: RGBSpace) -> OKLCH {
        if ColorMath.isInGamut(color, space) { return color }
        var best = color, lo = 0.0, hi = color.c
        best.c = 0
        for _ in 0..<24 {
            var c = color
            c.c = (lo + hi) / 2
            if ColorMath.isInGamut(c, space) { lo = c.c; best = c } else { hi = c.c }
        }
        return best
    }
}

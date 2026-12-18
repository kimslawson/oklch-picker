import Foundation

// OKLCH / OKLab / sRGB / Display P3 conversions.
// Display P3 uses the same transfer curve as sRGB.

public struct OKLCH: Equatable, Sendable {
    /// Lightness, 0...1
    public var l: Double
    /// Chroma, 0...~0.4
    public var c: Double
    /// Hue in degrees, 0..<360
    public var h: Double

    public init(l: Double, c: Double, h: Double) {
        self.l = l
        self.c = c
        self.h = h
    }

    public var lab: OKLab {
        let rad = h * .pi / 180
        return OKLab(l: l, a: c * cos(rad), b: c * sin(rad))
    }
}

public struct OKLab: Equatable, Sendable {
    public var l: Double
    public var a: Double
    public var b: Double

    public init(l: Double, a: Double, b: Double) {
        self.l = l
        self.a = a
        self.b = b
    }

    /// Hue falls back to `fallbackHue` for achromatic colors, so dragging
    /// chroma down to zero and back up doesn't snap the hue to 0.
    public func lch(fallbackHue: Double = 0) -> OKLCH {
        let c = (a * a + b * b).squareRoot()
        var h = c < 1e-6 ? fallbackHue : atan2(b, a) * 180 / .pi
        if h < 0 { h += 360 }
        return OKLCH(l: l, c: c, h: h)
    }
}

/// Linear-light RGB triple in some RGB space (sRGB or Display P3).
public struct LinearRGB: Equatable, Sendable {
    public var r: Double
    public var g: Double
    public var b: Double

    public init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    public var components: [Double] { [r, g, b] }

    /// Default tolerance only absorbs float noise; culori uses an exact 0...1 check.
    public func isInUnitCube(tolerance: Double = 1e-12) -> Bool {
        components.allSatisfy { $0 >= -tolerance && $0 <= 1 + tolerance }
    }

    public var clipped: LinearRGB {
        LinearRGB(r: min(1, max(0, r)), g: min(1, max(0, g)), b: min(1, max(0, b)))
    }

    /// Gamma-encoded components (sRGB transfer curve, also used by Display P3).
    /// Values outside 0...1 are extended symmetrically, matching extended sRGB.
    public var encoded: [Double] { components.map(ColorMath.encode) }
}

public enum RGBSpace: Sendable {
    case sRGB
    case displayP3
}

public enum ColorMath {
    public static func encode(_ x: Double) -> Double {
        let sign: Double = x < 0 ? -1 : 1
        let v = abs(x)
        return sign * (v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055)
    }

    public static func decode(_ x: Double) -> Double {
        let sign: Double = x < 0 ? -1 : 1
        let v = abs(x)
        return sign * (v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4))
    }

    // Coefficients are culori's (the library Oklchroma uses), so results
    // match Oklchroma to floating-point precision.
    public static func linearSRGB(from lab: OKLab) -> LinearRGB {
        let l = pow(lab.l + 0.3963377773761749 * lab.a + 0.2158037573099136 * lab.b, 3)
        let m = pow(lab.l - 0.1055613458156586 * lab.a - 0.0638541728258133 * lab.b, 3)
        let s = pow(lab.l - 0.0894841775298119 * lab.a - 1.2914855480194092 * lab.b, 3)
        return LinearRGB(
            r: 4.0767416360759574 * l - 3.3077115392580616 * m + 0.2309699031821044 * s,
            g: -1.2684379732850317 * l + 2.6097573492876887 * m - 0.3413193760026573 * s,
            b: -0.0041960761386756 * l - 0.7034186179359362 * m + 1.7076146940746117 * s
        )
    }

    public static func oklab(fromLinearSRGB c: LinearRGB) -> OKLab {
        let l = cbrt(0.412221469470763 * c.r + 0.5363325372617348 * c.g + 0.0514459932675022 * c.b)
        let m = cbrt(0.2119034958178252 * c.r + 0.6806995506452344 * c.g + 0.1073969535369406 * c.b)
        let s = cbrt(0.0883024591900564 * c.r + 0.2817188391361215 * c.g + 0.6299787016738222 * c.b)
        return OKLab(
            l: 0.210454268309314 * l + 0.7936177747023054 * m - 0.0040720430116193 * s,
            a: 1.9779985324311684 * l - 2.4285922420485799 * m + 0.450593709617411 * s,
            b: 0.0259040424655478 * l + 0.7827717124575296 * m - 0.8086757549230774 * s
        )
    }

    // sRGB and Display P3 both go through CIE XYZ (D65), as in CSS Color 4 / culori.
    static func xyz(fromLinearSRGB c: LinearRGB) -> (Double, Double, Double) {
        (0.4123907992659593 * c.r + 0.357584339383878 * c.g + 0.1804807884018343 * c.b,
         0.2126390058715102 * c.r + 0.715168678767756 * c.g + 0.0721923153607337 * c.b,
         0.0193308187155918 * c.r + 0.119194779794626 * c.g + 0.9505321522496607 * c.b)
    }

    static func linearSRGB(fromXYZ v: (Double, Double, Double)) -> LinearRGB {
        let (x, y, z) = v
        return LinearRGB(
            r: x * 3.2409699419045226 - y * 1.5373831775700939 - 0.4986107602930034 * z,
            g: x * -0.9692436362808796 + y * 1.8759675015077204 + 0.0415550574071756 * z,
            b: x * 0.0556300796969936 - y * 0.2039769588889765 + 1.0569715142428784 * z
        )
    }

    public static func linearP3(fromLinearSRGB c: LinearRGB) -> LinearRGB {
        let (x, y, z) = xyz(fromLinearSRGB: c)
        return LinearRGB(
            r: x * 2.4934969119414263 - y * 0.9313836179191242 - 0.402710784450717 * z,
            g: x * -0.8294889695615749 + y * 1.7626640603183465 + 0.0236246858419436 * z,
            b: x * 0.0358458302437845 - y * 0.0761723892680418 + 0.9568845240076871 * z
        )
    }

    public static func linearSRGB(fromLinearP3 c: LinearRGB) -> LinearRGB {
        linearSRGB(fromXYZ: (
            0.486570948648216 * c.r + 0.265667693169093 * c.g + 0.1982172852343625 * c.b,
            0.2289745640697487 * c.r + 0.6917385218365062 * c.g + 0.079286914093745 * c.b,
            0.0 * c.r + 0.0451133818589026 * c.g + 1.043944368900976 * c.b
        ))
    }

    public static func linear(_ color: OKLCH, in space: RGBSpace) -> LinearRGB {
        let srgb = linearSRGB(from: color.lab)
        return space == .sRGB ? srgb : linearP3(fromLinearSRGB: srgb)
    }

    /// Exact check, matching culori. Used for the ramp's gamut fit so shades
    /// match Oklchroma.
    public static func isInGamut(_ color: OKLCH, _ space: RGBSpace) -> Bool {
        linear(color, in: space).isInUnitCube()
    }

    /// Check for anything shown to the user (gamut pills, track stripes,
    /// which space to hand the app). Colors coming from AppKit carry 32-bit
    /// float noise (white converts to ~1.0000003), which the exact check
    /// would call out of gamut. 1e-5 is far below one 8-bit step.
    public static func appearsInGamut(_ color: OKLCH, _ space: RGBSpace) -> Bool {
        linear(color, in: space).isInUnitCube(tolerance: 1e-5)
    }

    public static func oklch(fromLinear c: LinearRGB, in space: RGBSpace, fallbackHue: Double = 0) -> OKLCH {
        let srgb = space == .sRGB ? c : linearSRGB(fromLinearP3: c)
        return oklab(fromLinearSRGB: srgb).lch(fallbackHue: fallbackHue)
    }

    /// Euclidean distance in OKLab (CSS Color 4's ΔEOK).
    public static func deltaEOK(_ x: OKLab, _ y: OKLab) -> Double {
        let dl = x.l - y.l, da = x.a - y.a, db = x.b - y.b
        return (dl * dl + da * da + db * db).squareRoot()
    }

    /// CSS Color 4 gamut mapping: reduce OKLCH chroma until the color is
    /// within a just-noticeable difference of its clipped version, then clip.
    /// This is the same algorithm culori's `toGamut` uses in Oklchroma.
    public static func gamutMap(_ origin: OKLCH, to space: RGBSpace) -> LinearRGB {
        if origin.l >= 1 { return LinearRGB(r: 1, g: 1, b: 1) }
        if origin.l <= 0 { return LinearRGB(r: 0, g: 0, b: 0) }
        if isInGamut(origin, space) { return linear(origin, in: space) }

        let jnd = 0.02
        let epsilon = 0.0001
        var lo = 0.0
        var hi = origin.c
        var loInGamut = true
        var current = origin
        var clipped = linear(current, in: space).clipped

        func distance(_ clipped: LinearRGB, _ current: OKLCH) -> Double {
            let clippedLab = oklch(fromLinear: clipped, in: space).lab
            return deltaEOK(clippedLab, current.lab)
        }

        if distance(clipped, current) < jnd { return clipped }

        while hi - lo > epsilon {
            let chroma = (lo + hi) / 2
            current.c = chroma
            if loInGamut && isInGamut(current, space) {
                lo = chroma
                continue
            }
            clipped = linear(current, in: space).clipped
            let e = distance(clipped, current)
            if e < jnd {
                if jnd - e < epsilon { return clipped }
                loInGamut = false
                lo = chroma
            } else {
                hi = chroma
            }
        }
        return clipped
    }

    /// Gamut-mapped OKLCH (the visible color a space can actually show).
    public static func gamutMapped(_ origin: OKLCH, to space: RGBSpace) -> OKLCH {
        if isInGamut(origin, space) { return origin }
        return oklch(fromLinear: gamutMap(origin, to: space), in: space, fallbackHue: origin.h)
    }
}

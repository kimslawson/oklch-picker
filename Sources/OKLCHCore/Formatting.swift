import Foundation

public enum ColorFormat {
    /// Oklchroma's formatComponentValue: show `minDecimals` when that loses
    /// nothing, otherwise keep extra digits up to `maxDecimals`.
    public static func component(_ value: Double, minDecimals: Int, maxDecimals: Int) -> String {
        let scale = pow(10, Double(maxDecimals))
        let rounded = (value * scale).rounded() / scale
        let fixed = String(format: "%.\(minDecimals)f", rounded)
        if Double(fixed) == rounded { return fixed }
        var text = String(format: "%.\(maxDecimals)f", rounded)
        while text.contains("."), text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }

    public static func css(_ c: OKLCH) -> String {
        let l = component(c.l * 100, minDecimals: 1, maxDecimals: 2)
        let ch = component(c.c, minDecimals: 3, maxDecimals: 4)
        let h = component(c.h, minDecimals: 0, maxDecimals: 2)
        return "oklch(\(l)% \(ch) \(h))"
    }

    /// Opacity counts as 100% (and is left out of copied values) from here up.
    public static func isOpaque(_ alpha: Double) -> Bool { alpha >= 0.9995 }

    /// "50%", "33.3%": opacity as CSS writes it after the slash.
    public static func alphaPercent(_ alpha: Double) -> String {
        "\(component(min(1, max(0, alpha)) * 100, minDecimals: 0, maxDecimals: 1))%"
    }

    /// `oklch(62.0% 0.150 260 / 50%)`, or plain `css(c)` when opaque.
    public static func css(_ c: OKLCH, alpha: Double) -> String {
        let base = css(c)
        guard !isOpaque(alpha) else { return base }
        return String(base.dropLast()) + " / \(alphaPercent(alpha)))"
    }

    /// #rrggbb of the color after CSS gamut mapping into sRGB.
    public static func hex(_ c: OKLCH) -> String {
        let rgb = ColorMath.gamutMap(c, to: .sRGB).encoded
        let bytes = rgb.map { Int((min(1, max(0, $0)) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", bytes[0], bytes[1], bytes[2])
    }

    /// `#rrggbbaa` when not opaque (alpha as the last two digits), else `#rrggbb`.
    public static func hex(_ c: OKLCH, alpha: Double) -> String {
        let byte = Int((min(1, max(0, alpha)) * 255).rounded())
        return byte < 255 ? hex(c) + String(format: "%02x", byte) : hex(c)
    }

    /// Accepts #rgb, #rrggbb (with or without #).
    public static func parseHex(_ text: String, fallbackHue: Double = 0) -> OKLCH? {
        guard let parsed = parseHexWithAlpha(text, fallbackHue: fallbackHue), parsed.alpha == nil else { return nil }
        return parsed.color
    }

    /// Accepts #rgb, #rgba, #rrggbb, #rrggbbaa (with or without #). Alpha is
    /// nil when the text has none.
    public static func parseHexWithAlpha(_ text: String, fallbackHue: Double = 0) -> (color: OKLCH, alpha: Double?)? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.allSatisfy(\.isHexDigit) else { return nil }
        if s.count == 3 || s.count == 4 { s = s.map { "\($0)\($0)" }.joined() }
        guard s.count == 6 || s.count == 8, let value = UInt64(s, radix: 16) else { return nil }
        let rgb = s.count == 8 ? value >> 8 : value
        let r = Double((rgb >> 16) & 0xff) / 255
        let g = Double((rgb >> 8) & 0xff) / 255
        let b = Double(rgb & 0xff) / 255
        let linear = LinearRGB(r: ColorMath.decode(r), g: ColorMath.decode(g), b: ColorMath.decode(b))
        let color = ColorMath.oklch(fromLinear: linear, in: .sRGB, fallbackHue: fallbackHue)
        return (color, s.count == 8 ? Double(value & 0xff) / 255 : nil)
    }

    /// Accepts `oklch(62% 0.15 260)`, `oklch(0.62 0.15 260deg / 50%)`, a
    /// bare `62% 0.15 260`, or a hex color.
    public static func parse(_ text: String, fallbackHue: Double = 0) -> OKLCH? {
        parseWithAlpha(text, fallbackHue: fallbackHue)?.color
    }

    /// Like `parse`, but also returns the opacity if the text has one
    /// (`/ 50%`, `/ 0.5`, or a #rrggbbaa / #rgba hex). Nil alpha means none given.
    public static func parseWithAlpha(_ text: String, fallbackHue: Double = 0) -> (color: OKLCH, alpha: Double?)? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let hex = parseHexWithAlpha(trimmed, fallbackHue: fallbackHue) { return hex }

        var body = trimmed
        if body.hasPrefix("oklch(") {
            guard body.hasSuffix(")") else { return nil }
            body = String(body.dropFirst(6).dropLast())
        }
        var alpha: Double?
        if let slash = body.firstIndex(of: "/") {
            let alphaText = body[body.index(after: slash)...].trimmingCharacters(in: .whitespaces)
            body = String(body[..<slash])
            if alphaText.hasSuffix("%") {
                guard let v = Double(alphaText.dropLast()) else { return nil }
                alpha = v / 100
            } else if alphaText != "none" {
                guard let v = Double(alphaText) else { return nil }
                alpha = v
            }
            alpha = alpha.map { min(1, max(0, $0)) }
        }
        let parts = body.replacingOccurrences(of: ",", with: " ")
            .split(whereSeparator: { $0 == " " || $0 == "\t" })
            .map(String.init)
        guard parts.count == 3 else { return nil }

        func number(_ s: String, percentScale: Double) -> Double? {
            if s == "none" { return 0 }
            if s.hasSuffix("%") { return Double(s.dropLast()).map { $0 / 100 * percentScale } }
            if s.hasSuffix("deg") { return Double(s.dropLast(3)) }
            return Double(s)
        }
        guard var l = number(parts[0], percentScale: 1),
              let c = number(parts[1], percentScale: 0.4),
              var h = number(parts[2], percentScale: 360)
        else { return nil }
        // A bare lightness above 1 is almost certainly a percentage without the % sign.
        if !parts[0].hasSuffix("%"), l > 1 { l /= 100 }
        h = h.truncatingRemainder(dividingBy: 360)
        if h < 0 { h += 360 }
        let color = OKLCH(l: min(1, max(0, l)), c: min(0.5, max(0, c)), h: parts[2] == "none" ? fallbackHue : h)
        return (color, alpha)
    }
}

import AppKit

/// 取色输出格式（P-02，默认 HEX）。截图悬停取色态使用。
enum ColorFormat: Int, CaseIterable {
    case hex, rgb, hsl

    /// 会话内记忆上次使用的格式。
    static var last: ColorFormat = .hex

    var label: String {
        switch self {
        case .hex: return "HEX"
        case .rgb: return "RGB"
        case .hsl: return "HSL"
        }
    }

    /// 把颜色格式化为可复制字符串（sRGB）。
    func string(for color: NSColor) -> String {
        let c = color.usingColorSpace(.sRGB) ?? color
        let r = Int(round(c.redComponent * 255))
        let g = Int(round(c.greenComponent * 255))
        let b = Int(round(c.blueComponent * 255))
        switch self {
        case .hex:
            return String(format: "#%02X%02X%02X", r, g, b)
        case .rgb:
            return "rgb(\(r), \(g), \(b))"
        case .hsl:
            let (h, s, l) = Self.hsl(c)
            return "hsl(\(h), \(s)%, \(l)%)"
        }
    }

    private static func hsl(_ c: NSColor) -> (Int, Int, Int) {
        let r = c.redComponent, g = c.greenComponent, b = c.blueComponent
        let maxv = max(r, g, b), minv = min(r, g, b)
        let l = (maxv + minv) / 2
        guard maxv != minv else { return (0, 0, Int(round(l * 100))) }
        let d = maxv - minv
        let s = l > 0.5 ? d / (2 - maxv - minv) : d / (maxv + minv)
        var h: CGFloat
        switch maxv {
        case r: h = (g - b) / d + (g < b ? 6 : 0)
        case g: h = (b - r) / d + 2
        default: h = (r - g) / d + 4
        }
        h /= 6
        return (Int(round(h * 360)), Int(round(s * 100)), Int(round(l * 100)))
    }
}

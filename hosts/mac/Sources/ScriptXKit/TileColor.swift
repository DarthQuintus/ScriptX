import CoreGraphics
import Foundation

/// Farbe einer Script-Kachel: aus einem Symbol ermitteln, Lesbarkeit der Schrift beurteilen.
public enum TileColor {
    private typealias RGB = (r: Double, g: Double, b: Double)

    /// Die prägende Farbe eines Bildes als „#RRGGBB“ – so abgedunkelt, dass weiße Schrift darauf lesbar ist.
    /// Bilder fast ohne Farbe ergeben ein Grau; nil, wenn nichts zu sehen ist.
    public static func dominant(in image: CGImage) -> String? {
        let side = 48
        var px = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = px.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let c = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            c.interpolationQuality = .medium
            c.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }

        // Farbige Pixel nach Farbton in 24 Fächer sortieren; kräftige zählen mehr.
        let bins = 24
        var weight = [Double](repeating: 0, count: bins)
        var sum = [RGB](repeating: (0, 0, 0), count: bins)
        var visible = 0.0, gray = 0.0
        for i in stride(from: 0, to: px.count, by: 4) where px[i + 3] > 127 {
            let a = Double(px[i + 3])
            let p: RGB = (min(1, Double(px[i]) / a), min(1, Double(px[i + 1]) / a), min(1, Double(px[i + 2]) / a))
            let c = hsb(p)
            visible += 1
            gray += c.b
            guard c.s > 0.2, c.b > 0.2 else { continue }
            let bin = Int(c.h * Double(bins)) % bins
            let w = c.s * c.b
            weight[bin] += w
            sum[bin] = (sum[bin].r + p.r * w, sum[bin].g + p.g * w, sum[bin].b + p.b * w)
        }
        guard visible > 0 else { return nil }
        guard weight.reduce(0, +) > visible * 0.05 else {
            let v = min(0.5, max(0.22, gray / visible))
            return hex((v, v, v))
        }
        // Benachbarte Fächer zusammen betrachten, sonst zerfällt ein Verlauf.
        func around(_ i: Int) -> [Int] { [(i + bins - 1) % bins, i, (i + 1) % bins] }
        let best = around((0 ..< bins).max { a, b in around(a).reduce(0) { $0 + weight[$1] } < around(b).reduce(0) { $0 + weight[$1] } }!)
        let total = best.reduce(0) { $0 + weight[$1] }
        var c = hsb((best.reduce(0) { $0 + sum[$1].r } / total, best.reduce(0) { $0 + sum[$1].g } / total, best.reduce(0) { $0 + sum[$1].b } / total))
        c.s = max(c.s, 0.4)
        c.b = min(0.95, max(0.45, c.b))
        while c.b > 0.3, luminance(rgb(c)) > 0.4 { c.b -= 0.02 }
        return hex(rgb(c))
    }

    /// Sehr helle Kacheln brauchen dunkle Schrift.
    public static func needsDarkText(_ hex: String) -> Bool {
        let v = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0
        return luminance((Double((v >> 16) & 0xff) / 255, Double((v >> 8) & 0xff) / 255, Double(v & 0xff) / 255)) > 0.6
    }

    private static func luminance(_ c: RGB) -> Double {
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b)
    }

    private static func hsb(_ c: RGB) -> (h: Double, s: Double, b: Double) {
        let top = max(c.r, c.g, c.b), d = top - min(c.r, c.g, c.b)
        guard d > 0 else { return (0, 0, top) }
        var h: Double
        if top == c.r { h = (c.g - c.b) / d } else if top == c.g { h = (c.b - c.r) / d + 2 } else { h = (c.r - c.g) / d + 4 }
        h /= 6
        return (h < 0 ? h + 1 : h, d / top, top)
    }

    private static func rgb(_ c: (h: Double, s: Double, b: Double)) -> RGB {
        func f(_ n: Double) -> Double {
            let k = (n + c.h * 6).truncatingRemainder(dividingBy: 6)
            return c.b - c.b * c.s * max(0, min(k, 4 - k, 1))
        }
        return (f(5), f(3), f(1))
    }

    private static func hex(_ c: RGB) -> String {
        String(format: "#%02X%02X%02X", Int((c.r * 255).rounded()), Int((c.g * 255).rounded()), Int((c.b * 255).rounded()))
    }
}

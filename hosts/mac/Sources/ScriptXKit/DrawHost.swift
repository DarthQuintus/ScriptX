import AppKit
import CoreGraphics
import Foundation
import ImageIO

/// img.draw (DrawContext) und img.symbol (SFSymbol) mit CoreGraphics. Koordinaten wie in Scriptable: Ursprung oben links.
enum DrawHost {
    static func draw(_ p: [String: Any], dark: Bool) throws -> [String: Any] {
        let width = (p["width"] as? NSNumber)?.doubleValue ?? 0
        let height = (p["height"] as? NSNumber)?.doubleValue ?? 0
        let scale = max(1, (p["scale"] as? NSNumber)?.doubleValue ?? 1)
        let opaque = (p["opaque"] as? Bool) ?? true
        guard width > 0, height > 0, let ops = p["ops"] as? [[String: Any]] else {
            throw WireError("invalid_params", "img.draw braucht width, height und ops")
        }
        let pw = Int((width * scale).rounded()), ph = Int((height * scale).rounded())
        guard pw * ph <= 64_000_000 else { throw WireError("invalid_params", "Bild zu groß (\(pw) × \(ph) Pixel)") }
        let info = opaque ? CGImageAlphaInfo.noneSkipLast.rawValue : CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info)
        else { throw WireError("host_error", "Zeichenfläche konnte nicht angelegt werden") }
        if opaque {
            // Wie UIKit: Undurchsichtige Flächen beginnen schwarz.
            ctx.setFillColor(CGColor(gray: 0, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: pw, height: ph))
        }
        // Oben links als Ursprung, Einheit Punkte
        ctx.translateBy(x: 0, y: CGFloat(ph))
        ctx.scaleBy(x: scale, y: -scale)
        ctx.interpolationQuality = .high

        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        defer { NSGraphicsContext.current = previous }

        for op in ops {
            switch op["op"] as? String {
            case "fill":
                ctx.addPath(path(op["path"]))
                ctx.setFillColor(color(op["color"], dark: dark))
                ctx.fillPath()
            case "stroke":
                ctx.addPath(path(op["path"]))
                ctx.setStrokeColor(color(op["color"], dark: dark))
                ctx.setLineWidth(CGFloat((op["lineWidth"] as? NSNumber)?.doubleValue ?? 1))
                ctx.strokePath()
            case "image":
                guard let img = op["image"] as? [String: Any], let b64 = img["data"] as? String, let cg = cgImage(b64) else {
                    throw WireError("invalid_params", "Bild in img.draw nicht lesbar")
                }
                let r = rect(op["rect"])
                ctx.saveGState()
                ctx.translateBy(x: r.minX, y: r.maxY)
                ctx.scaleBy(x: 1, y: -1)
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: r.width, height: r.height))
                ctx.restoreGState()
            case "text":
                drawText(op, dark: dark)
            default:
                continue
            }
        }
        guard let image = ctx.makeImage() else { throw WireError("host_error", "Bild konnte nicht erzeugt werden") }
        return ["data": try ImageHost.encode(image, format: "png", quality: 1).base64EncodedString()]
    }

    static func symbol(_ p: [String: Any]) throws -> [String: Any] {
        let name = (p["name"] as? String) ?? ""
        let size = (p["size"] as? NSNumber)?.doubleValue ?? 17
        let scale = max(1, (p["scale"] as? NSNumber)?.doubleValue ?? 1)
        let weight = fontWeight(p["weight"] as? String)
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil),
              let img = base.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: size, weight: weight))
        else { throw WireError("not_found", "Kein SF Symbol namens \(name)") }
        let pt = img.size
        let pw = max(1, Int((pt.width * scale).rounded(.up))), ph = max(1, Int((pt.height * scale).rounded(.up)))
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pw, pixelsHigh: ph, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let g = NSGraphicsContext(bitmapImageRep: rep)
        else { throw WireError("host_error", "Symbol konnte nicht gezeichnet werden") }
        rep.size = pt
        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = g
        img.draw(in: NSRect(origin: .zero, size: pt))
        NSGraphicsContext.current = previous
        guard let png = rep.representation(using: .png, properties: [:]) else { throw WireError("host_error", "Symbol konnte nicht gespeichert werden") }
        return ["data": png.base64EncodedString(), "width": pw, "height": ph]
    }

    // MARK: Helfer

    private static func drawText(_ op: [String: Any], dark: Bool) {
        let text = (op["text"] as? String) ?? ""
        let para = NSMutableParagraphStyle()
        switch op["align"] as? String {
        case "center": para.alignment = .center
        case "right": para.alignment = .right
        default: para.alignment = .left
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font(op["font"] as? [String: Any]),
            .foregroundColor: NSColor(cgColor: color(op["color"], dark: dark)) ?? .black,
            .paragraphStyle: para,
        ]
        let s = NSAttributedString(string: text, attributes: attrs)
        if op["rect"] is [String: Any] {
            s.draw(with: rect(op["rect"]), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        } else {
            let pt = op["point"] as? [String: Any]
            s.draw(at: NSPoint(x: num(pt?["x"]), y: num(pt?["y"])))
        }
    }

    static func font(_ f: [String: Any]?) -> NSFont {
        guard let f else { return .systemFont(ofSize: 17) }
        let size = CGFloat(num(f["size"], 17))
        var font: NSFont
        if (f["name"] as? String) == "system" || f["name"] == nil {
            font = .systemFont(ofSize: size, weight: fontWeight(f["weight"] as? String))
            let design: NSFontDescriptor.SystemDesign? = switch f["design"] as? String {
            case "monospaced": .monospaced
            case "rounded": .rounded
            case "serif": .serif
            default: nil
            }
            if let design, let d = font.fontDescriptor.withDesign(design), let df = NSFont(descriptor: d, size: size) { font = df }
        } else {
            font = NSFont(name: (f["name"] as? String) ?? "", size: size) ?? .systemFont(ofSize: size)
        }
        if (f["italic"] as? Bool) == true {
            font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
        }
        return font
    }

    static func fontWeight(_ w: String?) -> NSFont.Weight {
        switch w {
        case "ultraLight": return .ultraLight
        case "thin": return .thin
        case "light": return .light
        case "medium": return .medium
        case "semibold": return .semibold
        case "bold": return .bold
        case "heavy": return .heavy
        case "black": return .black
        default: return .regular
        }
    }

    /// Farbe {hex, alpha} oder {light, dark}.
    static func color(_ v: Any?, dark: Bool) -> CGColor {
        guard var c = v as? [String: Any] else { return CGColor(gray: 0, alpha: 1) }
        if let variant = c[dark ? "dark" : "light"] as? [String: Any] { c = variant }
        var n: UInt64 = 0
        Scanner(string: (c["hex"] as? String) ?? "000000").scanHexInt64(&n)
        return CGColor(srgbRed: CGFloat((n >> 16) & 0xff) / 255, green: CGFloat((n >> 8) & 0xff) / 255,
                       blue: CGFloat(n & 0xff) / 255, alpha: CGFloat(num(c["alpha"], 1)))
    }

    private static func num(_ v: Any?, _ fallback: Double = 0) -> Double {
        (v as? NSNumber)?.doubleValue ?? fallback
    }

    private static func rect(_ v: Any?) -> CGRect {
        let r = v as? [String: Any]
        return CGRect(x: num(r?["x"]), y: num(r?["y"]), width: num(r?["width"]), height: num(r?["height"]))
    }

    static func path(_ v: Any?) -> CGPath {
        let path = CGMutablePath()
        for seg in (v as? [[Any]]) ?? [] {
            guard let kind = seg.first as? String else { continue }
            let n = seg.dropFirst().map { CGFloat(($0 as? NSNumber)?.doubleValue ?? 0) }
            func pt(_ i: Int) -> CGPoint { CGPoint(x: n[i], y: n[i + 1]) }
            switch (kind, n.count) {
            case ("M", 2): path.move(to: pt(0))
            case ("L", 2): if path.isEmpty { path.move(to: pt(0)) } else { path.addLine(to: pt(0)) }
            case ("Q", 4): path.addQuadCurve(to: pt(2), control: pt(0))
            case ("C", 6): path.addCurve(to: pt(4), control1: pt(0), control2: pt(2))
            case ("Z", 0): path.closeSubpath()
            case ("R", 4): path.addRect(CGRect(x: n[0], y: n[1], width: n[2], height: n[3]))
            case ("E", 4): path.addEllipse(in: CGRect(x: n[0], y: n[1], width: n[2], height: n[3]))
            case ("RR", 6):
                let r = CGRect(x: n[0], y: n[1], width: n[2], height: n[3]).standardized
                let rx = min(max(0, n[4]), r.width / 2), ry = min(max(0, n[5]), r.height / 2)
                path.addRoundedRect(in: r, cornerWidth: rx, cornerHeight: ry)
            default: continue
            }
        }
        return path
    }

    private static func cgImage(_ base64: String) -> CGImage? {
        guard let data = Data(base64Encoded: base64), let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 16384,
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) ?? CGImageSourceCreateImageAtIndex(src, 0, nil)
    }
}

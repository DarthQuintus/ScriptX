import Foundation

/// Widget-Baum v1 aus dem Kern (ListWidget.toJSON), siehe docs/widget-tree.md.
/// Alles optional mit Standardwerten, damit ältere oder unvollständige Bäume trotzdem angezeigt werden.
public struct WidgetTree: Decodable, Sendable {
    public var backgroundColor: WidgetColor?
    public var backgroundImage: WidgetImageData?
    public var backgroundGradient: WidgetGradient?
    public var padding: WidgetPadding?
    public var spacing: Double
    public var url: String?
    public var refreshAfter: Double?
    public var addAccessoryWidgetBackground: Bool
    public var children: [WidgetElement]

    enum CodingKeys: String, CodingKey {
        case backgroundColor, backgroundImage, backgroundGradient, padding, spacing, url, refreshAfter, addAccessoryWidgetBackground, children
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        backgroundColor = try c.decodeIfPresent(WidgetColor.self, forKey: .backgroundColor)
        backgroundImage = try c.decodeIfPresent(WidgetImageData.self, forKey: .backgroundImage)
        backgroundGradient = try c.decodeIfPresent(WidgetGradient.self, forKey: .backgroundGradient)
        padding = try c.decodeIfPresent(WidgetPadding.self, forKey: .padding)
        spacing = try c.decodeIfPresent(Double.self, forKey: .spacing) ?? 0
        url = try c.decodeIfPresent(String.self, forKey: .url)
        refreshAfter = try c.decodeIfPresent(Double.self, forKey: .refreshAfter)
        addAccessoryWidgetBackground = try c.decodeIfPresent(Bool.self, forKey: .addAccessoryWidgetBackground) ?? false
        children = try c.decodeIfPresent([WidgetElement].self, forKey: .children) ?? []
    }

    /// Baum aus JSON-Daten.
    public static func decode(_ data: Data) throws -> WidgetTree {
        try JSONDecoder().decode(WidgetTree.self, from: data)
    }

    /// Einfacher Baum mit einer Meldung (Fehler, „Script wählen“ …).
    public static func message(_ text: String, detail: String? = nil) -> WidgetTree {
        var lines = [#"{"type":"text","text":\#(jsonString(text)),"font":{"name":"system","size":14,"weight":"semibold"}}"#]
        if let detail {
            lines.append(#"{"type":"text","text":\#(jsonString(detail)),"font":{"name":"system","size":11},"textOpacity":0.6,"lineLimit":5}"#)
        }
        let json = #"{"type":"widget","version":1,"spacing":4,"children":[\#(lines.joined(separator: ","))]}"#
        return (try? decode(Data(json.utf8))) ?? WidgetTree.empty
    }

    static let empty: WidgetTree = try! JSONDecoder().decode(WidgetTree.self, from: Data(#"{"type":"widget"}"#.utf8))

    private static func jsonString(_ s: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [s])) ?? Data("[\"\"]".utf8)
        return String(String(decoding: data, as: UTF8.self).dropFirst().dropLast())
    }
}

public struct WidgetPadding: Decodable, Sendable {
    public var top: Double
    public var leading: Double
    public var bottom: Double
    public var trailing: Double
}

/// Farbe {hex, alpha} oder {light, dark}.
public struct WidgetColor: Decodable, Sendable {
    public struct RGBA: Sendable {
        public var red, green, blue, alpha: Double
    }
    public var light: RGBA
    public var dark: RGBA

    enum CodingKeys: String, CodingKey { case hex, alpha, light, dark }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if c.contains(.light) {
            light = try Self.rgba(c.nestedContainer(keyedBy: CodingKeys.self, forKey: .light))
            dark = try Self.rgba(c.nestedContainer(keyedBy: CodingKeys.self, forKey: .dark))
        } else {
            light = try Self.rgba(c)
            dark = light
        }
    }

    private static func rgba(_ c: KeyedDecodingContainer<CodingKeys>) throws -> RGBA {
        let hex = try c.decodeIfPresent(String.self, forKey: .hex) ?? "000000"
        let alpha = try c.decodeIfPresent(Double.self, forKey: .alpha) ?? 1
        var v: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&v)
        return RGBA(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255, alpha: alpha)
    }

    public func resolved(dark isDark: Bool) -> RGBA { isDark ? dark : light }
}

public struct WidgetFont: Decodable, Sendable {
    public var name: String
    public var size: Double
    public var weight: String?
    public var design: String?
    public var italic: Bool?
}

public struct WidgetImageData: Decodable, Sendable {
    public struct Symbol: Decodable, Sendable {
        public var name: String
        public var size: Double?
        public var weight: String?
    }
    public var data: String
    public var width: Double
    public var height: Double
    public var scale: Double?
    public var symbol: Symbol?

    /// Größe in Punkten.
    public var pointSize: CGSize {
        let s = max(scale ?? 1, 0.01)
        return CGSize(width: width / s, height: height / s)
    }
}

public struct WidgetGradient: Decodable, Sendable {
    public struct UnitPoint: Decodable, Sendable { public var x: Double; public var y: Double }
    public var colors: [WidgetColor]
    public var locations: [Double]
    public var startPoint: UnitPoint
    public var endPoint: UnitPoint
}

public struct WidgetShadow: Decodable, Sendable {
    public var color: WidgetColor
    public var radius: Double
    public var x: Double
    public var y: Double
}

/// Gemeinsame Felder von Text und Datum.
public struct WidgetTextElement: Decodable, Sendable {
    public var text: String?
    public var date: Double?
    public var style: String?
    public var font: WidgetFont?
    public var textColor: WidgetColor?
    public var textOpacity: Double?
    public var lineLimit: Int?
    public var minimumScaleFactor: Double?
    public var align: String?
    public var shadow: WidgetShadow?
    public var url: String?
}

public struct WidgetImageElement: Decodable, Sendable {
    public var image: WidgetImageData?
    public var resizable: Bool?
    public var imageSize: WidgetSize?
    public var imageOpacity: Double?
    public var cornerRadius: Double?
    public var borderWidth: Double?
    public var borderColor: WidgetColor?
    public var containerRelativeShape: Bool?
    public var tintColor: WidgetColor?
    public var align: String?
    public var contentMode: String?
    public var url: String?
}

public struct WidgetSize: Decodable, Sendable {
    public var width: Double
    public var height: Double
}

public struct WidgetStackElement: Decodable, Sendable {
    public var layout: String?
    public var align: String?
    public var size: WidgetSize?
    public var spacing: Double?
    public var padding: WidgetPadding?
    public var backgroundColor: WidgetColor?
    public var backgroundImage: WidgetImageData?
    public var backgroundGradient: WidgetGradient?
    public var cornerRadius: Double?
    public var borderWidth: Double?
    public var borderColor: WidgetColor?
    public var url: String?
    public var children: [WidgetElement]?

    public var isVertical: Bool { layout == "vertical" }
}

public indirect enum WidgetElement: Decodable, Sendable {
    case text(WidgetTextElement)
    case date(WidgetTextElement)
    case image(WidgetImageElement)
    case spacer(Double?)
    case stack(WidgetStackElement)
    case unknown

    enum CodingKeys: String, CodingKey { case type, length }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decodeIfPresent(String.self, forKey: .type) {
        case "text": self = .text(try WidgetTextElement(from: decoder))
        case "date": self = .date(try WidgetTextElement(from: decoder))
        case "image": self = .image(try WidgetImageElement(from: decoder))
        case "spacer": self = .spacer(try c.decodeIfPresent(Double.self, forKey: .length))
        case "stack": self = .stack(try WidgetStackElement(from: decoder))
        default: self = .unknown
        }
    }
}

/// Widget-Familien mit ungefährer Größe auf dem Mac (wie WIDGET_FAMILIES im Kern).
public enum WidgetFamilyName: String, CaseIterable, Sendable {
    case small, medium, large, extraLarge, accessoryCircular, accessoryRectangular, accessoryInline

    public var size: CGSize {
        switch self {
        case .small: return CGSize(width: 170, height: 170)
        case .medium: return CGSize(width: 364, height: 170)
        case .large: return CGSize(width: 364, height: 382)
        case .extraLarge: return CGSize(width: 764, height: 382)
        case .accessoryCircular: return CGSize(width: 76, height: 76)
        case .accessoryRectangular: return CGSize(width: 172, height: 76)
        case .accessoryInline: return CGSize(width: 257, height: 26)
        }
    }

    public var isAccessory: Bool { rawValue.hasPrefix("accessory") }

    /// Deutscher Name für Menüs und Fenstertitel.
    public var title: String {
        switch self {
        case .small: return "Klein"
        case .medium: return "Mittel"
        case .large: return "Groß"
        case .extraLarge: return "Extragroß"
        case .accessoryCircular: return "Rund (Sperrbildschirm)"
        case .accessoryRectangular: return "Rechteckig (Sperrbildschirm)"
        case .accessoryInline: return "Einzeilig (Sperrbildschirm)"
        }
    }
}

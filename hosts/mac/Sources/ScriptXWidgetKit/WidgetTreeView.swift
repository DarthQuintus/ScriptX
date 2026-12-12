import AppKit
import SwiftUI

/// Zeichnet einen Widget-Baum mit SwiftUI – im Vorschaufenster und in der WidgetKit-Erweiterung.
/// Der Hintergrund ist getrennt (`WidgetBackgroundView`), weil WidgetKit ihn über `containerBackground` haben will.
public struct WidgetContentView: View {
    let tree: WidgetTree
    let family: WidgetFamilyName
    let rootLink: Bool
    @Environment(\.colorScheme) private var scheme

    /// - Parameter rootLink: `tree.url` als Link um das ganze Widget (in WidgetKit stattdessen `widgetURL`).
    public init(tree: WidgetTree, family: WidgetFamilyName, rootLink: Bool = true) {
        self.tree = tree
        self.family = family
        self.rootLink = rootLink
    }

    public var body: some View {
        let ctx = RenderContext(dark: scheme == .dark)
        if family == .accessoryInline {
            // Einzeilig: wie WidgetKit nur der erste Text
            inlineText(ctx)
        } else {
            VStack(alignment: .leading, spacing: tree.spacing) {
                ElementList(children: tree.children, vertical: true, ctx: ctx)
            }
            .padding(insets)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .modifier(LinkModifier(url: rootLink ? tree.url : nil))
        }
    }

    private var insets: EdgeInsets {
        if let p = tree.padding { return EdgeInsets(top: p.top, leading: p.leading, bottom: p.bottom, trailing: p.trailing) }
        let d: CGFloat = family.isAccessory ? 0 : 16
        return EdgeInsets(top: d, leading: d, bottom: d, trailing: d)
    }

    @ViewBuilder private func inlineText(_ ctx: RenderContext) -> some View {
        if let first = Self.firstText(tree.children) {
            TextElementView(el: first.0, isDate: first.1, vertical: false, ctx: ctx).lineLimit(1)
        }
    }

    static func firstText(_ els: [WidgetElement]) -> (WidgetTextElement, Bool)? {
        for el in els {
            switch el {
            case .text(let t): return (t, false)
            case .date(let t): return (t, true)
            case .stack(let s): if let f = firstText(s.children ?? []) { return f }
            default: continue
            }
        }
        return nil
    }
}

/// Hintergrund der Wurzel (Farbe, Verlauf, Bild); Standard wie Scriptable: Systemhintergrund.
public struct WidgetBackgroundView: View {
    let tree: WidgetTree
    let family: WidgetFamilyName
    @Environment(\.colorScheme) private var scheme

    public init(tree: WidgetTree, family: WidgetFamilyName) {
        self.tree = tree
        self.family = family
    }

    public var body: some View {
        let ctx = RenderContext(dark: scheme == .dark)
        ZStack {
            if family.isAccessory {
                if tree.addAccessoryWidgetBackground { Color.gray.opacity(0.3) } else { Color.clear }
            } else {
                if !tree.isTransparent { Color(nsColor: .windowBackgroundColor) }
            }
            if !tree.isTransparent { BackgroundLayers(color: tree.backgroundColor, gradient: tree.backgroundGradient, image: tree.backgroundImage, ctx: ctx) }
        }
    }
}

/// Vorschau wie auf dem Schreibtisch: feste Größe, abgerundete Ecken.
public struct WidgetPreviewView: View {
    let tree: WidgetTree
    let family: WidgetFamilyName

    public init(tree: WidgetTree, family: WidgetFamilyName) {
        self.tree = tree
        self.family = family
    }

    public var body: some View {
        let size = family.size
        let radius: CGFloat = family == .accessoryCircular ? size.width / 2 : family.isAccessory ? 12 : 22
        WidgetContentView(tree: tree, family: family)
            .frame(width: size.width, height: size.height)
            .background(WidgetBackgroundView(tree: tree, family: family))
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .compositingGroup() // sonst bekäme jeder Text einen eigenen Schatten
            .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
    }
}

// MARK: - Bausteine

struct RenderContext {
    let dark: Bool

    func color(_ c: WidgetColor?) -> Color? {
        guard let c else { return nil }
        let v = c.resolved(dark: dark)
        return Color(.sRGB, red: v.red, green: v.green, blue: v.blue, opacity: v.alpha)
    }
}

struct ElementList: View {
    let children: [WidgetElement]
    let vertical: Bool
    let ctx: RenderContext

    var body: some View {
        ForEach(Array(children.enumerated()), id: \.offset) { _, el in
            ElementView(el: el, vertical: vertical, ctx: ctx)
        }
    }
}

struct ElementView: View {
    let el: WidgetElement
    /// Liegt das Element in einer senkrechten Anordnung (Wurzel oder senkrechter Stack)?
    let vertical: Bool
    let ctx: RenderContext

    var body: some View {
        switch el {
        case .text(let t): TextElementView(el: t, isDate: false, vertical: vertical, ctx: ctx)
        case .date(let t): TextElementView(el: t, isDate: true, vertical: vertical, ctx: ctx)
        case .image(let i): ImageElementView(el: i, vertical: vertical, ctx: ctx)
        case .stack(let s): StackElementView(el: s, ctx: ctx)
        case .control(let c): ControlElementView(el: c, ctx: ctx)
        case .spacer(let length):
            if let length {
                if vertical { Spacer(minLength: 0).frame(height: length) } else { Spacer(minLength: 0).frame(width: length) }
            } else {
                Spacer()
            }
        case .unknown: EmptyView()
        }
    }
}

struct TextElementView: View {
    let el: WidgetTextElement
    let isDate: Bool
    let vertical: Bool
    let ctx: RenderContext

    var body: some View {
        let align = el.align ?? "left"
        textView
            .font(WidgetFonts.font(el.font))
            .foregroundColor(ctx.color(el.textColor) ?? .primary)
            .opacity(el.textOpacity ?? 1)
            .lineLimit((el.lineLimit ?? 0) > 0 ? el.lineLimit : nil)
            .minimumScaleFactor(el.minimumScaleFactor ?? 1)
            .multilineTextAlignment(align == "center" ? .center : align == "right" ? .trailing : .leading)
            .shadow(color: ctx.color(el.shadow?.color) ?? .clear, radius: el.shadow?.radius ?? 0, x: el.shadow?.x ?? 0, y: el.shadow?.y ?? 0)
            .modifier(SelfAlign(align: align, active: vertical && align != "left"))
            .modifier(LinkModifier(url: el.url))
    }

    private var textView: Text {
        guard isDate else { return Text(verbatim: el.text ?? "") }
        let date = Date(timeIntervalSince1970: (el.date ?? 0) / 1000)
        switch el.style {
        case "time": return Text(date, style: .time)
        case "relative": return Text(date, style: .relative)
        case "offset": return Text(date, style: .offset)
        case "timer": return Text(date, style: .timer)
        default: return Text(date, style: .date)
        }
    }
}

struct ImageElementView: View {
    let el: WidgetImageElement
    let vertical: Bool
    let ctx: RenderContext

    var body: some View {
        if let data = el.image {
            let natural = data.pointSize
            let size = el.imageSize.map { CGSize(width: $0.width, height: $0.height) } ?? natural
            let radius = el.cornerRadius ?? 0
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            imageView(data)
                .frame(width: size.width > 0 ? size.width : nil, height: size.height > 0 ? size.height : nil)
                .clipShape(shape)
                .overlay { BorderView(shape: shape, color: ctx.color(el.borderColor), width: el.borderWidth ?? 0) }
                .opacity(el.imageOpacity ?? 1)
                .modifier(SelfAlign(align: el.align ?? "left", active: vertical && (el.align ?? "left") != "left"))
                .modifier(LinkModifier(url: el.url))
        }
    }

    @ViewBuilder private func imageView(_ data: WidgetImageData) -> some View {
        let fill = el.contentMode == "fill"
        let tint = ctx.color(el.tintColor)
        if let symbol = data.symbol {
            Image(systemName: symbol.name)
                .resizable()
                .font(.system(size: symbol.size ?? 17, weight: WidgetFonts.weight(symbol.weight)))
                .aspectRatio(contentMode: fill ? .fill : .fit)
                .foregroundColor(tint ?? .primary)
        } else if let image = WidgetImages.image(data) {
            let base = Image(nsImage: image).renderingMode(tint == nil ? .original : .template)
            base.resizable()
                .aspectRatio(contentMode: fill ? .fill : .fit)
                .foregroundColor(tint)
        }
    }
}

struct StackElementView: View {
    let el: WidgetStackElement
    let ctx: RenderContext

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: el.cornerRadius ?? 0, style: .continuous)
        content
            .padding(insets)
            .frame(width: fixed(el.size?.width), height: fixed(el.size?.height))
            .background { if let p = el.progress { ProgressBackground(progress: p, ctx: ctx) } }
            .background(BackgroundLayers(color: el.backgroundColor, gradient: el.backgroundGradient, image: el.backgroundImage, ctx: ctx))
            .clipShape(shape)
            .overlay { BorderView(shape: shape, color: ctx.color(el.borderColor), width: el.borderWidth ?? 0) }
            .modifier(LinkModifier(url: el.url))
            .modifier(ActionModifier(action: el.action))
    }

    @ViewBuilder private var content: some View {
        let children = el.children ?? []
        if el.isVertical {
            VStack(alignment: horizontalAlignment, spacing: el.spacing ?? 0) {
                ElementList(children: children, vertical: true, ctx: ctx)
            }
        } else {
            HStack(alignment: verticalAlignment, spacing: el.spacing ?? 0) {
                ElementList(children: children, vertical: false, ctx: ctx)
            }
        }
    }

    private var insets: EdgeInsets {
        guard let p = el.padding else { return EdgeInsets() }
        return EdgeInsets(top: p.top, leading: p.leading, bottom: p.bottom, trailing: p.trailing)
    }

    /// 0 = in dieser Richtung nicht festgelegt
    private func fixed(_ v: Double?) -> CGFloat? {
        guard let v, v > 0 else { return nil }
        return CGFloat(v)
    }

    private var verticalAlignment: VerticalAlignment {
        switch el.align { case "center": return .center; case "bottom": return .bottom; default: return .top }
    }

    private var horizontalAlignment: HorizontalAlignment {
        switch el.align { case "center": return .center; case "bottom": return .trailing; default: return .leading }
    }
}

/// Ring oder Balken hinter dem Inhalt eines Stacks.
struct ProgressBackground: View {
    let progress: WidgetProgress
    let ctx: RenderContext

    var body: some View {
        let on = ctx.color(progress.progressColor) ?? .blue
        let off = ctx.color(progress.trackColor) ?? .gray.opacity(0.25)
        let part = max(0, min(1, progress.value / 100))
        if progress.style == "linear" {
            GeometryReader { geo in
                Capsule().fill(off)
                Capsule().fill(on).frame(width: geo.size.width * part)
            }
        } else {
            let line = StrokeStyle(lineWidth: progress.thickness, lineCap: .round)
            ZStack {
                Circle().stroke(off, lineWidth: progress.thickness)
                Circle().trim(from: 0, to: part).stroke(on, style: line).rotationEffect(.degrees(-90))
            }
            .padding(progress.thickness / 2)
        }
    }
}

/// Macht aus einer Ansicht ein Bedienelement. Nur die Widget-Erweiterung kann das (AppIntents); ohne sie sind die
/// Elemente – etwa in der Vorschau – nur zu sehen.
public struct WidgetActionBuilder: @unchecked Sendable {
    let button: @MainActor (WidgetAction?, AnyView) -> AnyView
    /// Aktion mit dem gewünschten neuen Zustand, gezeigter Zustand, Beschriftung
    let toggle: @MainActor (WidgetAction, Bool, AnyView) -> AnyView

    public init(button: @escaping @MainActor (WidgetAction?, AnyView) -> AnyView, toggle: @escaping @MainActor (WidgetAction, Bool, AnyView) -> AnyView) {
        self.button = button
        self.toggle = toggle
    }
}

private struct WidgetActionBuilderKey: EnvironmentKey {
    static let defaultValue: WidgetActionBuilder? = nil
}

public extension EnvironmentValues {
    var widgetActionBuilder: WidgetActionBuilder? {
        get { self[WidgetActionBuilderKey.self] }
        set { self[WidgetActionBuilderKey.self] = newValue }
    }
}

struct ControlElementView: View {
    let el: WidgetControlElement
    let ctx: RenderContext
    @Environment(\.widgetActionBuilder) private var builder

    var body: some View {
        if let isOn = el.isOn {
            if let builder, let id = el.action {
                builder.toggle(WidgetAction(id: id, isOn: !isOn), isOn, AnyView(label.frame(maxWidth: .infinity, alignment: .leading)))
            } else {
                HStack(spacing: 6) {
                    label
                    Spacer(minLength: 0)
                    Capsule().fill(isOn ? Color.green : .gray.opacity(0.4)).frame(width: 32, height: 18)
                        .overlay(alignment: isOn ? .trailing : .leading) { Circle().fill(.white).padding(2) }
                }
            }
        } else if let builder {
            builder.button(el.action.map { WidgetAction(id: $0) }, AnyView(pill))
        } else {
            pill
        }
    }

    private var label: some View { Text(verbatim: el.title).font(.system(size: 13)).lineLimit(1) }
    private var pill: some View {
        label.padding(.horizontal, 12).padding(.vertical, 5).background(Capsule().fill(.gray.opacity(0.2)))
    }
}

/// Antippbarer Stack (setAction).
struct ActionModifier: ViewModifier {
    let action: WidgetStackElement.Action?
    @Environment(\.widgetActionBuilder) private var builder

    func body(content: Content) -> some View {
        if let action, let builder {
            builder.button(WidgetAction(id: action.id), AnyView(content.contentShape(Rectangle()))).accessibilityLabel(action.title)
        } else {
            content
        }
    }
}

struct BorderView: View {
    let shape: RoundedRectangle
    let color: Color?
    let width: Double

    var body: some View {
        if let color, width > 0 { shape.strokeBorder(color, lineWidth: width) }
    }
}

struct BackgroundLayers: View {
    let color: WidgetColor?
    let gradient: WidgetGradient?
    let image: WidgetImageData?
    let ctx: RenderContext

    var body: some View {
        ZStack {
            if let c = ctx.color(color) { c }
            if let g = gradient, !g.colors.isEmpty {
                LinearGradient(
                    stops: g.colors.enumerated().map { i, c in
                        Gradient.Stop(color: ctx.color(c) ?? .clear, location: i < g.locations.count ? g.locations[i] : 0)
                    },
                    startPoint: UnitPoint(x: g.startPoint.x, y: g.startPoint.y),
                    endPoint: UnitPoint(x: g.endPoint.x, y: g.endPoint.y))
            }
            if let data = image, let img = WidgetImages.image(data) {
                GeometryReader { geo in
                    Image(nsImage: img).resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height).clipped()
                }
            }
        }
    }
}

/// Text und Bilder mit centerAlign…/rightAlign… in senkrechten Anordnungen: über die volle Breite ausrichten.
struct SelfAlign: ViewModifier {
    let align: String
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content.frame(maxWidth: .infinity, alignment: align == "center" ? .center : .trailing)
        } else {
            content
        }
    }
}

struct LinkModifier: ViewModifier {
    let url: String?

    func body(content: Content) -> some View {
        if let s = url, let u = ScriptXLink.url(for: s) {
            Link(destination: u) { content }.buttonStyle(.plain)
        } else {
            content
        }
    }
}

enum WidgetFonts {
    static func font(_ f: WidgetFont?) -> Font {
        guard let f else { return .system(size: 17) }
        var font: Font
        if f.name == "system" {
            font = .system(size: f.size, weight: weight(f.weight), design: design(f.design))
        } else {
            font = .custom(f.name, size: f.size)
        }
        if f.italic == true { font = font.italic() }
        return font
    }

    static func weight(_ w: String?) -> Font.Weight {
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

    static func design(_ d: String?) -> Font.Design {
        switch d {
        case "monospaced": return .monospaced
        case "rounded": return .rounded
        case "serif": return .serif
        default: return .default
        }
    }
}

enum WidgetImages {
    /// NSImage mit Größe in Punkten (berücksichtigt scale).
    static func image(_ d: WidgetImageData) -> NSImage? {
        guard let data = Data(base64Encoded: d.data), let img = NSImage(data: data) else { return nil }
        let pt = d.pointSize
        if pt.width > 0 && pt.height > 0 { img.size = pt }
        return img
    }
}

/// Widget als PNG (z. B. `scriptx run … --png`), gezeichnet mit demselben SwiftUI-Renderer.
public enum WidgetImageExport {
    @MainActor
    public static func png(tree: WidgetTree, family: WidgetFamilyName, dark: Bool, scale: CGFloat = 2) -> Data? {
        let view = WidgetPreviewView(tree: tree, family: family)
            .padding(20)
            .background(dark ? Color.black : Color(white: 0.9))
            .environment(\.colorScheme, dark ? .dark : .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        guard let cg = renderer.cgImage else { return nil }
        return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
    }
}

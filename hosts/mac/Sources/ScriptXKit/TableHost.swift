#if canImport(AppKit)
import AppKit
import SwiftUI

/// Modell einer UITable aus dem Kern (siehe docs/host-api.md, ui.table).
@MainActor
final class TableModel: ObservableObject {
    struct Cell: Identifiable {
        let id: Int
        let type: String
        let title: String?
        let subtitle: String?
        let titleColor: Color?
        let subtitleColor: Color?
        let titleFont: Font?
        let subtitleFont: Font?
        let align: String
        let weight: Double
        let image: NSImage?
        let url: URL?
        let tappable: Bool
        let dismissOnTap: Bool
    }

    struct Row: Identifiable {
        let id: Int
        let height: Double
        let isHeader: Bool
        let spacing: Double
        let background: Color?
        let selectable: Bool
        let dismissOnSelect: Bool
        let cells: [Cell]
    }

    @Published var rows: [Row] = []
    @Published var showSeparators = false

    func update(_ p: [String: Any]) {
        showSeparators = (p["showSeparators"] as? Bool) ?? false
        rows = ((p["rows"] as? [[String: Any]]) ?? []).enumerated().map { i, r in
            Row(id: i,
                height: (r["height"] as? NSNumber)?.doubleValue ?? 44,
                isHeader: (r["isHeader"] as? Bool) ?? false,
                spacing: (r["cellSpacing"] as? NSNumber)?.doubleValue ?? 0,
                background: Self.color(r["backgroundColor"]),
                selectable: (r["selectable"] as? Bool) ?? false,
                dismissOnSelect: (r["dismissOnSelect"] as? Bool) ?? true,
                cells: ((r["cells"] as? [[String: Any]]) ?? []).enumerated().map { j, c in
                    Cell(id: j,
                         type: (c["type"] as? String) ?? "text",
                         title: c["title"] as? String,
                         subtitle: c["subtitle"] as? String,
                         titleColor: Self.color(c["titleColor"]),
                         subtitleColor: Self.color(c["subtitleColor"]),
                         titleFont: Self.font(c["titleFont"]),
                         subtitleFont: Self.font(c["subtitleFont"]),
                         align: (c["align"] as? String) ?? "left",
                         weight: max(0.01, (c["widthWeight"] as? NSNumber)?.doubleValue ?? 1),
                         image: ((c["image"] as? [String: Any])?["data"] as? String).flatMap { Data(base64Encoded: $0) }.flatMap(NSImage.init(data:)),
                         url: (c["url"] as? String).flatMap(URL.init(string:)),
                         tappable: (c["tappable"] as? Bool) ?? false,
                         dismissOnTap: (c["dismissOnTap"] as? Bool) ?? false)
                })
        }
    }

    /// Color.toJSON aus dem Kern: {hex, alpha} oder {light, dark}.
    static func color(_ v: Any?) -> Color? {
        guard let o = v as? [String: Any] else { return nil }
        if let light = nsColor(o["light"]), let dark = nsColor(o["dark"]) {
            return Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light })
        }
        return nsColor(o).map { Color(nsColor: $0) }
    }

    static func nsColor(_ v: Any?) -> NSColor? {
        guard let o = v as? [String: Any], let hex = o["hex"] as? String, let n = UInt32(hex, radix: 16) else { return nil }
        let alpha = (o["alpha"] as? NSNumber)?.doubleValue ?? 1
        return NSColor(srgbRed: CGFloat((n >> 16) & 255) / 255, green: CGFloat((n >> 8) & 255) / 255,
                       blue: CGFloat(n & 255) / 255, alpha: alpha)
    }

    /// Font.toJSON aus dem Kern.
    static func font(_ v: Any?) -> Font? {
        guard let o = v as? [String: Any] else { return nil }
        let size = (o["size"] as? NSNumber)?.doubleValue ?? 17
        let name = (o["name"] as? String) ?? "system"
        if name != "system" { return .custom(name, size: size) }
        let weights: [String: Font.Weight] = ["ultraLight": .ultraLight, "thin": .thin, "light": .light, "regular": .regular,
                                              "medium": .medium, "semibold": .semibold, "bold": .bold, "heavy": .heavy, "black": .black]
        let designs: [String: Font.Design] = ["monospaced": .monospaced, "rounded": .rounded, "serif": .serif]
        var f = Font.system(size: size, weight: weights[(o["weight"] as? String) ?? "regular"] ?? .regular,
                            design: designs[(o["design"] as? String) ?? ""] ?? .default)
        if (o["italic"] as? Bool) == true { f = f.italic() }
        return f
    }
}

struct TableView: View {
    @ObservedObject var model: TableModel
    let onSelect: (_ row: Int, _ cell: Int?) -> Void

    var body: some View {
        List(model.rows) { row in
            RowView(row: row, onSelect: onSelect)
                .frame(minHeight: row.height)
                .listRowBackground(row.background)
                .listRowSeparator(model.showSeparators ? .visible : .hidden)
        }
        .listStyle(.plain)
    }
}

struct RowView: View {
    let row: TableModel.Row
    let onSelect: (_ row: Int, _ cell: Int?) -> Void

    var body: some View {
        GeometryReader { geo in
            let total = row.cells.reduce(0) { $0 + $1.weight }
            let free = max(0, geo.size.width - row.spacing * Double(max(0, row.cells.count - 1)))
            HStack(spacing: row.spacing) {
                ForEach(row.cells) { cell in
                    CellView(cell: cell, isHeader: row.isHeader) { onSelect(row.id, cell.id) }
                        .frame(width: total > 0 ? free * cell.weight / total : 0)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .contentShape(Rectangle())
        .onTapGesture { if row.selectable { onSelect(row.id, nil) } }
    }
}

struct CellView: View {
    let cell: TableModel.Cell
    let isHeader: Bool
    let tap: () -> Void

    private var alignment: Alignment { cell.align == "center" ? .center : cell.align == "right" ? .trailing : .leading }
    private var hAlign: HorizontalAlignment { cell.align == "center" ? .center : cell.align == "right" ? .trailing : .leading }

    var body: some View {
        Group {
            switch cell.type {
            case "button":
                Button(cell.title ?? "") { if cell.tappable { tap() } }
            case "image":
                if let img = cell.image {
                    Image(nsImage: img).resizable().scaledToFit()
                } else if let url = cell.url {
                    AsyncImage(url: url) { $0.resizable().scaledToFit() } placeholder: { ProgressView().controlSize(.small) }
                }
            default:
                VStack(alignment: hAlign, spacing: 2) {
                    if let t = cell.title {
                        Text(t).font(cell.titleFont ?? (isHeader ? .headline : .body)).foregroundStyle(cell.titleColor ?? .primary)
                    }
                    if let s = cell.subtitle {
                        Text(s).font(cell.subtitleFont ?? .caption).foregroundStyle(cell.subtitleColor ?? .secondary)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: alignment)
    }
}

/// Fenster einer UITable. Klicks gehen als ui.tableSelect an den Kern.
@MainActor
final class TableWindow {
    let id: String
    let model = TableModel()
    private let emit: HostEventSink
    private var window: NSWindow?
    private var onClose: (() -> Void)?

    init(id: String, model p: [String: Any], emit: @escaping HostEventSink, onClose: @escaping () -> Void) {
        self.id = id
        self.emit = emit
        self.onClose = onClose
        model.update(p)
    }

    func show(fullscreen: Bool) {
        let view = TableView(model: model) { [weak self] row, cell in self?.select(row: row, cell: cell) }
        let host = NSHostingView(rootView: view)
        let window = MacUIHost.window(title: "ScriptX", content: host, size: NSSize(width: 520, height: 640), fullscreen: fullscreen)
        let delegate = WindowCloseDelegate { [weak self] in self?.finish() }
        window.delegate = delegate
        objc_setAssociatedObject(window, &WindowCloseDelegate.key, delegate, .OBJC_ASSOCIATION_RETAIN)
        self.window = window
        MacUIHost.bringToFront()
        window.makeKeyAndOrderFront(nil)
    }

    func update(_ p: [String: Any]) { model.update(p) }

    func close() { window?.close() }

    private func select(row: Int, cell: Int?) {
        guard row < model.rows.count else { return }
        let r = model.rows[row]
        emit("ui.tableSelect", ["id": id, "row": row, "cell": cell.map { $0 as Any } ?? NSNull()])
        let dismiss = cell.map { r.cells[$0].dismissOnTap } ?? r.dismissOnSelect
        if dismiss { close() }
    }

    private func finish() {
        let f = onClose
        onClose = nil
        f?()
    }
}
#endif

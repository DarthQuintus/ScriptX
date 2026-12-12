// WidgetKit-Erweiterung von ScriptX. Sie führt selbst keine Scripts aus (Sandbox, wenig Rechenzeit),
// sondern zeigt den letzten Stand, den ScriptX in der Widget-Ablage hinterlegt (siehe WidgetUpdater).
import AppIntents
import os
import ScriptXWidgetKit
import SwiftUI
import WidgetKit

private let log = Logger(subsystem: "local.scriptx.mac.widget", category: "timeline")

struct ScriptWidgetEntry: TimelineEntry {
    let date: Date
    let tree: WidgetTree
    /// Welches Widget das ist – für Knöpfe und Schalter; nil, solange kein Script gewählt ist.
    var source: ScriptActionIntent.Source?
}

struct ScriptWidgetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ScriptWidgetEntry {
        ScriptWidgetEntry(date: Date(), tree: .message("ScriptX", detail: String(localized: "Scriptable-Scripts als Widget")))
    }

    func snapshot(for configuration: ScriptWidgetIntent, in context: Context) async -> ScriptWidgetEntry {
        entry(configuration, context).0
    }

    func timeline(for configuration: ScriptWidgetIntent, in context: Context) async -> Timeline<ScriptWidgetEntry> {
        let (e, next) = entry(configuration, context)
        // ScriptX lädt die Widgets nach jedem Lauf selbst neu; das hier ist nur die Rückfallebene.
        return Timeline(entries: [e], policy: .after(next))
    }

    private func entry(_ c: ScriptWidgetIntent, _ context: Context) -> (ScriptWidgetEntry, Date) {
        let now = Date()
        let fallback = now.addingTimeInterval(15 * 60)
        guard let script = c.script, !script.isEmpty else {
            log.notice("Zeitplan ohne Script")
            return (ScriptWidgetEntry(date: now, tree: .message(String(localized: "Script wählen"), detail: String(localized: "Widget bearbeiten und ein Script auswählen."))), fallback)
        }
        let family = WidgetFamilyName(context.family)?.rawValue ?? "medium"
        let parameter = c.parameter?.isEmpty == true ? nil : c.parameter
        let store = WidgetStore()
        do {
            try store.recordRequest(script: script, parameter: parameter, family: family)
        } catch {
            log.error("Widget nicht gemeldet: \(error.localizedDescription, privacy: .public)")
        }
        let found = store.snapshot(script: script, parameter: parameter, family: family)
        log.notice("Zeitplan \(script, privacy: .public) \(family, privacy: .public): \(found == nil ? "kein Stand" : "Stand vorhanden", privacy: .public)")
        guard let snap = found else {
            return (ScriptWidgetEntry(date: now, tree: .message(script, detail: String(localized: "Noch kein Stand – ScriptX öffnen, damit das Script läuft."))), now.addingTimeInterval(5 * 60))
        }
        let next = min(max(snap.nextUpdate.addingTimeInterval(60), now.addingTimeInterval(5 * 60)), fallback)
        if let tree = snap.decodedTree() {
            return (ScriptWidgetEntry(date: now, tree: tree, source: .init(script: script, parameter: parameter, family: family)), next)
        }
        return (ScriptWidgetEntry(date: now, tree: .message(script, detail: snap.error ?? String(localized: "Kein Widget"))), next)
    }
}

struct ScriptWidgetView: View {
    let entry: ScriptWidgetEntry
    @Environment(\.widgetFamily) private var widgetFamily

    var body: some View {
        let family = WidgetFamilyName(widgetFamily) ?? .medium
        WidgetContentView(tree: entry.tree, family: family, rootLink: false)
            .environment(\.widgetActionBuilder, entry.source.map(ScriptActionIntent.builder))
            .containerBackground(for: .widget) { WidgetBackgroundView(tree: entry.tree, family: family) }
            .widgetURL(entry.tree.url.flatMap { ScriptXLink.url(for: $0) })
    }
}

struct ScriptXWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetStore.kind, intent: ScriptWidgetIntent.self, provider: ScriptWidgetProvider()) { entry in
            ScriptWidgetView(entry: entry)
        }
        .configurationDisplayName("Script")
        .description("Zeigt das Widget eines Scriptable-Scripts.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
        .contentMarginsDisabled()
    }
}

@main
struct ScriptXWidgets: WidgetBundle {
    var body: some Widget {
        ScriptXWidget()
    }
}

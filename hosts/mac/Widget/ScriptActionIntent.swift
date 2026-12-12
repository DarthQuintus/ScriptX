// Knöpfe und Schalter in Widgets. Die Erweiterung hinterlegt die Aktion in der Widget-Ablage (actions/) und wartet,
// bis ScriptX das Script damit hat laufen lassen; danach lädt WidgetKit das Widget neu.
import AppIntents
import ScriptXWidgetKit
import SwiftUI
import WidgetKit

struct ScriptActionIntent: AppIntent {
    static let title: LocalizedStringResource = "Widget-Aktion"
    static let isDiscoverable = false

    struct Source {
        let script: String
        let parameter: String?
        let family: String
    }

    @Parameter(title: "Script") var script: String
    @Parameter(title: "Parameter") var parameter: String?
    @Parameter(title: "Größe") var family: String
    /// leer = nur neu laden
    @Parameter(title: "Aktion") var action: String
    @Parameter(title: "Zustand") var isOn: Bool?

    init() {}

    init(_ source: Source, _ a: WidgetAction?) {
        script = source.script
        parameter = source.parameter
        family = source.family
        action = a?.id ?? ""
        isOn = a?.isOn
    }

    func perform() async throws -> some IntentResult {
        let store = WidgetStore()
        let a = action.isEmpty ? nil : WidgetAction(id: action, isOn: isOn)
        let file = try store.postAction(.init(script: script, parameter: parameter, family: family, action: a))
        _ = await store.waitForAction(file)
        return .result()
    }

    static func builder(_ source: Source) -> WidgetActionBuilder {
        WidgetActionBuilder(
            button: { action, label in AnyView(Button(intent: ScriptActionIntent(source, action)) { label }.buttonStyle(.plain)) },
            toggle: { action, isOn, label in AnyView(Toggle(isOn: isOn, intent: ScriptActionIntent(source, action)) { label }.toggleStyle(.switch)) })
    }
}

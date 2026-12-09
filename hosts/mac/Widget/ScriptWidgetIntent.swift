// Auswahl von Script und Parameter beim Bearbeiten eines Widgets. Nur in der Erweiterung; ScriptX erfährt die
// Einstellungen über WidgetStore.recordRequest (Ordner requests/).
// Das Script ist bewusst ein Text mit Auswahlliste und keine AppEntity: Entity-Kennungen löst macOS bei ad hoc
// signierten Apps nicht zuverlässig auf („is not a registered AppEntity identifier“) – das Widget bekäme dann kein Script.
import AppIntents
import ScriptXWidgetKit
import WidgetKit

/// Script-Liste aus der Ablage (scripts.json, schreibt ScriptX); den iCloud-Ordner darf die Erweiterung nicht lesen.
struct ScriptOptionsProvider: DynamicOptionsProvider {
    func results() async throws -> [String] {
        WidgetStore().scripts().map(\.name)
    }
}

struct ScriptWidgetIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Script wählen"
    static let description = IntentDescription("Welches Script das Widget zeigt und mit welchem Parameter (args.widgetParameter).")

    @Parameter(title: "Script", optionsProvider: ScriptOptionsProvider())
    var script: String?

    @Parameter(title: "Parameter")
    var parameter: String?

    init() {}
}

extension WidgetFamilyName {
    init?(_ family: WidgetFamily) {
        switch family {
        case .systemSmall: self = .small
        case .systemMedium: self = .medium
        case .systemLarge: self = .large
        case .systemExtraLarge: self = .extraLarge
        case .accessoryCircular: self = .accessoryCircular
        case .accessoryRectangular: self = .accessoryRectangular
        case .accessoryInline: self = .accessoryInline
        default: return nil
        }
    }
}

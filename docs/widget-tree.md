# Widget-Baum v1

Was `ListWidget.toJSON()` liefert (`core/src/widget.js`). Der Kern baut den Baum, die Hosts zeichnen ihn:
Mac mit SwiftUI (Vorschaufenster und WidgetKit-Erweiterung, `hosts/mac/Sources/ScriptXWidgetKit`),
Vorschau/Linux mit `renderWidgetHTML` (`core/src/render-html.js`).

Farben sind `{hex, alpha}` oder `{light, dark}` (wie `Color.toJSON`), Schriften wie `Font.toJSON`
(`{name: "system", size, weight, design, italic, textStyle}` oder `{name: "<Schriftname>", size}`), `null` heißt jeweils Standard.
Bilder: `{data (Base64 PNG/JPEG), width, height (Pixel), scale?, symbol?: {name, size, weight}}` –
mit `symbol` sollen Renderer das SF Symbol selbst zeichnen (einfärbbar), `data` ist der Ersatz.

## Wurzel

```jsonc
{
  "type": "widget", "version": 1,
  "backgroundColor": Farbe | null, "backgroundImage": Bild | null, "backgroundGradient": Verlauf | null,
  "padding": {"top", "leading", "bottom", "trailing"} | null,   // null = Standard (16 pt, Zubehör-Widgets 0)
  "spacing": 0, "url": "…" | null,
  "refreshAfter": ms | null,              // refreshAfterDate
  "addAccessoryWidgetBackground": false,
  "backgroundStyle": "transparent",       // nur wenn gesetzt: kein Hintergrund
  "children": [Element, …]
}
```

Die Wurzel ordnet ihre Kinder untereinander an, linksbündig und senkrecht zentriert (wie Scriptable).

## Elemente

| `type` | Felder |
|---|---|
| `stack` | `layout: "horizontal"\|"vertical"`, `align: "top"\|"center"\|"bottom"` (bei senkrechten Stacks: links/Mitte/rechts), `size: {width, height}\|null` (0 = frei), `spacing`, `padding`, `backgroundColor`, `backgroundImage`, `backgroundGradient`, `cornerRadius`, `borderWidth`, `borderColor`, `url`, `children` |
| `text` | `text`, `font`, `textColor`, `textOpacity`, `lineLimit` (0 = unbegrenzt), `minimumScaleFactor`, `align: "left"\|"center"\|"right"`, `shadow?: {color, radius, x, y}`, `url` |
| `date` | wie `text`, statt `text`: `date` (ms), `style: "date"\|"time"\|"relative"\|"offset"\|"timer"` |
| `image` | `image`, `resizable`, `imageSize: {width, height}\|null`, `imageOpacity`, `cornerRadius`, `borderWidth`, `borderColor`, `containerRelativeShape`, `tintColor`, `align`, `contentMode: "fit"\|"fill"`, `url` |
| `button` | `title`, `action` (Kennung oder `null` = nur neu laden) |
| `toggle` | `title`, `action`, `isOn` (gezeigter Zustand) |
| `spacer` | `length` (Punkte) oder `null` = flexibel (mindestens 8 pt, wie `Spacer()` in SwiftUI) |

Ein `stack` kann außerdem `progress: {style: "circular"\|"linear", value (0–100), thickness, progressColor, trackColor}` haben (hinter dem Inhalt,
aus `addProgress`) und `action: {title, id}` (Antippen löst eine Widget-Aktion aus).

Widget-Aktionen: Antippen startet das Script erneut als Widget mit `args.widgetAction = {id}` (beim Schalter zusätzlich `isOn` = gewünschter Zustand)
und zeigt danach das neue Ergebnis. Mit `action: null` läuft es ohne `widgetAction`.

Stacks sind standardmäßig waagerecht und oben ausgerichtet. Ein Stack mit fester Breite bzw. Höhe zentriert seinen Inhalt in dieser Richtung.

## Verlauf

```jsonc
{ "colors": [Farbe, …], "locations": [0, 1], "startPoint": {"x": 0.5, "y": 0}, "endPoint": {"x": 0.5, "y": 1} }
```

Punkte relativ zur Fläche (0…1), Ursprung oben links.

## Familien und Größen

| Familie | Größe auf dem Mac (pt, ungefähr) |
|---|---|
| `small` | 170 × 170 |
| `medium` | 364 × 170 |
| `large` | 364 × 382 |
| `extraLarge` | 764 × 382 |
| `extraLargePortrait` | 382 × 764 (nur Vorschau) |
| `accessoryCircular` | 76 × 76 |
| `accessoryRectangular` | 172 × 76 |
| `accessoryInline` | 257 × 26 |

Die echte Größe bestimmt auf dem Schreibtisch macOS; die Vorschau nutzt diese Werte.

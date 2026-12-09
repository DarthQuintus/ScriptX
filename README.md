# ScriptX

Scriptable-kompatible Laufzeit für eigene Scripts auf Mac (später Linux), ohne App Store.
Scripts liegen im Scriptable-iCloud-Ordner und laufen auf iPad/iPhone weiter in Scriptable.

- Plan: [PLAN.md](PLAN.md)
- Host-Schnittstelle: [docs/host-api.md](docs/host-api.md)

## Bauen

```sh
tools/build-mac.sh
```

Ergebnis: `build/ScriptX.app` (Mac-App) und `build/scriptx` (Kommandozeile). Braucht nur Xcode bzw. die
Command Line Tools und `python3`.

## Kommandozeile

```sh
build/scriptx list                                   # Scripts im iCloud-Ordner von Scriptable
build/scriptx run Countdown                          # Script nach Name starten
build/scriptx run "Hallo ScriptX" --root examples --query name=Anna
build/scriptx run Countdown --widget small --param "2026-12-24;Weihnachten"
```

Ein anderer Scripts-Ordner lässt sich mit `--root`, der Umgebungsvariable `SCRIPTX_ICLOUD` oder
`defaults write local.scriptx.mac icloudRoot <Ordner>` einstellen.

## Tests

```sh
tools/test.sh
```

Kern-Tests laufen mit dem in macOS eingebauten `jsc` (JavaScriptCore), sonst mit `bun`; danach der
Bündel-Test und die Swift-Tests (`SCRIPTX_SKIP_SWIFT=1` überspringt sie).

## Aufbau

| Ordner | Inhalt |
|---|---|
| `core/src` | plattformneutraler JS-Kern (ES-Module) |
| `core/tests` | Kern-Tests gegen den Mock-Host |
| `hosts/test` | Mock-Host |
| `hosts/mac` | Swift-Paket: `ScriptXKit` (JSContext + Host), `ScriptXApp`, `scriptx` |
| `tools` | `bundle.py` (Kern → eine Datei), `build-mac.sh`, `test.sh` |
| `examples` | Beispiel-Scripts |

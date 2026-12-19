# Building and developing ScriptX

**English** · [Deutsch](entwicklung.md) · Back to the [README](../README.md)

- Writing scripts that use the ScriptX extras: [scripting.md](scripting.md)
- Plan and internal notes (German): [PLAN.md](../PLAN.md), host interface [host-api.md](host-api.md), widget tree [widget-tree.md](widget-tree.md), AI [ki-plan.md](ki-plan.md)

## Build

```sh
tools/build-mac.sh
```

Result: `/Applications/ScriptX.app` (Mac app with widget extension) and `build/scriptx` (command line).
Needs Xcode (for the app and the widget extension, `hosts/mac/ScriptX.xcodeproj`) and `python3`.
Note: the script quits a running ScriptX before installing.

### Signing

Without a certificate the app is signed ad hoc. That works, but macOS treats every build as a new program and asks again, e.g. for keychain
access. With a free certificate the identity stays the same – set it up once:

1. Xcode › Settings › Accounts (or “Apple Accounts”): sign in with your Apple ID.
2. Select the “Personal Team” › “Manage Certificates …” › **+** › “Apple Development”.
3. Run `tools/build-mac.sh` – it finds the certificate by itself. If macOS asks for keychain access for `codesign`: “Always Allow”.

The next time a keychain item is read, macOS asks once per item for ScriptX and for `scriptx`: “Always Allow”.
If the build script reports an invalid certificate, Apple's intermediate certificate “Worldwide Developer Relations G3” is usually missing:
download <https://www.apple.com/certificateauthority/AppleWWDRCAG3.cer> and import it into the login keychain.
The certificate is valid for one year; then repeat step 2. `SCRIPTX_SIGN` picks a specific certificate (`-` = ad hoc).

### Release

Releases of ScriptX are built **without** a Developer ID:

```sh
SCRIPTX_SIGN=- tools/build-mac.sh --release
```

This creates `build/ScriptX-<version>.zip` (Apple silicon and Intel), signed ad hoc and not notarized. Whoever downloads it allows ScriptX once
in System Settings (see [README](../README.md#install)). Attach the ZIP to a GitHub release; “Check for Updates…” takes the first `.zip` of the latest release.
Don't use the “Apple Development” certificate for files you hand out: it contains your name.

With the paid Apple Developer Program, `tools/build-mac.sh --release` (without `SCRIPTX_SIGN=-`) notarizes the ZIP instead; it needs a
“Developer ID Application” certificate and, once, `xcrun notarytool store-credentials scriptx`.

## Command line

```sh
build/scriptx list                                   # scripts in Scriptable's iCloud folder
build/scriptx run Countdown                          # run a script by name
build/scriptx run "Hallo ScriptX" --root examples --query name=Anna
build/scriptx run Countdown --widget small --param "2026-12-24;Christmas"
build/scriptx run Grundbefehle --root examples        # basics example (timers, files, dates …)
build/scriptx run KI-Test --root examples             # AI via your Claude subscription (needs Claude Code signed in)
build/scriptx run Widget-Beispiel --root examples --widget medium --preview   # widget in a window
build/scriptx run Kcal-Widget --widget large --no-ui --png /tmp/kcal.png      # widget as an image
build/scriptx widget Countdown --widget small --param "24.12.;Christmas"      # store a state for the desktop
build/scriptx mcp                                    # MCP server (stdio) for AI apps
```

Ctrl-C cancels a running script (timers and open requests); a second Ctrl-C quits immediately.
`Script.setShortcutOutput(…)` goes to standard output; `--shortcut -` reads the input from standard input,
`--json` as JSON, `--background` starts like a shortcut in the background. In the app, ⌘. stops a running script.

A different scripts folder can be set with `--root`, the environment variable `SCRIPTX_ICLOUD` or
in the app under Settings › Folder (which then also applies to `scriptx` in Terminal).

## Widgets on the desktop

1. `tools/build-mac.sh`, then start `/Applications/ScriptX.app` (registers the widget extension with macOS).
2. Right-click the desktop › “Edit Widgets …” › “ScriptX” › pick a size and drop it.
3. Edit the widget (right-click › “Edit Widget”): choose a script and optionally a parameter (`args.widgetParameter`).

The extension doesn't run scripts itself; it only reports which widgets are placed with which script.
ScriptX runs the scripts of placed widgets (`config.runsInWidget`, `config.widgetFamily`) when they are due (`refreshAfterDate`, otherwise every
15 minutes, at the earliest after 5 minutes) and stores the result in `~/Library/Application Support/ScriptX/Widgets/`.
ScriptX has to be running for this; otherwise the last state stays. Turn on “Open at Login” in the settings.
In the app, Script › Widget Preview shows a script's widget in every size.

## App

The “All Scripts” overview (⌘1) shows tiles: a click runs the script, the pencil opens the editor. Tiles can be dragged and grouped into sections
(right-click › “Move To”, toolbar “Arrange”); the arrangement is stored per folder in the settings (`ScriptLayout`).
Sections also appear in the sidebar; a click shows only their scripts. The search field is in the toolbar.
⌘2 opens the gallery, ⌘3 “Recently Deleted”.

In the editor, ⌘E shows or hides the code. It suggests the Scriptable API (as you type, otherwise ⌥Esc), searches with ⌘F and marks the line
of an error. ⌘S saves; ⌘R saves and runs, ⌘. stops. A dot on the tile means unsaved changes.
Script › Version History (⇧⌘Y) shows earlier versions, “Copy Bug Report…” collects details for a bug report.
If a script changes elsewhere (iPad, another editor), ScriptX reloads it; if there are unsaved changes here, it asks which version wins.
The Script menu also opens the script in VS Code (if installed) or the default app.

## macOS integration

- **Shortcuts**: action “Run Script” (app ScriptX). “Input” ends up in `args.shortcutParameter` (optionally parsed as JSON),
  “Files” in `args.fileURLs`; the result is `Script.setShortcutOutput(…)`. Without “Run in App”, `config.runsInApp` is `false` as in Scriptable.
- **Links**: `scriptx:///run/<name>?a=b` runs a script (`args.queryParameters`), `scriptx:///open/<name>` shows it.
- **Menu bar**: run and stop scripts (as a list or tiles). ScriptX keeps running without a window; ⌘0 or “Open ScriptX” brings it back.
- **Run Automatically…** (right-click a tile): a script as its own menu bar item or on a schedule – see [scripting.md](scripting.md).
- **Share/Import**: right-click › Share or Export, File › “Import Script…” (⇧⌘I), or drop a file on the Dock icon.
- **Settings** (⌘,): open at login (without a window), menu bar icon, system-wide keyboard shortcuts per script.
- **Notifications**: macOS asks for permission the first time. Clicking opens `openURL`, otherwise runs the script.

## AI

Scripts ask an AI with `new AI()` (ScriptX only); providers are Claude Code, Codex, Ollama and Apple Intelligence – no API keys.
`scriptx mcp` is an MCP server through which AI apps use tools, resources and prompts of scripts (`AITools`) and the built-in tools of the app (`BuiltinTool`, off by default); Settings › AI adds it to the Claude app.
Conversely, scripts use other MCP servers through `MCPClient` (`MCPClientHost`); only the user can add them there.
How scripts use this: [scripting.md](scripting.md). Design and decisions (German): [ki-plan.md](ki-plan.md).

## Tests

```sh
tools/test.sh
```

Core tests run with the `jsc` (JavaScriptCore) built into macOS, otherwise with `bun`; then the bundle test and the Swift tests
(`SCRIPTX_SKIP_SWIFT=1` skips them).

## Architecture

| Folder | Contents |
|---|---|
| `core/src` | platform-neutral JavaScript core (ES modules) |
| `core/tests` | core tests against the mock host |
| `hosts/test` | mock host |
| `hosts/mac` | Swift package: `ScriptXKit` (JSContext + host), `ScriptXWidgetKit` (widget tree, SwiftUI renderer, storage), `scriptx` (CLI) |
| `hosts/mac/ScriptX.xcodeproj` | app (`App/`) and widget extension (`Widget/`), Info.plist/entitlements in `Support/` |
| `editor` | editor page (CodeMirror 6, MIT), bundled with `tools/build-editor.sh` (Deno) |
| `tools` | `bundle.py` (core → one file), `build-mac.sh`, `test.sh` |
| `examples` | example scripts |

Code comments, internal docs and plans are in German.

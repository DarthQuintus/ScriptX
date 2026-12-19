<div align="center">

**English** · [Deutsch](README.de.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/bilder/symbol-hell.png">
  <img src="docs/bilder/symbol-dunkel.png" width="128" alt="ScriptX app icon">
</picture>

# ScriptX

**Your Scriptable scripts. Now on the Mac, too.**

[**⬇︎ Download ScriptX for Mac**](https://github.com/DarthQuintus/ScriptX/releases/latest)

macOS 14 or later · Apple silicon and Intel · English and German

</div>

![ScriptX with script tiles in custom sections](docs/bilder/app.png)

## What is ScriptX?

With [Scriptable](https://scriptable.app) ([App Store](https://apps.apple.com/app/scriptable/id1405459188)) you build your own widgets and
small apps in JavaScript on iPhone and iPad. Scriptable isn't available on the Mac. **ScriptX fills exactly that gap:** it reads the same
iCloud folder and runs the same scripts.

Write once, use everywhere: what you change on your iPad runs on your Mac a moment later, and vice versa.

## What do you get?

- 🧩 **Your own widgets on the desktop.** Weather, countdowns, calories: whatever your script draws becomes a real Mac widget on your desktop.
- ☁️ **Nothing to maintain twice.** ScriptX works directly with your Scriptable folder in iCloud Drive. No importing, no copying.
- ✏️ **Write on the big screen.** The built-in editor knows the Scriptable API and suggests it as you type.
- ⚡️ **Always at hand.** Run scripts by clicking a tile, from the menu bar, with a keyboard shortcut, from the Shortcuts app or via a `scriptx://` link.
- 🗂️ **Organized your way.** Drag tiles around like on your Home Screen and group them into sections you name yourself.
- ⏱️ **Run automatically.** Put a script in the menu bar as its own item, or run it on a schedule: every few minutes, daily, at launch or on wake.
- 🎨 **A gallery to browse.** Widgets and scripts from [awesome-scriptable](https://github.com/dersvenhesse/awesome-scriptable) and [scriptables.net](https://www.scriptables.net), with previews and search.
- 🤖 **AI in your scripts.** With a Claude subscription and Claude Code, or a ChatGPT account and Codex, your scripts can ask an AI – no API keys needed –
  or stay fully local with Ollama or Apple Intelligence (macOS 26 and later). The other way round, the Claude app can use tools your scripts offer (MCP) and – if you turn it on – read and run scripts and propose changes.
- 🛟 **Nothing gets lost.** Version history for every script, deleted scripts can be restored, and the console shows error lines and network requests.
- 📤 **Share.** Export scripts with their tile color and icon, or pass them on via the Share menu; the file also runs in Scriptable.

![Three widgets: the year in dots, the moon phase and a week overview](docs/bilder/widgets.png)

<div align="center"><sub>These widgets come as examples: <a href="examples/Jahr%20in%20Punkten.js">Year in dots</a>, <a href="examples/Mondphase.js">Moon phase</a>, <a href="examples/Widget-Beispiel.js">Widget example</a></sub></div>

## Install

**Tip:** If you also use your scripts on iPhone or iPad, we recommend the Scriptable folder in iCloud Drive: install Scriptable there, open it once,
done. ScriptX finds the folder by itself. Mac only? Then you don't need Scriptable and simply pick a folder of your own on first launch.

1. [Download ScriptX](https://github.com/DarthQuintus/ScriptX/releases/latest), open the ZIP file and drag **ScriptX** into your Applications folder.
2. Open ScriptX. The first time, macOS says it can't verify the app: click “Done”.
3. Open **System Settings › Privacy & Security**, scroll all the way down and choose “Open Anyway” for ScriptX.

The message appears because ScriptX isn't notarized by Apple, which would require a paid membership. If you'd rather check for yourself:
the full source code is right here and you can [build it yourself](docs/development.md).

**Updates:** **ScriptX › Check for Updates…** (or the settings) compares your version with the latest one here on GitHub and takes you
straight to the download. The new version simply replaces the old one in your Applications folder.

## Put a widget on your desktop

1. Right-click the desktop › **Edit Widgets …** › **ScriptX**.
2. Pick a size and drop the widget.
3. Right-click the widget › **Edit Widget** and choose your script.

ScriptX has to be running for widgets to update. The easiest way is to turn on “Open at Login” in the settings.

## Good to know

- **Permissions:** ScriptX only asks for calendars, reminders, contacts, location, photos or the microphone when a script actually uses them.
- **iPhone and iPad only:** taking photos with the camera. A script that tries gets a clear error message.
- **Scripts from elsewhere:** If another app or a website starts a script you've never run, or a script wants to use AI, ScriptX asks first.
- **Passwords and keys** in the keychain aren't synced. If a script is missing a key, ScriptX asks for it once; a helper script transfers all of them from your iPad (Settings › Keychain).
- **Sections and order** of the overview only apply on this Mac; Scriptable on your iPad stays as it is.
- **What's different from the iPad?** Help › “What’s Different on the Mac?” in the app.
- **Writing scripts for ScriptX:** What only works in ScriptX (AI, menu bar, schedules, widget buttons) and how a script uses it is explained in the
  [guide for script authors](docs/scripting.md).
- **Scriptable API reference:** [docs.scriptable.app](https://docs.scriptable.app). For VS Code, ScriptX can put matching type definitions into your scripts folder (Settings › Folder).

## For developers

Building, command line, tests and architecture: [docs/development.md](docs/development.md).

## License and privacy

ScriptX is licensed under the [Apache License 2.0](LICENSE). The editor uses CodeMirror and Lezer (MIT), see [third-party notices](THIRD-PARTY-NOTICES.md).
ScriptX collects no data; what it does load from the network is listed under [Privacy](docs/privacy.md).

---

<sub>ScriptX is an independent project and not affiliated with Scriptable. Thanks to Simon B. Støvring for the wonderful original.</sub>

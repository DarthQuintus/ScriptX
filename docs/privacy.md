# Privacy

**English** · [Deutsch](datenschutz.md)

ScriptX collects no data and has no server of its own. There are no usage statistics, no ads and no account.

## What ScriptX itself loads from the network

| When | Where | What |
|---|---|---|
| When you open the gallery, at most once a day | `raw.githubusercontent.com` (awesome-scriptable), `www.scriptables.de` | Lists of scripts and preview images. Only a normal web request is sent (IP address, device type). |
| Only when you choose “Check for Updates…” | `api.github.com` | The number of the latest ScriptX version. |

## What your scripts do

Scripts run with the same rights as in Scriptable: they can read and write files, send network requests to any address and, once macOS has
your permission, use calendars, contacts, location, photos and the microphone. What a script does with that is up to the script alone.
So only run scripts you trust, especially from the gallery or from websites.

ScriptX asks before another app, a website or a shortcut starts a script you have never run in ScriptX, and the first time you start a
script that was downloaded from the internet. You can reset this under Settings › Security.

In the app, scripts only load over encrypted connections (HTTPS); macOS blocks unencrypted addresses (HTTP) outside the local network. Under
Settings › Security › HTTP Exceptions you can allow individual domains. The list is empty at first. Others on the same network can read and
change such requests. ScriptX runs them with `/usr/bin/curl`; everything else stays blocked.

## AI

When a script uses the `AI` class, ScriptX starts the program of the provider chosen in Settings › AI, with your own sign-in:
`claude` (Claude Code, requests go to Anthropic) or `chatgpt` (Codex, requests go to OpenAI). With `ollama`, ScriptX only talks to the
Ollama service on your Mac (`http://127.0.0.1:11434`); with `apple`, it uses the model built into macOS. In both cases requests, images and
the conversation (kept in memory only) stay on your Mac. Otherwise the script's request and any images go to that company, under its terms
and privacy policy. ScriptX never sees your credentials and never uses API keys. Nothing happens unless the program is installed and signed in.
For Codex, ScriptX briefly stores images as files in `~/Library/Application Support/ScriptX/AI-Codex` and deletes them after the answer.
Before a script uses AI for the first time, ScriptX asks you, because requests count against your subscription. Allowed scripts are listed
under Settings › AI. When that page opens, ScriptX only checks on your Mac whether the programs are installed and signed in
(`claude auth status`, `codex login status`, and for Ollama the model list from the local service); only the “Test Request” button sends a short
fixed question (“Reply only with the word: OK”) to the provider.

**Tools for AI apps (MCP):** If a script offers tools, resources or prompts with `AITools`, ScriptX reaches them only through a socket on your Mac
(`~/Library/Application Support/ScriptX/MCP`, for your user only). ScriptX itself sends nothing to the internet. If you have added ScriptX
to an AI app (Settings › AI, e.g. the Claude app), the results go to that app and thus to its maker – only what the script offers this way.
If you turn on “Write scripts with AI” (off at first), the app also gets, depending on the switch, names and source code of your scripts (including keys
written in them), console output and widget pictures; scripts are only run and changed with your approval. A call starts ScriptX in the background if needed.
“Add to Claude” changes the file `~/Library/Application Support/Claude/claude_desktop_config.json` (backed up first as `….scriptx-backup`) and nothing else.

**MCP servers for scripts:** If you add your own MCP servers under Settings › AI (none at first), ScriptX starts these programs when a script you
allowed uses them or when you click “Check”. ScriptX only talks to the program on your Mac; what the server sends to the internet or downloads (`npx`,
for example, loads packages from npm) is up to the server. Name and command are stored in the settings, the values of environment variables in the
keychain (service “ScriptX MCP”); the server gets them at start, scripts do not.

## Where ScriptX stores data

- Your scripts: in the chosen folder, usually the Scriptable folder in iCloud Drive.
- Settings, tile colors, sections and order of the overview, widget states: `~/Library/Preferences` and `~/Library/Application Support/ScriptX`.
- Version history: `~/Library/Application Support/ScriptX/Versions` (on this Mac only).
- Values from `Keychain.set`: in the Mac's keychain (local, not in iCloud).
- Transfer from iPad: the helper script stores the keys encrypted (password, PBKDF2 and HMAC-SHA256) as `ScriptX-Schluessel.sxkeys`
  in the Scriptable folder in iCloud Drive. ScriptX deletes the file after reading it.

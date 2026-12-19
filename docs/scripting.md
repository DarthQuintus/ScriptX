# Writing scripts for ScriptX

**English** · [Deutsch](scripting.de.md) · Back to the [README](../README.md)

Your Scriptable scripts run in ScriptX as they are. This guide is about the things **only ScriptX** can do: AI, tools for AI apps,
the menu bar, schedules and buttons in widgets. For everything else, the [Scriptable documentation](https://docs.scriptable.app) applies.

Each section has a small example. Complete scripts are in the [examples](../examples) folder; if you chose your own folder on first launch
with “Add Examples”, they are already there.

## 1. Run in both apps: check where you are

Scriptable on iPhone and iPad doesn't know these extras. If a script should keep working there, check first:

```js
if (typeof ScriptX === "undefined") {
  // Scriptable on iPhone/iPad – do it the classic way
} else {
  console.log(`ScriptX ${ScriptX.version} on ${ScriptX.platform}`)
  if (ScriptX.supports("ai")) { /* … */ }
}
```

`ScriptX.supports(name)` tells you whether a feature is available, e.g. `"ai"`, `"tools"`, `"widgets"`, `"calendar"`, `"contacts"`.

## 2. Ask an AI

```js
const ai = new AI()                 // the provider chosen in Settings › AI
ai.instructions = "Answer briefly."  // rules for the whole conversation
try {
  const answer = await ai.ask("What is the capital of Australia?")
  console.log(answer)
  console.log(await ai.ask("And how many people live there?")) // follow-up in the same conversation
} catch (e) {
  console.error(`${e.code}: ${e.message}`)
}
```

**Before it works**, set up a provider once in **Settings › AI**. ScriptX shows what's missing and has a “Test Request” button.

| Provider | `new AI("…")` | What you need | Where your data goes |
|---|---|---|---|
| Claude | `"claude"` | Claude subscription, [Claude Code](https://claude.com/claude-code) installed and signed in | Anthropic |
| ChatGPT | `"chatgpt"` | ChatGPT account, [Codex](https://github.com/openai/codex) installed and signed in | OpenAI |
| Ollama | `"ollama"` | [Ollama](https://ollama.com) running with at least one model | stays on your Mac |
| Apple Intelligence | `"apple"` | macOS 26 or later, Apple Intelligence turned on | stays on your Mac |

ScriptX never uses API keys and never falls back to another provider by itself. The first time a script uses AI, ScriptX asks you whether it may;
allowed scripts are listed in Settings › AI.

**What you can use:**

| | |
|---|---|
| `ai.ask(prompt, images)` | Sends a question; resolves with the answer text. `images` is optional: an `Image` or `Data` (PNG/JPEG), or an array of them. Not with Apple Intelligence. |
| `ai.instructions` | Rules for the whole conversation (“Reply in German”, “Only output code”). |
| `ai.model` | e.g. `"sonnet"` or `"opus"` for Claude, a model name for Ollama; `null` = default. |
| `ai.onText = (newText, fullText) => …` | Called while the answer arrives, e.g. to show it live. |
| `ai.reset()` | Forget the conversation; the next `ask()` starts fresh. |
| `ai.cancel()` | Stops the running request; `ask()` then fails with `cancelled`. |
| `ai.limits` | After an answer: how much of your subscription is used, `{fiveHour, sevenDay}` with `{used (0–1), resetsAt}` – or `null` if unknown. |
| `await AI.providers()` | All providers with `available`, `reason` (what's missing), `preferred`, `models` and `tools`. |

**Errors** have a `code`: `login_required` (sign in to the provider's app), `limit_reached` (subscription limit reached, or the conversation
is too long for Apple Intelligence), `refused` (you didn't allow the script), `cancelled`, `invalid_params`.

**Let the AI call your functions** (only Apple Intelligence, see `examples/KI-Apple.js`):

```js
const ai = new AI("apple")
ai.tools = [{
  name: "add",
  description: "Adds two numbers.",
  parameters: { type: "object", properties: { a: { type: "number" }, b: { type: "number" } }, required: ["a", "b"] },
  run: ({ a, b }) => ({ sum: a + b }),   // may also be async; return text or an object
}]
console.log(await ai.ask("What is 1234 plus 4321?"))
```

The AI only gets the tools your script hands over – never access to files or commands on your Mac.

## 3. Offer tools to AI apps (MCP)

The other way round: while your script runs, an AI app such as the Claude app can call functions your script offers.
Set it up once under **Settings › AI › Tools for AI apps (MCP)** (“Add to Claude”). Full example: `examples/KI-Werkzeuge.js`.

```js
const notes = ["Buy milk"]
const tools = new AITools("Notes")
tools.add({ name: "read_notes", description: "Returns all notes.", run: () => notes })
tools.add({
  name: "add_note",
  description: "Adds a note.",
  parameters: { type: "object", properties: { text: { type: "string" } }, required: ["text"] },
  run: ({ text }) => { notes.push(text); return "Added." },
})
tools.open()   // the script keeps running until tools.close() or you stop it
```

Then ask in the Claude app, e.g. “What's in my ScriptX notes?”. Every call shows up in the script's console.
Tip: ask with an `Alert` before your tool changes anything.

**Hints, progress, cancelling:** `readOnly: true` (changes nothing) and `destructive: true` (may delete or overwrite something) help the AI app
decide whether to ask you first. For longer work, `run` gets a second parameter:

```js
tools.add({
  name: "load_all",
  readOnly: true,
  run: async (args, call) => {
    const texts = []
    for (let i = 0; i < urls.length; i++) {
      if (call.isCancelled) return                       // the AI app no longer wants the answer; also: call.onCancel(() => …)
      texts.push(await new Request(urls[i]).loadString())
      call.progress((i + 1) / urls.length, `${i + 1} loaded`)   // 0 to 1, text is optional
    }
    return texts
  },
})
```

ScriptX waits 5 minutes for an answer; every progress report extends that.

**Structured results:** with `returns` (a JSON schema with `type: "object"`) you describe what a tool returns. The AI app then gets the result
as data too, not only as text. `run` must return an object with all `required` fields:

```js
tools.add({
  name: "today",
  returns: { type: "object", properties: { kcal: { type: "number" } }, required: ["kcal"] },
  run: () => ({ kcal: 1850 }),
})
```

**Resources and prompts:** besides tools, a script can offer content to attach (resources) and ready-made requests (prompts):

```js
tools.addResource({
  name: "notes",
  title: "All notes",                  // shown in the menu
  description: "The current list",
  mimeType: "text/markdown",           // optional; text, Image, Data or an object (sent as JSON)
  read: () => notes.join("\n"),        // only runs when the AI app asks; may be async
})
tools.addPrompt({
  name: "week",
  title: "Plan my week",
  arguments: [{ name: "week", description: "e.g. week 52", required: true }],
  run: ({ week }) => `Plan ${week} with these notes:\n${notes.join("\n")}`,
})
```

- `run` of a prompt returns text or a list like `[{ role: "user", content: "…" }, { role: "assistant", content: "…" }]`. The values in its
  arguments are always text. `read(call)` and `run(args, call)` get the same second parameter `call` as tools.
- The Claude app only asks for resources and prompts when it starts. Start your script first and then Claude, or turn on **Offer tools on demand**.
- Claude app: both are in the **+** menu under the ScriptX connector; you attach a resource yourself. Claude Code: type `@` for resources (Claude can
  also read them on its own) and `/` for prompts, e.g. `/mcp__scriptx__week 52`. What Claude should fetch by itself is better off as a tool.
- ScriptX assigns the address of a resource: `script://<script>/<name>`. Remove with `removeResource(name)` and `removePrompt(name)`.

**On demand:** right-click the tile › **Run Automatically…** › **Offer tools on demand**. The AI app then always sees the tools, resources and prompts, and ScriptX starts
the script only when one is used (`config.runsForTools` is `true`). After 2 minutes without a call ScriptX closes the tools again, so keep
anything that should last in a file or the keychain. Call `open()` in this case too, and don't show windows at the start.

### Let the AI write scripts

Under **Settings › AI › Write scripts with AI** you can turn on tools that ScriptX itself provides. All are off at first:

| Switch | Tools | What you decide |
|---|---|---|
| Read scripts | `scriptx_list_scripts`, `scriptx_read_script`, `scriptx_api_reference` | – |
| Run scripts | `scriptx_run_script`, `scriptx_preview_widget`, `scriptx_read_console` | ScriptX asks the first time and after every change to the script |
| Propose changes | `scriptx_propose_script` | You see the changes line by line; nothing is saved until you choose “Accept” |

Then ask, for example: “Write me a widget with the next public holiday and check that it runs.” The previous version stays in the version history.
The AI app gets the source code of your scripts: keys belong in the keychain, not in the script.

## 4. Use tools of other MCP servers

Your script can also call tools itself: those of MCP servers you add under **Settings › AI › MCP servers for scripts**.
Enter a name, the command (from the server's instructions, e.g. `npx -y @modelcontextprotocol/server-github`) and any environment variables it needs.
“Check” starts the server and shows whether it answers. A script only knows the name; it cannot add servers.

```js
const github = new MCPClient("github")
const tools = await github.listTools()      // [{name, description, parameters, returns, readOnly, destructive}]
const r = await github.callTool("search_repositories", { query: "scriptable widget" })
console.log(r.text)                         // r.images: [Image], r.data: structured data or null
```

Resources (content) and prompts (ready-made requests) of a server work the same way:

```js
const files = await github.listResources()         // [{uri, name, title, description, mimeType}]
const file = await github.readResource(files[0].uri)
console.log(file.text)                              // file.images: [Image], file.contents: [{uri, mimeType, text, data}]
const prompts = await github.listPrompts()          // [{name, title, description, arguments}]
const p = await github.getPrompt("review", { pr: "12" })
console.log(p.text)                                 // p.messages: [{role, text, images}]; e.g. pass it to new AI().ask(p.text)
```

Some servers only name patterns such as `file:///{path}`: `listResourceTemplates()` returns them as `uriTemplate`; replace the placeholder yourself and
pass the address to `readResource`. If a server offers none of this, the lists are empty.

- Before the first use, ScriptX asks once per script and server, and again after the command changes. From then on the script may call all
  tools and read all resources and prompts of that server. Revoke it under **Settings › Security**.
- Errors carry `e.code`: `not_found` (server not added, or no resource at this address), `cancelled` (not allowed), `tool_error` (the tool reports an error, text in
  `e.message`), `host_error` (the server does not start or answer).
- A call fails when neither an answer nor progress arrives for 5 minutes. To follow long calls, pass
  `callTool(name, args, { onProgress: (p) => console.log(p.progress, p.total, p.message) })`; `total` and `message` can be `null`, and not every server reports progress.
- The server starts with the first call and ends with the run (earlier with `github.close()`). In a widget this means it starts anew on every refresh.
- `await MCPClient.servers()` lists the names you added; `ScriptX.supports("mcp")` tells whether this version can do it.
- Only servers that run as a program on your Mac (stdio) work, not addresses on the network. The values of the variables are in the keychain; scripts cannot read them.

## 5. Show a script in the menu bar

Right-click a tile › **Run Automatically…** › **Show in Menu Bar**. ScriptX then runs the script regularly and shows its result as an item
in the menu bar. Full example: `examples/Menueleiste.js`.

```js
if (typeof ScriptX !== "undefined" && config.runsInMenuBar) {
  if (args.menuBarAction === "reset") { /* the user chose “Reset” */ }
  ScriptX.setMenuBar({
    title: "21 °C",                   // text in the menu bar
    symbol: "thermometer",            // SF Symbol name (optional)
    items: [
      "Updated 10:15",                // plain line
      "-",                            // separator
      { title: "Reset", action: "reset", symbol: "arrow.counterclockwise" },
      { title: "Open website", url: "https://example.com" },
    ],
    refreshAfter: new Date(Date.now() + 15 * 60 * 1000), // next update (default: every 5 minutes)
  })
}
```

An item can also have `checked`, `disabled` and its own `items` (submenu). Choosing an item with `action` runs the script again with
`args.menuBarAction` set to that value. **No `setMenuBar`?** If the script sets a widget instead (`Script.setWidget`), ScriptX builds the menu bar
item from the widget: the first text becomes the title, the other texts and dates go into the menu. So most widget scripts work as they are.

## 6. Run on a schedule

Right-click a tile › **Run Automatically…** and add a schedule: every few minutes, daily at a set time (optionally on certain weekdays),
when ScriptX starts or when the Mac wakes up. The script can tell why it runs:

```js
if (config.runsOnSchedule) {
  console.log(`Started by: ${args.trigger}`)   // "interval", "daily", "launch" or "wake"
}
```

Schedules only run while ScriptX is running (turn on “Open at Login” in the settings). A missed interval is caught up once, a missed daily run isn't.
Setting up a menu bar item or schedule counts as trusting the script; ScriptX never asks from a timer.

## 7. Buttons, switches and progress in widgets

Desktop widgets in ScriptX can react to clicks. Clicking a button runs the script again as a widget with `args.widgetAction` set,
then shows the new result. These methods don't exist in Scriptable, so guard them:

```js
const w = new ListWidget()
let count = Keychain.contains("count") ? Number(Keychain.get("count")) : 0
if (args.widgetAction?.id === "plus") count++
Keychain.set("count", String(count))
w.addText(`Count: ${count}`)

if (typeof ScriptX !== "undefined") {
  w.addButton("+1", { id: "plus" })
  w.addToggle("Night mode", false, { id: "night" })   // args.widgetAction.isOn = the new state
  w.addRefreshButton("Refresh")                        // just runs the script again
  w.addProgress(65, { style: "linear", progressColor: Color.green() })  // 0–100; "circular" is the default
}
Script.setWidget(w)
```

A whole stack can be clickable, too: `stack.setAction("Description for VoiceOver", { id: "open" })`.
Buttons only work while ScriptX is running.

## 8. Good to know

- **Things that work differently on the Mac** (keychain, notifications, Shortcuts, dialogs): Help › “What’s Different on the Mac?” in the app.
- **Links to scripts:** `URLScheme.forRunningScript()` returns a `scriptx://` link. Existing `scriptable:///run/…` links are redirected to ScriptX.
- **Types for VS Code:** Settings › Folder puts type definitions for the whole API (including the ScriptX extras) into your scripts folder.
- **The editor** in ScriptX suggests all of these classes and methods as you type.

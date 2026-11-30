# RAMTach

A tachometer for your Mac's memory. Local AI models are the gas pedal: they push RAM toward
redline. RAMTach shows how hard you're revving and lets you ease off before your Mac stalls.

A small macOS app for keeping an eye on memory while you run local AI models. Everything stays
on your Mac: it only talks to `localhost` and makes no network requests to the outside world.

<img width="1629" height="961" alt="image" src="https://github.com/user-attachments/assets/884bf56c-9d8f-4d2b-9069-f83caf7df1b7" />



## What it does

**Menu bar.** Shows memory pressure and % of RAM in use. Click it to open the dashboard:
- A tach-style bar showing used memory: green while cruising, yellow as you approach redline, red
  past it. The local AI share is orange, and the red zone marks your auto-unload threshold.
- Loaded models in **Ollama** and **LM Studio**, each with an eject button. Unloading a model frees
  its RAM and clears its context (KV cache). The next prompt reloads it fresh.
- AI processes (Ollama, llama.cpp, LM Studio, MLX, Jan, GPT4All, ComfyUI, etc.) and the top other
  apps, with memory per app. Helper processes are grouped under their parent app.
- **Free memory now**: unloads every model and tells you how much was freed.
- **Quit** button on each app. Right-click for Force Quit. System processes are protected.
- **Purge disk cache…**: runs macOS `purge` (asks for your password). This mostly frees file
  cache, not app memory, so it's a last resort.

**Auto-guard (on by default).** When RAM goes over your threshold (default 90%) or macOS reports
*critical* memory pressure, RAMTach unloads AI models automatically and sends a notification.
This stops a big model from freezing your Mac.

**Desktop widget** (small / medium / large). Shows a tachometer dial (needle, redline zone, orange AI arc), the AI share, top apps, and an
**Unload AI** button that works right from the desktop.

**Live panel.** A small window that floats above your other windows and updates every 3 seconds.
Widgets only refresh every minute or so; the panel is live.

**Renamed from RAM Watch.** Bundle IDs and the App Group are unchanged, so an existing install
keeps its settings, widget and Launch at login. `scripts/install.sh` removes the old
`/Applications/RAM Watch.app`.

## Build it (about 5 minutes)

**Using an AI coding agent?** Ask it to "set up RAMTach". Claude Code picks up the
`setup-ramtach` skill automatically, and other agents are pointed to it by `AGENTS.md`.
To do it yourself in one step once Xcode is ready: `scripts/install.sh`.

You need a Mac with macOS 15 or newer and Xcode 16 or newer. A free Apple ID works for signing.

```bash
brew install xcodegen
git clone https://github.com/DamianAGarcia/RAMWatch.git
cd RAMWatch
# optional: copy project.yml to project.local.yml (git ignores it), put your Team ID and a
# unique bundle prefix in the copy, and generate from it so you never re-pick your Team:
#   xcodegen generate --spec project.local.yml
xcodegen generate
open RAMTach.xcodeproj
```

In Xcode:
1. Select the **RAMTach** project, then for **both** targets (RAMTach and RAMTachWidget) go to
   *Signing & Capabilities* and choose your Team.
2. Press **⌘R**. The tach icon appears in your menu bar.
3. To add the widget: right-click your desktop, choose **Edit Widgets**, search for "RAMTach",
   and drag it onto the desktop.
4. Optional: in the dashboard's Settings, turn on **Launch at login**.

If `xcodegen` or `xcodebuild` says it needs Xcode, point the command-line tools at it once:
`sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`.

The widget may show grey placeholders for a minute after the first launch from Xcode. If it
stays grey, remove it and add it again.

To keep a copy outside Xcode: *Product → Archive → Distribute App → Custom → Copy App*, then move
`RAMTach.app` to Applications.

### No Xcode? Menu bar app only

With just the Command Line Tools (`xcode-select --install`), `./build-cli.sh` builds the menu bar
app (without the widget) into `build/RAMTach.app`. Widgets need full Xcode and a signing team.

## Notes

- **Why the app isn't sandboxed:** reading other apps' memory isn't allowed from a sandbox. The
  widget *is* sandboxed and gets its data from the app through a shared App Group.
- **Accuracy:** per-app numbers are the "physical footprint", the same figure as Activity Monitor's
  Memory column. On Apple Silicon this includes GPU memory a model uses.
- **LM Studio:** model listing needs LM Studio's local server switched on (Developer tab).
  Unloading uses the `lms` CLI at `~/.lmstudio/bin/lms`. To install it, run
  `~/.lmstudio/bin/lms bootstrap` once.
- **Other tools:** if your AI tool isn't detected, add its process name under Settings → AI app
  names. Python-based tools (like MLX scripts) show up as `python3.x`, so add `python` if you want
  those counted.
- **Widget blank or says "Open RAMTach":** the menu bar app must be running. If it stays blank,
  check that both targets list the same App Group in *Signing & Capabilities*.

## Files

```
App/      Menu bar app: memory probe, Ollama/LM Studio control, dashboard UI
Shared/   Code used by both: snapshot model, tach palette and gauge, Ollama client, "Unload AI" intent
Widget/   WidgetKit desktop widget
project.yml  XcodeGen project definition
build-cli.sh Builds the menu bar app without Xcode
```

## License

MIT. See [LICENSE](LICENSE).

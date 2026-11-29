---
name: setup-ram-watch
description: Set up RAM Watch (macOS menu bar memory monitor + desktop widget for local AI models) on the user's Mac — prerequisites, signing, build, install to /Applications, widget, and troubleshooting. Use when the user asks to install, build, set up, update, or fix RAM Watch or its widget.
---

# Set up RAM Watch

Goal: `/Applications/RAM Watch.app` running, its desktop widget showing live numbers, and
Launch at login on. Most of it is automated by `scripts/install.sh`. Your job is to get the
prerequisites in place, run it, and walk the user through the few steps only they can do.

## Ground rules

- **Never type the user's passwords, Apple ID, or 2FA codes.** Steps that need them are
  marked *(user)*. Give the user the exact command or click path, then wait for them.
- Ask before installing software (Homebrew packages, Xcode) and before quitting apps.
- In zsh, `log` is a shell builtin. Always call `/usr/bin/log` for system logs.
- macOS privacy rules block reading `~/Library/Group Containers/…` from a terminal
  ("Operation not permitted"). That's normal. Check the logs instead (see Verify).

## 1. Check what's already there

Run these and note what's missing:

```bash
sw_vers -productVersion                 # needs macOS 15 or newer
xcodebuild -version                     # needs full Xcode, not just Command Line Tools
command -v xcodegen brew
security find-identity -v -p codesigning | grep "Apple Development"
```

## 2. Fill the gaps, in order

1. **Homebrew** missing → point the user to https://brew.sh *(user: needs their password)*.
2. **xcodegen** missing → `brew install xcodegen`.
3. **Xcode** missing → the user installs it from the Mac App Store and opens it once
   *(user)*. If `xcodebuild` still complains about "CommandLineTools", the user runs
   *(user: password)*:
   `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`
   If that says "invalid developer directory", Xcode isn't actually installed yet.
4. **No "Apple Development" certificate** → *(user)* Xcode → Settings → Accounts → **+** →
   Apple ID → sign in. Then select the account → **Manage Certificates → + → Apple
   Development**. A free Apple ID works.

If the user can't or won't install Xcode, offer the fallback: `./build-cli.sh` builds the
menu bar app only (no widget) with just the Command Line Tools, into `build/RAM Watch.app`.

## 3. Build and install

From the repo root:

```bash
scripts/install.sh            # detects the team ID; prefix defaults to com.<username>
```

Options: `--team ABCDE12345` if several teams are found, `--prefix com.something` for a
custom bundle ID prefix. The script writes `project.local.yml` (gitignored, holds the
user's IDs), builds Release, replaces `/Applications/RAM Watch.app`, makes sure macOS only
knows about the installed copy's widget, launches it, and verifies.

Exit codes: `0` all good · `2` missing prerequisite (message says which) · `3` build or
copy failed (errors printed, full log in `build/xcodebuild.log`) · `4` installed but not
fully verified (often just timing, so wait a minute and run the Verify checks).

The script quits any running RAM Watch first. That's expected.

## 4. Steps for the user

- **Add the widget** *(user)*: right-click the desktop → **Edit Widgets** → search
  "RAM Watch" → drag a size onto the desktop.
- **Launch at login** *(user)*: menu bar icon (chip + %) → **Settings** → **Launch at login**.
- Optional: macOS may ask to allow notifications. Allowing lets auto-guard report when it
  unloads models.

## Verify

```bash
pgrep -fl "RAM Watch.app/Contents/MacOS"            # exactly one, from /Applications
pluginkit -m -v -i <prefix>.ramwatch.widget          # path should be /Applications/…
/usr/bin/log show --last 2m --info --style compact --predicate 'subsystem == "ramwatch"'
```

`save ok to '<TEAM>.<prefix>.ramwatch'` means the app is feeding the widget. Errors from
`SharedStore` say whether saving or loading failed. You can't screenshot the screen
without Screen Recording permission, so ask the user what the widget shows.

## Troubleshooting

| Symptom | Cause → fix |
|---|---|
| Widget shows grey placeholder bars | It loaded before the app saved data, and refreshes got throttled. Check the `save ok` log. If it's there, have the user remove and re-add the widget. |
| Widget says "Open RAM Watch" | No data for 10+ minutes: the app isn't running. Launch it and turn on Launch at login. |
| Widget missing from Edit Widgets | `pluginkit` shows nothing or a build-folder path. Rerun `scripts/install.sh`. As a last resort, `killall chronod NotificationCenter` (they restart on their own). |
| Two menu bar icons | A copy started from Xcode (⌘R) is also running. Have the user press Stop in Xcode. A copy paused in Xcode's debugger ignores `kill`. |
| Signing errors in the build log | No certificate or wrong team: redo step 2.4, or pass `--team`. |
| App ID already taken | Someone else registered that bundle ID. Rerun with `--prefix com.<something unique>`. |
| Widget data mismatch after using `build-cli.sh` | The CLI build has no app group and no widget. Use `scripts/install.sh` for the widget. |
| Ollama models not listed | Ollama must be running on 127.0.0.1:11434 (`curl -s 127.0.0.1:11434/api/ps`). |
| LM Studio models not listed / can't unload | Its local server must be on (Developer tab, port 1234), and the `lms` CLI installed: `~/.lmstudio/bin/lms bootstrap`. |

## Updating later

`git pull` then `scripts/install.sh` again. Settings live in the app's preferences and
survive reinstalls.

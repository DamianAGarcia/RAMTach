#!/bin/zsh
# Builds RAMTach (app + desktop widget), installs it to /Applications and launches it.
#
#   scripts/install.sh [--team TEAMID] [--prefix com.yourname]
#
# Needs: full Xcode (selected with xcode-select), xcodegen, and an Apple ID signed in to
# Xcode with an "Apple Development" certificate. The script never asks for passwords.
# Exit codes: 0 ok, 2 missing prerequisite, 3 build failed, 4 installed but not verified.
set -uo pipefail
cd "${0:A:h}/.."

TEAM=""
PREFIX=""
while (( $# )); do
  case "$1" in
    --team) TEAM="$2"; shift 2 ;;
    --prefix) PREFIX="$2"; shift 2 ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

say()  { print -- "==> $*"; }
fail() { print -u2 -- "ERROR: $1"; exit "${2:-2}"; }

# --- Prerequisites ----------------------------------------------------------------------
xcodebuild -version >/dev/null 2>&1 || fail "Full Xcode isn't installed or selected.
  Install Xcode from the App Store, open it once, then run:
  sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
command -v xcodegen >/dev/null || fail "xcodegen is missing. Install it with: brew install xcodegen"

if [[ -z "$TEAM" ]]; then
  # The team ID is the OU field of each "Apple Development" certificate in the keychain.
  # awk hands each certificate to openssl separately (openssl only reads the first one).
  teams=(${(u)${(f)"$(security find-certificate -a -c "Apple Development" -p 2>/dev/null \
    | awk -v cmd="openssl x509 -noout -subject" \
        '/BEGIN CERT/{buf=""} {buf=buf $0 "\n"} /END CERT/{printf "%s", buf | cmd; close(cmd)}' 2>/dev/null \
    | grep -o 'OU *= *[A-Z0-9]\{10\}' | sed 's/.*= *//')"}})
  case ${#teams} in
    0) fail "No Apple Development certificate found. In Xcode: Settings > Accounts, sign in
  with an Apple ID, select it, Manage Certificates > + > Apple Development. Then rerun." ;;
    1) TEAM="${teams[1]}" ;;
    *) fail "Several signing teams found (${teams[*]}). Rerun with --team <one of them>." ;;
  esac
fi
TEAM_RE="^[A-Z0-9]{10}\$"   # regexes live in variables: zsh mangles inline backslashes
[[ "$TEAM" =~ $TEAM_RE ]] || fail "Team ID '$TEAM' doesn't look like a 10-character Apple team ID."

if [[ -z "$PREFIX" ]]; then
  PREFIX="com.$(id -un | tr -cd 'a-zA-Z0-9' | tr 'A-Z' 'a-z')"
fi
PREFIX_RE="^[a-zA-Z0-9-]+([.][a-zA-Z0-9-]+)+\$"
[[ "$PREFIX" =~ $PREFIX_RE ]] || fail "Prefix '$PREFIX' should look like com.yourname."
say "Team $TEAM, bundle prefix $PREFIX"

# --- Project with this user's IDs (git ignores project.local.yml) -----------------------
sed -e "s/com\.yourname/$PREFIX/g" \
    -e "s/DEVELOPMENT_TEAM: \"\".*/DEVELOPMENT_TEAM: \"$TEAM\"/" \
    project.yml > project.local.yml
xcodegen generate --spec project.local.yml >/dev/null || fail "xcodegen failed." 3

# --- Build ------------------------------------------------------------------------------
say "Building (this takes a minute)…"
LOG="build/xcodebuild.log"; mkdir -p build
if ! xcodebuild -project RAMTach.xcodeproj -scheme RAMTach -configuration Release \
      -derivedDataPath build/dd -allowProvisioningUpdates build >"$LOG" 2>&1; then
  grep -E "error:" "$LOG" | head -15 >&2
  fail "Build failed. Full log: $LOG" 3
fi
BUILT="$PWD/build/dd/Build/Products/Release/RAMTach.app"

# --- Install ----------------------------------------------------------------------------
DEST="/Applications/RAMTach.app"
OLD="/Applications/RAM Watch.app"   # the app's name before it became RAMTach
LSR=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
say "Installing to $DEST"
pkill -f "RAMTach.app/Contents/MacOS/RAMTach" 2>/dev/null
pkill -f "RAM Watch.app/Contents/MacOS/RAM Watch" 2>/dev/null
pkill -f "RAMTachWidget.appex" 2>/dev/null
pkill -f "RAMWatchWidget.appex" 2>/dev/null
sleep 1
# Same bundle ID as RAMTach: remove the old copy so macOS has only one app and one widget.
if [[ -d "$OLD" ]]; then
  "$LSR" -u "$OLD" >/dev/null 2>&1
  rm -rf "$OLD" && say "Removed the old $OLD"
fi
rm -rf "$DEST" && ditto "$BUILT" "$DEST" || fail "Couldn't copy the app to /Applications." 3
# Only the installed copy should provide the widget, or macOS may pick a build-folder copy.
"$LSR" -u "$BUILT" >/dev/null 2>&1
"$LSR" -f "$DEST"
open "$DEST"

# --- Verify -----------------------------------------------------------------------------
sleep 6
ok=1
pgrep -f "$DEST/Contents/MacOS/RAMTach" >/dev/null && say "App is running." || { print -u2 "App isn't running."; ok=0; }
pluginkit -m -v -i "$PREFIX.ramwatch.widget" 2>/dev/null | grep -q "/Applications/RAMTach.app" \
  && say "Widget is registered." || { print -u2 "Widget isn't registered yet."; ok=0; }
# Use /usr/bin/log: zsh has a builtin called `log`.
/usr/bin/log show --last 1m --info --style compact --predicate 'subsystem == "ramwatch"' 2>/dev/null \
  | grep -q "save ok" && say "App is sharing data with the widget." \
  || { print -u2 "No widget data saved yet (check again in a minute)."; ok=0; }

(( ok )) || exit 4
say "Done. Add the widget: right-click the desktop > Edit Widgets > search \"RAMTach\"."

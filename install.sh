#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

name='AI Command Center.app'
src="Build/$name"
apps="${COMMAND_CENTER_APPLICATIONS_DIR:-$HOME/Applications}"
installed="$apps/$name"
workspace="$HOME/Library/Application Support/AI Command Center/workspace.json"

[[ -x "$src/Contents/MacOS/Buro" ]] || { echo 'Build the application first with ./build.sh' >&2; exit 1; }
/usr/bin/codesign --verify --strict "$src"
version=$(/usr/bin/plutil -extract CFBundleShortVersionString raw "$src/Contents/Info.plist")

app_process() {
    /usr/bin/osascript -l JavaScript - "$1" "$installed" <<'JXA'
ObjC.import("AppKit");
function run([action, destination]) {
    const apps = $.NSRunningApplication.runningApplicationsWithBundleIdentifier("app.aicommandcenter.desktop");
    const pids = [];
    for (let i = 0; i < apps.count; i++) {
        const app = apps.objectAtIndex(i);
        if (action === "quit") {
            app.terminate;
        } else if (action === "list" ||
                   (app.finishedLaunching && ObjC.unwrap(app.executableURL.path).normalize() ===
                    (destination + "/Contents/MacOS/Buro").normalize())) {
            pids.push(app.processIdentifier);
        }
    }
    return pids.join(" ");
}
JXA
}

installed_process() {
    local pids pid inode
    pids=$(app_process started) || return 1
    inode=$(/usr/bin/stat -f '%i' "$installed/Contents/MacOS/Buro") || return 1
    for pid in $pids; do
        if /usr/sbin/lsof -a -p "$pid" -d txt -Fi |
           /usr/bin/awk -v inode="i$inode" '$0 == inode { found = 1 } END { exit !found }'; then
            printf '%s\n' "$pid"
        fi
    done
}

active_runs() {
    /usr/bin/python3 - "$workspace" <<'PY'
import json
import sqlite3
import sys
from pathlib import Path

legacy = Path(sys.argv[1])
database = legacy.with_name("workspace.sqlite3")
if database.is_file():
    with sqlite3.connect(database.as_uri() + "?mode=ro", uri=True) as db:
        configured = db.execute("SELECT 1 FROM sqlite_master WHERE name = 'configuration'").fetchone()
        if configured and db.execute("SELECT 1 FROM configuration WHERE id = 1").fetchone():
            print(db.execute("SELECT count(*) FROM tasks WHERE running = 1 AND archived_at IS NULL").fetchone()[0])
            sys.exit(0)
try:
    board = json.loads(legacy.read_text())
except FileNotFoundError:
    print(0)
else:
    print(sum(card.get("running") is True for card in board["cards"]))
PY
}

mkdir -p "$apps"
legacy="$apps/Командный центр.app"
if [[ -d "$legacy" ]]; then
    echo "A legacy copy remains in $apps." >&2
fi
staging=$(mktemp -d "$apps/.buro-update.XXXXXX")
candidate="$staging/$name"
previous="$staging/previous.app"
lock="$apps/.buro-install.lock"
owns_lock=false
cleanup() {
    if [[ -d "$previous" ]]; then
        echo "Previous version saved at $previous" >&2
    else
        rm -rf "$staging"
    fi
    if $owns_lock; then rmdir "$lock"; fi
}
trap cleanup EXIT
trap 'exit 143' TERM
if ! mkdir "$lock"; then
    echo 'An update is already running.' >&2
    exit 1
fi
owns_lock=true

if [[ -d "$installed" ]] && diff -qr "$src" "$installed" >/dev/null; then
    started=$(installed_process)
    if [[ -n "$started" ]]; then
        echo "AI - Command Center $version is already installed and running (PID $started)."
        exit 0
    fi
fi

/usr/bin/ditto "$src" "$candidate"
/usr/bin/codesign --verify --strict "$candidate"
diff -qr "$src" "$candidate"
echo "Build $version staged at $candidate"

pid=$(app_process list)
if [[ -n "$pid" ]]; then
    active=$(active_runs)
    if (( active > 0 )); then
        echo 'Waiting for active tasks to finish and save their results.'
        while (( active > 0 )); do
            sleep 3
            pid=$(app_process list)
            [[ -n "$pid" ]] || break
            active=$(active_runs)
        done
    fi
fi

if [[ -n "$pid" ]]; then
    app_process quit >/dev/null
    for (( attempt=0; attempt<30; attempt++ )); do
        running=$(app_process list)
        [[ -n "$running" ]] || break
        sleep 1
    done
    if [[ -n "$running" ]]; then
        echo 'The application is still running. Update stopped.' >&2
        exit 1
    fi
fi

restore_previous() {
    [[ -d "$previous" ]] || return 1
    local running
    running=$(app_process list) || return 1
    [[ -z "$running" ]] || return 1
    if [[ -d "$installed" ]]; then mv "$installed" "$candidate" || return 1; fi
    mv "$previous" "$installed" || return 1
    /usr/bin/open "$installed" || return 1
    echo 'The previous version was restored and opened.' >&2
}

if [[ -e "$installed" ]]; then mv "$installed" "$previous"; fi
if ! mv "$candidate" "$installed" || ! /usr/bin/codesign --verify --strict "$installed" ||
   ! /usr/bin/open "$installed"; then
    restore_previous || true
    exit 1
fi
for (( attempt=0; attempt<30; attempt++ )); do
    started=$(installed_process)
    if [[ -n "$started" ]]; then
        echo "AI - Command Center $version installed and running (PID $started)."
        exit 0
    fi
    sleep 1
done
echo 'The installed application did not start within 30 seconds.' >&2
restore_previous || true
exit 1

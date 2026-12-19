#!/usr/bin/env bash
# Opens Tacit's Settings: `open.sh [page]` shows a page (a key of services/SettingsCatalog.qml),
# `open.sh --toggle` closes it when it has the focus and otherwise opens it.
# One window only: a running Settings is turned to the page and brought forward, and -n stops a
# second start from making a second window.
app=$(readlink -f "${0%/*}/../../tacit-settings.qml")
page="${1:-}"
ipc_bin="${TACIT_BIN:-$HOME/.local/bin}/tacit-ipc"
use_fast_ipc=0
if [ -x "$ipc_bin" ] && [ -n "${XDG_RUNTIME_DIR:-}" ] && [ -d "$XDG_RUNTIME_DIR/quickshell/by-path" ]; then
    use_fast_ipc=1
fi

ipc_call() {
    if [ "$use_fast_ipc" = 1 ]; then
        "$ipc_bin" -p "$app" ipc call "$@"
    else
        qs -p "$app" ipc call "$@"
    fi
}

if [ "$page" = "--toggle" ]; then
    if hyprctl activewindow -j 2>/dev/null | grep -q '"class": "settings"'; then
        if [ "$use_fast_ipc" = 1 ]; then
            exec "$ipc_bin" -p "$app" ipc call settingsApp close
        fi
        exec qs -p "$app" ipc call settingsApp close
    fi
    page=""
fi

if ipc_call settingsApp page "$page" >/dev/null 2>&1; then
    hyprctl dispatch 'hl.dsp.focus({ window = "class:settings" })' >/dev/null 2>&1
else
    out=$(TACIT_SETTINGS_PAGE="$page" qs -n -d -p "$app" 2>&1)
    # When qs -n -d launched a fresh instance ("Launching config:"), it already holds
    # TACIT_SETTINGS_PAGE=$page — exit immediately instead of polling and contending with startup.
    case "$out" in
        *"Launching config:"*) exit 0 ;;
    esac
    # A Settings still starting (opened a moment ago) holds the instance but does not answer yet, so -n started
    # nothing and the page would be lost: ask it again until it answers. One this started has it already.
    [ -n "$page" ] || exit 0
    if [ "$use_fast_ipc" = 1 ]; then
        "$ipc_bin" -p "$app" --wait-ms 1500 ipc call settingsApp page "$page" >/dev/null 2>&1 && exit 0
    fi
    for _ in $(seq 40); do
        qs -p "$app" ipc call settingsApp page "$page" >/dev/null 2>&1 && exit 0
        sleep 0.025
    done
fi

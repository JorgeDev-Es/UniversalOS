import QtQuick
import Quickshell.Io

// Asynchronous persisted text file helper (never stalls the GUI thread with blockLoading: true).
// Callers bind to `text` (initialized to `fallback` until loaded) and call `save(value)` to persist.
Item {
    id: state

    property string path: ""
    property string fallback: ""
    property int debounceMs: 180
    property string text: fallback
    property bool loaded: false
    property string _pending: ""
    property bool _hasPending: false

    signal ready(string value)

    function save(value) {
        const s = String(value ?? "");
        state.text = s;
        state._pending = s;
        state._hasPending = true;
        if (state.debounceMs <= 0) flush();
        else writeTimer.restart();
    }

    function flush() {
        writeTimer.stop();
        if (!state._hasPending || !state.path.length) return;
        state._hasPending = false;
        fv.setText(state._pending);
    }

    Component.onDestruction: flush()

    Timer {
        id: writeTimer
        interval: Math.max(16, state.debounceMs)
        repeat: false
        onTriggered: state.flush()
    }

    FileView {
        id: fv
        path: state.path
        blockLoading: false
        printErrors: false
        onLoaded: {
            if (!state._hasPending) {
                const raw = fv.text();
                state.text = raw !== undefined && raw !== null ? raw : state.fallback;
            }
            state.loaded = true;
            state.ready(state.text);
        }
        onLoadFailed: {
            if (!state._hasPending) state.text = state.fallback;
            state.loaded = true;
            state.ready(state.text);
        }
    }
}

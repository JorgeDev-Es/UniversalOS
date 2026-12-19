import QtQuick

// LIFO docked Stage history preserving underlying task/form/quiz state across Peek pushes.
QtObject {
    id: stack

    property var entries: []

    readonly property int depth: entries ? entries.length : 0
    readonly property bool canGoBack: depth > 1
    readonly property bool open: depth > 0
    readonly property var current: depth > 0 ? entries[depth - 1] : null

    signal stackChanged()

    function _normalize(entry) {
        const e = entry || {};
        return {
            kind: String(e.kind ?? ""),
            title: String(e.title ?? ""),
            subtitle: String(e.subtitle ?? ""),
            props: e.props && typeof e.props === "object" ? e.props : ({}),
            yourTurnEdge: Boolean(e.yourTurnEdge ?? (e.props && e.props.yourTurnEdge) ?? false)
        };
    }

    function push(entry) {
        const next = (entries || []).slice();
        next.push(_normalize(entry));
        entries = next;
        stackChanged();
        return entries.length;
    }

    function replace(entry) {
        const norm = _normalize(entry);
        const next = (entries || []).slice();
        if (next.length === 0)
            next.push(norm);
        else
            next[next.length - 1] = norm;
        entries = next;
        stackChanged();
        return entries.length;
    }

    function pop() {
        if (!entries || entries.length === 0)
            return null;
        const next = entries.slice();
        const popped = next.pop();
        entries = next;
        stackChanged();
        return popped;
    }

    function clear() {
        if (!entries || entries.length === 0)
            return;
        entries = [];
        stackChanged();
    }
}

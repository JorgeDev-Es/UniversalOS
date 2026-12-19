import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Io

// Live NDJSON Role::Shell/Assistant client for $PRAXIS_SOCK / $XDG_RUNTIME_DIR/praxisd.sock.
// Matches Host.qml's `{ connected, request(obj, cb), pushed(ev) }` contract, with exponential
// backoff reconnect paused while hidden, role-downgrade only on explicit not_allowed, and 15s RPC timeout sweep.
Item {
    id: client

    property string clientName: "praxis-assistant"
    property string role: "shell"
    property string _effectiveRole: "shell"
    property bool autoWatch: true
    property bool active: true
    readonly property bool _windowVisible: client.Window.window ? client.Window.window.visible : true
    readonly property bool canReconnect: client.active && client.visible && client._windowVisible
    readonly property string socketPath: {
        const explicit = String(Quickshell.env("PRAXIS_SOCK") ?? "").trim();
        if (explicit.length > 0) return explicit;
        const xdg = String(Quickshell.env("XDG_RUNTIME_DIR") ?? "").trim();
        return xdg.length > 0 ? `${xdg}/praxisd.sock` : "";
    }
    readonly property bool connected: link ? link.connected : false
    property bool _helloSent: false
    property bool greeted: false
    property var callbacks: ({})
    property int _pendingCount: 0
    property int _reconnectAttempt: 0
    property bool _roleRejectedOnce: false
    property bool _fastRoleRetryPending: false
    readonly property var _backoffMs: [1500, 5000, 15000, 30000]
    property int nextTag: 1
    property int gen: 0
    property var link: null

    Component.onCompleted: {
        _effectiveRole = role;
        if (!client.connected && client.canReconnect && client.socketPath.length > 0)
            client._scheduleReconnect(1500);
    }

    onRoleChanged: {
        _effectiveRole = role;
        _roleRejectedOnce = false;
        _fastRoleRetryPending = false;
    }

    onCanReconnectChanged: {
        if (!client.canReconnect) {
            client._fastRoleRetryPending = false;
            reconnectTimer.stop();
        } else {
            if (client._pendingCount > 0)
                client._sweepTimeouts();
            if (!client.connected && client.socketPath.length > 0) {
                client._reconnectAttempt = 0;
                client._effectiveRole = client.role;
                client._roleRejectedOnce = false;
                client._fastRoleRetryPending = false;
                client._scheduleReconnect(50);
            }
        }
    }

    signal pushed(var ev)
    signal ready()

    function _nextBackoffMs() {
        const idx = Math.min(Math.max(0, client._reconnectAttempt), client._backoffMs.length - 1);
        return client._backoffMs[idx];
    }

    function _scheduleReconnect(explicitMs) {
        if (!client.canReconnect || client.connected || client.socketPath.length === 0) {
            reconnectTimer.stop();
            return;
        }
        reconnectTimer.interval = (explicitMs !== undefined && explicitMs >= 0) ? explicitMs : client._nextBackoffMs();
        reconnectTimer.restart();
    }

    function _writeObj(obj) {
        if (!client.link || !client.link.connected) return false;
        client.link.write(JSON.stringify(obj) + "\n");
        client.link.flush();
        return true;
    }

    function _timeoutForOp(opName) {
        const op = String(opName ?? "");
        if (op === "studio_generate")
            return 90000;
        return 15000;
    }

    function _registerCallback(tag, cb, opName) {
        if (!cb) return;
        const existed = Object.prototype.hasOwnProperty.call(client.callbacks, tag);
        client.callbacks[tag] = {
            cb: cb,
            ts: Date.now(),
            op: String(opName ?? ""),
            timeoutMs: client._timeoutForOp(opName)
        };
        if (!existed)
            client._pendingCount = client._pendingCount + 1;
    }

    function _takeCallback(tag) {
        if (!Object.prototype.hasOwnProperty.call(client.callbacks, tag))
            return null;
        const entry = client.callbacks[tag];
        delete client.callbacks[tag];
        client._pendingCount = Math.max(0, client._pendingCount - 1);
        return entry;
    }

    function request(obj, cb) {
        if (!client.connected) {
            if (cb) cb({ ev: "error", code: "disconnected", message: "Reconnecting to Assistant…" });
            return "";
        }
        const tag = "px_" + (client.nextTag++);
        const payload = Object.assign({}, obj, { tag: tag });
        if (cb) client._registerCallback(tag, cb, obj?.op);
        client._writeObj(payload);
        return tag;
    }

    function send(obj) {
        return client._writeObj(obj);
    }

    function _failPending() {
        const pending = client.callbacks;
        client.callbacks = ({});
        client._pendingCount = 0;
        for (const t in pending) {
            const entry = pending[t];
            const fn = typeof entry === "function" ? entry : (entry && typeof entry.cb === "function" ? entry.cb : null);
            if (fn)
                fn({ ev: "error", code: "disconnected", message: "Reconnecting to Assistant…" });
        }
    }

    function _sweepTimeouts() {
        const now = Date.now();
        const expired = [];
        for (const t in client.callbacks) {
            const entry = client.callbacks[t];
            if (!entry || typeof entry !== "object") continue;
            const limit = Number(entry.timeoutMs || 15000);
            if (limit > 0 && (now - Number(entry.ts || 0)) >= limit)
                expired.push(t);
        }
        for (let i = 0; i < expired.length; i++) {
            const entry = client._takeCallback(expired[i]);
            if (entry && typeof entry.cb === "function")
                entry.cb({ ev: "error", code: "timeout", message: "Assistant took too long to respond.", timeout: true });
        }
    }

    function _receive(line) {
        let m;
        try { m = JSON.parse(line); } catch (e) { return; }
        if (!m || typeof m !== "object") return;

        if (m.tag !== undefined && Object.prototype.hasOwnProperty.call(client.callbacks, m.tag)) {
            const entry = client._takeCallback(m.tag);
            const fn = typeof entry === "function" ? entry : (entry && typeof entry.cb === "function" ? entry.cb : null);
            if (fn) fn(m);
            return;
        }
        if (m.ev === "hello" && !client.greeted) {
            client.greeted = true;
            client._reconnectAttempt = 0;
            client._roleRejectedOnce = false;
            reconnectTimer.stop();
            if (client.autoWatch) {
                client._writeObj({ op: "watch", topics: ["asks", "tasks", "offers", "leases", "lenses"], tag: "px_watch" });
            }
            client.ready();
            return;
        }
        client.pushed(m);
    }

    Instantiator {
        model: client.socketPath.length > 0 ? [client.gen] : []
        onObjectAdded: (index, object) => client.link = object
        onObjectRemoved: (index, object) => { if (client.link === object) client.link = null; }
        delegate: Socket {
            id: sock
            path: client.socketPath
            connected: true
            function _sendHello() {
                if (client._helloSent) return;
                client._helloSent = true;
                client.link = sock;
                client.greeted = false;
                const wantedRole = client._effectiveRole || client.role || "client";
                client._registerCallback("px_hello", r => {
                    if (r && r.ev === "hello") {
                        client.greeted = true;
                        client._reconnectAttempt = 0;
                        client._roleRejectedOnce = false;
                        client._fastRoleRetryPending = false;
                        reconnectTimer.stop();
                        if (client.autoWatch) {
                            sock.write(JSON.stringify({ op: "watch", topics: ["asks", "tasks", "offers", "leases", "lenses"], tag: "px_watch" }) + "\n");
                            sock.flush();
                        }
                        client.ready();
                    } else if (r && r.ev === "error") {
                        const code = String(r.code ?? "").trim().toLowerCase();
                        const msg = String(r.message ?? "").trim().toLowerCase();
                        const explicitNotAllowed = code === "not_allowed"
                            || code === "role_not_allowed"
                            || code === "unknown_role"
                            || msg.indexOf("not_allowed") >= 0
                            || msg.indexOf("not allowed") >= 0;
                        if (explicitNotAllowed && wantedRole === "shell") {
                            // Another desktop shell process explicitly holds Role::Shell; fall back to Role::Assistant.
                            client._effectiveRole = "assistant";
                            client._roleRejectedOnce = true;
                            client._fastRoleRetryPending = true;
                            sock.connected = false;
                            if (client._fastRoleRetryPending && !client.connected) {
                                client._fastRoleRetryPending = false;
                                client._scheduleReconnect(80);
                            }
                        } else if (explicitNotAllowed && wantedRole === "assistant") {
                            // Older praxisd explicitly rejected Role::Assistant; fall back to Role::Client.
                            client._effectiveRole = "client";
                            client._roleRejectedOnce = true;
                            client._fastRoleRetryPending = true;
                            sock.connected = false;
                            if (client._fastRoleRetryPending && !client.connected) {
                                client._fastRoleRetryPending = false;
                                client._scheduleReconnect(80);
                            }
                        } else {
                            // Transient error: keep desired role and retry with backoff.
                            client._scheduleReconnect();
                        }
                    }
                }, "hello");
                sock.write(JSON.stringify({
                    op: "hello",
                    proto: 1,
                    role: wantedRole,
                    name: client.clientName,
                    tag: "px_hello"
                }) + "\n");
                sock.flush();
            }
            Component.onCompleted: {
                client.link = sock;
                if (sock.connected && !client._helloSent)
                    sock._sendHello();
            }
            onConnectedChanged: {
                if (connected) {
                    reconnectTimer.stop();
                    sock._sendHello();
                } else {
                    const wasGreeted = client.greeted;
                    client._helloSent = false;
                    client.greeted = false;
                    client._failPending();
                    // Never permanently downgrade role on transient disconnect; retry preferred role on clean reconnect.
                    if (wasGreeted || !client._roleRejectedOnce) {
                        client._effectiveRole = client.role;
                        client._roleRejectedOnce = false;
                    }
                    if (wasGreeted)
                        client._reconnectAttempt = 0;
                    if (client._fastRoleRetryPending) {
                        client._fastRoleRetryPending = false;
                        client._scheduleReconnect(80);
                    } else {
                        client._scheduleReconnect();
                    }
                }
            }
            parser: SplitParser {
                onRead: line => client._receive(line)
            }
        }
    }

    Timer {
        id: reconnectTimer
        interval: 1500
        repeat: false
        onTriggered: {
            if (client.connected || !client.canReconnect || client.socketPath.length === 0)
                return;
            client._reconnectAttempt = Math.min(client._reconnectAttempt + 1, client._backoffMs.length - 1);
            client.gen++;
            // Re-arm with next backoff step in case rebuilt Socket refuses immediately without toggling connected.
            client._scheduleReconnect();
        }
    }

    Timer {
        id: timeoutSweep
        interval: 2000
        repeat: true
        running: (client.Window.window?.visible ?? true) && client._pendingCount > 0
        onTriggered: client._sweepTimeouts()
    }
}

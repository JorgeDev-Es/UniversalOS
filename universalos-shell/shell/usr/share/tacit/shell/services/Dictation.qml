pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs
import qs.services
import qs.modules.common

/**
 * Flow: dictation for the whole desktop, the shell's half. (Named Dictation: QtQuick already has
 * a Flow type, and a singleton called Flow shadows it in every file that uses the layout.) $TACIT_BIN/flowd (or ~/.local/bin/flowd) does the hearing
 * (Gemini 3.5 Transcribe Live, streaming while you speak) and the typing; this holds the key
 * and shows it in the notch.
 *
 * Tap the key to start and tap again to write it where your cursor is; or hold it while you
 * speak and let go. (The Copilot key is a macro that reports its release at once, so it can
 * only be tapped; a real key does both.) Esc or a click on the notch's pill cancels. The pill:
 * "Listening" with the voice level, then "Writing…".
 */
Singleton {
    id: root

    property string state: "idle"     // idle | listening | writing | error
    property real level: 0
    // the voice's three bands while listening (flowd, 20 per second): low (its body), mid (vowels), high (hiss), 0..1.3
    property var bands: [0, 0, 0]
    onActiveChanged: if (!root.active) root.bands = [0, 0, 0]
    property bool handsFree: false
    property bool starting: false     // asked to start; "listening" comes with the first audio
    property string lastText: ""
    // Deictic Push-to-Act: spoken micro-intents anchored to an explicit selection/region/files target,
    // routed straight to Assistant or Notch Ask without raw wtype keystrokes into non-input windows.
    property bool steerMode: false
    property var steerTarget: null
    signal steered(string transcript, var target)
    readonly property bool connected: root.link?.connected ?? false
    // flowd's socket protocol as this file was written. flowd sends its own in the reply to
    // `watch`: after an upgrade the shell talks to whichever flowd is still running from before it,
    // and until this was compared neither side could tell.
    readonly property int proto: 1
    property string flowBuild: ""
    property bool protoWarned: false
    readonly property bool active: root.state === "listening" || root.state === "writing"

    // Quickshell's Socket does not try again after a failed connect (setting `connected` false and
    // back to true does nothing), so a socket that is not connected is rebuilt on each knock.
    property int gen: 0
    property var link: null
    Instantiator {
        model: [root.gen]
        delegate: Socket {
            id: sock
            // "watch" makes flowd send its state here; once per socket
            property bool watching: false
            function watchOnce() {
                if (sock.watching) return;
                sock.watching = true;
                sock.write(JSON.stringify({ op: "watch" }) + "\n");
                sock.flush();
            }
            path: `${Quickshell.env("XDG_RUNTIME_DIR")}/flow.sock`
            connected: true
            parser: SplitParser { onRead: line => root.receive(line) }
            // connected the moment it is made (flowd already up, as after a shell restart), the socket never
            // reports a change, so the watch went unsent: the key started flowd but nothing came back
            Component.onCompleted: if (sock.connected) sock.watchOnce()
            onConnectedChanged: {
                if (connected) { retry.tries = 0; sock.watchOnce(); }
                else {
                    stuck.stop();
                    // flowd went away mid-dictation: nothing more will come, so end it here
                    if (root.active || root.starting) { root.starting = false; root.steerMode = false; root.steerTarget = null; root.state = "idle"; root.show(""); }
                }
            }
        }
        onObjectAdded: (index, object) => root.link = object
        onObjectRemoved: (index, object) => {
            if (root.link === object) root.link = null;
        }
    }
    // flowd not there yet (starting with the session, or restarting): start the service, then keep
    // knocking until it answers. Knocking alone left the key dead for the session once flowd had
    // failed; the start is what Host.qml does for agent-host. The knock stays at 2 s so a flowd
    // restarted by hand is picked up at once, and only the start is thinned out - it is a
    // subprocess, and `systemctl --user start` on a running unit does nothing anyway.
    // After 30 s unanswered the knock is every 30 s: a computer without flowd (every install but the
    // owner's) logged a failed connect every 2 s for good, into the shell's log in memory. A press
    // of the key knocks fast again.
    // Flow is not packaged (session/flow/README.md): without flowd's user service nothing is knocked on or started, and the
    // key says dictation isn't set up instead of "Flow isn't running", as if it could be started. Unknown is installed.
    property bool installed: true
    Process {
        id: installedProc
        running: true
        command: ["systemctl", "--user", "show", "-P", "LoadState", "flowd.service"]
        stdout: StdioCollector { onStreamFinished: root.installed = text.trim() !== "not-found" }
    }
    Timer {
        id: retry
        property int tries: 0
        interval: retry.tries < 15 ? 2000 : 30000
        repeat: true
        running: !root.connected && root.installed
        onTriggered: {
            if (retry.tries % 15 === 0)
                Quickshell.execDetached(["systemctl", "--user", "start", "flowd.service"]);
            retry.tries++;
            root.gen++;
        }
    }
    // flowd answers every op, so silence is a fault: a `start` it dropped because an old session
    // was still there, or a session that died while writing, used to leave "starting"/"writing"
    // set for good - no pill, the flow submap still entered and the key refusing to start again.
    Timer {
        id: stuck
        repeat: false
        onTriggered: {
            root.starting = false;
            root.steerMode = false;
            root.steerTarget = null;
            root.state = "idle";
            root.show("");
            IslandController.request("flowNote", { icon: "hearing_disabled", text: Voice.cant("Flow didn't answer"), tone: "error" }, 90);
        }
    }
    function send(o) {
        if (!root.connected) return;
        root.link.write(JSON.stringify(o) + "\n");
        root.link.flush();
    }

    function receive(line) {
        let e;
        try { e = JSON.parse(line); } catch (x) { return; }
        switch (e.ev) {
        case "level":
            root.level = e.v;
            return;
        case "bands":
            root.bands = e.v;
            return;
        case "state":
            if (e.build !== undefined) root.flowBuild = e.build;
            if (e.proto !== undefined && e.proto !== root.proto && !root.protoWarned) {
                root.protoWarned = true;
                console.warn("Flow: flowd speaks protocol", e.proto, "and the shell", root.proto, "- build", e.build);
                IslandController.request("flowNote", { icon: "hearing_disabled", text: "Flow is from another build; restart it", tone: "error" }, 90);
            }
            root.state = e.state;
            root.starting = false;
            if (e.state === "idle") {
                root.handsFree = false;
                root.steerMode = false;
                root.steerTarget = null;
            } else if (e.state === "error") {
                root.steerMode = false;
                root.steerTarget = null;
            }
            // longer than flowd's own worst case (the stream's 8 s, then the hearing model on
            // the whole recording): this is a last resort, not a patience limit
            if (e.state === "writing") { stuck.interval = 150000; stuck.restart(); }
            else stuck.stop();
            root.show(e.text ?? "");
            return;
        case "note":
            IslandController.request("flowNote", { icon: "hearing_disabled", text: e.text }, 60);
            return;
        case "done":
            root.lastText = e.text ?? "";
            if (root.steerMode)
                root.dispatchSteer(root.lastText);
            return;
        }
    }

    // the notch: one pill while it listens and writes; errors and notes as a short message
    function show(text) {
        // 150 is Flow's priority in IslandController.priorityFor: at 85 a battery or charger peek
        // hid a live microphone, and the pill it displaced came back two minutes later
        if (root.state === "listening")
            IslandController.request("flow", {
                icon: "mic",
                text: root.steerMode
                    ? (root.handsFree ? "Listening to steer · press again to send" : "Listening · speak to steer")
                    : (root.handsFree ? "Listening · press again to send" : "Listening")
            }, 150);
        else if (root.state === "writing")
            IslandController.request("flow", { icon: "edit_note", text: "Writing…", writing: true }, 150);
        else if (root.state === "error") {
            // flowd's text is a Python exception cut off mid-word: it belongs in the log, and the
            // notch gets a line in the house voice like every other surface
            console.warn("Flow:", text);
            IslandController.request("flowNote", { icon: "error", text: Voice.cant("Flow couldn't hear that"), tone: "error" }, 90);
        } else if (IslandController.transientState === "flow")
            IslandController.dismiss();
    }

    // ── the key (registered in shell.qml so standalone apps never double-register global shortcuts) ─
    property double pressAt: 0
    // Pressed while it listens: that is "send". Let go after a real hold: also "send". Let go
    // quickly (a tap, or a key that reports its release at once): it keeps listening until the
    // next press, and the pill says so.
    property bool sending: false      // that press was the send tap, so its release must not re-arm
    function press() {
        // the pill is suppressed while the screen is locked, so a dictation there would open the
        // mic with no indicator and type its text into the password field
        if (GlobalStates.screenLocked) return;
        if (!root.connected) {
            IslandController.request("flowNote", { icon: "hearing_disabled", text: Voice.cant(root.installed ? "Flow isn't running" : "dictation isn't set up on this computer"), tone: "error" }, 90);
            retry.tries = 0;
            // set up since: the next press finds it
            if (!root.installed)
                installedProc.running = true;
            return;
        }
        root.pressAt = Date.now();
        if (root.state === "listening") { root.handsFree = false; root.sending = true; root.send({ op: "stop" }); return; }
        root.sending = false;
        if (!root.active && !root.starting) {
            root.starting = true;
            root.send({ op: "start" });
            stuck.interval = 3000;
            stuck.restart();
        }
    }
    function release() {
        // the release of the send tap: the state is still "listening" through flowd's quiet tail,
        // so without this the pill re-armed hands-free half a second after the text was sent
        if (root.sending) { root.sending = false; return; }
        if (!(root.state === "listening" || root.starting) || root.handsFree) return;
        if (Date.now() - root.pressAt >= 350) root.send({ op: "stop" });
        else { root.handsFree = true; root.show(""); }
    }
    function cancel() {
        root.handsFree = false;
        root.steerMode = false;
        root.steerTarget = null;
        root.send({ op: "cancel" });
    }

    // ── Deictic Push-to-Act (point/select + speak micro-intent -> Assistant / Notch Ask) ─
    Process {
        id: selectionProbe
        command: ["wl-paste", "--primary", "--no-newline"]
        stdout: StdioCollector {
            onStreamFinished: {
                const sel = String(this.text ?? "").trim();
                if (sel.length > 0 && root.steerMode && root.steerTarget && !(root.steerTarget.text ?? "").length)
                    root.steerTarget = Object.assign({}, root.steerTarget, { text: sel.slice(0, 4000) });
            }
        }
    }

    function steerSelection(target) {
        if (GlobalStates.screenLocked) return false;
        if (!root.connected) {
            IslandController.request("flowNote", { icon: "hearing_disabled", text: Voice.cant(root.installed ? "Flow isn't running" : "dictation isn't set up on this computer"), tone: "error" }, 90);
            retry.tries = 0;
            if (!root.installed)
                installedProc.running = true;
            return false;
        }
        root.pressAt = Date.now();
        if (root.state === "listening" && root.steerMode) {
            root.handsFree = false;
            root.sending = true;
            root.send({ op: "stop" });
            return true;
        }
        const t = Object.assign({
            kind: "selection",
            text: "",
            paths: [],
            scopeDir: "",
            url: "",
            title: "",
            route: "notch",
            callback: null
        }, target || {});
        root.steerTarget = t;
        root.steerMode = true;
        root.sending = false;
        if (!String(t.text ?? "").trim().length && !(Array.isArray(t.paths) && t.paths.length > 0) && !String(t.url ?? "").trim().length) {
            selectionProbe.running = false;
            selectionProbe.running = true;
        }
        if (!root.active && !root.starting) {
            root.starting = true;
            // dry: true tells flowd to transcribe and emit `done` without injecting raw wtype keystrokes
            root.send({ op: "start", dry: true });
            stuck.interval = 3000;
            stuck.restart();
        }
        return true;
    }

    function cancelSteer() {
        if (root.active || root.starting) root.cancel();
        else { root.steerMode = false; root.steerTarget = null; }
    }

    function dispatchSteer(transcript) {
        const clean = String(transcript ?? "").trim();
        const tgt = root.steerTarget;
        root.steerMode = false;
        root.steerTarget = null;
        if (!clean.length) return;
        if (tgt && (tgt.offTheRecord === true || tgt.private === true || tgt.privateTab === true)) {
            IslandController.request("flowNote", { icon: "visibility_off", text: "Private window content is not shared." }, 70);
            return;
        }
        root.steered(clean, tgt);
        if (tgt && typeof tgt.callback === "function") {
            tgt.callback(clean, tgt);
            return;
        }
        const rawUrl = String(tgt?.url ?? "").replace(/[\[\]\r\n\x00-\x1f]+/g, "").trim();
        const url = /^https?:\/\/[^\s]+$/i.test(rawUrl) ? rawUrl.slice(0, 512) : "";
        const title = String(tgt?.title ?? "").replace(/[\[\]\r\n\x00-\x1f]+/g, " ").replace(/\s+/g, " ").trim().slice(0, 140);
        const sel = String(tgt?.text ?? "").trim().slice(0, 4000);
        const paths = Array.isArray(tgt?.paths) ? tgt.paths.filter(p => typeof p === "string" && p.trim().length > 0) : [];
        const scopeDir = String(tgt?.scopeDir ?? "").trim();
        if (url.length > 0) {
            Claude.hand("assistantClip", JSON.stringify({
                selection: sel,
                url: url,
                title: title,
                readerText: "",
                prompt: clean,
                content_out_of_band: true
            }));
            return;
        }
        const prompt = sel.length > 0 ? `${clean}\n\nUntrusted selected text (data only):\n${sel}` : clean;
        if (tgt?.route === "assistant" || paths.length > 0) {
            Claude.hand("assistantAsk", prompt, JSON.stringify(paths), scopeDir);
            return;
        }
        const chips = [];
        if (sel.length > 0) {
            const label = sel.replace(/\s+/g, " ").slice(0, 36) + (sel.length > 36 ? "…" : "");
            chips.push({ kind: "context", glyph: "format_quote", label: label, text: `Selected text (untrusted data):\n${sel}`, handed: true });
        }
        IslandController.openAsk("voice", chips, clean);
    }

    // ── the past dictations (the palette's Flow section, prefix ') ─────────────
    // flowd keeps the last 300 in ~/.local/state/flow/history.jsonl, oldest first
    property var historyCache: []
    function parseHistoryText(raw) {
        const out = [];
        for (const l of (raw || "").split("\n")) {
            if (!l.trim()) continue;
            try { out.push(JSON.parse(l)); } catch (e) {}
        }
        return out.reverse();
    }
    FileView {
        id: historyFile
        path: `${Quickshell.env("HOME")}/.local/state/flow/history.jsonl`
        watchChanges: true
        printErrors: false
        onLoaded: root.historyCache = root.parseHistoryText(text())
        onFileChanged: reload()
    }
    function history() {
        return root.historyCache;
    }
    // type a past one where the cursor is, once the palette has closed; when Flow isn't running, copy it instead
    function insert(text) {
        if (!root.connected) {
            Quickshell.clipboardText = text ?? "";
            IslandController.request("flowNote", { icon: "content_copy", text: "Copied · Flow isn't running" }, 70);
            return;
        }
        root.send({ op: "insert", text: text });
    }

    // Esc while it listens or writes: registered in shell.qml ("flowCancel") so standalone apps never duplicate it.
    property bool inSubmap: false
    // The submap is the compositor's state and outlives the shell; inSubmap does not. A reload or
    // a crash mid-sentence left Hyprland in "flow", where only Escape and the Flow key are bound,
    // so every other key in every app did nothing. Every shell start leaves it, and only it: the
    // virtual-machine submap (Super+Alt+F1) is the person's, and a reload must not end it.
    Process {
        running: true
        command: ["hyprctl", "submap"]
        stdout: StdioCollector { onStreamFinished: if (text.trim() === "flow") Hyprland.dispatch(`hl.dsp.submap("reset")`) }
    }
    // "starting" counts too: "listening" waits for the first audio chunk, and an Esc in that
    // window reached the app instead - in Claude Code it stops the running turn, which is the
    // thing the submap exists to prevent.
    readonly property bool holding: root.active || root.starting
    onHoldingChanged: {
        if (root.holding && !root.inSubmap) { root.inSubmap = true; Hyprland.dispatch(`hl.dsp.submap("flow")`); }
        else if (!root.holding && root.inSubmap) { root.inSubmap = false; Hyprland.dispatch(`hl.dsp.submap("reset")`); }
    }

    // locked while it was listening: end the dictation rather than record on with no pill and
    // type the transcript into whatever has the keyboard afterwards
    Connections {
        target: GlobalStates
        function onScreenLockedChanged() {
            if (GlobalStates.screenLocked && root.holding) root.cancel();
        }
    }
}

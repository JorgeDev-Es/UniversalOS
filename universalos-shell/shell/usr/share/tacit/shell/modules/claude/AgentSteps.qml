import QtQuick
import Quickshell
import qs.modules.common.functions
import qs.modules.stratum as S

/**
 * The step an agent's account needs before it can start a session (praxis-composer-accounts-plan
 * §2.4), drawn under its row in the agent cove: the ways to sign in, the sign-in in progress, a
 * device code, an install. Everything goes through `model` (AccountsModel). Keys are never typed
 * here: key methods ask for Settings. Nothing shows while the account is ready.
 */
Item {
    id: steps
    property var model: null           // AccountsModel
    property string agent: ""
    property string account: ""        // an account id; "" is the agent's default account
    property bool setup: false         // the first-run form (§2.15); the steps read the same in it
    property real inset: 12            // where the text starts, as in the rows above
    signal done()                      // the account became ready here; the cove closes
    signal settingsRequested(string anchor)

    readonly property string accountId: steps.account || (steps.model?.defaultAccount(steps.agent)?.id ?? "")
    readonly property var acct: steps.model?.account(steps.accountId) ?? null
    readonly property var flow: steps.accountId && steps.model?.signin?.account === steps.accountId ? steps.model.signin : null
    readonly property string standing: steps.model ? steps.model.stepOf(steps.agent, steps.accountId) : ""
    property bool codeOpen: false      // "I have a code" was chosen
    property bool finishing: false     // the 1.2 s of facts and a check before done()
    property bool copied: false
    // how the last sign-in from here began, for Try again
    property string method: ""
    property string provider: ""
    // a sign-in or install asked for here that the host has not reported on yet: "signin" | "install"; or "check", a
    // look asked for with Check again, shown as one until the step changes or a moment has passed
    property string pending: ""
    // the host's error reply to a request from here: { kind: "signin" | "install" | "code", message }
    property var refusal: null
    // a code was sent from here and the host has not answered with a new step or an error yet
    property bool checkingCode: false

    // signedOut, noProvider, starting, signingIn, code, device, busy, expired, noKey, keyRefused,
    // locked, noKeyring, notInstalled, installing, needsNode, failed, done, checking, ready or ""
    readonly property string shown: {
        if (steps.finishing) return "done";
        const f = steps.flow?.step ?? "";
        if (f === "busy" || f === "failed" || f === "device") return f;
        if (f === "waiting" || f === "code" || steps.standing === "signingIn")
            return f === "code" || steps.codeOpen ? "code" : "signingIn";
        if (steps.pending === "signin" && steps.standing !== "ready") return "starting";
        if (steps.pending === "install" && (steps.standing === "notInstalled" || steps.standing === "needsNode")) return "installing";
        if (steps.pending === "check" && steps.owes(steps.standing)) return "checking";
        if (steps.refusal?.kind === "signin" && steps.standing !== "ready") return "failed";
        // pi and opencode sign in per provider: signed out means no provider yet
        if (steps.standing === "signedOut" && (steps.agent === "pi" || steps.agent === "opencode")) return "noProvider";
        return steps.standing;
    }
    // this view has shown a step: the account turning ready ends it with done()
    property bool owed: false
    function owes(s) { return !["", "ready", "done", "checking"].includes(s); }
    Component.onCompleted: steps.owed = steps.owes(steps.shown)
    // on `standing`, not `shown`: `finishing` feeds `shown`, so setting it from shown's own change
    // is a binding loop
    onStandingChanged: {
        if (steps.pending === "check") steps.pending = "";
        if (steps.standing === "ready" && steps.owed && !steps.finishing) steps.finish();
    }
    onShownChanged: {
        if (steps.owes(steps.shown)) steps.owed = true;
        if (steps.shown !== "code") {
            field.text = "";
            if (steps.shown !== "signingIn") steps.codeOpen = false;
        } else {
            Qt.callLater(() => field.forceActiveFocus());
        }
        steps.pick = -1;
        steps.checkingCode = false;
        swap.restart();
    }
    onCheckingCodeChanged: if (!steps.checkingCode && steps.shown === "code") Qt.callLater(() => field.forceActiveFocus())
    onFlowChanged: {
        if (steps.flow && steps.pending === "signin") steps.pending = "";
        if (steps.flow?.step === "done") steps.finish();
        // every step is a push of its own: a code step while one is checked is the host asking again (it was refused)
        if (steps.flow?.step === "code") steps.checkingCode = false;
    }
    Connections {
        target: steps.model
        function onInstallChanged() {
            if (steps.model.install?.agent === steps.agent && steps.pending === "install") steps.pending = "";
        }
    }
    function finish() {
        steps.owed = false;
        steps.finishing = true;
        finishTimer.restart();
    }
    Timer {
        id: finishTimer
        interval: 1200
        onTriggered: {
            steps.finishing = false;
            steps.done();
        }
    }
    // a code the host took but never answered (the page asked again): the field comes back
    Timer { id: checkTimer; interval: 20000; onTriggered: steps.checkingCode = false }
    Timer { id: copiedReset; interval: 1500; onTriggered: steps.copied = false }
    // the host answers a look at once and pushes what it found as each account is read: a step that is still the
    // same after this is what the look found
    Timer { id: checkWait; interval: 4000; onTriggered: if (steps.pending === "check") steps.pending = "" }

    // An error reply is the host refusing to start: shown as a failed sign-in or install.
    function refused(kind) {
        return r => {
            if (r.ev !== "error") return;
            if (steps.pending === kind) steps.pending = "";
            if (kind === "code") steps.checkingCode = false;
            steps.refusal = { kind: kind, message: r.message ?? "" };
        };
    }
    function signIn(method, provider) {
        steps.method = method;
        steps.provider = provider;
        steps.refusal = null;
        steps.pending = "signin";
        steps.model.login(steps.accountId, method, provider, steps.refused("signin"));
    }
    function install(withNode) {
        steps.refusal = null;
        steps.pending = "install";
        steps.model.installAgent(steps.agent, withNode, steps.refused("install"));
    }
    // An install or sign-in done in a terminal: the host reads the agents only when asked (or every ten minutes), so
    // it is asked for all of them, agents included, as the window's focus asks (Composer)
    function checkAgain() {
        steps.pending = "check";
        checkWait.restart();
        steps.model.check("");
    }
    // Cancel on a sign-in: the host's, or only the refusal shown here
    function cancelSignIn() {
        steps.pending = "";
        if (steps.refusal && !steps.flow) steps.refusal = null;
        else steps.model.cancel(steps.accountId);
    }
    function again() {
        const p = steps.provider || steps.flow?.provider || (steps.acct?.providers ?? []).find(x => x.state === "expired")?.id || "";
        steps.signIn(steps.method || (p ? "" : steps.acct?.use === "console" ? "console" : "browser"), p);
    }
    // Settings' deep link to the key this account signs in with: keys:<provider>:<account id>
    function keyAnchor(provider) { return `keys:${provider}` + (steps.accountId ? `:${steps.accountId}` : ""); }
    function esc(s) { return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;"); }

    function signInMethods() {
        if (steps.agent === "claude") return [
            { title: "Your Claude plan", hint: "opens your browser", run: () => steps.signIn("browser", "") },
            { title: "A Console account", hint: "opens your browser", run: () => steps.signIn("console", "") },
            { title: "An Anthropic key", hint: "in Settings", out: true, run: () => steps.settingsRequested(steps.keyAnchor("anthropic")) }
        ];
        if (steps.agent === "codex") return [
            { title: "ChatGPT", hint: "opens your browser", run: () => steps.signIn("browser", "") },
            { title: "A code on another device", run: () => steps.signIn("device", "") },
            { title: "An OpenAI key", hint: "in Settings", out: true, run: () => steps.settingsRequested(steps.keyAnchor("openai")) }
        ];
        if (steps.agent === "antigravity") return [
            { title: "Your Google account", hint: "opens your browser", run: () => steps.signIn("browser", "") },
            { title: "A Google API key", hint: "in Settings", out: true, run: () => steps.settingsRequested(steps.keyAnchor("google")) }
        ];
        return [{ title: "Sign in", hint: "opens your browser", run: () => steps.signIn("browser", "") }];
    }
    // pi's and opencode's own provider ids
    function providerMethods() {
        const oc = steps.agent === "opencode";
        return [
            { title: "ChatGPT plan", run: () => steps.signIn("", oc ? "openai" : "openai-codex") },
            { title: "GitHub Copilot", run: () => steps.signIn("", "github-copilot") }
        ].concat(oc ? [{ title: "OpenCode Zen", run: () => steps.signIn("", "opencode") }] : [], [
            { title: "A key", hint: "in Settings", out: true, run: () => steps.settingsRequested("keys") },
            { title: "More in Settings", out: true, run: () => steps.settingsRequested("") }
        ]);
    }

    // What a state draws: method rows, or a line (with a Spinner or a check before it, a sub and
    // an output line under it, or the code field), then action words.
    readonly property var view: {
        const m = steps.model;
        if (!m) return ({});
        const name = m.agentName(steps.agent);
        const cancel = { word: "Cancel", run: () => steps.cancelSignIn() };
        const checkAgain = { word: "Check again", run: () => steps.checkAgain() };
        // why the last install did not happen: the host's refusal, or the install's failed step
        const instFail = steps.refusal?.kind === "install" ? steps.refusal.message
            : m.install?.agent === steps.agent && m.install.step === "failed" ? (m.install.line ?? "") : null;
        // agent-host gets Node.js as the Apps window gets an app, so not while system updates wait (install.rs NODE_UPDATE)
        const updates = instFail === "Node.js needs a system update first"
            ? { word: "Open Updates", out: true, run: () => Quickshell.execDetached([FileUtils.trimFileProtocol(Quickshell.shellPath("scripts/settings/open.sh")), "about:updates"]) } : null;
        switch (steps.shown) {
        case "signedOut":
            return { methods: steps.signInMethods(), actions: [checkAgain] };
        case "noProvider":
            return { methods: steps.providerMethods(), actions: [checkAgain] };
        case "signingIn":
            // the host could not open a browser: the page is the first thing to do
            const unopened = steps.flow?.opened === false && !!steps.flow?.url;
            return { spin: true, line: unopened ? "Open this page to sign in" : "Finish signing in in your browser", actions: [
                steps.flow?.url ? { word: unopened ? "Open the page" : "Open it again", lead: unopened, run: () => Qt.openUrlExternally(steps.flow.url) } : null,
                steps.agent === "claude" ? { word: "I have a code", run: () => { steps.codeOpen = true; } } : null,
                cancel
            ].filter(x => x) };
        case "starting":
            return { spin: true, line: "Starting the sign-in…", actions: [cancel] };
        case "code": {
            if (steps.checkingCode) return { spin: true, line: "Checking the code…", actions: [cancel] };
            // the host's code step: the page that shows the code (a new one when opencode 2 started again), and why it
            // asks again; before one, "I have a code" on Claude's sign-in has that page from its waiting step (codeUrl)
            const page = steps.flow?.step === "code" ? (steps.flow.url ?? "") : (steps.flow?.codeUrl ?? "");
            return { field: true, sub: steps.refusal?.kind === "code" ? `The code didn't go through: ${steps.refusal.message}`
                                                                      : steps.flow?.step === "code" ? (steps.flow.message ?? "") : "",
                     actions: [page ? { word: "Open the page", run: () => Qt.openUrlExternally(page) } : null, cancel].filter(x => x) };
        }
        case "device": {
            const where = (steps.flow?.url ?? "").replace(/^https?:\/\//, "");
            return { rich: true,
                     line: `Enter <span style="font-family:'Tacit Mono'">${steps.esc(steps.flow?.userCode ?? "")}</span> at ${steps.esc(where)}`,
                     actions: [{ word: "Copy", glyph: steps.copied ? "check" : "content_copy", run: () => {
                         Quickshell.clipboardText = steps.flow?.userCode ?? "";
                         steps.copied = true;
                         copiedReset.restart();
                     } }, cancel] };
        }
        case "busy": {
            // the holder: one of the host's sign-ins (an account id or an agent), else whatever
            // the host could name, else nothing (a sign-in outside the host)
            const h = steps.flow?.holder ?? "";
            const held = m.account(h) ?? m.accounts.find(a => a.agent === h && a.state === "signingIn") ?? null;
            const who = held ? m.agentName(held.agent) : h ? m.agentName(h) : "";
            // the host has one sign-in slot for every agent; no holder is a program on ChatGPT's port
            return { line: who ? `Another sign-in is open (${who})` : "Another ChatGPT sign-in is open", actions: [
                held ? { word: "Cancel it", run: () => { m.cancel(held.id); m.cancel(steps.accountId); } }
                     : { word: "Try again", run: () => steps.again() },
                steps.agent === "codex" ? { word: "Use a code instead", run: () => steps.signIn("device", "") } : null,
                cancel
            ].filter(x => x) };
        }
        case "failed": {
            const why = steps.flow?.message ?? (steps.flow ? "" : steps.refusal?.message ?? "");
            return { line: "Sign-in didn't finish" + (why ? `: ${why}` : ""),
                     actions: [{ word: "Try again", run: () => steps.again() }, cancel] };
        }
        case "expired":
            return { line: m.factsOf(steps.agent, steps.accountId), actions: [{ word: "Sign in again", run: () => steps.again() }, checkAgain] };
        case "noKey":
        case "keyRefused": {
            const p = m.keyProvider(steps.acct);
            const label = steps.acct?.label ?? "";
            return { line: steps.shown === "keyRefused" ? `The ${m.providerName(p)} key for ${label} was refused`
                                                        : `There is no ${m.providerName(p)} key for ${label}`,
                     // a refusal can be one provider hiccup: the host's look asks the provider about the key again
                     actions: [{ word: "Replace in Settings", out: true, run: () => steps.settingsRequested(steps.keyAnchor(p)) }, checkAgain] };
        }
        case "locked":
            // the host reads the keyring again only when asked (or every ten minutes)
            return { line: "The keyring is locked", sub: "It opens when you unlock the screen with your password",
                     actions: [{ word: "Check again", run: () => m.check(steps.accountId) }] };
        case "noKeyring":
            // no Secret Service answered: a key account has nowhere to read its key from until one does
            return { line: "The keyring isn't running", sub: "Sign out and in again to start it",
                     actions: [{ word: "Check again", run: () => m.check(steps.accountId) }] };
        case "notInstalled":
            // the row above already says Not installed: the step adds only a failed install, and its actions
            return { line: instFail !== null ? "The install didn't finish" : "", mono: instFail ?? "",
                     actions: [updates, { word: "Install", run: () => steps.install(false) }, checkAgain].filter(x => x) };
        case "installing":
            return { spin: true, lineMono: true, line: m.install?.step === "running" && m.install.line || `Installing ${name}…`,
                     actions: [{ word: "Cancel", run: () => { steps.pending = ""; m.cancelInstall(steps.agent); } }] };
        case "needsNode":
            return { line: `${name} needs one more install first. Installing both asks for your password.`,
                     sub: instFail !== null ? "The install didn't finish" : "", mono: instFail ?? "",
                     actions: [updates, { word: "Install both", run: () => steps.install(true) }, checkAgain].filter(x => x) };
        case "done": {
            const a = Object.assign({}, steps.acct ?? {}, steps.flow?.who ?? {});
            return { check: true, line: steps.standing === "ready" ? m.factsOf(steps.agent, steps.accountId) : (m.planWords(a) || "Signed in") };
        }
        case "checking":
            return { spin: true, line: "Checking…" };
        }
        return ({});
    }

    // the keyboard (the cove's keys drive it): methods, then action words, as one list
    readonly property var choices: (steps.view.methods ?? []).concat(steps.view.actions ?? [])
    property int pick: -1
    // false when the move leaves the list, so the cove moves its own cursor instead
    function move(d) {
        const n = steps.choices.length;
        const next = steps.pick < 0 ? (d > 0 ? 0 : n - 1) : steps.pick + d;
        if (!n || next < 0 || next >= n) {
            steps.pick = -1;
            return false;
        }
        steps.pick = next;
        return true;
    }
    function activate() {
        const c = steps.choices[steps.pick];
        if (!c) return false;
        c.run();
        return true;
    }

    implicitHeight: body.implicitHeight > 0 ? body.implicitHeight + 10 : 0
    clip: true

    NumberAnimation { id: swap; target: body; property: "opacity"; from: 0; to: 1; duration: 140 }

    Column {
        id: body
        width: parent.width
        spacing: 4

        Column {
            width: parent.width
            visible: (steps.view.methods ?? []).length > 0
            // two or more ways: what they are ways to do
            S.TText {
                visible: (steps.view.methods ?? []).length > 1
                x: steps.inset
                height: 26
                verticalAlignment: Text.AlignVCenter
                text: "Sign in with"
                role: "meta"
                size: 13
                wght: 520
                ink: "meta"
            }
            Repeater {
                model: steps.view.methods ?? []
                delegate: Rectangle {
                    id: mRow
                    required property var modelData
                    required property int index
                    width: body.width
                    height: 36
                    radius: S.DS.rControl
                    color: steps.pick === mRow.index ? S.DS.washActive
                        : mArea.containsMouse ? S.DS.washHover : "transparent"
                    Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                    S.TText {
                        id: mTitle
                        x: steps.inset
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: mRow.modelData.title
                        role: "row"
                        size: 14
                        wght: 480
                        ink: "main"
                    }
                    S.TText {
                        id: mHint
                        visible: text.length > 0
                        anchors { left: mTitle.right; leftMargin: 10; verticalCenter: parent.verticalCenter }
                        text: mRow.modelData.hint ?? ""
                        role: "meta"
                        size: 13
                        ink: "meta"
                    }
                    S.TGlyph {
                        visible: mRow.modelData.out ?? false
                        anchors { left: mHint.visible ? mHint.right : mTitle.right; leftMargin: mHint.visible ? 4 : 6; verticalCenter: parent.verticalCenter }
                        text: "open_in_new"
                        size: 14
                        ink: "meta"
                    }
                    MouseArea { id: mArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: mRow.modelData.run() }
                }
            }
        }

        Item {
            width: parent.width
            visible: (steps.view.line ?? "").length > 0
            implicitHeight: lineText.implicitHeight + 6
            Spinner {
                visible: steps.view.spin ?? false
                rests: true
                x: steps.inset
                y: 6 + (Math.min(lineText.implicitHeight, 22) - height) / 2
                implicitSize: 14
                colShape: S.DS.accent
            }
            S.TGlyph {
                visible: steps.view.check ?? false
                x: steps.inset - 1
                y: 6 + (Math.min(lineText.implicitHeight, 22) - height) / 2
                text: "check"
                size: 16
                ink: "success"
            }
            S.TText {
                id: lineText
                readonly property bool mono: steps.view.lineMono ?? false
                x: steps.inset + ((steps.view.spin || steps.view.check) ? 22 : 0)
                y: 6
                width: parent.width - x - steps.inset
                text: steps.view.line ?? ""
                textFormat: (steps.view.rich ?? false) ? Text.RichText : Text.PlainText
                wrapMode: lineText.mono ? Text.NoWrap : Text.Wrap
                elide: lineText.mono ? Text.ElideMiddle : Text.ElideNone
                role: lineText.mono ? "mono" : "row"
                size: lineText.mono ? 13 : 14
                ink: lineText.mono ? "meta" : "main"
            }
        }
        S.TText {
            visible: text.length > 0
            x: steps.inset
            width: parent.width - 2 * steps.inset
            text: steps.view.sub ?? ""
            wrapMode: Text.Wrap
            role: "meta"
            size: 13
            ink: "sec"
        }
        S.TText {
            visible: text.length > 0
            x: steps.inset
            width: parent.width - 2 * steps.inset
            text: steps.view.mono ?? ""
            elide: Text.ElideMiddle
            role: "mono"
            size: 13
            ink: "meta"
        }

        // the code a sign-in page shows: its own field, never the message box
        Rectangle {
            visible: steps.view.field ?? false
            x: steps.inset - 4
            width: parent.width - 2 * (steps.inset - 4)
            height: 36
            radius: S.DS.rControl
            color: field.activeFocus ? S.DS.washSubtle : S.DS.washTray
            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
            S.TFocusRing {
                shown: field.activeFocus
                corner: S.DS.rControl
            }
            TextInput {
                id: field
                anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                verticalAlignment: TextInput.AlignVCenter
                clip: true
                renderType: Text.NativeRendering
                font.family: S.DS.fontCode
                font.pixelSize: 13
                font.hintingPreference: Font.PreferNoHinting
                color: S.DS.inkMain
                selectionColor: S.DS.washActive
                selectedTextColor: S.DS.inkMain
                function submit() {
                    const c = field.text.trim();
                    if (c.length) {
                        steps.refusal = null;
                        steps.checkingCode = true;
                        checkTimer.restart();
                        steps.model.code(steps.accountId, c, steps.refused("code"));
                    }
                    field.text = "";
                }
                Keys.onReturnPressed: field.submit()
                Keys.onEnterPressed: field.submit()
                Keys.onEscapePressed: event => {
                    if (steps.codeOpen && steps.flow?.step !== "code") steps.codeOpen = false;
                    else event.accepted = false;
                }
            }
            S.TText {
                visible: field.text.length === 0
                anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                text: "Paste the code the page shows"
                role: "row"
                size: 13
                ink: "meta"
            }
        }

        Row {
            visible: (steps.view.actions ?? []).length > 0
            x: steps.inset - 6
            height: 28
            spacing: 2
            Repeater {
                model: steps.view.actions ?? []
                delegate: Row {
                    id: aRow
                    required property var modelData
                    required property int index
                    readonly property bool lit: aArea.containsMouse || (aRow.modelData.lead ?? false) || steps.pick === (steps.view.methods ?? []).length + aRow.index
                    height: 28
                    spacing: 2
                    S.TText {
                        visible: aRow.index > 0
                        anchors.verticalCenter: parent.verticalCenter
                        text: "·"
                        role: "meta"
                        size: 13
                        ink: "faint"
                    }
                    Rectangle {
                        implicitWidth: aInner.implicitWidth + 12
                        height: 28
                        radius: S.DS.rControl
                        color: aArea.pressed ? S.DS.washActive : aArea.containsMouse ? S.DS.washHover : "transparent"
                        Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                        Row {
                            id: aInner
                            anchors.centerIn: parent
                            spacing: 4
                            S.TGlyph {
                                visible: !!aRow.modelData.glyph
                                anchors.verticalCenter: parent.verticalCenter
                                text: aRow.modelData.glyph ?? ""
                                size: 14
                                ink: aRow.lit ? "main" : "sec"
                            }
                            S.TText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: aRow.modelData.word
                                role: "row"
                                size: 13
                                wght: 500
                                ink: aRow.lit ? "main" : "sec"
                            }
                            S.TGlyph {
                                visible: aRow.modelData.out ?? false
                                anchors.verticalCenter: parent.verticalCenter
                                text: "open_in_new"
                                size: 14
                                ink: aRow.lit ? "main" : "sec"
                            }
                        }
                        MouseArea { id: aArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: aRow.modelData.run() }
                    }
                }
            }
        }
    }
}

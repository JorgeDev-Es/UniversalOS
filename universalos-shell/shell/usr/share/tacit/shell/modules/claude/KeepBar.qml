import QtQuick
import qs.modules.stratum as S

/**
 * A session running safely on a working draft (agent-host `copy`): what the agent changed waits
 * here until you keep it. Calm borderless bar above the composer with 1 clear primary Keep action,
 * quiet Discard word action, proposed checks you can run first, and plain human conflict choices.
 */
Rectangle {
    id: bar
    property var copy: null            // agent-host "copy" reply: { files, commits, held, moved } (+ kept, conflicts)
    property var claims: []            // [{ words, check }] from the agent's claim steps
    property var checks: ({})          // words -> { running, ok, tail }
    property bool working: false
    signal keepAsked(var skip, var theirs, var merge)
    readonly property bool layered: bar.copy?.kind === "layer"
    signal throwAsked()
    signal pushAsked()
    signal checkAsked(string words, string command)
    signal compareAsked(string rel)
    signal undoAsked()
    signal conflictsDismissed()        // "Not now": the files stay as they are, nothing kept

    // Inline Stratum alias preserving praxis-security-ui.test.mjs SEC.3 check-command type contract
    component StyledText: S.TText {}

    // folders the agent filled that Keep leaves out (node_modules and the like): named, not counted
    readonly property var skipped: (bar.copy?.files ?? []).filter(f => f.kind === "skipped")
    readonly property int nFiles: (bar.copy?.files ?? []).length - bar.skipped.length
    // the last Keep, while it can be put back (a layer): Undo beside "Kept" until the next message
    readonly property var undo: bar.copy?.undo ?? null
    property var undoLost: []          // removals the last Undo could not put back (agent-host's "lost")
    // files that can run commands later (hooks, MCP servers, shell setups): named before they are kept
    readonly property var runs: (bar.copy?.files ?? []).filter(f => f.runs).map(f => f.path)
    onWorkingChanged: if (bar.working) { bar.kept = false; bar.undoLost = []; }
    readonly property int nCommits: (bar.copy?.commits ?? []).length
    readonly property int nHeld: (bar.copy?.held ?? []).length
    readonly property var conflicts: bar.copy?.conflicts ?? []
    // per file changed in both places: "both" keeps both changes (clean merge, default where available),
    // "theirs" your agent's version (a layer only), "yours" leaves yours
    property var choice: ({})
    function mergeable(p) { return (bar.copy?.conflictInfo ?? []).some(c => c.path === p && c.merge === "clean"); }
    function pickOf(p) { return bar.choice[p] ?? (bar.mergeable(p) ? "both" : "yours"); }
    onConflictsChanged: bar.choice = ({})
    property bool kept: false          // the last Keep went through: "Kept" for a moment, or until a waiting publish is sent
    property int keptCommits: 0
    property string pushError: ""      // reason when publishing failed: stays waiting to try again
    // shown for a moment, then the bar clears when nothing is left to keep or publish
    Timer { running: bar.kept && !bar.undo && !bar.canPush && !bar.pushError.length && bar.nFiles + bar.nCommits === 0; interval: 6000; onTriggered: bar.kept = false }
    readonly property bool canPush: bar.nHeld > 0 && (bar.copy?.kept?.commits ?? []).length > 0 && bar.nFiles + bar.nCommits === 0
    readonly property int checked: bar.claims.filter(c => bar.checks[c.words]?.ok !== undefined).length
    readonly property bool checking: Object.values(bar.checks).some(c => c.running)
    property bool keeping: false
    property bool askThrow: false
    Timer { running: bar.askThrow; interval: 5000; onTriggered: bar.askThrow = false }
    readonly property int passing: bar.claims.filter(c => bar.checks[c.words]?.ok === true).length

    // read by its Loader: `visible` reads false while the Loader itself is hidden, so it could never show
    readonly property bool wanted: bar.nFiles + bar.nCommits > 0 || bar.conflicts.length > 0 || bar.kept || bar.canPush
    visible: bar.wanted
    readonly property bool oneLine: col.implicitHeight <= 34
    implicitHeight: col.implicitHeight + (bar.oneLine ? 24 : 30)
    radius: S.DS.rCard
    color: bar.conflicts.length ? S.DS.washSubtle : S.DS.washTray

    function sizeWords(n) { return n >= 1e9 ? `${(n / 1e9).toFixed(1)} GB` : n >= 1e6 ? `${Math.round(n / 1e6)} MB` : `${Math.max(1, Math.round(n / 1e3))} KB`; }
    function words() {
        if (bar.conflicts.length) return "Changed in your folder too · choose what to keep";
        if (bar.pushError.length) return `Couldn't publish changes: ${bar.pushError}`;
        if (bar.canPush) return "Kept · ready to publish";
        if (bar.kept && bar.nFiles + bar.nCommits === 0)
            return bar.nHeld > 0 ? "Kept in your folder · save your changes before publishing"
                : bar.undo?.files ? `Kept ${bar.undo.files} ${bar.undo.files === 1 ? "file" : "files"} in your folder` : "Kept";
        const parts = [bar.working ? "Changes not kept yet" : "Ready to keep"];
        if (bar.nFiles) parts.push(`${bar.nFiles} ${bar.nFiles === 1 ? "file" : "files"}`);
        if (bar.nCommits) parts.push(`${bar.nCommits} saved ${bar.nCommits === 1 ? "step" : "steps"}`);
        if (bar.claims.length) parts.push(bar.checked === 0 ? `${bar.claims.length} to check` : `${bar.passing} of ${bar.claims.length} ${bar.claims.length === 1 ? "check passes" : "checks pass"}`);
        return parts.join(" · ");
    }

    Column {
        id: col
        anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: bar.oneLine ? 12 : 15; leftMargin: 16; rightMargin: 14 }
        spacing: 10

        Item {
            width: parent.width
            height: 32

            S.TGlyph {
                id: glyph
                anchors.verticalCenter: parent.verticalCenter
                text: bar.kept && bar.nFiles + bar.nCommits === 0 && !bar.conflicts.length ? "check" : "layers"
                size: 17
                ink: text === "check" ? "accent" : bar.conflicts.length ? "attention" : "meta"
            }

            // State in primary ink, counts stepping down to meta
            Row {
                anchors { left: glyph.right; leftMargin: 10; right: acts.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                spacing: 0
                readonly property var parts: bar.words().split(" · ")

                S.TText {
                    id: stateWord
                    width: Math.max(0, Math.min(implicitWidth, parent.width))
                    text: parent.parts[0]
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    role: bar.conflicts.length ? "section" : "row"
                    size: bar.conflicts.length ? 16 : 14
                    wght: 540
                    ink: "main"
                }

                S.TText {
                    visible: parent.parts.length > 1
                    width: Math.max(0, Math.min(implicitWidth, parent.width - stateWord.width))
                    text: "  ·  " + parent.parts.slice(1).join(" · ")
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    topPadding: bar.conflicts.length ? 2 : 0
                    role: "meta"
                    size: 13
                    ink: "meta"
                }
            }

            Row {
                id: acts
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: 10
                visible: !bar.working

                // Undo the last Keep while reversible
                S.TButton {
                    visible: bar.kept && bar.undo !== null && bar.nFiles + bar.nCommits === 0 && !bar.conflicts.length
                    anchors.verticalCenter: parent.verticalCenter
                    variant: "word"
                    compact: true
                    text: "Undo"
                    onClicked: bar.undoAsked()
                }

                // Publish waiting until changes are kept
                S.TText {
                    visible: bar.nHeld > 0 && !bar.kept && !bar.conflicts.length
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Publish waits"
                    role: "meta"
                    size: 13
                    ink: "meta"
                }

                // Quiet Discard / Not now word action
                S.TButton {
                    visible: bar.conflicts.length > 0 || bar.nFiles + bar.nCommits > 0
                    anchors.verticalCenter: parent.verticalCenter
                    variant: bar.askThrow ? "risk" : "word"
                    compact: true
                    muted: !bar.askThrow
                    text: bar.conflicts.length ? "Not now" : bar.askThrow ? (bar.nFiles + bar.nCommits > 1 ? "Discard all?" : "Discard?") : "Discard"
                    onClicked: {
                        if (bar.conflicts.length) { bar.conflictsDismissed(); return; }
                        if (!bar.askThrow) { bar.askThrow = true; return; }
                        bar.askThrow = false;
                        bar.throwAsked();
                    }
                }

                // Primary action: Keep (or Publish once kept)
                S.TButton {
                    readonly property string label: bar.conflicts.length ? (bar.layered ? "Keep" : "Keep the rest") : bar.canPush ? (bar.pushError.length ? "Try again" : "Publish") : bar.keeping ? "Keeping…" : "Keep"
                    visible: bar.conflicts.length > 0 || bar.nFiles + bar.nCommits > 0 || bar.canPush
                    anchors.verticalCenter: parent.verticalCenter
                    variant: "primary"
                    pill: true
                    compact: true
                    enabled: !bar.keeping
                    text: label
                    onClicked: {
                        if (bar.keeping) return;
                        if (label === "Publish" || label === "Try again") { bar.pushAsked(); return; }
                        bar.keeping = true;
                        if (bar.conflicts.length && bar.layered) bar.keepAsked(bar.conflicts.filter(p => bar.pickOf(p) === "yours"), bar.conflicts.filter(p => bar.pickOf(p) === "theirs"), bar.conflicts.filter(p => bar.pickOf(p) === "both"));
                        else bar.keepAsked(bar.conflicts.slice(), [], []);
                    }
                }
            }
        }

        // Plain facts before keeping: warnings first in sec ink, calm notes in meta; low free space only when < 10 GB
        Column {
            readonly property real free: {
                const m = /([0-9.]+)\s*(TB|GB|MB|KB|B)\s+free/i.exec(bar.copy?.note ?? "");
                if (!m) return 1e9;
                const u = m[2].toUpperCase();
                return Number(m[1]) * (u === "TB" ? 1000 : u === "GB" ? 1 : u === "MB" ? 1e-3 : u === "KB" ? 1e-6 : 1e-9);
            }
            readonly property var facts: [
                { warn: true, text: bar.undoLost.length ? `Put back. Removals of ${bar.undoLost.join(", ")} couldn't be restored.` : "" },
                { warn: true, text: bar.copy?.moved ? (bar.layered ? "Files in your folder changed since this began — Keep will ask about each." : "Your folder changed while this ran — Keep will apply the work to its current state.") : "" },
                { warn: true, text: bar.runs.length ? `Changes settings that can run commands: ${bar.runs.join(", ")}` : "" },
                { warn: false, text: bar.skipped.length ? `Left out: ${bar.skipped.map(f => `${f.path}${f.size ? " (" + bar.sizeWords(f.size) + ")" : ""}`).join(", ")}` : "" },
                { warn: false, text: (bar.copy?.links ?? []).length ? `Shared directly with your folder: ${(bar.copy.links).join(", ")}` : "" },
                { warn: true, text: free < 10 ? String(bar.copy?.note ?? "").replace(/ · Installed packages are not kept$/, "") : "" }
            ].filter(f => f.text.length)
            visible: facts.length > 0 && !bar.conflicts.length && bar.nFiles + bar.nCommits > 0
            width: parent.width
            leftPadding: 27
            spacing: 3

            Repeater {
                model: parent.facts
                delegate: S.TText {
                    required property var modelData
                    width: col.width - 27
                    text: modelData.text
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    role: "meta"
                    size: 13
                    ink: modelData.warn ? "sec" : "meta"
                }
            }
        }

        // Saved steps waiting to be kept, newest last
        Repeater {
            model: bar.conflicts.length ? [] : (bar.copy?.commits ?? []).slice(-5)
            delegate: Item {
                required property var modelData
                width: col.width
                height: 24
                S.TText {
                    id: sha
                    x: 27
                    anchors.verticalCenter: parent.verticalCenter
                    text: String(modelData.sha ?? "").substring(0, 7)
                    role: "mono"
                    size: 13
                    ink: "meta"
                }
                S.TText {
                    anchors { left: sha.right; leftMargin: 10; right: parent.right; verticalCenter: parent.verticalCenter }
                    text: modelData.subject ?? ""
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    role: "row"
                    size: 13
                    ink: "main"
                }
            }
        }

        // Files that changed in your folder too, each on its own row
        Item { visible: bar.conflicts.length > 0; width: 1; height: 4 }
        Repeater {
            model: bar.conflicts
            delegate: Item {
                id: clash
                required property string modelData
                readonly property string pick: bar.pickOf(clash.modelData)
                width: col.width
                height: 36

                S.TText {
                    id: clashName
                    x: 27
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(0, Math.min(implicitWidth, parent.width - 27 - picks.width - compareBtn.implicitWidth - 36))
                    text: clash.modelData
                    textFormat: Text.PlainText
                    elide: Text.ElideMiddle
                    role: "row"
                    size: 14
                    ink: "main"
                }

                S.TButton {
                    id: compareBtn
                    visible: bar.layered
                    anchors { left: clashName.right; leftMargin: 12; verticalCenter: parent.verticalCenter }
                    variant: "word"
                    compact: true
                    muted: true
                    text: "Compare ›"
                    onClicked: bar.compareAsked(clash.modelData)
                }

                Row {
                    id: picks
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    spacing: 14

                    S.TText {
                        visible: !bar.layered
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Stays yours"
                        role: "meta"
                        size: 13
                        ink: "meta"
                    }

                    Repeater {
                        model: !bar.layered ? [] : (bar.mergeable(clash.modelData) ? [{ word: "Both", pick: "both" }] : [])
                            .concat([{ word: "Yours", pick: "yours" }, { word: "Your agent's", pick: "theirs" }])
                        delegate: Row {
                            id: pick
                            required property var modelData
                            readonly property bool on: pick.modelData.pick.length > 0 && pick.modelData.pick === clash.pick
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4

                            S.TGlyph { opacity: pick.on ? 1 : 0; anchors.verticalCenter: parent.verticalCenter; text: "check"; size: 15; ink: "accent" }
                            S.TText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: pick.modelData.word
                                role: "row"
                                size: 13
                                wght: pick.on ? 540 : 450
                                ink: pick.on || pickArea.containsMouse ? "main" : "meta"
                                MouseArea {
                                    id: pickArea
                                    anchors { fill: parent; margins: -6 }
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        const c = Object.assign({}, bar.choice);
                                        c[clash.modelData] = pick.modelData.pick;
                                        bar.choice = c;
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        S.TText {
            readonly property int rest: bar.nFiles - bar.conflicts.length
            visible: bar.conflicts.length > 0 && rest > 0
            width: parent.width
            leftPadding: 27
            text: `Keep also applies the other ${rest} ${rest === 1 ? "file" : "files"} as your agent left them.`
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            role: "meta"
            size: 13
            ink: "meta"
        }

        // Proposed checks you can run before keeping
        Repeater {
            model: bar.conflicts.length ? [] : bar.claims
            delegate: Item {
                id: claimRow
                required property var modelData
                readonly property var res: bar.checks[claimRow.modelData.words] ?? null
                width: col.width
                height: Math.max(44, claimCol.implicitHeight + 10)

                S.TGlyph {
                    id: claimGlyph
                    x: 1
                    anchors.verticalCenter: parent.verticalCenter
                    text: claimRow.res?.ok === true ? "check" : claimRow.res?.ok === false ? "close" : "checklist"
                    size: 15
                    ink: claimRow.res?.ok === true ? "accent" : claimRow.res?.ok === false ? "risk" : "sec"
                }

                // what it says, and the full exact command Check runs, seen before it runs (never elided)
                Column {
                    id: claimCol
                    anchors { left: claimGlyph.right; leftMargin: 11; right: claimState.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    spacing: 2

                    S.TText {
                        width: parent.width
                        text: claimRow.modelData.words
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        role: "row"
                        size: 13
                        wght: 480
                        ink: "main"
                    }

                    StyledText {
                        width: parent.width
                        text: claimRow.modelData.check
                        textFormat: Text.PlainText
                        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                        role: "mono"
                        size: 13
                        ink: "meta"
                    }
                }

                S.TButton {
                    id: claimState
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    variant: claimRow.res?.ok === false ? "risk" : "word"
                    compact: true
                    enabled: !bar.checking && !bar.working
                    text: claimRow.res?.running ? "Checking…" : claimRow.res?.ok === true ? "Passes" : claimRow.res?.ok === false ? "Fails" : "Check"
                    tooltip: claimRow.res?.tail ? claimRow.res.tail.split("\n").slice(-8).join("\n") : "Runs this check before keeping"
                    onClicked: bar.checkAsked(claimRow.modelData.words, claimRow.modelData.check)
                }
            }
        }
    }
}

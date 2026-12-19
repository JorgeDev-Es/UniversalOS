import QtQuick
import qs.modules.stratum as S
import "ActivityWords.js" as Words

/**
 * A Claude Code workflow run in the side panel: name, Stop control, standing with ETA,
 * phase pipeline overview (RunLanes), collapsible completed phase chips, and per-phase agent lists.
 */
PanelPage {
    id: rp
    bodyHeight: col.implicitHeight
    readonly property var p: rp.pane
    readonly property var run: rp.p.runs.find(r => r.run === rp.entry.id) ?? null
    readonly property var members: rp.run?.agents ?? []
    function bump() { rp.entryChanged(); }

    readonly property var phases: {
        const ms = rp.members;
        const loose = ms.filter(m => !m.phase);
        if (!ms.some(m => m.phase)) return [{ name: "Agents", members: ms }];
        const names = (rp.run?.phases ?? []).slice();
        for (const m of ms) if (m.phase && !names.includes(m.phase)) names.push(m.phase);
        const out = names.map(n => ({ name: n, members: ms.filter(m => m.phase === n) }));
        if (loose.length) out.push({ name: "Agents", members: loose });
        return out;
    }
    readonly property bool huge: rp.phases.some(ph => ph.members.length > 12)
    readonly property bool allSingle: rp.phases.length > 1 && rp.phases.every(ph => ph.members.length === 1)
    readonly property int doneCount: rp.members.filter(m => m.state === "done").length
    readonly property int badCount: rp.members.filter(m => m.state === "failed").length
    readonly property var donePhases: rp.phases.filter(ph => ph.members.length > 0 && ph.members.every(m => m.state === "done"))

    function isPhaseCollapsed(ph) {
        return rp.phases.length > 1 && rp.run?.state === "running"
            && ph.members.length > 0 && ph.members.every(m => m.state === "done")
            && !rp.entry.f[`open-${ph.name}`];
    }
    function cleanTitle(label, phase) {
        const base = rp.p.niceLabel(label, phase);
        if (!phase || !base) return base;
        const esc = String(phase).replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
        const stripped = base.replace(new RegExp("^" + esc + "\\s*[·:—-]\\s*", "i"), "").trim();
        return stripped.length ? stripped : base;
    }

    readonly property string eta: {
        if (rp.run?.state !== "running") return "";
        const times = rp.members.filter(m => m.state === "done" && m.ended && m.started).map(m => m.ended - m.started).sort((a, b) => a - b);
        const running = rp.members.filter(m => m.state === "running").length;
        const waiting = rp.members.filter(m => !["done", "running", "failed", "stopped"].includes(m.state)).length;
        if (times.length < 3 || running === 0) return "";
        const left = Math.ceil((waiting + running / 2) / running) * times[Math.floor(times.length / 2)];
        return `about ${Words.span(Math.max(60000, left))} left`;
    }
    readonly property var order: ({ failed: 0, running: 1, waiting: 2, done: 3, stopped: 4 })
    function sorted(ms) { return ms.slice().sort((a, b) => (rp.order[a.state] ?? 2) - (rp.order[b.state] ?? 2)); }

    function navIds() {
        const out = [];
        for (let i = 0; i < phaseList.count; i++) {
            const ph = phaseList.itemAt(i);
            if (ph?.drawn) for (const m of ph.shown) out.push(m.agent);
        }
        return out;
    }
    function navKey(k) {
        const ids = rp.navIds(), n = ids.length;
        if (!n) return false;
        const at = ids.indexOf(rp.entry.f.cursor ?? "");
        if (k === Qt.Key_Down || k === Qt.Key_Up) { rp.entry.f.cursor = ids[Math.max(0, Math.min(n - 1, at < 0 ? 0 : at + (k === Qt.Key_Down ? 1 : -1)))]; rp.bump(); return true; }
        if ((k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Right) && at >= 0) { rp.p.openAgent(ids[at]); return true; }
        return false;
    }
    property string came: ""
    Timer { running: rp.came.length > 0; interval: 1600; onTriggered: rp.came = "" }

    component Member: PanelRow {
        id: member
        property var m: ({})
        mark: m.state === "stopped" ? "stopped" : (m.state ?? "waiting")
        title: rp.cleanTitle(m.label, m.phase)
        line: rp.p.lineOf(m)
        tone: m.state === "failed" ? "bad" : m.state === "running" ? "live" : ""
        meta: rp.p.took(m)
        cursor: (rp.entry.f.cursor ?? "") === m.agent
        onCursorChanged: if (cursor) rp.reveal(member)
        cameFrom: rp.came === `agent:${m.agent}`
        onClicked: rp.p.openAgent(m.agent)
    }
    component Quiet: Item {
        id: q
        property string text: ""
        property string glyph: ""
        signal clicked()
        width: qRow.implicitWidth + 16
        height: 30
        S.MaterialSurface {
            anchors.fill: parent
            radius: S.DS.rControl
            role: 1
            fillColor: qArea.pressed ? S.DS.washActive : qArea.containsMouse ? S.DS.washHover : "transparent"
            hovered: qArea.containsMouse
            pressed: qArea.pressed
        }
        Row {
            id: qRow
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            S.TGlyph { visible: q.glyph.length > 0; anchors.verticalCenter: parent.verticalCenter; text: q.glyph; size: 16; ink: qArea.containsMouse ? "main" : "sec" }
            S.TText { anchors.verticalCenter: parent.verticalCenter; text: q.text; role: "row"; size: 14; ink: qArea.containsMouse ? "main" : "sec" }
        }
        MouseArea { id: qArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: q.clicked() }
    }

    Column {
        id: col
        width: parent.width
        spacing: 4
        S.TText {
            visible: !rp.run
            width: parent.width
            topPadding: 16
            text: "This workflow is no longer in the session's list."
            role: "row"
            size: 14
            ink: "sec"
        }
        Item {
            visible: !!rp.run
            width: parent.width
            height: Math.max(runTitleTxt.implicitHeight, 30) + 6
            S.TText {
                id: runTitleTxt
                anchors { left: parent.left; right: stopRunBtn.visible ? stopRunBtn.left : parent.right; rightMargin: stopRunBtn.visible ? 10 : 0; top: parent.top; topMargin: 4 }
                wrapMode: Text.Wrap
                text: rp.p.runName(rp.run)
                role: "section"
                size: 21
                wght: 600
                ink: "main"
            }
            PillButton {
                id: stopRunBtn
                visible: rp.p.canStop && rp.run?.state === "running" && (rp.run?.task ?? "").length > 0
                anchors { right: parent.right; top: parent.top; topMargin: 4 }
                text: rp.p.stopShows(rp.run) === "stopping" ? "Stopping…" : "Stop"
                onClicked: rp.p.stop(rp.run)
            }
        }
        S.TText {
            visible: !!rp.run
            width: parent.width
            topPadding: 2
            textFormat: Text.StyledText
            text: {
                const parts = [
                    rp.run?.state === "running" ? `Running ${rp.p.took(rp.run)}`
                        : rp.run?.state === "failed" ? `Failed after ${rp.p.took(rp.run)}`
                        : rp.run?.state === "stopped" ? `Stopped after ${rp.p.took(rp.run)}`
                        : `Finished in ${rp.p.took(rp.run)}`,
                    rp.members.length ? `${rp.doneCount} of ${rp.members.length} done` : "",
                    rp.badCount > 0 ? `<font color="${S.DS.risk}">${rp.badCount} failed</font>` : "",
                    rp.eta
                ].filter(x => x);
                return parts.join(" · ");
            }
            role: "row"
            size: 14
            tabular: true
            ink: "sec"
        }
        S.TText {
            visible: (rp.run?.summary ?? "").length > 0
            width: parent.width
            topPadding: 6
            wrapMode: Text.Wrap
            maximumLineCount: rp.entry.f.what ? 400 : 2
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: rp.run?.summary ?? ""
            role: "row"
            size: 14
            lineHeight: 1.25
            ink: "meta"
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { rp.entry.f.what = !rp.entry.f.what; rp.bump(); } }
        }
        S.TText {
            readonly property var err: rp.run?.error ?? null
            readonly property string line: err === null || err === "" ? "" : (typeof err === "string" ? err : (err.message ?? JSON.stringify(err))).trim().split("\n")[0]
            visible: line.length > 0
            width: parent.width
            topPadding: 4
            wrapMode: Text.Wrap
            text: line
            role: "row"
            size: 14
            ink: "risk"
        }
        S.TText {
            visible: rp.run?.state === "running" && rp.p.stopShows(rp.run) === "refused"
            width: parent.width
            wrapMode: Text.Wrap
            text: rp.p.refusal(rp.run)
            role: "row"
            size: 14
            ink: "sec"
        }

        // Phase pipeline overview card
        Item { visible: rp.phases.length > 1; width: 1; height: 4 }
        Item {
            visible: rp.phases.length > 1
            width: parent.width
            implicitHeight: lanesWidget.implicitHeight + 20
            S.MaterialSurface {
                anchors.fill: parent
                radius: S.DS.rGroup
                role: 1
                fillColor: S.DS.washTray
            }
            RunLanes {
                id: lanesWidget
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10; leftMargin: 12; rightMargin: 12 }
                phases: rp.phases
                now: rp.p.now
                onOpenAgent: id => rp.p.openAgent(id)
            }
        }
        // Compact disclosure chips for folded completed phases
        Flow {
            readonly property var folded: rp.donePhases.filter(ph => rp.isPhaseCollapsed(ph))
            visible: folded.length > 0
            width: parent.width
            topPadding: 6
            spacing: 6
            Repeater {
                model: parent.folded
                Item {
                    id: doneChip
                    required property var modelData
                    implicitWidth: doneChipRow.implicitWidth + 18
                    implicitHeight: 26
                    S.MaterialSurface {
                        anchors.fill: parent
                        radius: S.DS.rPill
                        role: 1
                        fillColor: doneChipArea.pressed ? S.DS.washActive : doneChipArea.containsMouse ? S.DS.washHover : S.DS.washSubtle
                        hovered: doneChipArea.containsMouse
                        pressed: doneChipArea.pressed
                    }
                    Row {
                        id: doneChipRow
                        anchors.centerIn: parent
                        spacing: 5
                        S.TGlyph { anchors.verticalCenter: parent.verticalCenter; text: "check"; size: 14; ink: "sec" }
                        S.TText { anchors.verticalCenter: parent.verticalCenter; text: `${doneChip.modelData.name} (${doneChip.modelData.members.length})`; role: "meta"; size: 13; ink: "sec" }
                        S.TGlyph { anchors.verticalCenter: parent.verticalCenter; text: "expand_more"; size: 14; ink: "faint" }
                    }
                    MouseArea {
                        id: doneChipArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { rp.entry.f[`open-${doneChip.modelData.name}`] = true; rp.bump(); }
                    }
                }
            }
        }
        Item { visible: rp.phases.length > 1; width: 1; height: 2 }

        // ── the agents, phase by phase ─────────────────────────────────────
        PanelSection { visible: rp.allSingle; text: "Agents"; count: rp.members.length }
        Repeater {
            id: phaseList
            model: rp.phases
            Column {
                id: phaseCol
                required property var modelData
                readonly property var ms: phaseCol.modelData.members
                readonly property bool big: phaseCol.ms.length > 12
                readonly property string key: phaseCol.modelData.name
                readonly property bool single: phaseCol.ms.length === 1
                readonly property var byState: {
                    const b = { failed: [], running: [], waiting: [], done: [], stopped: [] };
                    for (const m of phaseCol.ms) (b[m.state] ?? b.waiting).push(m);
                    return b;
                }
                readonly property bool allDone: phaseCol.ms.length > 0 && phaseCol.byState.done.length === phaseCol.ms.length
                readonly property bool hasFail: phaseCol.byState.failed.length > 0
                readonly property bool collapsed: rp.isPhaseCollapsed(phaseCol.modelData)
                readonly property string pick: rp.entry.f[`st-${phaseCol.key}`] ?? rp.entry.f.pick
                    ?? (phaseCol.byState.running.length ? "running" : phaseCol.byState.waiting.length ? "waiting" : "done")
                readonly property int limit: rp.entry.f[`lim-${phaseCol.key}`] ?? 30
                readonly property var shown: phaseCol.collapsed ? []
                    : phaseCol.big ? (phaseCol.byState[phaseCol.pick] ?? []).slice(0, phaseCol.limit)
                    : phaseCol.ms.length > 5 ? rp.sorted(phaseCol.ms).filter(m => m.state !== "done" || rp.entry.f[`done-${phaseCol.key}`]) : rp.sorted(phaseCol.ms)
                readonly property bool drawn: !(rp.huge && phaseCol.ms.length <= 2) && !phaseCol.collapsed
                visible: phaseCol.drawn
                width: parent.width
                spacing: 4
                topPadding: phaseCol.single && !rp.allSingle ? 12 : 6

                PanelSection {
                    visible: !phaseCol.single
                    topPadding: 14
                    text: phaseCol.key
                    count: phaseCol.ms.length
                    textInk: S.DS.inkMeta
                    trailing: Row {
                        spacing: 6
                        height: 22
                        S.TText {
                            visible: phaseCol.hasFail
                            anchors.verticalCenter: parent.verticalCenter
                            text: `${phaseCol.byState.failed.length} failed`
                            role: "meta"
                            size: 13
                            wght: 540
                            ink: "risk"
                        }
                        S.TText {
                            visible: phaseCol.hasFail
                            anchors.verticalCenter: parent.verticalCenter
                            text: "·"
                            role: "meta"
                            size: 13
                            ink: "faint"
                        }
                        S.TText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: `${phaseCol.byState.done.length} of ${phaseCol.ms.length}`
                            role: "meta"
                            size: 13
                            tabular: true
                            ink: "meta"
                        }
                    }
                }
                Row {
                    visible: phaseCol.big && phaseCol.byState.failed.length > 0 && phaseCol.pick !== "failed"
                    x: -8
                    spacing: 2
                    S.TGlyph { anchors.verticalCenter: parent.verticalCenter; leftPadding: 8; text: "error"; size: 16; ink: "risk" }
                    S.TText { anchors.verticalCenter: parent.verticalCenter; leftPadding: 4; rightPadding: 4; text: `${phaseCol.byState.failed.length} failed`; role: "row"; size: 14; ink: "risk" }
                    Quiet { text: "Show"; onClicked: { rp.entry.f[`st-${phaseCol.key}`] = "failed"; rp.bump(); } }
                }
                Flow {
                    visible: phaseCol.big
                    width: parent.width
                    spacing: 4
                    topPadding: 6
                    bottomPadding: 4
                    Repeater {
                        model: phaseCol.big ? ["running", "waiting", "done", "failed", "stopped"].filter(k => phaseCol.byState[k].length) : []
                        Item {
                            id: chip
                            required property string modelData
                            readonly property bool on: phaseCol.pick === chip.modelData
                            width: chipRow.implicitWidth + 20
                            height: 28
                            S.MaterialSurface {
                                anchors.fill: parent
                                radius: S.DS.rPill
                                role: 1
                                fillColor: chip.on ? S.DS.washActive : chipArea.containsMouse ? S.DS.washHover : "transparent"
                                hovered: chipArea.containsMouse
                                pressed: chipArea.pressed
                            }
                            Row {
                                id: chipRow
                                anchors.centerIn: parent
                                spacing: 6
                                S.TText {
                                    text: ({ running: "Running", waiting: "Waiting", done: "Done", failed: "Failed", stopped: "Stopped" })[chip.modelData]
                                    role: "meta"
                                    size: 13
                                    wght: chip.on ? 540 : 450
                                    ink: chip.modelData === "failed" ? "risk" : chip.on ? "accent" : "meta"
                                }
                                S.TText {
                                    text: String(phaseCol.byState[chip.modelData].length)
                                    role: "meta"
                                    size: 13
                                    tabular: true
                                    ink: "faint"
                                }
                            }
                            MouseArea { id: chipArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { rp.entry.f[`st-${phaseCol.key}`] = chip.modelData; rp.entry.f[`lim-${phaseCol.key}`] = 30; rp.bump(); } }
                        }
                    }
                }
                Item {
                    visible: phaseCol.shown.length > 0
                    width: parent.width
                    height: phaseMembersCol.implicitHeight + 8
                    S.MaterialSurface {
                        anchors { fill: parent; leftMargin: -8; rightMargin: -8 }
                        radius: S.DS.rGroup
                        role: 1
                        fillColor: S.DS.washTray
                    }
                    Column {
                        id: phaseMembersCol
                        y: 4
                        width: parent.width
                        spacing: 1
                        Repeater {
                            model: phaseCol.shown
                            Member { required property var modelData; m: modelData }
                        }
                    }
                }
                Quiet {
                    visible: !phaseCol.collapsed && phaseCol.big && (phaseCol.byState[phaseCol.pick] ?? []).length > phaseCol.limit
                    x: -8
                    glyph: "expand_more"
                    text: `${Math.min(30, (phaseCol.byState[phaseCol.pick] ?? []).length - phaseCol.limit)} more of ${(phaseCol.byState[phaseCol.pick] ?? []).length - phaseCol.limit}`
                    onClicked: { rp.entry.f[`lim-${phaseCol.key}`] = phaseCol.limit + 30; rp.bump(); }
                }
                Quiet {
                    visible: !phaseCol.collapsed && !phaseCol.big && phaseCol.ms.length > 5 && phaseCol.byState.done.length > 0
                    x: -8
                    glyph: rp.entry.f[`done-${phaseCol.key}`] ? "expand_less" : "check"
                    text: rp.entry.f[`done-${phaseCol.key}`] ? "Hide the finished" : `${phaseCol.byState.done.length} done`
                    onClicked: { rp.entry.f[`done-${phaseCol.key}`] = !rp.entry.f[`done-${phaseCol.key}`]; rp.bump(); }
                }
                S.TText { visible: !phaseCol.collapsed && phaseCol.ms.length === 0; text: "Not started"; role: "row"; size: 14; ink: "meta" }
            }
        }

        // the log, folded
        Item {
            visible: (rp.run?.logs ?? []).length > 0
            width: parent.width
            height: 40
            S.TText {
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                text: `Log · ${(rp.run?.logs ?? []).length} ${(rp.run?.logs ?? []).length === 1 ? "line" : "lines"}`
                role: "row"
                size: 14
                ink: logArea.containsMouse ? "main" : "sec"
            }
            S.TGlyph { anchors { right: parent.right; verticalCenter: parent.verticalCenter } text: rp.entry.f.log ? "expand_more" : "chevron_right"; size: 17; ink: "faint" }
            MouseArea { id: logArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { rp.entry.f.log = !rp.entry.f.log; rp.bump(); } }
        }
        S.TText {
            visible: (rp.run?.logs ?? []).length > 0 && !!rp.entry.f.log
            width: parent.width
            wrapMode: Text.Wrap
            text: (rp.run?.logs ?? []).join("\n")
            role: "mono"
            size: 13
            lineHeight: 1.2
            ink: "sec"
        }
    }
    function begin() { rp.came = rp.entry.came ?? ""; }
}

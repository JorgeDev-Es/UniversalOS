import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.tacit
import qs.modules.stratum as S

/**
 * The agent asks before running something: what and on what, then Allow once / Always / Deny.
 * Drawn as a borderless Stratum wash card; Allow once is the one accent action, the rest are quieter controls.
 * "Always" hands back Claude Code's own suggestion, so the rule lands where the CLI puts it.
 * The host's own asks come here too: a copy session reaching a network host (Door: once, this session or this
 * folder) and a write outside its folder (Wall: open that folder for the session).
 */
Item {
    id: card
    property var pending: ({})    // { request, tool, input, suggestions }
    // the room the conversation leaves the card: a plan grows into it, past the 220 px an action gets
    property real maxHeight: 0
    property string folder: ""      // the task's folder, to name where "Always" reaches
    property bool detailsExpanded: false
    readonly property string home: Quickshell.env("HOME") ?? ""
    signal answered(bool allow, var permissions, var input, string message)

    onPendingChanged: {
        card.detailsExpanded = false;
        card.sent = false;
        card._armEnterSettle();
    }

    function _humanToolName(raw) {
        const t = String(raw ?? "").trim();
        if (t.length === 0) return "";
        if (t === "Bash") return "Action";
        if (t === "Edit" || t === "MultiEdit") return "File edit";
        if (t === "Write") return "Write file";
        if (t === "WebFetch") return "Web page";
        if (t === "WebSearch") return "Web search";
        if (t === "Door") return "Network";
        if (t === "Wall") return "Folder access";
        if (t === "ExitPlanMode") return "";
        if (t === "RunAction") return "App action";
        if (t === "mcp__tacit__hand_over") return "Helper";
        let cleaned = t;
        if (cleaned.indexOf("mcp__") === 0) {
            const parts = cleaned.split("__").filter(p => p.length > 0);
            cleaned = parts[parts.length - 1] || cleaned;
        }
        cleaned = cleaned.replace(/[_-]+/g, " ").replace(/([a-z])([A-Z])/g, "$1 $2").trim();
        return cleaned.length > 0 ? (cleaned.charAt(0).toUpperCase() + cleaned.slice(1)) : "Action";
    }

    readonly property string toolBadge: _humanToolName(card.pending.tool)

    readonly property string label: {
        switch (card.pending.tool) {
        case "Bash": return "Run this action?";
        case "Edit": case "MultiEdit": return "Edit this file?";
        case "Write": return "Write this file?";
        case "WebFetch": return "Open this web page?";
        case "Door": return "Let it reach this address?";
        case "Wall": return "Let it write outside its folder?";
        case "ExitPlanMode": return "Start on this plan?";
        // Tacit's own hand_over: the first helper of a task asks
        case "mcp__tacit__hand_over": return (card.pending.input?.continue ?? "").length ? "Carry on with this helper?" : "Start a helper on this?";
        }
        const pretty = card._humanToolName(card.pending.tool);
        return pretty.length > 0 ? ("Allow " + pretty.toLowerCase() + "?") : "Allow this action?";
    }
    // the plan Plan mode ends with, drawn as the agent's replies are
    readonly property string plan: card.pending.tool === "ExitPlanMode" ? String(card.pending.input?.plan ?? "") : ""
    readonly property bool hasStructuredSummary: {
        const i = card.pending.input ?? {};
        const t = card.pending.tool;
        if (t === "Door" || t === "Wall" || t === "mcp__tacit__hand_over")
            return true;
        return Boolean(i.command ?? i.file_path ?? i.url ?? i.pattern ?? i.query ?? i.description);
    }
    readonly property string rawInputJson: {
        const i = card.pending.input;
        if (!i || typeof i !== "object" || Object.keys(i).length === 0)
            return "";
        try { return JSON.stringify(i, null, 2); } catch (e) { return ""; }
    }
    readonly property bool canExpandDetails: !card.plan.length
        && card.rawInputJson.length > 0
        && (!card.hasStructuredSummary || Object.keys(card.pending.input ?? {}).length > 1)
    readonly property string detail: {
        const i = card.pending.input ?? {};
        if (card.pending.tool === "Door") return `${i.host ?? ""}${i.port ? ":" + i.port : ""}` + ((i.step ?? "").length ? `\n${i.step}` : "");
        if (card.pending.tool === "Wall") return `${i.path ?? ""}\nOpens ${i.folder ?? "its folder"} for this task`;
        // a helper: its name and what it is asked to do, never the tool's raw input
        if (card.pending.tool === "mcp__tacit__hand_over")
            return [i.title ?? "", String(i.prompt ?? "").trim()].filter(x => x.length).join(": ") + (i.copy ? " (on a copy)" : "");
        const primary = i.description ?? i.command ?? i.file_path ?? i.url ?? i.pattern ?? i.query;
        if (primary !== undefined && String(primary).trim().length > 0) {
            const d = String(primary);
            return i.file_path && card.home.length && d.startsWith(card.home + "/") ? "~" + d.substring(card.home.length) : d;
        }
        const keys = Object.keys(i);
        if (keys.length === 0)
            return "";
        const lines = [];
        for (let k = 0; k < keys.length && lines.length < 3; k++) {
            const keyName = keys[k].replace(/[_-]+/g, " ");
            const val = i[keys[k]];
            const valStr = (typeof val === "object" && val !== null) ? "…" : String(val ?? "");
            if (valStr.length > 0)
                lines.push(keyName + ": " + (valStr.length > 90 ? (valStr.slice(0, 87) + "…") : valStr));
        }
        return lines.length > 0 ? lines.join("\n") : "Review details before allowing.";
    }
    // "Always" says how far it reaches, from the agent's suggestion
    readonly property string alwaysLabel: {
        const s = (card.pending.suggestions ?? [])[0] ?? {};
        const name = card.folder === card.home ? "Home" : card.folder.split("/").filter(x => x.length).pop() ?? "";
        const where = s.destination === "session" ? "for this task" : s.destination === "userSettings" ? "everywhere"
            : name.length ? `in ${name}` : "in this folder";
        if (s.type === "setMode" && s.mode === "acceptEdits") return "Allow all edits for this task";
        if (s.type === "addDirectories") return `Allow in ${(s.directories ?? [""])[0].split("/").pop() || "that folder"} ${where}`;
        if (s.type === "addRules" || s.type === "replaceRules") {
            const r = (s.rules ?? [])[0] ?? {};
            const c = String(r.ruleContent ?? "").replace(/:\*$/, "").replace(/^domain:/, "");
            switch (r.toolName) {
            case "Edit": case "MultiEdit": case "Write": return `Always allow edits ${where}`;
            case "Bash": return c.length ? `Always allow ${c.split(" ").slice(0, 3).join(" ")} ${where}` : `Always allow actions ${where}`;
            case "WebFetch": return c.length ? `Always allow ${c} ${where}` : `Always allow pages ${where}`;
            case "mcp__tacit__hand_over": return `Allow helpers ${where}`;
            }
        }
        return "Always allow";
    }
    readonly property bool canAlways: (card.pending.suggestions ?? []).length > 0
        && card.pending?.never_always !== true
        && card.pending?.tier !== 3
        && card.pending?.tool !== "RunAction"
    readonly property var buttons: {
        switch (card.pending.tool) {
        case "Door": return [
            { label: "Allow once", accent: true, allow: true, input: { scope: "once" } },
            { label: "For this task", accent: false, allow: true, input: { scope: "session" } },
            { label: "This folder", accent: false, allow: true, input: { scope: "folder" } },
            { label: "Deny", accent: false, allow: false }];
        case "Wall": return [
            { label: "Open the folder", accent: true, allow: true },
            { label: "Deny", accent: false, allow: false }];
        case "ExitPlanMode": return [
            { label: "Start on this plan", accent: true, allow: true },
            { label: "Keep planning", accent: false, allow: false,
              message: "The user wants to keep planning. Stay in plan mode and wait for them to say what to change." }];
        }
        return [
            { label: "Allow once", accent: true, allow: true },
            { label: card.alwaysLabel, accent: false, allow: true, always: true },
            { label: "Deny", accent: false, allow: false }
        ].filter(b => !b.always || card.canAlways);
    }
    // what an edit will change, drawn as a finished one is (DiffView): the path alone asked for a yes to an edit
    // you could not see. Clipped as the transcript clips them; cut: the characters left out, said under the diff
    readonly property var change: {
        const i = card.pending.input ?? {};
        const clip = t => String(t ?? "").substring(0, 3000);
        const left = t => Math.max(0, String(t ?? "").length - 3000);
        const all = k => (i.edits ?? []).map(e => e[k] ?? "").join("\n");
        switch (card.pending.tool) {
        case "Edit": return { old: clip(i.old_string), new: clip(i.new_string), cut: left(i.old_string) + left(i.new_string) };
        case "MultiEdit": return { old: clip(all("old_string")), new: clip(all("new_string")), cut: left(all("old_string")) + left(all("new_string")) };
        case "Write": return { new: clip(i.content), cut: left(i.content) };
        }
        return null;
    }
    // answered: the card stays until the host takes the request away; a second click answered a closed
    // request and put up "That request had already closed"
    property bool sent: false
    // the card on top (a second card waiting waits its turn) answers to the keys the box hands it while nothing is
    // typed there (Composer.cardKey), one set on every card: Enter its first answer, Esc the one that says no
    property bool keys: true
    property bool enterArmed: true
    property bool _enterSettled: false
    readonly property bool keyed: card.keys && card.visible && !card.sent
    readonly property bool _blockEnterAutoApprove: {
        const p = card.pending || ({});
        const t = String(p.tool ?? "");
        const risk = String(p.risk ?? p.input?.risk ?? "").toLowerCase();
        const tier = Number(p.tier ?? p.input?.tier ?? 0);
        return t === "Wall"
            || t === "RunAction"
            || p.never_always === true
            || (Number.isFinite(tier) && tier >= 3)
            || risk === "high"
            || risk === "critical"
            || risk === "destructive"
            || p.high_risk === true
            || p.destructive === true;
    }
    readonly property bool canEnterApprove: card.keyed && card.enterArmed && card._enterSettled && !card._blockEnterAutoApprove

    Timer {
        id: enterSettleTimer
        interval: 250
        repeat: false
        onTriggered: card._enterSettled = true
    }
    function _armEnterSettle() {
        card._enterSettled = false;
        enterSettleTimer.restart();
    }
    Component.onCompleted: card._armEnterSettle()
    onVisibleChanged: {
        if (card.visible)
            card._armEnterSettle();
    }

    // Enter and Esc only: a digit stays the box's, so a message started with "2" can never grant Always allow.
    // Bare Enter is refused on Wall, RunAction, Tier-3/high-risk, never_always, and during the 250ms settle window.
    function key(k) {
        if (!card.keyed) return false;
        if (k === "enter") {
            if (!card.canEnterApprove) return false;
            const b = card.buttons[0];
            if (!b) return false;
            card.pick(b);
            return true;
        }
        if (k === "esc") {
            const b = card.buttons.find(x => !x.allow);
            if (!b) return false;
            card.pick(b);
            return true;
        }
        return false;
    }
    enabled: !card.sent
    // still here well after the answer (it did not reach the host): it can be answered again
    Timer { running: card.sent; interval: 5000; onTriggered: card.sent = false }
    function pick(b) {
        if (card.sent) return;
        card.sent = true;
        card.answered(b.allow, b.always ? card.pending.suggestions : null, b.input ?? null, b.message ?? "");
    }

    readonly property real effectiveMaxHeight: card.maxHeight > 0 ? card.maxHeight : 100000
    implicitHeight: Math.min(card.effectiveMaxHeight, column.implicitHeight + 28)
    clip: true

    Rectangle {
        anchors.fill: parent
        radius: S.DS.rCard
        color: card.sent ? S.DS.washWell : S.DS.washTray
    }

    ColumnLayout {
        id: column
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
        spacing: 12
        RowLayout {
            id: headerRow
            spacing: 10
            S.TGlyph {
                text: card.pending.tool === "Bash" ? "play_circle"
                    : card.pending.tool === "Edit" || card.pending.tool === "MultiEdit" || card.pending.tool === "Write" ? "edit_note"
                    : card.pending.tool === "WebFetch" ? "language"
                    : "gpp_maybe"
                size: 18
                ink: "attention"
            }
            S.TText {
                Layout.fillWidth: true
                text: card.label
                role: "row"
                size: 15
                wght: 580
                ink: "main"
            }
        }
        // Scrollable body container so detail + raw details + diff never overflow card.maxHeight or push actions off-screen
        Flickable {
            id: bodyScroll
            visible: card.plan.length > 0 || card.detail.length > 0 || card.canExpandDetails || card.change !== null
            Layout.fillWidth: true
            readonly property real maxBodyRoom: card.maxHeight > 0
                ? Math.max(64, card.maxHeight - headerRow.implicitHeight - actionsFlow.implicitHeight - 48)
                : bodyCol.implicitHeight
            Layout.preferredHeight: Math.min(bodyCol.implicitHeight, bodyScroll.maxBodyRoom)
            contentWidth: width
            contentHeight: bodyCol.implicitHeight
            clip: true
            interactive: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: StyledScrollBar {}

            ColumnLayout {
                id: bodyCol
                width: bodyScroll.width
                spacing: 10

                // Summary / plan well: recessed borderless wash sibling behind Flickable so well never collapses to 0px
                Item {
                    id: detailWell
                    visible: card.plan.length > 0 || card.detail.length > 0
                    Layout.fillWidth: true
                    readonly property Item shown: card.plan.length ? planText : detailText
                    Layout.preferredHeight: Math.min(detailFlick.shown.implicitHeight, card.plan.length ? Math.max(220, card.maxHeight - 110) : 220)

                    Rectangle {
                        visible: !card.plan.length
                        anchors.fill: parent
                        radius: S.DS.rGroup
                        color: S.DS.washWell
                    }

                    Flickable {
                        id: detailFlick
                        anchors.fill: parent
                        property alias shown: detailWell.shown
                        contentWidth: width
                        contentHeight: detailWell.shown.implicitHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: StyledScrollBar {}
                        GlideWheel { view: detailFlick; chain: true; gain: 1.6; gainPerSpeed: 3; gainMax: 6 }
                        TextEdit {
                            id: detailText
                            visible: !card.plan.length
                            readonly property bool _mono: card.pending.tool === "Bash" || card.pending.tool === "Edit" || card.pending.tool === "Write"
                            readonly property int _px: Math.max(13, Math.round(13 * S.DS.fontScale))
                            width: detailFlick.width
                            leftPadding: 12; rightPadding: 12; topPadding: 9; bottomPadding: 9
                            readOnly: true
                            selectByMouse: true
                            activeFocusOnTab: false
                            text: card.detail
                            textFormat: Text.PlainText
                            wrapMode: TextEdit.Wrap
                            renderType: Text.NativeRendering
                            font.family: _mono ? S.DS.fontCode : S.DS.fontMain
                            font.pixelSize: _px
                            font.variableAxes: ({ "wght": 450 })
                            font.letterSpacing: _mono ? (_px * 0.004) : S.DS.darkOpticalTracking(_px)
                            font.hintingPreference: Font.PreferNoHinting
                            color: S.DS.inkMain
                            selectionColor: Qt.alpha(S.DS.accent, 0.28)
                            selectedTextColor: S.DS.inkMain

                            MouseArea {
                                anchors.fill: parent
                                acceptedButtons: Qt.NoButton
                                hoverEnabled: true
                                cursorShape: Qt.IBeamCursor
                            }
                        }
                        ClaudeText {
                            id: planText
                            visible: card.plan.length > 0
                            width: detailFlick.width
                            compact: true
                            markdown: card.plan
                        }
                    }
                }
                // Expandable Details toggle for raw JSON payload
                RowLayout {
                    visible: card.canExpandDetails
                    Layout.fillWidth: true
                    S.TButton {
                        variant: "word"
                        compact: true
                        muted: true
                        icon: card.detailsExpanded ? "expand_less" : "expand_more"
                        text: card.detailsExpanded ? "Hide details" : "Details"
                        onClicked: card.detailsExpanded = !card.detailsExpanded
                    }
                    Item { Layout.fillWidth: true }
                }
                Item {
                    id: rawDetailsWell
                    visible: card.canExpandDetails && card.detailsExpanded
                    Layout.fillWidth: true
                    Layout.preferredHeight: visible ? Math.min(rawDetailsTxt.height, 160) : 0

                    Rectangle {
                        anchors.fill: parent
                        radius: S.DS.rGroup
                        color: S.DS.washWell
                    }

                    Flickable {
                        id: rawDetailsFlick
                        anchors.fill: parent
                        contentWidth: width
                        contentHeight: rawDetailsTxt.height
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: StyledScrollBar {}

                        TextEdit {
                            id: rawDetailsTxt
                            readonly property int _px: Math.max(13, Math.round(13 * S.DS.fontScale))
                            width: rawDetailsFlick.width
                            leftPadding: 12; rightPadding: 12; topPadding: 8; bottomPadding: 8
                            height: Math.max(20, Math.ceil(contentHeight) + topPadding + bottomPadding)
                            readOnly: true
                            selectByMouse: true
                            activeFocusOnTab: false
                            text: card.rawInputJson
                            textFormat: TextEdit.PlainText
                            wrapMode: TextEdit.Wrap
                            renderType: Text.NativeRendering
                            font.family: S.DS.fontCode
                            font.pixelSize: _px
                            font.variableAxes: ({ "wght": 450 })
                            font.letterSpacing: _px * 0.004
                            font.hintingPreference: Font.PreferNoHinting
                            color: S.DS.inkSec
                            selectionColor: Qt.alpha(S.DS.accent, 0.28)
                            selectedTextColor: S.DS.inkMain

                            MouseArea {
                                anchors.fill: parent
                                acceptedButtons: Qt.NoButton
                                hoverEnabled: true
                                cursorShape: Qt.IBeamCursor
                            }
                        }
                    }
                }
                DiffView {
                    visible: card.change !== null
                    calm: true
                    Layout.fillWidth: true
                    Layout.preferredHeight: visible ? Math.min(implicitHeight, 220) : 0
                    item: card.change ?? ({})
                }
                // a Write of 10,000 characters read as if its first 3000 were the whole file
                S.TText {
                    visible: (card.change?.cut ?? 0) > 0
                    Layout.fillWidth: true
                    text: `… ${card.change?.cut ?? 0} more characters not shown`
                    role: "meta"
                    size: 13
                    ink: "meta"
                }
            }
        }
        Flow {
            id: actionsFlow
            Layout.fillWidth: true
            spacing: 8
            Repeater {
                model: card.buttons.filter(b => b.allow)
                delegate: Item {
                    id: allowBtn
                    required property var modelData
                    readonly property real padX: modelData.accent ? 28 : 24
                    readonly property real glyphW: enterKeycap.visible ? (Math.ceil(enterKeycap.implicitWidth) + 6) : 0
                    width: Math.min(parent.width, Math.ceil(allowLbl.implicitWidth) + glyphW + padX)
                    height: 32
                    activeFocusOnTab: (visible && !card.sent) || activeFocus
                    Keys.onReturnPressed: event => { if (card._enterSettled) card.pick(modelData); event.accepted = true; }
                    Keys.onEnterPressed: event => { if (card._enterSettled) card.pick(modelData); event.accepted = true; }
                    Keys.onSpacePressed: event => { if (card._enterSettled) card.pick(modelData); event.accepted = true; }
                    scale: (btnArea.pressed && !card.sent) ? 0.97 : 1.0
                    Behavior on scale {
                        NumberAnimation {
                            duration: btnArea.pressed ? 0 : S.DS.dur(S.DS.msPress)
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: S.DS.easeArrive
                        }
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: S.DS.rControl
                        color: modelData.accent
                            ? (btnArea.pressed && !card.sent ? Qt.darker(S.DS.accent, 1.08) : btnArea.containsMouse && !card.sent ? Qt.lighter(S.DS.accent, 1.06) : S.DS.accent)
                            : (btnArea.pressed && !card.sent ? S.DS.washActive : btnArea.containsMouse && !card.sent ? S.DS.washHover : S.DS.washSubtle)
                        Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                    }
                    S.TFocusRing { shown: allowBtn.activeFocus; corner: S.DS.rControl; outset: 0 }
                    Row {
                        id: btnRow
                        anchors.centerIn: parent
                        spacing: 6
                        S.TText {
                            id: allowLbl
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(Math.ceil(implicitWidth), Math.max(40, allowBtn.width - allowBtn.glyphW - allowBtn.padX))
                            elide: Text.ElideRight
                            text: modelData.label
                            role: "row"
                            size: 14
                            wght: modelData.accent ? 600 : 500
                            ink: modelData.accent ? "onAccent" : (btnArea.containsMouse ? "main" : "sec")
                        }
                        Rectangle {
                            id: enterKeycap
                            visible: modelData.accent && card.canEnterApprove
                            anchors.verticalCenter: parent.verticalCenter
                            implicitWidth: Math.max(20, Math.ceil(enterGlyph.implicitWidth) + 8)
                            implicitHeight: 19
                            width: implicitWidth
                            height: implicitHeight
                            radius: 5
                            color: Qt.alpha(S.DS.accentInk, 0.18)
                            S.TText {
                                id: enterGlyph
                                anchors.centerIn: parent
                                anchors.verticalCenterOffset: opticalDy
                                opticalCenter: true
                                text: "↵"
                                role: "mono"
                                size: 13
                                wght: 600
                                ink: "onAccent"
                            }
                        }
                    }
                    MouseArea {
                        id: btnArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: !card.sent
                        cursorShape: !card.sent ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onPressed: S.DS.markPointer()
                        onClicked: card.pick(modelData)
                    }
                }
            }
            Repeater {
                model: card.buttons.filter(b => !b.allow)
                delegate: Item {
                    id: denyBtn
                    required property var modelData
                    width: denyRow.implicitWidth + 18
                    height: 32
                    activeFocusOnTab: (visible && !card.sent) || activeFocus
                    Keys.onReturnPressed: event => { if (card._enterSettled) card.pick(modelData); event.accepted = true; }
                    Keys.onEnterPressed: event => { if (card._enterSettled) card.pick(modelData); event.accepted = true; }
                    Keys.onSpacePressed: event => { if (card._enterSettled) card.pick(modelData); event.accepted = true; }
                    scale: (denyArea.pressed && !card.sent) ? 0.97 : 1.0
                    Behavior on scale {
                        NumberAnimation {
                            duration: denyArea.pressed ? 0 : S.DS.dur(S.DS.msPress)
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: S.DS.easeArrive
                        }
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: S.DS.rControl
                        color: denyArea.pressed ? S.DS.washActive : S.DS.washHover
                        opacity: (denyArea.containsMouse || denyArea.pressed) && !card.sent ? 1.0 : 0.0
                        Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                    }
                    S.TFocusRing { shown: denyBtn.activeFocus; corner: S.DS.rControl; outset: 0 }
                    Row {
                        id: denyRow
                        anchors.centerIn: parent
                        spacing: 5
                        S.TText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.label
                            role: "row"
                            size: 14
                            wght: 500
                            ink: denyArea.containsMouse ? "main" : "sec"
                        }
                        S.TText {
                            visible: card.keyed
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Esc"
                            role: "mono"
                            size: 13
                            ink: "faint"
                        }
                    }
                    MouseArea {
                        id: denyArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: !card.sent
                        cursorShape: !card.sent ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onPressed: S.DS.markPointer()
                        onClicked: card.pick(modelData)
                    }
                }
            }
        }
    }
}

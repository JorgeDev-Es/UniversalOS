pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.stratum as S
import "../../../claude"

/**
 * Ask: the notch's quick Claude chat (Super+Shift+Space, the palette's Claude row, a capture).
 * Built on the Stratum Arena dual-plane hierarchy: lifted Plane 0 warm reading sheet inset 10px
 * inside the Plane -1 cool bezel, a recessed role 0 washWell prompt trough at the top, and
 * borderless tonal suggestions or GPU-faded conversation turns underneath.
 */
Item {
    id: ask
    signal close()

    readonly property bool talking: Claude.earlier.length > 0 || Claude.items.length > 0 || Claude.pendingQ.length > 0
    // the notch window is 440 tall; its header takes 34
    readonly property real room: 406
    // IslandContent opens Ask 600 wide. The content keeps that width while the notch widens
    // round it, so text is laid out once instead of re-wrapping on every frame of the open.
    readonly property real fullWidth: 600

    implicitHeight: sheetCard.implicitHeight + 14
    clip: true

    function focusInput() { input.forceActiveFocus(); }
    Component.onCompleted: { input.text = Claude.draftText; input.cursorPosition = input.text.length; }
    Connections {
        target: Claude
        // a conversation just (re)built lands at its end
        function onLoaded() { talk.instant = true; settleTalk.restart(); }
        function onDraftTextChanged() { if (input.text !== Claude.draftText) input.text = Claude.draftText; }
    }

    // ── the conversation, as turns: your question, the steps, the answer ────
    readonly property var turns: {
        const out = [];
        for (const it of Claude.earlier.concat(Claude.items)) {
            if (it.kind === "result") continue;
            if (it.role === "user" && (it.kind === "text" || it.kind === "command")) { out.push({ q: Claude.strip(it.text), steps: [], answer: [] }); continue; }
            if (it.role === "user") continue;
            if (!out.length) out.push({ q: "", steps: [], answer: [] });
            const t = out[out.length - 1];
            if (it.kind === "tool" || it.kind === "thinking") t.steps.push(it);
            else if (it.kind === "text") t.answer.push(it.text);
        }
        if (Claude.pendingQ.length && !out.some(t => t.q === Claude.pendingQ)) out.push({ q: Claude.pendingQ, steps: [], answer: [] });
        return out.slice(-3);
    }
    // "read 2 files · ran 1 command": what a turn did, in one line
    function stepLine(steps) {
        const n = { read: 0, ran: 0, edited: 0, looked: 0, other: 0 };
        for (const s of steps) {
            if (s.kind !== "tool") continue;
            const t = s.tool;
            if (t === "Read" || t === "view_image") n.read++;
            else if (["Bash", "shell", "exec_command", "shell_command"].includes(t)) n.ran++;
            else if (["Edit", "Write", "MultiEdit", "apply_patch"].includes(t)) n.edited++;
            else if (["Grep", "Glob", "WebSearch", "WebFetch"].includes(t)) n.looked++;
            else n.other++;
        }
        const parts = [];
        if (n.read) parts.push(n.read === 1 ? "read 1 file" : `read ${n.read} files`);
        if (n.ran) parts.push(n.ran === 1 ? "ran 1 command" : `ran ${n.ran} commands`);
        if (n.edited) parts.push(n.edited === 1 ? "edited 1 file" : `edited ${n.edited} files`);
        if (n.looked) parts.push(n.looked === 1 ? "searched once" : `searched ${n.looked} times`);
        if (n.other) parts.push(n.other === 1 ? "used 1 tool" : `used ${n.other} tools`);
        return parts.join(" · ");
    }
    function lastStep(steps) {
        for (let i = steps.length - 1; i >= 0; i--)
            if (steps[i].kind === "tool") return steps[i].desc || steps[i].summary || steps[i].tool;
        return "Thinking";
    }
    // what is on screen of the live answer: whole words, with an open code fence, ** or `
    // closed for now so half-written markup never flashes
    readonly property string liveShown: {
        let s = Claude.liveText.substring(0, Claude.shown);
        if (((s.match(/^```/gm) ?? []).length) % 2) s += "\n```";
        const prose = s.split(/^```[\s\S]*?^```/m).join("");
        if (((prose.match(/\*\*/g) ?? []).length) % 2) s += "**";
        if (((prose.match(/`/g) ?? []).length) % 2) s += "`";
        return s;
    }
    // prose and fenced code, drawn as the Claude app draws them
    function blocksOf(md) {
        return StringUtils.splitMarkdownBlocks(md).map(b => b.type === "code" ? { code: true, content: b.content.replace(/\n+$/, ""), lang: b.lang ?? "" }
                                                                              : { code: false, content: b.content.trim() })
            .filter(b => b.code || b.content.length);
    }

    // ── what you probably mean, before you have asked anything ──────────────
    FileView {
        id: originsFile
        path: `${Directories.state}/user/files/origins.json`
        printErrors: false
    }
    readonly property var latest: {
        let idx = {};
        try { const d = JSON.parse(originsFile.text() || "{}"); idx = d.index ?? d; } catch (e) {}
        const p = Object.keys(idx).filter(k => idx[k]?.kind === "screenshot" || idx[k]?.kind === "download")
            .sort((a, b) => (idx[b].at ?? 0) - (idx[a].at ?? 0))[0];
        return p ? { path: p, kind: idx[p].kind, at: idx[p].at ?? 0, title: idx[p].title ?? "" } : null;
    }
    // origins.json records what happened, not what is still on disk. A deleted screenshot must
    // not be offered: the row would draw an empty thumbnail and the question would reach the
    // agent with a path that is not there.
    property string latestGone: ""
    onLatestChanged: {
        ask.latestGone = "";
        if (ask.latest) {
            latestCheck.command = ["test", "-e", ask.latest.path];
            latestCheck.running = true;
        }
    }
    Process {
        id: latestCheck
        onExited: exitCode => {
            if (exitCode !== 0)
                ask.latestGone = latestCheck.command[2];
        }
    }
    readonly property var suggestions: {
        const rows = [{ glyph: "crop_free", title: "Look at part of the screen", sub: "draw a box", act: "region" }];
        const w = ToplevelManager.activeToplevel;
        if (w) rows.push({ glyph: "select_window", title: "This window", sub: w.title ?? w.appId ?? "", act: "window" });
        if (ask.latest && ask.latest.path !== ask.latestGone) {
            const rawName = ask.latest.path.split("/").pop();
            const shotM = /^screenshot-\d{4}-\d{2}-\d{2}_(\d{2})\.(\d{2})\.\d{2}\.\w+$/i.exec(rawName);
            const cleanTitle = shotM ? `Latest screenshot (${shotM[1]}:${shotM[2]})` : rawName;
            rows.push({ glyph: ask.latest.kind === "screenshot" ? "screenshot_monitor" : "download", title: cleanTitle,
                sub: Voice.facts([ask.latest.title, Voice.age(ask.latest.at)]), act: "file", path: ask.latest.path, thumb: Claude.isImage(ask.latest.path) });
        }
        rows.push({ glyph: "open_in_new", title: "Open Praxis", sub: "every session", act: "app" });
        return rows;
    }
    // A capture happens with the notch folded, so the sheet is not in the picture; the file then
    // comes back through `island askWith`, which reopens Ask with it attached.
    function pick(row) {
        if (row.act === "file") { Claude.chips = Claude.chips.concat([Claude.fileChip(row.path)]); input.forceActiveFocus(); return; }
        if (row.act === "app") { Claude.openInApp(); ask.close(); return; }
        ask.close();
        if (row.act === "region")
            // This instance by its own path: under any other config name the capture never came back
            Quickshell.execDetached(["qs", "-p", Quickshell.shellPath(""), "ipc", "call", "region", "claude"]);
        else if (row.act === "window")
            // The wait is for the notch to fold out of the shot. Nothing focused by then - an
            // empty workspace, or the focus still on a layer surface - gives hyprctl no geometry
            // at all, and this used to hand grim "null,null nullxnull" and end there: the notch
            // was already folded, so the failure had nowhere to appear. It says so now.
            Quickshell.execDetached(["bash", "-c", `sleep 0.55; g=$(hyprctl activewindow -j | jq -r 'if (.at | type) == "array" then "\\(.at[0]),\\(.at[1]) \\(.size[0])x\\(.size[1])" else "" end'); if [ -z "$g" ]; then notify-send 'Ask' 'No window was focused, so there was nothing to look at.' -a "Tacit"; exit 1; fi; d="$HOME/.cache/agent-host/region"; mkdir -p "$d"; f="$d/window-$(date '+%Y-%m-%d_%H.%M.%S').png"; grim -g "$g" "$f" || { notify-send 'Ask' 'That window could not be captured.' -a "Tacit"; exit 1; }; qs -p '${StringUtils.shellSingleQuoteEscape(Quickshell.shellPath(""))}' ipc call island askWith "$f"`]);
    }

    // Quiet Stratum text link in the sheet's tone (subordinate to active context line).
    component Link: S.TText {
        id: link
        signal clicked()
        role: "meta"
        size: 13
        scalable: false
        wght: 440
        ink: linkArea.containsMouse ? "main" : "meta"
        Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
        MouseArea {
            id: linkArea
            anchors { fill: parent; margins: -4 }
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPressed: S.DS.markPointer()
            onClicked: link.clicked()
        }
    }

    // Direct monolithic notch content (zero floating inner sheet box).
    Item {
        id: sheetCard
        x: Math.round((ask.width - width) / 2)
        y: 2
        width: ask.fullWidth - 20
        implicitHeight: body.implicitHeight + 22
        height: implicitHeight

        Column {
            id: body
            x: 12
            y: 10
            width: sheetCard.width - 24

            // ── Recessed role 0 washWell prompt trough + chips + continuity ────
            Column {
                id: header
                width: parent.width
                bottomPadding: 10
                spacing: 8

                Item {
                    id: inputWell
                    width: parent.width
                    implicitHeight: Math.max(44, inputRow.implicitHeight + 16)
                    height: implicitHeight

                    S.MaterialSurface {
                        anchors.fill: parent
                        role: 0
                        radius: S.DS.rCard
                        fillColor: S.DS.washWell
                        edgeColor: input.activeFocus ? Qt.rgba(1, 1, 1, 0.14) : S.DS.hairlineSoft
                        hovered: input.activeFocus
                    }

                    RowLayout {
                        id: inputRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 12
                        anchors.rightMargin: 8
                        spacing: 10

                        Item {
                            id: glyph
                            readonly property bool windowVisible: Window.window?.visible ?? false
                            Layout.alignment: Qt.AlignTop
                            Layout.topMargin: 2
                            implicitWidth: 22
                            implicitHeight: 22
                            S.TGlyph {
                                anchors.centerIn: parent
                                text: Claude.busy ? "progress_activity" : "diamond"
                                size: 19
                                ink: Claude.busy || input.text.length > 0 ? "accent" : "meta"
                                RotationAnimation on rotation {
                                    from: 0; to: 360; duration: 1100
                                    loops: Animation.Infinite
                                    running: Claude.busy && ask.visible && glyph.windowVisible
                                }
                            }
                        }

                        TextArea {
                            id: input
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            wrapMode: TextEdit.Wrap
                            renderType: Text.NativeRendering
                            font.family: S.DS.fontMain
                            font.pixelSize: 16
                            font.hintingPreference: Font.PreferNoHinting
                            color: S.DS.inkMain
                            selectionColor: Qt.alpha(S.DS.accent, 0.28)
                            selectedTextColor: S.DS.inkMain
                            placeholderText: Claude.busy ? "Add to the queue" : Claude.continuing ? "Ask a follow-up" : "Ask Assistant"
                            placeholderTextColor: S.DS.inkFaint
                            padding: 0
                            topPadding: 2
                            bottomPadding: 2
                            background: null
                            onTextChanged: if (Claude.draftText !== text) Claude.draftText = text
                            Keys.onPressed: e => {
                                if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && !(e.modifiers & Qt.ShiftModifier)) { Claude.send(input.text); e.accepted = true; }
                                else if (e.key === Qt.Key_Escape) { ask.close(); e.accepted = true; }
                            }
                        }

                        // Working: stop it; otherwise take the conversation or staged draft/chips to Praxis.
                        S.TButton {
                            visible: Claude.sid.length > 0 || Claude.chips.some(c => c.kind !== "context") || input.text.trim().length > 0
                            Layout.alignment: Qt.AlignTop
                            variant: Claude.busy ? "risk" : "subtle"
                            compact: true
                            pill: true
                            scalable: false
                            implicitHeight: 26
                            text: Claude.busy ? "Stop" : "Open in app"
                            icon: Claude.busy ? "stop_circle" : "arrow_outward"
                            onClicked: {
                                if (Claude.busy) Claude.stop();
                                else { Claude.openInApp(); ask.close(); }
                            }
                        }
                    }
                }

                // Attached context chips (what Claude sees alongside the question).
                Flow {
                    visible: Claude.chips.length > 0
                    x: 4
                    width: parent.width - 8
                    spacing: 6
                    Repeater {
                        model: Claude.chips
                        delegate: Item {
                            id: chip
                            required property var modelData
                            required property int index
                            readonly property bool thumb: chip.modelData.kind === "image"
                            width: chip.thumb ? 64 : Math.min(chipRow.implicitWidth + 20, 260)
                            height: chip.thumb ? 48 : 28
                            scale: 0.85
                            opacity: 0
                            Component.onCompleted: { chip.scale = 1; chip.opacity = 1; }
                            Behavior on scale { NumberAnimation { duration: S.DS.dur(240); easing.type: Easing.OutBack; easing.overshoot: 1.3 } }
                            Behavior on opacity { NumberAnimation { duration: S.DS.dur(160) } }

                            HoverHandler { id: chipArea }

                            S.MaterialSurface {
                                anchors.fill: parent
                                role: 1
                                radius: chip.thumb ? S.DS.rThumb : S.DS.rPill
                                hovered: chipArea.hovered
                                fillColor: chipArea.hovered ? S.DS.washHover : S.DS.washSubtle
                                edgeColor: S.DS.hairlineSoft
                            }

                            ClippingRectangle {
                                visible: chip.thumb
                                anchors.fill: parent
                                radius: S.DS.rThumb
                                color: "transparent"
                                antialiasing: true
                                Image {
                                    id: chipThumb
                                    visible: chip.thumb && chipThumb.status === Image.Ready
                                    anchors.fill: parent
                                    source: chip.thumb ? FileUtils.fileUrl(chip.modelData.path) : ""
                                    fillMode: Image.PreserveAspectCrop
                                    sourceSize.height: 96
                                    asynchronous: true
                                }
                            }
                            // still loading, or gone from disk: its glyph rather than a blank tile
                            S.TGlyph {
                                visible: chip.thumb && chipThumb.status !== Image.Ready
                                anchors.centerIn: parent
                                text: "image"
                                size: 19
                                ink: "meta"
                            }
                            Row {
                                id: chipRow
                                visible: !chip.thumb
                                anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                                spacing: 5
                                S.TGlyph { text: chip.modelData.glyph; size: 15; ink: "sec"; anchors.verticalCenter: parent.verticalCenter }
                                S.TText {
                                    text: chip.modelData.label
                                    width: Math.min(implicitWidth, 190)
                                    elide: Text.ElideRight
                                    role: "meta"
                                    size: 13
                                    scalable: false
                                    ink: chipArea.hovered ? "main" : "sec"
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.verticalCenterOffset: opticalDy
                                    opticalCenter: true
                                }
                                S.TGlyph { text: "close"; size: 13; ink: chipArea.hovered ? "main" : "faint"; anchors.verticalCenter: parent.verticalCenter }
                            }
                            Item {
                                visible: chip.thumb
                                anchors { right: parent.right; top: parent.top; margins: 3 }
                                width: 16; height: 16
                                S.MaterialSurface {
                                    anchors.fill: parent
                                    role: 3
                                    radius: S.DS.rPill
                                    fillColor: Qt.rgba(S.DS.baseCool.r, S.DS.baseCool.g, S.DS.baseCool.b, 0.85)
                                    edgeColor: S.DS.hairlineSoft
                                }
                                S.TGlyph { anchors.centerIn: parent; text: "close"; size: 11; ink: "main" }
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onPressed: S.DS.markPointer()
                                onClicked: Claude.removeChip(chip.index)
                            }
                            S.TTooltip { text: "Leave this out"; hovered: chipArea.hovered; below: true }
                        }
                    }
                }

                // Continuity line: always explicit, one click to flip.
                Row {
                    x: 4
                    spacing: 6
                    S.TText {
                        text: Claude.note.length ? Claude.note
                            : Claude.continuing ? `Continuing “${Claude.current?.title ?? ""}” · ${Claude.ago(Claude.current?.lastAt)}`
                                                  + (Claude.current && Claude.current.cwd !== Claude.cwd ? ` · in ${Claude.folderName(Claude.current.cwd)}` : "")
                            : `New chat in ${Claude.folderName(Claude.cwd)}`
                        role: "meta"
                        size: 13
                        scalable: false
                        wght: 520
                        ink: "sec"
                    }
                    S.TText { visible: flip.visible; text: "·"; role: "meta"; size: 13; scalable: false; ink: "faint" }
                    Link {
                        id: flip
                        visible: Claude.continuing || !!(Claude.current && Claude.current.id)
                        text: Claude.continuing ? "New chat" : `Continue “${Claude.current?.title ?? ""}”`
                        onClicked: { Claude.continuing ? Claude.newChat() : Claude.continueChat(); input.forceActiveFocus(); }
                    }
                }
            }

            // Whisper-quiet hairline between prompt zone and results/conversation.
            Rectangle { width: parent.width; height: 1; color: S.DS.hairlineSoft }

            // agent-host is not there (notch20): state clearly that nothing was sent and offer one way forward.
            Column {
                visible: !Claude.connected
                x: 4
                width: parent.width - 8
                topPadding: 12
                bottomPadding: 12
                spacing: 10
                S.TText {
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: "Your question wasn't sent. Assistant isn't running yet."
                    size: 14
                    scalable: false
                    ink: "main"
                }
                Row {
                    spacing: 8
                    S.TButton {
                        variant: "primary"
                        pill: true
                        compact: true
                        scalable: false
                        text: "Start Assistant"
                        onClicked: Claude.startHost()
                    }
                    S.TButton {
                        variant: "word"
                        pill: true
                        compact: true
                        scalable: false
                        text: "Cancel"
                        onClicked: ask.close()
                    }
                }
            }

            Rectangle {
                visible: !Claude.connected && !ask.talking
                width: parent.width
                height: 1
                color: S.DS.hairlineSoft
            }

            // ── before anything is asked: borderless Stratum suggestion rows ────────
            Column {
                visible: !ask.talking
                width: parent.width
                topPadding: 6
                spacing: 2
                Repeater {
                    model: ask.talking ? [] : ask.suggestions
                    delegate: Item {
                        id: row
                        required property var modelData
                        required property int index
                        width: parent.width
                        height: 38
                        opacity: 0
                        transform: Translate { id: rowRise; y: 6 }
                        Component.onCompleted: rowIn.start()
                        SequentialAnimation {
                            id: rowIn
                            PauseAnimation { duration: S.DS.dur(45 + row.index * 30) }
                            ParallelAnimation {
                                NumberAnimation { target: row; property: "opacity"; to: 1; duration: S.DS.dur(Appearance.animation.elementMoveFast.duration); easing.type: Easing.OutCubic }
                                NumberAnimation { target: rowRise; property: "y"; to: 0; duration: S.DS.dur(Appearance.animation.elementMoveEnter.duration); easing.type: Appearance.animation.elementMoveEnter.type; easing.bezierCurve: Appearance.animation.elementMoveEnter.bezierCurve }
                            }
                        }

                        S.MaterialSurface {
                            anchors.fill: parent
                            role: 1
                            radius: S.DS.rControl
                            hovered: rowArea.containsMouse
                            pressed: rowArea.pressed
                            fillColor: rowArea.pressed ? S.DS.washActive
                                : rowArea.containsMouse ? S.DS.washHover
                                : "transparent"
                        }

                        // Glyph or thumbnail when loaded.
                        S.TGlyph {
                            id: rowGlyph
                            anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                            text: row.modelData.glyph
                            size: 17
                            ink: rowArea.containsMouse ? "main" : "sec"
                            opacity: rowThumb.status === Image.Ready ? 0 : 1
                        }
                        ClippingRectangle {
                            visible: (row.modelData.thumb ?? false) && rowThumb.status === Image.Ready
                            anchors.centerIn: rowGlyph
                            width: 24; height: 24
                            radius: S.DS.rChip
                            color: "transparent"
                            antialiasing: true
                            Image {
                                id: rowThumb
                                anchors.fill: parent
                                source: row.modelData.thumb ? FileUtils.fileUrl(row.modelData.path) : ""
                                fillMode: Image.PreserveAspectCrop
                                sourceSize.height: 52
                                asynchronous: true
                            }
                        }
                        S.TText {
                            id: rowTitle
                            anchors { left: parent.left; leftMargin: 44; verticalCenter: parent.verticalCenter; verticalCenterOffset: opticalDy }
                            width: Math.min(implicitWidth, Math.max(100, parent.width - 44 - (rowSub.text.length > 0 ? Math.min(rowSub.implicitWidth, 180) + 28 : 16)))
                            elide: Text.ElideRight
                            opticalCenter: true
                            text: row.modelData.title
                            size: 14
                            scalable: false
                            wght: rowArea.containsMouse ? 520 : 480
                            ink: "main"
                        }
                        S.TText {
                            id: rowSub
                            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter; verticalCenterOffset: opticalDy }
                            width: Math.min(implicitWidth, Math.max(0, parent.width - rowTitle.x - rowTitle.width - 24))
                            horizontalAlignment: Text.AlignRight
                            opticalCenter: true
                            text: row.modelData.sub ?? ""
                            elide: Text.ElideRight
                            role: "meta"
                            size: 13
                            scalable: false
                            ink: "meta"
                        }
                        MouseArea {
                            id: rowArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onPressed: S.DS.markPointer()
                            onClicked: ask.pick(row.modelData)
                        }
                    }
                }
            }

            // ── the conversation: the last few turns, newest at the bottom ──────
            Item { visible: ask.talking; width: 1; height: 10 }
            Flickable {
                id: talk
                visible: ask.talking
                x: 4
                width: parent.width - 8
                // everything else first; the conversation takes what is left of the notch
                height: visible ? Math.min(turnColumn.implicitHeight, Math.max(0, ask.room - 38 - header.height - 1 - 10 - queued.height - cards.height - (errorLine.visible ? errorLine.height : 0))) : 0
                contentHeight: turnColumn.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                // Follows the end as the answer grows, on a spring so the lines glide up rather than
                // step; scrolled up by hand, it stays where you left it.
                property bool pinned: true
                onMovementEnded: talk.pinned = talk.contentY >= talk.contentHeight - talk.height - 4
                onContentHeightChanged: if (talk.pinned) talk.contentY = Math.max(0, talk.contentHeight - talk.height)
                onHeightChanged: if (talk.pinned) talk.contentY = Math.max(0, talk.contentHeight - talk.height)
                // a conversation just loaded lands at its end; only growth after that glides
                property bool instant: true
                Timer { id: settleTalk; interval: 400; running: true; onTriggered: talk.instant = false }
                Behavior on contentY { enabled: !talk.moving && !talk.instant; SpringAnimation { spring: 0.9; damping: 0.2; epsilon: 0.25 } }
                Column {
                    id: turnColumn
                    width: talk.width
                    spacing: 14
                    Repeater {
                        model: ask.turns
                        delegate: Column {
                            id: turn
                            required property var modelData
                            required property int index
                            readonly property bool current: turn.index === ask.turns.length - 1
                            width: turnColumn.width
                            spacing: 6
                            opacity: 0
                            transform: Translate { id: turnRise; y: 8 }
                            Component.onCompleted: turnIn.start()
                            ParallelAnimation {
                                id: turnIn
                                NumberAnimation { target: turn; property: "opacity"; to: 1; duration: S.DS.dur(Appearance.animation.elementMoveFast.duration); easing.type: Easing.OutCubic }
                                NumberAnimation { target: turnRise; property: "y"; to: 0; duration: S.DS.dur(Appearance.animation.elementMoveEnter.duration); easing.type: Appearance.animation.elementMoveEnter.type; easing.bezierCurve: Appearance.animation.elementMoveEnter.bezierCurve }
                            }
                            // 4px in: Qt's rich text keeps a 4px document margin, the answers start there
                            S.TText {
                                visible: turn.modelData.q.length > 0
                                leftPadding: 4
                                width: parent.width
                                text: turn.modelData.q
                                wrapMode: Text.Wrap
                                maximumLineCount: 3
                                elide: Text.ElideRight
                                size: 15
                                scalable: false
                                wght: 560
                                ink: "main"
                            }
                            // the work, in one line: what it is doing now, or what it did
                            Row {
                                visible: turn.modelData.steps.length > 0 || (turn.current && Claude.busy && !Claude.liveText.length)
                                x: 4
                                spacing: 7
                                height: 22
                                S.TGlyph {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "stacks"
                                    size: 15
                                    ink: "meta"
                                }
                                ShineText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.min(implicitWidth, turn.width - 30)
                                    text: turn.current && Claude.busy && !Claude.liveText.length ? ask.lastStep(turn.modelData.steps) : ask.stepLine(turn.modelData.steps) || "thought it over"
                                    pixelSize: 13
                                    color: S.DS.inkMeta
                                    active: turn.current && Claude.busy
                                }
                            }
                            Repeater {
                                id: answers
                                model: turn.modelData.answer
                                delegate: Column {
                                    id: answer
                                    required property string modelData
                                    required property int index
                                    // the newest answer is drawn by the live text until it is all out
                                    visible: !(turn.current && Claude.liveDone && Claude.liveText.length && answer.index === answers.count - 1)
                                    width: turn.width
                                    spacing: 8
                                    Repeater {
                                        model: ask.blocksOf(answer.modelData)
                                        delegate: Loader {
                                            required property var modelData
                                            width: answer.width
                                            sourceComponent: modelData.code ? codeC : textC
                                            property var block: modelData
                                        }
                                    }
                                }
                            }
                            Column {
                                visible: turn.current && Claude.liveText.length > 0
                                width: turn.width
                                spacing: 8
                                Repeater {
                                    model: turn.current ? ask.blocksOf(ask.liveShown) : []
                                    delegate: Loader {
                                        required property var modelData
                                        width: turn.width
                                        sourceComponent: modelData.code ? codeC : textC
                                        property var block: modelData
                                    }
                                }
                            }
                        }
                    }
                }
            }
            Component { id: textC; ClaudeText { markdown: parent ? parent.block.content : ""; font.pixelSize: 15 } }
            Component { id: codeC; CodeBlock { code: parent ? parent.block.content : ""; lang: parent ? parent.block.lang : "" } }

            // typed while it works: sent in order when it is done
            Column {
                id: queued
                x: 6
                width: parent.width - 12
                topPadding: Claude.queue.length ? 8 : 0
                spacing: 4
                Repeater {
                    model: Claude.queue
                    delegate: Row {
                        required property var modelData
                        spacing: 7
                        S.TGlyph { text: "schedule"; size: 14; ink: "meta"; anchors.verticalCenter: parent.verticalCenter }
                        S.TText {
                            text: modelData.question
                            width: Math.min(implicitWidth, queued.width - 30)
                            elide: Text.ElideRight
                            role: "meta"
                            size: 13
                            scalable: false
                            ink: "meta"
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.verticalCenterOffset: opticalDy
                            opticalCenter: true
                        }
                    }
                }
            }

            // the agent asks something, or asks to run something: the Claude app's own cards (bounded & scrollable so Allow/Deny/Submit never clip off-screen)
            Flickable {
                id: cards
                visible: Claude.pending.length > 0
                x: 4
                width: parent.width - 8
                readonly property real maxHeight: Math.max(140, ask.room - 38 - header.height - 1 - (ask.talking ? 10 : 0) - queued.height - (errorLine.visible ? errorLine.height : 0))
                height: visible ? Math.min(cardsColumn.implicitHeight, cards.maxHeight) : 0
                contentHeight: cardsColumn.implicitHeight
                clip: true
                interactive: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                Column {
                    id: cardsColumn
                    width: cards.width
                    topPadding: 10
                    spacing: 8
                    Repeater {
                        model: Claude.pending
                        delegate: Loader {
                            id: card
                            required property var modelData
                            readonly property bool isQuestion: card.modelData.tool === "AskUserQuestion" || card.modelData.tool === "Choose"
                            width: cardsColumn.width
                            source: Qt.resolvedUrl(card.isQuestion ? "../../../claude/QuestionCard.qml" : "../../../claude/PermissionCard.qml")
                            onLoaded: {
                                card.item.pending = card.modelData;
                                card.item.maxHeight = Qt.binding(() => Math.max(160, cards.maxHeight - 16));
                                const id = Claude.sid;
                                if (card.isQuestion) {
                                    card.item.answered.connect(input => Claude.request({ op: "answer", id: id, request: card.modelData.request, allow: true, input: input }));
                                    card.item.skipped.connect(() => Claude.request({ op: "answer", id: id, request: card.modelData.request, allow: false, message: "The user skipped the question." }));
                                } else {
                                    card.item.folder = Claude.cwd;
                                    card.item.answered.connect((allow, permissions, input, message) => {
                                        const req = { op: "answer", id: id, request: card.modelData.request, allow: allow };
                                        if (permissions) req.permissions = permissions;
                                        if (input) req.input = input;
                                        if (message) req.message = message;
                                        Claude.request(req);
                                    });
                                }
                            }
                        }
                    }
                }
            }

            S.TText {
                id: errorLine
                visible: Claude.error.length > 0
                x: 6
                width: parent.width - 12
                topPadding: 8
                text: Claude.error
                wrapMode: Text.Wrap
                role: "meta"
                size: 13
                scalable: false
                ink: "risk"
            }
        }
    }
}

pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.stratum as S

/**
 * The browser's Ctrl+L and Ctrl+T in the notch (~/book4-edge/ctrll-notch-plan.md).
 * Built on the Stratum Arena dual-plane architecture: lifted Plane 0 warm sheet inset 10px inside
 * the Plane -1 cool bezel, a recessed role 0 washWell URL/search trough at the top, borderless
 * washActive suggestion rows below, and recessed keycap hints along the foot.
 */
Item {
    id: addr
    signal close()

    // 680 wide, 40 px rows (the owner's pick 2026-10-02, "B" with 15 px titles)
    readonly property real fullWidth: 680

    property string mode: IslandController.addressMode   // "edit" (Ctrl+L) or "new" (Ctrl+T)
    property string link: ""
    property string host: ""
    property bool touched: addr.mode === "new"   // typed into, or the caret moved, since the link was shown
    property bool setting: false      // the text set from here, not typed
    property var whereRows: []        // the browser's rows before anything is typed: Where next, or Recent and Earlier
    property var typedRows: []        // its rows for the text typed
    property string dest: ""          // new: where the page goes ("new thread", "new page in x1p42100 camera")
    property var praxisChip: null     // { label, text }: the task's pages, for the notch's Ask
    // the where rows until something is typed (Ctrl+T: while the line is empty)
    readonly property bool whereShown: addr.mode === "new" ? input.text.trim() === "" : !addr.touched
    readonly property var rows: addr.whereShown ? addr.whereRows : addr.typedRows
    onWhereShownChanged: addr.resetCurrent()
    property int rowsSeq: -1
    property int seq: 0
    property int current: -1
    property bool finished: false     // go, reload or close sent: nothing more to say
    property int serial: -1           // the call this sheet answers (IslandController.addressSerial)
    property var sock: null           // one Socket per call: one that failed to connect never connects again

    readonly property real rowsHeight: addr.rows.reduce((h, r) => h + (r.kind === "label" ? 28 : 40), addr.rows.length > 0 ? 6 : 0)
    // the heights, the notch row's 34 included: 314 just pressed, 422 typing
    implicitHeight: (addr.touched ? 422 : 314) - 34
    // room between the recessed URL trough and the bottom keybar inside the Plane 0 sheet
    readonly property real rowsRoom: Math.max(0, (addr.implicitHeight - 14) - 66 - 42)
    readonly property real rowsShown: Math.min(addr.rowsHeight, addr.rowsRoom)
    clip: true

    function focusInput() { input.forceActiveFocus(); }

    // ── the browser ─────────────────────────────────────────────────────
    Component {
        id: sockComponent
        Socket {
            id: s
            parser: SplitParser { onRead: line => { if (s === addr.sock) addr.receive(line); } }
            // a local socket connects at once, inside createObject: hello goes out from here
            onConnectedChanged: {
                if (s.connected) {
                    s.write(JSON.stringify({ op: "hello" }) + "\n");
                    s.flush();
                } else if (s === addr.sock && !addr.finished) {
                    addr.fold();
                }
            }
            // nothing listens there (the browser gone): it has its own card
            onError: if (!s.connected && (addr.sock === null || s === addr.sock) && !addr.finished) addr.fold()
        }
    }
    Component.onCompleted: addr.connectTo()
    function connectTo() {
        addr.serial = IslandController.addressSerial;
        const old = addr.sock;
        addr.sock = null;
        if (old)
            old.destroy();
        addr.sock = sockComponent.createObject(addr, { path: IslandController.addressSocket, connected: true });
    }
    function send(o) {
        if (!addr.sock || !addr.sock.connected)
            return;
        addr.sock.write(JSON.stringify(o) + "\n");
        addr.sock.flush();
    }
    // Esc's way, or the lock: the browser hears close, then the notch folds
    Component.onDestruction: {
        if (addr.finished)
            return;
        try { addr.send({ op: "close" }); } catch (e) {}
    }

    function receive(line) {
        let m;
        try { m = JSON.parse(line); } catch (e) { return; }
        if (m.op === "hello") {
            addr.link = m.link ?? "";
            addr.host = m.host ?? "";
            addr.praxisChip = m.praxis ?? null;
            addr.dest = m.dest ?? "";
            IslandController.addressTask = m.task ?? "";
            IslandController.addressPages = m.pages ?? 0;
            addr.whereRows = m.where ?? [];
            addr.resetCurrent();
            // typed in the browser first, then here before the hello came
            const early = addr.touched ? input.text : "";
            const typed = (m.typed ?? "") + early;
            if (typed !== "") {
                addr.setText(typed, false);
                addr.touched = true;
                addr.query();
            } else if (addr.mode === "edit") {
                addr.setText(addr.link, true);
            }
        } else if (m.op === "where") {
            addr.whereRows = m.rows ?? [];
            if (addr.whereShown)
                addr.resetCurrent();
        } else if (m.op === "rows") {
            if (m.seq !== addr.seq || !addr.touched)
                return;
            addr.typedRows = m.rows ?? [];
            addr.rowsSeq = m.seq;
            if (m.dest !== undefined)
                addr.dest = m.dest;
            if (!addr.whereShown)
                addr.resetCurrent();
        } else if (m.op === "close") {
            addr.finished = true;
            addr.fold();
        }
    }
    function setText(text, selected) {
        addr.setting = true;
        input.text = text;
        if (selected)
            input.selectAll();
        else
            input.cursorPosition = input.text.length;
        addr.setting = false;
    }
    // Ctrl+T asks for an empty line too: where the page goes follows the text
    function query() {
        addr.seq++;
        if (input.text.trim() === "") {
            addr.typedRows = [];
            if (addr.mode !== "new")
                return;
        }
        addr.send({ op: "query", text: input.text, seq: addr.seq });
    }
    // the first row current (Enter goes there), except over Ctrl+T's empty line, where Down picks one
    function resetCurrent() {
        addr.current = -1;
        if (!(addr.whereShown && addr.mode === "new"))
            addr.step(1);
    }
    function step(delta) {
        // whereShown changes while the sheet is still being made, before `rows` has its binding
        const rows = addr.rows ?? [];
        let i = addr.current;
        do
            i += delta;
        while (i >= 0 && i < rows.length && rows[i].kind === "label");
        if (i >= 0 && i < rows.length)
            addr.current = i;
        addr.showRow(addr.current);
    }
    // the current row in view when the rows scroll
    function showRow(index) {
        let top = 6;
        for (let k = 0; k < index; k++)
            top += addr.rows[k].kind === "label" ? 28 : 40;
        if (index <= 1)
            rowList.contentY = 0;
        else if (top < rowList.contentY)
            rowList.contentY = top;
        else if (top + 40 > rowList.contentY + rowList.height)
            rowList.contentY = top + 40 - rowList.height;
    }
    // Enter: the row picked for the text as it is, else the text; untouched, the where row picked,
    // else the link. Ask Praxis asks.
    function go(where) {
        const text = input.text.trim();
        const row = addr.rows[addr.current];
        if (row && row.kind === "praxis")
            addr.praxis();
        else if (addr.whereShown) {
            if (row)
                addr.finish({ op: "go", next: addr.current, where: where });
            else if (!addr.touched)
                addr.finish({ op: "go", text: addr.link, where: where });
        } else if (addr.rowsSeq === addr.seq && row)
            addr.finish({ op: "go", index: addr.current, seq: addr.rowsSeq, text: text, where: where });
        else if (text !== "")
            addr.finish({ op: "go", text: text, where: where });
    }
    // Tab, or Enter on Ask Praxis: the question (a ? dropped) goes to the notch's Ask with the
    // task's pages as its context chip; the browser hears praxis and leaves the keys with the notch
    function praxis() {
        if (addr.finished)
            return;
        const question = addr.touched ? input.text.trim().replace(/^\?\s*/, "") : "";
        addr.send({ op: "praxis", text: question });
        addr.finished = true;
        const chips = addr.praxisChip ? [Object.assign({ kind: "context", glyph: "language", handed: true }, addr.praxisChip)] : [];
        // after this call: Ask takes the sheet's place, and this item goes with it
        Qt.callLater(IslandController.openAsk, "browser", chips, question, IslandController.keyboard);
    }
    function finish(message) {
        if (addr.finished)
            return;
        addr.send(message);
        addr.finished = true;
        addr.fold();
    }
    // later, not inside a socket's signal: a failure inside createObject comes before IslandContent
    // has hooked `close`
    function fold() { Qt.callLater(() => addr.close()); }

    // A call while the sheet is up (the browser asked again): start over on the new socket
    Connections {
        target: IslandController
        function onAddressRequested() {
            if (IslandController.addressSerial === addr.serial)
                return;
            addr.finished = false;
            addr.mode = IslandController.addressMode;
            addr.touched = addr.mode === "new";
            addr.whereRows = [];
            addr.typedRows = [];
            addr.rowsSeq = -1;
            addr.dest = "";
            addr.praxisChip = null;
            addr.link = "";
            addr.setText("", false);
            addr.connectTo();
            input.forceActiveFocus();
        }
        // test hooks (`island addressType`, `island addressKey`): keys without a keyboard
        function onAddressTyped(text) { input.remove(input.selectionStart, input.selectionEnd); input.insert(input.cursorPosition, text); }
        function onAddressKeyed(key) {
            if (key === "down") addr.step(1);
            else if (key === "up") addr.step(-1);
            else if (key === "enter") addr.go("here");
            else if (key === "alt+enter") addr.go(addr.mode === "new" ? "background" : "new");
            else if (key === "shift+enter" && addr.mode === "edit") addr.finish({ op: "reload" });
            else if (key === "tab") addr.praxis();
            else if (key === "escape") addr.finish({ op: "close" });
        }
    }

    // ── the sheet: contents rise 8 px as they fade in, over the shape's last 200 ms ──
    property real reveal: 0
    SequentialAnimation {
        running: true
        PauseAnimation { duration: S.DS.dur(Appearance.animationCurves.expressiveDefaultSpatialDuration - Appearance.animationCurves.expressiveDefaultEffectsDuration) }
        Anim { target: addr; property: "reveal"; to: 1; type: Anim.DefaultEffects }
    }

    // Recessed Stratum keycap hint.
    component Key: Row {
        id: key
        property string cap: ""
        property string label: ""
        spacing: 6
        Item {
            anchors.verticalCenter: parent.verticalCenter
            height: 22
            width: Math.max(22, capText.implicitWidth + 12)
            S.MaterialSurface {
                anchors.fill: parent
                role: 0
                radius: S.DS.rChip
                fillColor: S.DS.washWell
                edgeColor: S.DS.hairlineSoft
            }
            S.TText {
                id: capText
                anchors.centerIn: parent
                anchors.verticalCenterOffset: opticalDy
                opticalCenter: true
                text: key.cap
                role: "meta"
                size: 13
                scalable: false
                wght: 500
                ink: "sec"
            }
        }
        S.TText {
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: opticalDy
            opticalCenter: true
            text: key.label
            role: "meta"
            size: 13
            scalable: false
            ink: "meta"
        }
    }

    Item {
        id: body
        x: Math.round((addr.width - width) / 2)
        width: addr.fullWidth
        height: addr.implicitHeight
        opacity: addr.reveal
        transform: Translate { y: 8 * (1 - addr.reveal) }

        // Direct monolithic notch content (zero floating inner sheet box).
        Item {
            id: sheetCard
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            anchors.topMargin: 2
            anchors.bottomMargin: 10

            // Recessed role 0 washWell URL / search trough.
            Item {
                id: line
                x: 12
                y: 12
                width: parent.width - 24
                height: 46

                S.MaterialSurface {
                    anchors.fill: parent
                    role: 0
                    radius: S.DS.rCard
                    fillColor: S.DS.washWell
                    edgeColor: input.activeFocus ? Qt.rgba(1, 1, 1, 0.14) : S.DS.hairlineSoft
                    hovered: input.activeFocus
                }

                // Untouched selected URL pill inside the trough.
                Item {
                    visible: !addr.touched && addr.link !== ""
                    x: 12
                    anchors.verticalCenter: parent.verticalCenter
                    height: 30
                    width: Math.min(linkRow.implicitWidth + 14, parent.width - 24)
                    clip: true

                    S.MaterialSurface {
                        anchors.fill: parent
                        role: 1
                        radius: S.DS.rChip
                        fillColor: Qt.alpha(S.DS.accent, 0.15)
                        edgeColor: Qt.alpha(S.DS.accent, 0.24)
                    }

                    Row {
                        id: linkRow
                        x: 7
                        anchors.verticalCenter: parent.verticalCenter
                        readonly property int at: addr.host !== "" ? addr.link.indexOf(addr.host) : -1
                        S.TText {
                            id: hostText
                            text: linkRow.at >= 0 ? addr.host : addr.link
                            width: Math.min(implicitWidth, line.width - 42)
                            elide: Text.ElideRight
                            size: 18
                            scalable: false
                            wght: 500
                            ink: "main"
                        }
                        S.TText {
                            visible: linkRow.at >= 0
                            text: linkRow.at >= 0 ? addr.link.slice(linkRow.at + addr.host.length) : ""
                            width: Math.max(0, Math.min(implicitWidth, line.width - 42 - hostText.width))
                            elide: Text.ElideRight
                            size: 18
                            scalable: false
                            wght: 420
                            ink: "meta"
                        }
                    }
                }

                S.TGlyph {
                    visible: addr.touched
                    x: 14
                    anchors.verticalCenter: parent.verticalCenter
                    text: "search"
                    size: 18
                    ink: "meta"
                }

                // Ctrl+T's empty line placeholder.
                S.TText {
                    visible: addr.mode === "new" && input.text === ""
                    x: 42
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: opticalDy
                    opticalCenter: true
                    text: "Search or enter address"
                    size: 18
                    scalable: false
                    wght: 420
                    ink: "faint"
                }

                // What the line does, or for Ctrl+T where the page goes.
                S.TText {
                    id: hint
                    visible: addr.touched && text !== ""
                    anchors.right: parent.right
                    anchors.rightMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: opticalDy
                    opticalCenter: true
                    text: addr.mode === "new" ? addr.dest : "search, or ask Praxis"
                    role: "meta"
                    size: 13
                    scalable: false
                    ink: "faint"
                }

                // Takes the keys from the first frame; drawn once typed into (the link above until then).
                TextInput {
                    id: input
                    x: addr.touched ? 42 : 14
                    width: parent.width - x - 14 - (hint.visible ? hint.implicitWidth + 14 : 0)
                    anchors.verticalCenter: parent.verticalCenter
                    opacity: addr.touched ? 1 : 0
                    clip: true
                    font.family: S.DS.fontMain
                    font.variableAxes: ({ "wght": 450 })
                    font.hintingPreference: Font.PreferNoHinting
                    font.pixelSize: 18
                    renderType: Text.NativeRendering
                    color: S.DS.inkMain
                    selectionColor: Qt.alpha(S.DS.accent, 0.28)
                    selectedTextColor: S.DS.inkMain
                    selectByMouse: true
                    cursorDelegate: Rectangle {
                        width: 2
                        height: Math.round(input.font.pixelSize * 1.22)
                        radius: 1
                        color: S.DS.accent
                    }
                    onTextChanged: {
                        if (addr.setting)
                            return;
                        addr.touched = true;
                        addr.query();
                    }
                    // the caret moved off the selected link: the link is being edited
                    onCursorPositionChanged: if (!addr.setting && !addr.touched && addr.link !== "" && input.selectedText === "") addr.touched = true
                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Escape)
                            addr.finish({ op: "close" });
                        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                            if (event.modifiers & Qt.ShiftModifier) {
                                if (addr.mode === "edit")
                                    addr.finish({ op: "reload" });
                            } else if (event.modifiers & Qt.AltModifier)
                                addr.go(addr.mode === "new" ? "background" : "new");
                            else
                                addr.go("here");
                        } else if (event.key === Qt.Key_Down)
                            addr.step(1);
                        else if (event.key === Qt.Key_Up)
                            addr.step(-1);
                        else if (event.key === Qt.Key_Tab)
                            addr.praxis();
                        else if (event.key !== Qt.Key_Backtab)
                            return;
                        event.accepted = true;
                    }
                }
            }

            // Suggestions list on the Plane 0 warm sheet: borderless washActive active row.
            Flickable {
                id: rowList
                x: 10
                y: 64
                width: parent.width - 20
                height: addr.rowsShown
                contentHeight: addr.rowsHeight
                interactive: addr.rowsHeight > addr.rowsRoom
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                Column {
                    width: rowList.width
                    Item { visible: addr.rows.length > 0; width: 1; height: 6 }
                    Repeater {
                        model: addr.rows
                        delegate: Item {
                            id: row
                            required property var modelData
                            required property int index
                            readonly property bool label: row.modelData.kind === "label"
                            readonly property bool bright: row.index === addr.current
                            width: parent.width
                            height: row.label ? 28 : 40

                            S.TText {
                                visible: row.label
                                x: 12
                                height: parent.height
                                verticalAlignment: Text.AlignBottom
                                bottomPadding: 6
                                text: row.modelData.title
                                role: "meta"
                                size: 13
                                scalable: false
                                wght: 520
                                ink: "faint"
                            }

                            S.MaterialSurface {
                                visible: !row.label
                                anchors.fill: parent
                                role: 1
                                radius: S.DS.rControl
                                hovered: row.bright
                                fillColor: row.bright ? S.DS.washActive : "transparent"
                            }

                            Image {
                                id: face
                                visible: !row.label && status === Image.Ready
                                x: 12
                                anchors.verticalCenter: parent.verticalCenter
                                width: 18
                                height: 18
                                sourceSize: Qt.size(36, 36)
                                source: row.label ? "" : (row.modelData.icon ?? "")
                                smooth: true
                                mipmap: true
                                asynchronous: true
                            }

                            S.TGlyph {
                                readonly property bool praxis: row.modelData.kind === "praxis"
                                visible: !row.label && !face.visible
                                x: 11
                                anchors.verticalCenter: parent.verticalCenter
                                text: row.modelData.glyph || "language"
                                size: 18
                                filled: praxis
                                ink: praxis ? "accent" : (row.bright ? "main" : "sec")
                            }

                            Row {
                                visible: !row.label
                                x: 42
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 10
                                width: parent.width - x - rightMeta.width - 20
                                clip: true
                                S.TText {
                                    id: title
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.verticalCenterOffset: opticalDy
                                    opticalCenter: true
                                    text: row.modelData.title
                                    width: Math.min(implicitWidth, parent.width - (detail.text !== "" ? detail.implicitWidth + 10 : 0))
                                    elide: Text.ElideRight
                                    size: 15
                                    scalable: false
                                    wght: row.bright ? 540 : 460
                                    ink: "main"
                                }
                                S.TText {
                                    id: detail
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.verticalCenterOffset: opticalDy
                                    opticalCenter: true
                                    text: row.modelData.detail ?? ""
                                    role: "meta"
                                    size: 13
                                    scalable: false
                                    ink: "meta"
                                }
                            }

                            Row {
                                id: rightMeta
                                visible: !row.label
                                anchors.right: parent.right
                                anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 8
                                S.TText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.verticalCenterOffset: opticalDy
                                    opticalCenter: true
                                    text: row.modelData.word ?? ""
                                    role: "meta"
                                    size: 13
                                    scalable: false
                                    ink: row.bright ? "sec" : "meta"
                                }
                                Item {
                                    visible: row.bright
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 22
                                    height: 22
                                    S.MaterialSurface {
                                        anchors.fill: parent
                                        role: 0
                                        radius: S.DS.rChip
                                        fillColor: S.DS.washWell
                                        edgeColor: S.DS.hairlineSoft
                                    }
                                    S.TText {
                                        anchors.centerIn: parent
                                        anchors.verticalCenterOffset: opticalDy
                                        opticalCenter: true
                                        text: "↵"
                                        role: "meta"
                                        size: 13
                                        scalable: false
                                        wght: 500
                                        ink: "main"
                                    }
                                }
                            }

                            // a row becomes current when the pointer moves over it, not when rows swap under a resting one
                            MouseArea {
                                visible: !row.label
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                property point at: Qt.point(-1, -1)
                                onPressed: S.DS.markPointer()
                                onPositionChanged: mouse => {
                                    if (at.x >= 0 && (Math.abs(mouse.x - at.x) + Math.abs(mouse.y - at.y)) > 0.5)
                                        addr.current = row.index;
                                    at = Qt.point(mouse.x, mouse.y);
                                }
                                onClicked: { addr.current = row.index; addr.go("here"); }
                            }
                        }
                    }
                }
            }

            // Whisper-quiet hairline above keybar.
            Rectangle {
                x: 12
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 40
                width: parent.width - 24
                height: 1
                color: S.DS.hairlineSoft
            }

            // Keyboard hints aligned cleanly along the foot of the Plane 0 sheet.
            Row {
                x: 14
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 10
                spacing: 16
                Key { cap: "↵"; label: addr.mode === "new" ? "open" : addr.touched ? "here" : "go" }
                Key { visible: addr.touched; cap: "Alt ↵"; label: addr.mode === "new" ? "in background" : "new page" }
                Key { visible: !addr.touched; cap: "⇧ ↵"; label: "reload" }
            }
            Row {
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 10
                spacing: 16
                Key { cap: "Tab"; label: "Praxis" }
                Key { cap: "Esc"; label: "back" }
            }
        }
    }
}

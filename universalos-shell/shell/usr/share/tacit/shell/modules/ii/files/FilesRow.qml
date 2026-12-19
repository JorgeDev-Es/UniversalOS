import QtQuick
import Quickshell.Widgets
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S
import Tacit.Kit as K

/**
 * One file or folder as a line, drawn by the kit's ListRow: its kind (or the picture itself),
 * the name, where it came from beside it (when the desktop knows), size and time. A day's
 * heading sits above the row when the list starts a section here. ListRow's own pointer
 * handlers sit under this row's MouseArea, which keeps the input (drag out, band, middle and
 * slow click); the row's look follows it through previewState.
 */
Item {
    id: row

    required property string fileName
    required property string filePath
    required property bool fileIsDir
    required property double fileSize
    required property date fileModified
    required property int index

    property bool selected: false
    property bool joinAbove: false   // the shown row above is selected too: one wash
    property bool joinBelow: false
    property bool ring: false        // the keyboard's row (the ring shows only after a key)
    property string heading: ""      // a day's section starts at this row
    property string when: ""         // the time, as the list writes it
    property url picture: ""         // a picture shows itself instead of its kind
    property bool flash: false
    property bool editing: false     // the name is a field (F2); the window's binding sets it, never assign it here (that drops the binding for good)
    property bool hidden: false      // the filter keeps the row in the model, off the screen
    property bool cut: false         // waiting to be pasted elsewhere: drawn faint
    property bool takesDrops: row.fileIsDir   // a folder is a place to drop into, but not in the Trash
    property bool canRename: true           // disabled inside Trash so Trash/files never desyncs from Trash/info
    property bool taken: false       // the edited name is already here
    property var offer: null         // { label, glyph, run }: one thing the desktop suggests
    signal offerTaken(int index)
    signal offerDismissed(int index)
    readonly property var thing: Things.describe(row.filePath + (row.fileIsDir ? "/" : ""))
    readonly property string from: row.fileIsDir ? "" : row.thing.from
    readonly property bool partial: /\.(part|crdownload|tmp)$/i.test(row.fileName)
    // the size and time columns; the offer takes its own room before them, and a narrow window drops it
    readonly property var factWidths: [96, 108]
    readonly property bool offerShown: row.offer !== null && !row.editing && offerPill.implicitWidth <= row.width * 0.4
    readonly property real headingHeight: row.heading.length > 0 ? dayHeading.implicitHeight : 0

    signal pressedAt(var mouse, int index)
    signal clicked(var mouse, int index)
    signal doubleClicked(int index)
    signal contextRequested(int index, real x, real y)
    signal renamed(int index, string name)
    signal refused(string why)                 // a typed name that cannot be: what the foot says
    signal editDone()
    signal droppedInto(int index, var urls, int modifiers, bool internal)
    signal band(real sceneX, real sceneY)      // a drag from the blank part of the row: a selection band
    signal bandEnd()
    signal middleClicked(int index)
    signal slowClicked(int index)   // a second click on the name of the one selected row

    function splitExt(name, isDir) {
        const s = name ?? "";
        if (isDir)
            return { "stem": s, "ext": "" };
        const m = /^(.+?)(\.tar\.[^.\s]+|\.[^.\s]+)$/.exec(s);
        return m ? { "stem": m[1], "ext": m[2] } : { "stem": s, "ext": "" };
    }
    // Preserve the original file extension when the user types a bare stem ("Shopping.txt" -> "Groceries" => "Groceries.txt"),
    // while honoring an explicit new extension ("Groceries.md") or dotfiles (".env").
    function resolvedName(typed) {
        const n = (typed ?? "").trim();
        if (n.length === 0 || n === "." || n === ".." || n.includes("/") || row.fileIsDir)
            return n;
        const orig = row.splitExt(row.fileName, false);
        if (orig.ext.length === 0)
            return n;
        if (/^.+(\.[^.\s]+)$/.test(n))
            return n;
        const base = n.replace(/\.+$/, "");
        return base.length > 0 ? base + orig.ext : n;
    }

    width: ListView.view ? ListView.view.width : 400
    height: row.hidden ? 0 : row.headingHeight + line.height
    visible: !row.hidden
    property bool ignoreBlur: false
    function ensureEditFocus() {
        if (!row.editing)
            return;
        if (!nameEdit.activeFocus)
            nameEdit.forceActiveFocus();
        if (nameEdit.text === row.fileName)
            nameEdit.select(0, row.splitExt(row.fileName, row.fileIsDir).stem.length);
    }
    Timer {
        id: selectStem
        interval: 40
        onTriggered: {
            row.ignoreBlur = false;
            if (!row.editing)
                return;
            if (!nameEdit.activeFocus)
                nameEdit.forceActiveFocus();
            if (nameEdit.text === row.fileName)
                nameEdit.select(0, row.splitExt(row.fileName, row.fileIsDir).stem.length);
        }
    }
    Component.onCompleted: {
        if (row.editing) {
            row.ignoreBlur = true;
            nameEdit.text = row.fileName;
            nameEdit.forceActiveFocus();
            nameEdit.select(0, row.splitExt(row.fileName, row.fileIsDir).stem.length);
            selectStem.restart();
        }
    }
    onEditingChanged: {
        if (editing) {
            row.ignoreBlur = true;
            nameEdit.text = row.fileName;
            nameEdit.forceActiveFocus();
            nameEdit.select(0, row.splitExt(row.fileName, row.fileIsDir).stem.length);
            selectStem.restart();
        } else {
            row.ignoreBlur = false;
        }
    }

    K.SectionHeading {
        id: dayHeading
        visible: row.heading.length > 0
        width: row.width
        text: row.heading
    }

    Item {
        id: line
        y: row.headingHeight
        width: row.width
        height: row.from.length > 0 ? 50 : 38

        Item {
            id: look
            anchors.fill: parent
            opacity: row.partial || row.cut ? 0.5 : 1
            readonly property real textRoom: Math.max(60, meta.x - 48 - (row.offerShown ? offerPill.implicitWidth + 14 : 0) - 12)
            readonly property real nameRoom: Math.min(nameText.implicitWidth, look.textRoom)

            S.MaterialSurface {
                anchors.fill: parent
                radius: S.DS.rControl
                role: 1
                fillColor: row.selected ? S.DS.washActive : S.DS.washSubtle
                hovered: area.containsMouse
                pressed: area.pressed
                opacity: row.selected ? 1.0 : (area.containsMouse ? 0.92 : 0.0)
                Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
            }
            S.TFocusRing {
                shown: row.ring && !row.selected
                corner: S.DS.rControl + 1
            }
            S.TGlyph {
                anchors.left: parent.left
                anchors.leftMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                visible: !thumb.visible
                text: row.thing.glyph
                filled: row.fileIsDir
                size: 20
                ink: row.fileIsDir ? "accent" : (row.selected ? "main" : "sec")
            }
            S.MediaSquircle {
                id: thumb
                visible: row.picture.toString().length > 0 && ready
                x: 10
                anchors.verticalCenter: parent.verticalCenter
                width: 26
                height: 26
                sourceUrl: row.picture
                radius: 5
                rimAlpha: 0.14
            }
            Column {
                x: 48
                width: look.textRoom
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1
                S.TText {
                    id: nameText
                    width: parent.width
                    visible: !row.editing
                    text: row.fileName
                    elide: Text.ElideMiddle
                    role: "row"
                    size: 14
                    wght: row.selected ? 540 : 450
                    ink: "main"
                }
                S.TText {
                    width: parent.width
                    visible: row.from.length > 0 && !row.editing
                    text: row.from
                    elide: Text.ElideRight
                    role: "meta"
                    size: 12
                    ink: "meta"
                }
            }
            Row {
                id: meta
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 18
                S.TText {
                    width: 88
                    horizontalAlignment: Text.AlignRight
                    text: row.partial ? "downloading" : Voice.age(row.fileModified.getTime())
                    role: "meta"
                    size: 13
                    tabular: true
                    ink: row.partial ? "accent" : row.selected ? "sec" : "meta"
                }
                S.TText {
                    width: 72
                    horizontalAlignment: Text.AlignRight
                    text: row.fileIsDir ? "—" : Voice.size(row.fileSize)
                    role: "meta"
                    size: 13
                    tabular: true
                    ink: row.selected ? "sec" : "meta"
                }
            }
        }
        // A folder row is a place to drop into: a ring of the accent while something is held over it.
        DropArea {
            id: into
            anchors.fill: parent
            enabled: row.takesDrops
            keys: ["text/uri-list"]
            onDropped: drop => {
                drop.accept();
                row.droppedInto(row.index, drop.urls ?? [], drop.keyboardModifiers, drop.source !== null);
            }
        }
        Rectangle {
            anchors.fill: parent
            radius: Tacit.radius.row
            color: "transparent"
            border.width: Tacit.state.focusRing
            border.color: Tacit.accent
            opacity: into.containsDrag ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Tacit.motion.hover.ms } }
        }
        // the arrival after a reveal: the accent faintly over the row, fading over a second
        Rectangle {
            anchors.fill: parent
            radius: Tacit.radius.row
            color: Tacit.accent
            opacity: row.flash ? 0.18 : 0
            Behavior on opacity { NumberAnimation { duration: 1200; easing.type: Easing.OutCubic } }
        }

        // Dragging a row carries the selection as files, so it lands in any app that takes them.
        // The drag source is the window's, not this delegate's: a row destroyed mid-drag (the
        // folder changed, the window closed) left Qt reading a dead item and took the shell down.
        readonly property Item dragProxy: row.ListView.view?.dragProxy ?? null
        // where the name ends: past it a press draws a band instead of taking the file
        readonly property real nameEnd: 46 + look.nameRoom
        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            property bool rightHeld: false
            property bool metaPress: false      // pressed past the name: a band, not a file drag
            property bool banding: false
            drag.target: rightHeld || metaPress || !line.dragProxy ? null : line.dragProxy
            drag.threshold: 10
            property real pressX: 0
            property real pressY: 0
            property bool grabbed: false
            property real lastClick: 0
            onPressed: mouse => {
                rightHeld = mouse.button !== Qt.LeftButton;
                metaPress = !rightHeld && mouse.x > line.nameEnd + 12;
                banding = false;
                pressX = mouse.x; pressY = mouse.y; grabbed = false;
                row.pressedAt(mouse, row.index);
            }
            // the drag image is taken only once the hand moves with the button down (before the
            // drag threshold): a plain click never pays for a render
            onPositionChanged: mouse => {
                if (!pressed || rightHeld)
                    return;
                if (metaPress) {
                    if (!banding && Math.abs(mouse.x - pressX) + Math.abs(mouse.y - pressY) < 6)
                        return;
                    if (!banding) {   // the band starts where the button went down, not where the hand is now
                        banding = true;
                        const o = line.mapToItem(null, pressX, pressY);
                        row.band(o.x, o.y);
                    }
                    const p = line.mapToItem(null, mouse.x, mouse.y);
                    row.band(p.x, p.y);
                    return;
                }
                if (grabbed || row.partial || Math.abs(mouse.x - pressX) + Math.abs(mouse.y - pressY) < 4)
                    return;
                grabbed = true;
                line.grabToImage(result => { if (line.dragProxy) line.dragProxy.Drag.imageSource = result.url; });
            }
            onClicked: mouse => {
                if (mouse.button === Qt.RightButton) {
                    const p = line.mapToItem(null, mouse.x, mouse.y);   // window coordinates
                    row.contextRequested(row.index, p.x, p.y);
                } else if (mouse.button === Qt.MiddleButton) {
                    row.middleClicked(row.index);
                } else {
                    // the one selected row, clicked again on its name after a pause (past the
                    // double-click window, within a few seconds): a rename, right now
                    const now = Date.now();
                    const since = now - lastClick;
                    lastClick = now;
                    const onName = mouse.x > 46 - 4 && mouse.x < line.nameEnd + 8;
                    const alone = row.selected && row.ListView.view.selectedCount() === 1 && !(mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier));
                    row.clicked(mouse, row.index);
                    if (row.canRename && alone && onName && since > 450 && since < 3000)
                        row.slowClicked(row.index);
                }
            }
            onDoubleClicked: mouse => { if (mouse.button === Qt.LeftButton) { lastClick = 0; row.doubleClicked(row.index); } }
            drag.onActiveChanged: {
                if (!line.dragProxy)
                    return;
                if (drag.active && !row.partial) {
                    line.dragProxy.Drag.mimeData = { "text/uri-list": row.ListView.view.uriList(row.index) };
                    line.dragProxy.Drag.active = true;
                } else if (!drag.active) {
                    line.dragProxy.Drag.active = false;
                }
            }
            onReleased: {
                if (banding) { banding = false; row.bandEnd(); }
                if (line.dragProxy && line.dragProxy.Drag.active)
                    line.dragProxy.Drag.drop();
            }
        }

        // The name as a hairline-anchored inline field (no boxed outline): only the stem is selected
        // and the extension is preserved unless explicitly replaced; Enter commits, Escape reverts,
        // Tab commits and edits the next row. A name already here turns the hairline and text to risk ink.
        Item {
            visible: row.editing
            x: 46
            width: look.textRoom
            height: line.height
            anchors.verticalCenter: parent.verticalCenter
            TextInput {
                id: nameEdit
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                clip: true
                color: row.taken ? Tacit.kit.risk : Tacit.inkMain
                selectionColor: Qt.alpha(Tacit.accent, 0.4)
                selectedTextColor: Tacit.inkMain
                font.family: Tacit.font.main
                font.pixelSize: 15
                font.variableAxes: ({ "wght": Tacit.weight.regular, "wdth": 100 })
                font.hintingPreference: Font.PreferNoHinting
                renderType: Text.NativeRendering
                cursorDelegate: Rectangle { width: 1.5; color: Tacit.accent; visible: nameEdit.cursorVisible }
                onTextChanged: row.taken = row.ListView.view ? row.ListView.view.nameTaken(row.resolvedName ? row.resolvedName(text) : text.trim(), row.fileName) : false
                // why a typed name is refused, or "": closing the field on it said nothing, and the old name came back
                function refusal(n) { return n.includes("/") ? "A name can't hold /" : row.taken ? `${n} is already here` : ""; }
                // a click elsewhere commits a good name, as Finder does; a bad one is dropped, saying why.
                // ignoreBlur suppresses transient focus churn while a context menu exit finishes.
                onActiveFocusChanged: {
                    if (activeFocus) {
                        row.ignoreBlur = false;
                        return;
                    }
                    if (!row.editing || row.ignoreBlur)
                        return;
                    const n = row.resolvedName ? row.resolvedName(text) : text.trim();
                    if (n.length > 0 && n !== "." && n !== ".." && !n.includes("/") && n !== row.fileName && !row.taken)
                        row.renamed(row.index, n);
                    else if (refusal(n).length > 0)
                        row.refused(refusal(n));
                    row.editDone();
                }
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Escape) { row.editDone(); event.accepted = true; }
                    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Tab) {
                        const n = row.resolvedName ? row.resolvedName(text) : text.trim();
                        if (refusal(n).length > 0) { row.refused(refusal(n)); event.accepted = true; return; }   // the field stays
                        if (n.length > 0 && n !== "." && n !== ".." && !n.includes("/") && n !== row.fileName && !row.taken)
                            row.renamed(row.index, n);
                        if (event.key === Qt.Key_Tab) row.ListView.view.editNext(row.index); else row.editDone();
                        event.accepted = true;
                    }
                }
            }
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 3
                height: 2
                radius: 1
                color: row.taken ? Tacit.kit.risk : Tacit.accent
            }
        }

        // The offer: a quiet word action before the size (no outlined pill). Click takes it, as do Right on the
        // row; a right click or Escape dismisses it for this file. Shown once per file per window.
        K.WordAction {
            id: offerPill
            visible: row.offerShown
            anchors.right: parent.right
            anchors.rightMargin: 12 + 84 + 18 + 72 + 14
            anchors.verticalCenter: parent.verticalCenter
            width: wordsWidth
            text: row.offer?.label ?? ""
            onActivated: row.offerTaken(row.index)
        }
        MouseArea {
            anchors.fill: offerPill
            enabled: row.offerShown
            acceptedButtons: Qt.RightButton
            onClicked: row.offerDismissed(row.index)
        }
    }
}

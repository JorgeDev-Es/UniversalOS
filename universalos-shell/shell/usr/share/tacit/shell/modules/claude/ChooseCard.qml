import QtQuick
import QtQuick.Controls
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.stratum as S

/**
 * The agent asks you to pick among files or folders (the host's choose tool): borderless Stratum card,
 * one or several selections, optional note well, and clear primary/secondary word actions.
 */
Rectangle {
    id: card
    property var pending: ({})        // { request, tool: "Choose", input: { question, items, header, multiSelect, verb } }
    property var picked: []           // the paths ticked
    // the most the card may take; past it the paths scroll and the actions stay in view
    property real maxHeight: 100000
    signal answered(var input)        // { chosen, note, none }
    signal declined()
    // the first card waiting answers to the keys the box hands it while nothing is typed there (Composer.cardKey),
    // the set every card has: 1-9 ticks a path, Enter answers, Esc leaves it to the agent
    property bool keys: false
    readonly property bool keysOn: card.keys && card.visible && !card.sent
    function key(k) {
        if (!card.keysOn) return false;
        if (k === "enter") { if (card.picked.length) card.submit(false); return true; }
        if (k === "esc") { card.sent = true; card.declined(); return true; }
        const p = card.items[k - 1];
        if (p === undefined) return false;
        card.toggle(p);
        return true;
    }

    // Half an answer, kept by the conversation while another session is open (the card is made anew on the way back,
    // and its ticks and note went): `half` is what to keep, `kept` what was kept, put back once made.
    readonly property var half: ({ picked: card.picked, note: other.text })
    property var kept: null
    Component.onCompleted: if (card.kept) {
        card.picked = (card.kept.picked ?? []).filter(p => card.items.includes(p));
        other.text = card.kept.note ?? "";
    }

    readonly property var items: card.pending.input?.items ?? []
    readonly property bool multi: card.pending.input?.multiSelect ?? true
    readonly property string verb: card.pending.input?.verb ?? ""
    // answered: the card stays until the host takes the request away; a second click answered a closed request
    property bool sent: false
    // still here well after the answer (it did not reach the host): it can be answered again
    Timer { running: card.sent; interval: 5000; onTriggered: card.sent = false }
    enabled: !card.sent

    function home(p) {
        const h = Quickshell.env("HOME");
        return p.startsWith(h + "/") ? "~" + p.substring(h.length) : p;
    }
    function toggle(path) {
        card.picked = card.multi ? (card.picked.includes(path) ? card.picked.filter(p => p !== path) : card.picked.concat([path])) : [path];
    }
    function submit(none) {
        card.sent = true;
        const chosen = none ? [] : card.items.filter(p => card.picked.includes(p));
        card.answered({ chosen: chosen, note: other.text.trim(), none: none });
    }

    readonly property int pad: 20
    implicitHeight: column.implicitHeight + 2 * card.pad
    radius: S.DS.rCard
    color: card.sent ? S.DS.washWell : S.DS.washTray

    Column {
        id: column
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: card.pad }
        spacing: 14
        S.TText {
            text: card.pending.input?.header || "Choose"
            role: "meta"
            size: 13
            wght: 520
            ink: "sec"
        }
        S.TText {
            width: parent.width
            text: card.pending.input?.question ?? ""
            wrapMode: Text.Wrap
            role: "section"
            size: 16
            wght: 540
            ink: card.sent ? "meta" : "main"
            lineHeight: 1.35
        }
        Flickable {
            id: body
            width: parent.width
            height: Math.min(rows.implicitHeight, Math.max(120, card.maxHeight - 280))
            contentHeight: rows.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height
            ScrollBar.vertical: StyledScrollBar {}
            Column {
                id: rows
                width: body.width
                spacing: 6
                Repeater {
                    model: card.items
                    delegate: Item {
                        id: row
                        required property string modelData
                        required property int index
                        readonly property bool on: card.picked.includes(row.modelData)
                        readonly property string rel: card.home(row.modelData)
                        readonly property int cut: row.rel.replace(/\/+$/, "").lastIndexOf("/")
                        width: rows.width
                        height: 32
                        Rectangle {
                            anchors.fill: parent
                            radius: S.DS.rControl
                            color: row.on ? S.DS.washActive : rowArea.containsMouse ? S.DS.washHover : "transparent"
                            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                        }
                        Rectangle {
                            x: 8
                            anchors.verticalCenter: parent.verticalCenter
                            width: 18; height: 18
                            radius: card.multi ? 5 : 9
                            color: row.on ? S.DS.accent : (rowArea.containsMouse ? S.DS.washHover : S.DS.washSubtle)
                            Behavior on color { ColorAnimation { duration: S.DS.dur(140) } }
                            S.TGlyph {
                                visible: card.multi && row.on
                                anchors.centerIn: parent
                                text: "check"
                                size: 13
                                ink: "onAccent"
                            }
                            Rectangle {
                                visible: !card.multi && row.on
                                anchors.centerIn: parent
                                width: 8; height: 8
                                radius: 4
                                color: S.DS.accentInk
                            }
                        }
                        // the name in full tone, its folder quiet beside it
                        S.TText {
                            id: name
                            x: 36
                            width: Math.min(implicitWidth, Math.max(0, row.width - 44))
                            anchors.verticalCenter: parent.verticalCenter
                            text: row.rel.replace(/\/+$/, "").substring(row.cut + 1)
                            elide: Text.ElideMiddle
                            role: "row"
                            size: 14
                            wght: row.on ? 540 : 460
                            ink: "main"
                        }
                        S.TText {
                            anchors { left: name.right; leftMargin: 10; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                            text: row.cut > 0 ? row.rel.substring(0, row.cut) : ""
                            elide: Text.ElideLeft
                            role: "meta"
                            size: 13
                            ink: "meta"
                        }
                        MouseArea {
                            id: rowArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onPressed: S.DS.markPointer()
                            onClicked: card.toggle(row.modelData)
                        }
                    }
                }
            }
        }
        // your own words: borderless recessed well
        Rectangle {
            width: parent.width
            height: 36
            radius: S.DS.rControl
            color: other.activeFocus ? S.DS.washSubtle : S.DS.washWell
            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
            S.TFocusRing {
                shown: other.activeFocus
                corner: S.DS.rControl
                outset: 0
            }
            TextInput {
                renderType: Text.NativeRendering
                font.hintingPreference: Font.PreferNoHinting
                id: other
                anchors { left: parent.left; right: parent.right; leftMargin: 12; rightMargin: 12; verticalCenter: parent.verticalCenter }
                font.family: S.DS.fontMain
                font.pixelSize: Math.max(13, Math.round(14 * S.DS.fontScale))
                color: S.DS.inkMain
                selectionColor: Qt.alpha(S.DS.accent, 0.30)
                selectedTextColor: S.DS.inkMain
                clip: true
                Keys.onReturnPressed: if (card.picked.length) card.submit(false)
            }
            S.TText {
                anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                visible: other.text.length === 0
                text: "Add a note…"
                role: "meta"
                size: 13
                ink: "faint"
            }
            MouseArea {
                id: otherArea
                anchors.fill: parent
                visible: !other.activeFocus
                hoverEnabled: true
                cursorShape: Qt.IBeamCursor
                onClicked: other.forceActiveFocus()
            }
        }
        // footer: quiet word actions on the left/right, single primary pill on the right
        Item {
            width: parent.width
            height: Math.max(forward.implicitHeight, 32)
            S.TButton {
                anchors.verticalCenter: parent.verticalCenter
                variant: "word"
                compact: true
                muted: true
                text: "Leave it to the agent"
                onClicked: { card.sent = true; card.declined(); }
            }
            Row {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: 12
                S.TButton {
                    anchors.verticalCenter: parent.verticalCenter
                    variant: "word"
                    compact: true
                    muted: true
                    text: "None of these"
                    onClicked: card.submit(true)
                }
                S.TButton {
                    id: forward
                    anchors.verticalCenter: parent.verticalCenter
                    variant: card.picked.length ? "primary" : "subtle"
                    pill: true
                    enabled: card.picked.length > 0 && !card.sent
                    text: (card.verb || "Choose") + (card.multi && card.picked.length > 1 ? ` ${card.picked.length}` : "")
                    onClicked: if (card.picked.length) card.submit(false)
                }
            }
        }
    }
}

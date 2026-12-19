import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S

/**
 * The network door (agent-host, sessions on a copy): the agent's processes have no way out but the door, and a host
 * it has not been allowed stops here. Drawn as a borderless Stratum wash card: where it wants to go
 * and what it was doing, then Allow once (the one accent pill), For this task, This folder, Not now.
 * The file wall shares it: the agent tried to change a file outside its folder ("Wall"), requiring a 900ms hold via
 * S.THoldAction (INV-6) or Not now.
 */
Item {
    id: card
    property var pending: ({})         // { request, tool: "Door"|"Wall", input: { host, port, step, folder, path } }
    property string folder: ""
    property real maxHeight: 420
    signal answered(bool allow, string scope)

    readonly property string host: card.pending.input?.host ?? "a website"
    readonly property bool wall: card.pending.tool === "Wall"
    // full unambiguous path (~-relative under $HOME, full path outside): never a basename alone,
    // so a spoofed folder name in another directory cannot masquerade as the real folder
    function fullPath(p) {
        const s = String(p ?? "").replace(/\/+$/, "");
        if (!s.length) return "";
        const home = (Quickshell.env("HOME") ?? "").replace(/\/+$/, "");
        if (home.length && (s === home || s.startsWith(home + "/"))) return "~" + s.substring(home.length);
        return s;
    }
    readonly property string wallFolder: card.fullPath(card.pending.input?.folder) || "a folder"
    readonly property string wallPath: card.fullPath(card.pending.input?.path)
    readonly property string where: card.fullPath(card.folder) || "this folder"
    property bool sent: false
    property bool keys: true
    property bool enterArmed: true
    property bool _enterSettled: false
    readonly property bool keyed: card.keys && card.visible && !card.sent
    readonly property bool canEnterApprove: card.keyed && !card.wall && card.enterArmed && card._enterSettled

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
    onPendingChanged: {
        card.sent = false;
        card._armEnterSettle();
    }
    onVisibleChanged: {
        if (card.visible)
            card._armEnterSettle();
    }

    // the wall's allow can't be put back, so bare Enter never approves it: it requires S.THoldAction (900ms hold)
    function key(k) {
        if (!card.keyed) return false;
        if (k === "enter") {
            if (!card.canEnterApprove) return false;
            card.sent = true;
            card.answered(true, "once");
            return true;
        }
        if (k === "esc") {
            card.sent = true;
            card.answered(false, "");
            return true;
        }
        return false;
    }
    enabled: !card.sent
    Timer { running: card.sent; interval: 5000; onTriggered: card.sent = false }

    readonly property real effectiveMaxHeight: card.maxHeight > 0 ? card.maxHeight : 420
    implicitHeight: Math.min(card.effectiveMaxHeight, column.implicitHeight + 28)
    clip: true

    Rectangle {
        anchors.fill: parent
        radius: S.DS.rCard
        color: card.wall
            ? Qt.rgba(Qt.color(S.DS.risk).r, Qt.color(S.DS.risk).g, Qt.color(S.DS.risk).b, 0.10)
            : (card.sent ? S.DS.washWell : S.DS.washTray)
    }

    ColumnLayout {
        id: column
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14; leftMargin: 18 }
        spacing: 10

        Flickable {
            id: bodyFlick
            Layout.fillWidth: true
            readonly property real maxBodyRoom: Math.max(56, card.effectiveMaxHeight - actions.implicitHeight - 46)
            Layout.preferredHeight: Math.min(bodyCol.implicitHeight, bodyFlick.maxBodyRoom)
            contentWidth: width
            contentHeight: bodyCol.implicitHeight
            clip: true
            interactive: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: StyledScrollBar {}

            ColumnLayout {
                id: bodyCol
                width: bodyFlick.width
                spacing: 10
                // the glyph hangs; every line under it starts on the title's column
                RowLayout {
                    spacing: 10
                    S.TGlyph {
                        text: card.wall ? "folder_off" : "language"
                        size: 18
                        ink: card.wall ? "risk" : "attention"
                    }
                    S.TText {
                        Layout.fillWidth: true
                        text: card.wall ? `Let your agent change files in ${card.wallFolder}?` : `Let your agent reach ${card.host}?`
                        textFormat: Text.PlainText
                        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                        role: "row"
                        size: 16
                        wght: 600
                        ink: "main"
                    }
                }
                // the wall: what allowing means comes first (the line that decides), what happened under it
                S.TText {
                    Layout.fillWidth: true
                    Layout.leftMargin: 28
                    visible: card.wall
                    text: "Allowed, it changes files there directly, not on a copy."
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    role: "row"
                    size: 14
                    ink: "main"
                }
                // what it was doing when it tried (its own words), or what happened at the wall: the quiet line
                S.TText {
                    Layout.fillWidth: true
                    Layout.leftMargin: 28
                    visible: text.length > 0
                    text: card.wall ? `It tried to change ${card.wallPath || "a file"}. Nothing changed.`
                        : (card.pending.input?.step ?? "").length ? card.pending.input.step : "Nothing leaves this computer for it until you say so."
                    textFormat: Text.PlainText
                    wrapMode: card.wall ? Text.WrapAtWordBoundaryOrAnywhere : Text.Wrap
                    maximumLineCount: card.wall ? 0 : 3
                    elide: card.wall ? Text.ElideNone : Text.ElideRight
                    role: "meta"
                    size: 13
                    ink: "meta"
                }
            }
        }
        Flow {
            id: actions
            Layout.fillWidth: true
            Layout.topMargin: 4
            Layout.leftMargin: 28
            spacing: 8

            S.THoldAction {
                id: wallHoldAction
                visible: card.wall
                enabled: !card.sent
                holdMs: 900
                compact: false
                text: "Hold to allow for this task"
                riskHint: "Direct access"
                tooltip: "Press and hold for 0.9s (or hold Space/Enter when focused)"
                onConfirmed: {
                    if (card.sent)
                        return;
                    card.sent = true;
                    card.answered(true, "session");
                }
            }

            Repeater {
                model: card.wall ? [
                    { label: "Not now", accent: false, allow: false, scope: "" }
                ] : [
                    { label: "Allow once", accent: true, allow: true, scope: "once" },
                    { label: "For this task", accent: false, allow: true, scope: "session" },
                    { label: card.where === "this folder" ? "This folder" : `This folder (${card.where})`, accent: false, allow: true, scope: "folder" },
                    { label: "Not now", accent: false, allow: false, scope: "" }
                ]
                delegate: Item {
                    id: slot
                    required property var modelData
                    required property int index
                    readonly property real gap: !modelData.allow && (index > 0 || card.wall) ? 20 : 0
                    width: btn.width + gap
                    height: card.wall ? Math.max(40, btn.height) : btn.height

                    Item {
                        id: btn
                        x: slot.gap
                        anchors.verticalCenter: parent.verticalCenter
                        readonly property real pad: slot.modelData.accent ? 28 : 22
                        readonly property real glyphW: doorEnterKeycap.visible
                            ? (Math.ceil(doorEnterKeycap.implicitWidth) + 6)
                            : (doorEscHint.visible ? (Math.ceil(doorEscHint.implicitWidth) + 6) : 0)
                        width: Math.min(Math.max(80, actions.width - slot.gap), Math.ceil(btnText.implicitWidth) + glyphW + pad)
                        height: Math.max(32, btnText.implicitHeight + 12)
                        activeFocusOnTab: (visible && !card.sent) || activeFocus
                        Keys.onReturnPressed: event => {
                            if (card._enterSettled && !card.sent) {
                                card.sent = true;
                                card.answered(slot.modelData.allow, slot.modelData.scope);
                            }
                            event.accepted = true;
                        }
                        Keys.onEnterPressed: event => {
                            if (card._enterSettled && !card.sent) {
                                card.sent = true;
                                card.answered(slot.modelData.allow, slot.modelData.scope);
                            }
                            event.accepted = true;
                        }
                        Keys.onSpacePressed: event => {
                            if (card._enterSettled && !card.sent) {
                                card.sent = true;
                                card.answered(slot.modelData.allow, slot.modelData.scope);
                            }
                            event.accepted = true;
                        }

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
                            color: slot.modelData.accent
                                ? (btnArea.pressed && !card.sent ? Qt.darker(S.DS.accent, 1.08) : btnArea.containsMouse && !card.sent ? Qt.lighter(S.DS.accent, 1.06) : S.DS.accent)
                                : slot.modelData.allow
                                    ? (btnArea.pressed && !card.sent ? S.DS.washActive : btnArea.containsMouse && !card.sent ? S.DS.washHover : S.DS.washSubtle)
                                    : (btnArea.pressed && !card.sent ? S.DS.washActive : S.DS.washHover)
                            opacity: (slot.modelData.accent || slot.modelData.allow || btnArea.containsMouse || btnArea.pressed) ? 1.0 : 0.0
                            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                            Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                        }

                        S.TFocusRing { shown: btn.activeFocus; corner: S.DS.rControl; outset: 0 }

                        Row {
                            anchors.centerIn: parent
                            spacing: 6
                            S.TText {
                                id: btnText
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.min(Math.ceil(implicitWidth), Math.max(40, btn.width - btn.glyphW - btn.pad))
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideMiddle
                                text: slot.modelData.label
                                textFormat: Text.PlainText
                                role: "row"
                                size: 14
                                wght: slot.modelData.accent ? 600 : 500
                                ink: slot.modelData.accent ? "onAccent" : (btnArea.containsMouse ? "main" : "sec")
                            }
                            Rectangle {
                                id: doorEnterKeycap
                                visible: slot.modelData.accent && card.canEnterApprove
                                anchors.verticalCenter: parent.verticalCenter
                                implicitWidth: Math.max(20, Math.ceil(doorEnterGlyph.implicitWidth) + 8)
                                implicitHeight: 19
                                width: implicitWidth
                                height: implicitHeight
                                radius: 5
                                color: Qt.alpha(S.DS.accentInk, 0.18)
                                S.TText {
                                    id: doorEnterGlyph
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
                            S.TText {
                                id: doorEscHint
                                visible: !slot.modelData.allow && card.keyed
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Esc"
                                role: "mono"
                                size: 13
                                ink: "faint"
                            }
                        }

                        MouseArea {
                            id: btnArea
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: !card.sent
                            cursorShape: !card.sent ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onPressed: S.DS.markPointer()
                            onClicked: {
                                if (card.sent)
                                    return;
                                card.sent = true;
                                card.answered(slot.modelData.allow, slot.modelData.scope);
                            }
                        }
                    }
                }
            }
        }
    }
}

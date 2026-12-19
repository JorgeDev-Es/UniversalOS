import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.primitives
import qs.modules.stratum as S

Rectangle {
    id: btn
    property string label: ""
    property string glyph: ""
    property string confirm: ""
    property bool asked: false
    property bool askedByPointer: false
    property real armedMinWidth: 0
    readonly property bool asking: btn.confirm !== "" && btn.asked
    readonly property real fontScale: typeof S !== "undefined" ? S.DS.fontScale : 1.0
    signal pressed()
    function press(byPointer) {
        if (btn.confirm !== "" && !btn.asked) {
            btn.armedMinWidth = Number(btn.width) || 0;
            btn.askedByPointer = byPointer;
            btn.asked = true;
            btn.forceActiveFocus();
            askWait.restart();
            return;
        }
        btn.cancelAsk();
        btn.pressed();
    }
    function cancelAsk() {
        btn.asked = false;
        btn.armedMinWidth = 0;
        askWait.stop();
    }
    onConfirmChanged: if (btn.confirm === "") btn.cancelAsk()
    onActiveFocusChanged: if (!btn.activeFocus) btn.cancelAsk()
    Timer {
        id: askWait
        interval: Tacit.motion.confirmWait.ms
        onTriggered: btn.cancelAsk()
    }
    implicitHeight: Math.round(34 * Math.max(1.0, btn.fontScale))
    implicitWidth: Math.max(btnRow.implicitWidth + 20, btn.asking ? btn.armedMinWidth : 0)
    radius: 7
    color: btn.asking ? ColorUtils.transparentize(Tacit.risk, 0.86)
        : btnArea.containsMouse ? ColorUtils.transparentize(Tacit.inkMain, 0.91) : "transparent"
    border.width: btn.activeFocus && S.DS.keyboardNavActive ? 2 : 0
    border.color: Tacit.accent
    activeFocusOnTab: btn.visible && btn.enabled
    Keys.onReturnPressed: btn.press(false)
    Keys.onEnterPressed: btn.press(false)
    Keys.onSpacePressed: btn.press(false)
    // only while asking: otherwise Esc goes on to the page, which closes Settings
    Keys.onEscapePressed: event => {
        if (btn.asked)
            btn.cancelAsk();
        else
            event.accepted = false;
    }
    Behavior on color { ColorAnimation { duration: typeof S !== "undefined" ? S.DS.dur(80) : 80 } }
    Row {
        id: btnRow
        anchors.centerIn: parent
        spacing: 7
        MaterialSymbol {
            visible: btn.asking || btn.glyph.length > 0
            anchors.verticalCenter: parent.verticalCenter
            text: btn.asking ? "warning" : btn.glyph
            iconSize: Math.round(16 * btn.fontScale)
            color: btn.asking ? Tacit.risk : Tacit.inkSec
        }
        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            text: btn.asking ? btn.confirm : btn.label
            font.pixelSize: Math.round(15 * btn.fontScale)
            color: !btn.enabled ? Appearance.colors.colInkFaint : btn.asking ? Tacit.risk : Tacit.inkMain
        }
    }
    MouseArea {
        id: btnArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: btn.press(true)
        onExited: if (btn.askedByPointer) btn.cancelAsk()
    }
}

import QtQuick
import qs.modules.stratum as S

/**
 * A setting that is a piece of text: a folder, a city, a key. Commits on Enter or focus leave,
 * styled as a calm Stratum recessed input well.
 */
SettingRow {
    id: root
    property string text: ""
    property string placeholder: ""
    property bool secret: false
    property int fieldWidth: 280
    property bool compact: false
    signal committed(string value)
    activeFocusOnTab: false
    function revert() {
        input.text = Qt.binding(() => root.text);
    }
    function focusInput() {
        input.forceActiveFocus();
        input.selectAll();
    }
    clickable: false

    control: S.MaterialSurface {
        implicitWidth: root.compact ? 44 : root.fieldWidth
        implicitHeight: 34
        radius: S.DS.rControl
        role: 0
        fillColor: S.DS.washWell
        edgeColor: "transparent"

        TextInput {
            id: input
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            verticalAlignment: TextInput.AlignVCenter
            horizontalAlignment: root.compact ? TextInput.AlignHCenter : TextInput.AlignLeft
            font.pixelSize: Math.round((root.compact ? 14 : 13.5) * S.DS.fontScale)
            font.family: root.compact ? S.DS.fontCode : S.DS.fontMain
            color: S.DS.inkMain
            selectionColor: S.DS.accent
            selectedTextColor: S.DS.accentInk
            renderType: Text.NativeRendering
            echoMode: root.secret && !activeFocus ? TextInput.Password : TextInput.Normal
            clip: true
            activeFocusOnTab: true
            text: root.text
            onEditingFinished: if (text !== root.text) root.committed(text.trim())
            onTextChanged: if (!activeFocus) cursorPosition = 0
            onActiveFocusChanged: if (!activeFocus) cursorPosition = 0
            Keys.onEscapePressed: { text = Qt.binding(() => root.text); focus = false; }
        }
        S.TText {
            anchors.left: parent.left
            anchors.leftMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            visible: input.text.length === 0 && !input.activeFocus
            text: root.placeholder
            role: "meta"
            size: 13
            ink: "meta"
        }
    }
}

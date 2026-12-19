import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.primitives
import qs.modules.stratum as S

Rectangle {
    id: lf
    property alias text: lfInput.text
    property string placeholder: ""
    property bool secret: false
    property bool clearOnEscape: true
    property bool _cancelling: false
    property string _savedText: ""
    signal accepted()
    signal editingFinished()
    // Esc empties the box and leaves it, and a row with a Cancel closes its line on it: Esc went on to the page,
    // which closed Settings with what was typed
    signal cancelled()
    readonly property real fontScale: typeof S !== "undefined" ? S.DS.fontScale : 1.0
    implicitWidth: 180
    implicitHeight: Math.round(34 * Math.max(1.0, lf.fontScale))
    radius: typeof S !== "undefined" ? S.DS.rControl : Appearance.rounding.small
    color: typeof S !== "undefined"
        ? S.DS.washWell
        : (Appearance.m3colors.darkmode
            ? Qt.rgba(0.025, 0.025, 0.030, 0.56)
            : Qt.rgba(0, 0, 0, 0.055))
    border.width: lfInput.activeFocus ? 1.5 : 0
    border.color: lfInput.activeFocus
        ? (typeof S !== "undefined"
            ? Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.72)
            : ColorUtils.transparentize(Tacit.accent, 0.28))
        : "transparent"
    Behavior on border.color { ColorAnimation { duration: typeof S !== "undefined" ? S.DS.dur(120) : 120 } }
    function focusInput() { lfInput.forceActiveFocus(); }
    TextInput {
        id: lfInput
        renderType: Text.NativeRendering
        anchors.fill: parent
        anchors.leftMargin: 10
        anchors.rightMargin: 10
        verticalAlignment: TextInput.AlignVCenter
        font.pixelSize: Math.round(15 * lf.fontScale)
        font.family: Appearance.font.family.main
        font.hintingPreference: Font.PreferNoHinting
        color: Tacit.inkMain
        selectionColor: ColorUtils.transparentize(Tacit.accent, 0.65)
        selectedTextColor: Tacit.inkMain
        echoMode: lf.secret ? TextInput.Password : TextInput.Normal
        clip: true
        activeFocusOnTab: true
        onActiveFocusChanged: if (activeFocus) lf._savedText = lfInput.text
        onAccepted: lf.accepted()
        onEditingFinished: if (!lf._cancelling) lf.editingFinished()
        Keys.onEscapePressed: {
            lf._cancelling = true;
            lfInput.text = lf.clearOnEscape ? "" : lf._savedText;
            lfInput.focus = false;
            lf._cancelling = false;
            lf.cancelled();
        }
    }
    StyledText {
        anchors.left: parent.left
        anchors.leftMargin: lfInput.activeFocus ? 14 : 10
        anchors.verticalCenter: parent.verticalCenter
        visible: lfInput.text.length === 0
        text: lf.placeholder
        font.pixelSize: Math.round(15 * lf.fontScale)
        color: typeof S !== "undefined" ? S.DS.inkMeta : Tacit.inkMeta
    }
}

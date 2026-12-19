import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Layouts

RippleButton {
    id: root
    property var keyData
    property string key: keyData.label
    property string type: keyData.keytype
    property var keycode: keyData.keycode
    property string shape: keyData.shape
    property bool isShift: Ydotool.shiftKeys.includes(keycode)
    property bool isBackspace: (key.toLowerCase() == "backspace")
    property bool isEnter: (key.toLowerCase() == "enter" || key.toLowerCase() == "return")
    property real baseWidth: 45
    property real baseHeight: 45
    property var widthMultiplier: ({
        "normal": 1,
        "fn": 1,
        "tab": 1.6,
        "caps": 1.9,
        "shift": 2.5,
        "control": 1.3
    })
    property var heightMultiplier: ({
        "normal": 1,
        "fn": 0.7,
        "tab": 1,
        "caps": 1,
        "shift": 1,
        "control": 1
    })
    toggled: isShift ? Ydotool.shiftMode : false

    enabled: shape != "empty"
    // Praxis's answer buttons (PermissionCard.qml): soft washes of onSurface; a latched key
    // takes the stronger wash and a primary glyph.
    colBackground: shape == "empty" ? "transparent" : ColorUtils.transparentize(Appearance.m3colors.m3onSurface, 0.93)
    colBackgroundHover: ColorUtils.transparentize(Appearance.m3colors.m3onSurface, 0.88)
    colBackgroundToggled: ColorUtils.transparentize(Appearance.m3colors.m3onSurface, 0.86)
    colBackgroundToggledHover: colBackgroundToggled
    buttonRadius: implicitHeight / 2
    implicitWidth: baseWidth * widthMultiplier[shape] || baseWidth
    implicitHeight: baseHeight * heightMultiplier[shape] || baseHeight
    Layout.fillWidth: shape == "space" || shape == "expand"

    Connections {
        target: Ydotool
        enabled: isShift
        function onShiftModeChanged() {
            if (Ydotool.shiftMode == 0) {
                capsLockTimer.hasStarted = false;
            }
        }
    }

    Timer {
        id: capsLockTimer
        property bool hasStarted: false
        property bool canCaps: false
        interval: 300
        function startWaiting() {
            hasStarted = true;
            canCaps = true;
            start();
        }
        onTriggered: {
            canCaps = false;
        }
    }

    property bool physicallyHeld: false
    property bool latchedBeforePress: false

    function ensureReleased(force) {
        if (!root.physicallyHeld)
            return;
        if (!force && root.down)
            return;
        if (root.type == "normal") {
            root.physicallyHeld = false;
            Ydotool.release(root.keycode);
        } else if (root.isShift) {
            if (!root.latchedBeforePress && Ydotool.shiftMode == 1 && !capsLockTimer.hasStarted) {
                root.physicallyHeld = false;
                Ydotool.releaseShiftKeys();
            }
        } else if (root.type == "modkey") {
            if (!root.toggled) {
                root.physicallyHeld = false;
                Ydotool.release(root.keycode);
            }
        } else {
            root.physicallyHeld = false;
            Ydotool.release(root.keycode);
        }
    }

    onDownChanged: {
        if (!root.down && root.physicallyHeld)
            Qt.callLater(() => root.ensureReleased(false));
    }
    Component.onDestruction: root.ensureReleased(true)

    downAction: () => {
        root.latchedBeforePress = root.isShift ? (Ydotool.shiftMode > 0) : root.toggled;
        root.physicallyHeld = true;
        Ydotool.press(root.keycode);
        if (isShift && Ydotool.shiftMode == 0) Ydotool.shiftMode = 1;
    }
    releaseAction: () => {
        if (root.type == "normal") {
            root.physicallyHeld = false;
            Ydotool.release(root.keycode);
            if (Ydotool.shiftMode == 1) {
                Ydotool.releaseShiftKeys()
            }
        } else if (isShift) {
            if (Ydotool.shiftMode == 1) {
                if (!capsLockTimer.hasStarted) {
                    capsLockTimer.startWaiting();
                } else {
                    if (capsLockTimer.canCaps) {
                        Ydotool.shiftMode = 2; // Caps lock mode
                    } else {
                        root.physicallyHeld = false;
                        Ydotool.releaseShiftKeys()
                    }
                }
            } else if (Ydotool.shiftMode == 2) {
                root.physicallyHeld = false;
                Ydotool.releaseShiftKeys();
            }
        } else if (root.type == "modkey") {
            root.toggled = !root.toggled;
            if (!root.toggled) {
                root.physicallyHeld = false;
                if (isShift) {
                    Ydotool.releaseShiftKeys();
                } else { 
                    Ydotool.release(root.keycode);
                }
            }
        }

    }

    contentItem: StyledText {
        id: keyText
        anchors.fill: parent
        font.family: (isBackspace || isEnter) ? Appearance.font.family.iconMaterial : Appearance.font.family.main
        font.pixelSize: root.shape == "fn" ? Appearance.font.pixelSize.small : 
            (isBackspace || isEnter) ? Appearance.font.pixelSize.huge :
            Appearance.font.pixelSize.large
        horizontalAlignment: Text.AlignHCenter
        color: root.toggled ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0
        text: root.isBackspace ? "backspace" : root.isEnter ? "subdirectory_arrow_left" :
            Ydotool.shiftMode == 2 ? (root.keyData.labelCaps || root.keyData.labelShift || root.keyData.label) :
            Ydotool.shiftMode == 1 ? (root.keyData.labelShift || root.keyData.label) : 
            root.keyData.label
    }
}

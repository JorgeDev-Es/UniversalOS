import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S

/**
 * The pairing question, drawn as the notch opening down into it, the way the password request is
 * (../polkit/PolkitContent.qml): the notch's shape, frost, strip and type. The window is a
 * full-screen overlay (BluetoothPairing.qml) that holds the keyboard while asking; the real notch
 * stays closed underneath.
 *
 * Five kinds arrive from quiet-btagent. Four are questions; "display" is a code to type on the other
 * device and has nothing to answer, so it gets one action that only puts the sheet away.
 */
Item {
    id: root
    // The last question stays readable while the sheet folds back after the answer.
    property var held: null
    readonly property var ask: BluetoothAgent.ask ?? root.held
    readonly property string kind: root.ask?.kind ?? ""
    readonly property string device: root.ask?.device ?? ""
    readonly property string code: root.ask?.code ?? ""
    readonly property bool needsTyping: root.kind === "pin" || root.kind === "passkey"
    readonly property bool informational: root.kind === "display"
    // False while the window stays up for the fold back into the notch.
    readonly property bool shown: BluetoothAgent.asking && root.entered
    property bool entered: false
    // Enter answers only after the sheet has been up a moment, so a key meant for another window
    // cannot pair a device the user has not looked at.
    property bool armed: false

    function submit(): void {
        if (!BluetoothAgent.asking) return;
        if (root.needsTyping && codeField.text.length === 0) return;
        BluetoothAgent.accept(codeField.text);
    }
    function close(): void {
        if (!BluetoothAgent.asking) return;
        if (root.informational) BluetoothAgent.dismiss();
        else BluetoothAgent.refuse();
    }
    function focusEntry(): void {
        if (root.needsTyping) codeField.forceActiveFocus();
        else root.forceActiveFocus();
    }

    Component.onCompleted: {
        root.held = BluetoothAgent.ask;
        root.entered = true;
        arm.restart();
        root.focusEntry();
    }
    Timer {
        id: arm
        interval: 600
        onTriggered: root.armed = true
    }
    Connections {
        target: BluetoothAgent
        // A new question in the same sheet must not inherit the last one's typing.
        function onAskChanged() {
            if (!BluetoothAgent.ask) return;
            root.held = BluetoothAgent.ask;
            codeField.text = "";
            root.armed = false;
            arm.restart();
            root.focusEntry();
        }
    }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) {
            root.close();
            event.accepted = true;
        } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !root.needsTyping && root.armed) {
            if (root.informational) root.close();
            else root.submit();
            event.accepted = true;
        }
    }

    // WindowDialog's dim. Clicks outside do nothing, so a stray click cannot answer or refuse.
    Rectangle {
        anchors.fill: parent
        color: ColorUtils.transparentize(Appearance.colors.colScrim, 0.5)
        opacity: root.shown ? 1 : 0
        Behavior on opacity {
            NumberAnimation { duration: S.DS.dur(S.DS.msLeave) }
        }
        MouseArea {
            anchors.fill: parent
            onPressed: root.focusEntry()
        }
    }

    // The notch's closed and open geometry (IslandController.geometryFor, IslandContent.qml:162).
    readonly property var closedGeometry: IslandController.geometryFor(IslandController.transientShowing ? IslandController.transientState : "idle")
    readonly property real openWidth: Math.min(560, Math.max(360, root.width - 48))

    Item {
        id: sheet
        property real fillet: root.shown ? 12 : 6
        width: root.shown ? root.openWidth : root.closedGeometry.w
        height: root.shown ? 34 + body.implicitHeight : 34
        property real cornerRadius: root.shown ? 24 : root.closedGeometry.r
        x: (root.width - width) / 2
        y: Config.options.island.topMargin

        // Open on the notch's spring curve, fold back on its close curve (IslandContent.qml:153-158).
        readonly property int duration: root.shown ? Appearance.animationCurves.expressiveDefaultSpatialDuration : 450
        readonly property list<real> curve: root.shown ? Appearance.animationCurves.expressiveDefaultSpatial : Appearance.animationCurves.emphasizedDecel
        Behavior on width {
            NumberAnimation { duration: sheet.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: sheet.curve }
        }
        Behavior on height {
            NumberAnimation { duration: sheet.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: sheet.curve }
        }
        Behavior on cornerRadius {
            NumberAnimation { duration: sheet.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: sheet.curve }
        }
        Behavior on fillet {
            NumberAnimation { duration: sheet.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: sheet.curve }
        }

        DockedRect {
            anchors.fill: parent
            cornerRadius: sheet.cornerRadius
            fillet: sheet.fillet
            color: S.DS.panelGround
        }

        // The strip: the time where it always is (IslandHeader.qml:85-87).
        S.TText {
            width: parent.width
            height: 34
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: DateTime.time
            role: "row"
            size: 15
            wght: 500
            tabular: true
            ink: "main"
        }

        Item {
            anchors.fill: parent
            anchors.topMargin: 34
            clip: true

            ColumnLayout {
                id: body
                x: 24
                width: root.openWidth - 48
                spacing: 12
                opacity: root.shown ? 1 : 0
                Behavior on opacity {
                    NumberAnimation { duration: S.DS.dur(S.DS.msLeave) }
                }

                RowLayout {
                    Layout.topMargin: 10
                    Layout.fillWidth: true
                    spacing: 12
                    S.TGlyph {
                        Layout.alignment: Qt.AlignVCenter
                        text: "bluetooth"
                        size: 22
                        ink: "accent"
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        S.TText {
                            Layout.fillWidth: true
                            text: {
                                if (root.kind === "service") return Translation.tr("Let %1 connect?").arg(root.device);
                                if (root.informational) return Translation.tr("Type this on %1").arg(root.device);
                                return Translation.tr("Pair with %1?").arg(root.device);
                            }
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            role: "section"
                            size: 16
                            wght: 540
                            ink: "main"
                        }
                        // The address earns its place only when the name is the address, or absent.
                        S.TText {
                            Layout.fillWidth: true
                            visible: (root.ask?.address ?? "").length > 0 && root.device !== root.ask?.address
                            text: root.ask?.address ?? ""
                            elide: Text.ElideMiddle
                            role: "mono"
                            size: 13
                            ink: "meta"
                        }
                    }
                }

                S.TText {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    role: "row"
                    size: 14
                    ink: "sec"
                    text: {
                        switch (root.kind) {
                        case "confirm":
                            return Translation.tr("The same code should be on the other screen. If it is not, this is not the device you think it is.");
                        case "authorize":
                            return Translation.tr("It asked to pair. Nothing is shown on either side to compare, so only accept a device you just put in pairing mode.");
                        case "service":
                            return Translation.tr("A device you have paired is asking to use a service on this machine.");
                        case "pin":
                            return Translation.tr("The device has a PIN, usually printed on it or shown on its screen. Older keyboards and speakers use 0000.");
                        case "passkey":
                            return Translation.tr("Enter the digits the device is showing.");
                        case "display":
                            return Translation.tr("The pairing finishes on the other device, or it goes away on its own.");
                        }
                        return "";
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    visible: root.code.length > 0 || root.needsTyping
                    implicitHeight: 1
                    color: S.DS.hairlineSoft
                }

                // The code: the one thing on the sheet the user has to read carefully, so it is set
                // out on its own line rather than left inside a sentence.
                S.TText {
                    visible: root.code.length > 0
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: root.code
                    role: "display"
                    size: 40
                    wght: 500
                    tabular: true
                    font.letterSpacing: 8
                    ink: "main"
                }

                // Recessed Stratum entry well for PIN / Passkey typing.
                Item {
                    visible: root.needsTyping
                    Layout.fillWidth: true
                    Layout.preferredHeight: 44

                    S.MaterialSurface {
                        anchors.fill: parent
                        radius: S.DS.rControl
                        role: 0
                        fillColor: S.DS.washWell
                        edgeColor: codeField.activeFocus ? Qt.rgba(1, 1, 1, 0.16) : S.DS.hairlineSoft
                        hovered: codeField.activeFocus
                    }

                    S.TFocusRing {
                        shown: codeField.activeFocus
                        corner: S.DS.rControl
                    }

                    S.TText {
                        visible: codeField.text.length === 0
                        anchors.left: parent.left
                        anchors.leftMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: opticalDy
                        opticalCenter: true
                        text: root.kind === "pin" ? Translation.tr("PIN") : Translation.tr("Passkey")
                        role: "row"
                        size: 15
                        wght: 430
                        ink: "faint"
                    }

                    TextInput {
                        id: codeField
                        renderType: Text.NativeRendering
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        verticalAlignment: TextInput.AlignVCenter
                        font.family: S.DS.fontCode
                        font.pixelSize: 18
                        font.letterSpacing: 2
                        font.hintingPreference: Font.PreferNoHinting
                        color: S.DS.inkMain
                        selectionColor: Qt.alpha(S.DS.accent, 0.28)
                        selectedTextColor: S.DS.inkMain
                        clip: true
                        inputMethodHints: root.kind === "passkey" ? Qt.ImhDigitsOnly : Qt.ImhNone
                        // the hint only shapes an on-screen keyboard; a passkey is a number up to six digits, and
                        // digits only: an IntValidator takes the locale's group separator (123,456) and a sign, which
                        // the agent's strtoull reads as a shorter number
                        validator: root.kind === "passkey" ? passkeyValidator : null
                        RegularExpressionValidator {
                            id: passkeyValidator
                            regularExpression: /[0-9]{0,6}/
                        }
                        onAccepted: root.submit()
                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Escape) {
                                root.close();
                                event.accepted = true;
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 2
                    Layout.bottomMargin: 16
                    spacing: 8
                    S.TText {
                        Layout.fillWidth: true
                        text: {
                            if (root.informational) return Translation.tr("Enter or Esc hides");
                            return root.kind === "service" ? Translation.tr("Enter allows · Esc refuses") : Translation.tr("Enter pairs · Esc refuses");
                        }
                        role: "meta"
                        size: 13
                        ink: "meta"
                    }
                    S.TButton {
                        visible: !root.informational
                        variant: "word"
                        pill: true
                        text: Translation.tr("Refuse")
                        onClicked: root.close()
                    }
                    S.TButton {
                        visible: root.informational
                        variant: "subtle"
                        pill: true
                        text: Translation.tr("Hide")
                        onClicked: root.close()
                    }
                    S.TButton {
                        visible: !root.informational
                        variant: "primary"
                        pill: true
                        icon: "check"
                        text: root.kind === "service" ? Translation.tr("Allow") : Translation.tr("Pair")
                        enabled: !root.needsTyping || codeField.text.length > 0
                        onClicked: root.submit()
                    }
                }
            }
        }
    }
}

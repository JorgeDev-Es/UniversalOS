import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.ii.lock
import qs.modules.stratum as S

/**
 * The administrator password prompt, drawn as the notch opening down into it (notch20).
 * Plain words for who asks and what will change, password dots, Allow pill + Cancel, and a
 * wrong-password message that states nothing was changed. Preserves all PolkitService and
 * Faillock wiring without touching Keyring.qml.
 */
Item {
    id: root
    readonly property bool usePasswordChars: !(PolkitService.flow?.responseVisible ?? false)
    // False while the window stays up for the fold back into the notch.
    readonly property bool shown: PolkitService.active && root.entered
    property bool entered: false
    property bool submitted: false
    property bool failed: false
    readonly property bool checking: root.submitted && !PolkitService.interactionAvailable

    // pkexec says "Authentication is needed to run `CMD' as the super user" (or "as user NAME");
    // everything else is shown as polkit words it.
    readonly property var request: {
        const m = PolkitService.cleanMessage.match(/^Authentication is needed to run [`'](.+)[`'] as (the super user|user (.+))$/);
        if (m && !m[3]) {
            // Tacit's own installs (Apps, a part a feature needs: stored.py's pacman) in words, not the command line
            // (Discord 2026-10-29: Set up your phone asked under "/usr/bin/env LC_ALL=C /usr/bin/stdbuf ... kdeconnect")
            // (polkit shortens a long command in the middle: ".../usr/bin/stdbuf  ...  -Syu --noconfirm ...")
            const pm = m[1].match(/^\/usr\/bin\/env LC_ALL=C \/usr\/bin\/stdbuf\b.*?\s(-[SR]\S*)(\s|$)/);
            if (pm && /^-S/.test(pm[1]))
                return { "title": Translation.tr("Install on this computer"), "words": true,
                         "detail": pm[1].includes("u") ? Translation.tr("Adds what is needed and brings the system up to date")
                                                       : Translation.tr("Adds what is needed") };
            if (pm && /^-R/.test(pm[1]))
                return { "title": Translation.tr("Remove from this computer"), "detail": "", "words": true };
        }
        if (m)
            return { "title": m[3] ? Translation.tr("Run as %1").arg(m[3]) : Translation.tr("Run as administrator"), "detail": m[1] };
        return { "title": PolkitService.cleanMessage, "detail": "" };
    }

    function submit() {
        if (!PolkitService.interactionAvailable)
            return;
        // nothing typed is not an answer: PAM counts it as a wrong password toward faillock's lockout
        if (field.text.length === 0) {
            field.forceActiveFocus();
            return;
        }
        root.submitted = true;
        PolkitService.submit(field.text);
    }

    Component.onCompleted: {
        root.entered = true;
        field.forceActiveFocus();
    }
    Connections {
        target: PolkitService
        // A new request while the last one folds away reuses this content.
        function onFlowChanged() {
            root.failed = false;
            root.submitted = false;
            field.text = "";
        }
        function onInteractionAvailableChanged() {
            if (!PolkitService.interactionAvailable)
                return;
            if (root.submitted) {
                Faillock.read();
                root.failed = true;
                shake.restart();
            }
            root.submitted = false;
            field.text = "";
            field.forceActiveFocus();
        }
    }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape)
            PolkitService.cancel();
    }

    // WindowDialog's dim. Clicks outside do nothing, so a stray click cannot answer or cancel.
    Rectangle {
        anchors.fill: parent
        color: ColorUtils.transparentize(Appearance.colors.colScrim, 0.5)
        opacity: root.shown ? 1 : 0
        Behavior on opacity {
            NumberAnimation { duration: S.DS.dur(S.DS.msLeave) }
        }
        MouseArea {
            anchors.fill: parent
            onPressed: field.forceActiveFocus()
        }
    }

    // The notch's closed and open geometry (IslandController.geometryFor, IslandContent.qml).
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

        // Open on the notch's spring curve, fold back on its close curve.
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

        // The strip: the quiet time at the centre (IslandHeader.qml).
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
                x: 28
                width: root.openWidth - 56
                spacing: 8
                opacity: root.shown ? 1 : 0
                Behavior on opacity {
                    NumberAnimation { duration: S.DS.dur(S.DS.msLeave) }
                }

                // Lock symbol + plain headline (states nothing was changed on wrong password).
                RowLayout {
                    Layout.topMargin: 12
                    Layout.fillWidth: true
                    spacing: 10
                    S.TGlyph {
                        Layout.alignment: Qt.AlignVCenter
                        text: "lock"
                        size: 20
                        ink: root.failed ? "risk" : "sec"
                    }
                    S.TText {
                        Layout.fillWidth: true
                        text: root.failed
                            ? Translation.tr("That password didn't work. Nothing was changed.")
                            : root.request.title
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        role: "section"
                        size: 16
                        wght: 540
                        ink: "main"
                    }
                }

                // Plain subtitle indented to align under the headline text.
                S.TText {
                    Layout.fillWidth: true
                    Layout.leftMargin: 30
                    text: root.failed
                        ? (root.request.detail.length > 0
                            ? Translation.tr("Type your password again — %1").arg(root.request.detail)
                            : Translation.tr("Type your password again to allow it."))
                        : (root.request.detail.length > 0
                            ? root.request.detail
                            : Translation.tr("Type your password to allow it."))
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideMiddle
                    role: root.request.words || root.request.detail.length === 0 ? "row" : "mono"
                    size: 14
                    ink: root.failed ? "risk" : "meta"
                }

                // Stratum recessed password well with password dots (notch20).
                Item {
                    id: fieldBox
                    property real shiftX: 0
                    Layout.fillWidth: true
                    Layout.leftMargin: 30
                    Layout.topMargin: 8
                    implicitHeight: 42
                    transform: Translate { x: fieldBox.shiftX }

                    Rectangle {
                        anchors.fill: parent
                        radius: S.DS.rControl
                        color: root.failed
                            ? Qt.alpha(S.DS.risk, 0.16)
                            : (field.activeFocus ? S.DS.washActive : S.DS.washWell)
                        Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                    }

                    S.TText {
                        visible: field.text.length === 0 && field.placeholderText.length > 0
                        anchors.left: parent.left
                        anchors.leftMargin: 14
                        anchors.right: parent.right
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: opticalDy
                        opticalCenter: true
                        elide: Text.ElideRight
                        text: field.placeholderText
                        role: "row"
                        size: 14
                        wght: 430
                        ink: root.failed ? "risk" : "faint"
                    }

                    TextInput {
                        id: field
                        property string placeholderText: root.failed ? Faillock.failure : PolkitService.cleanPrompt
                        renderType: Text.NativeRendering
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        verticalAlignment: TextInput.AlignVCenter
                        focus: true
                        clip: true
                        // read-only, not disabled: a disabled field drops the keyboard focus, and Esc must
                        // still cancel while PAM is slow to answer
                        readOnly: !PolkitService.interactionAvailable
                        font.family: S.DS.fontMain
                        font.pixelSize: 15
                        font.hintingPreference: Font.PreferNoHinting
                        echoMode: root.usePasswordChars ? TextInput.Password : TextInput.Normal
                        inputMethodHints: Qt.ImhSensitiveData
                        color: root.usePasswordChars ? "transparent" : (root.checking ? S.DS.inkMeta : S.DS.inkMain)
                        selectedTextColor: root.usePasswordChars ? "transparent" : S.DS.inkMain
                        selectionColor: root.usePasswordChars ? "transparent" : Qt.alpha(S.DS.accent, 0.28)
                        cursorVisible: !root.usePasswordChars
                        onAccepted: root.submit()
                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Escape)
                                PolkitService.cancel();
                        }

                        Loader {
                            active: root.usePasswordChars
                            anchors.fill: parent
                            sourceComponent: PasswordChars {
                                length: field.text.length
                                selectionStart: field.selectionStart
                                selectionEnd: field.selectionEnd
                                cursorPosition: field.cursorPosition
                                charSize: 16
                                color: root.checking ? S.DS.inkMeta : S.DS.inkMain
                            }
                        }
                    }

                    SequentialAnimation {
                        id: shake
                        NumberAnimation { target: fieldBox; property: "shiftX"; to: -12; duration: 50 }
                        NumberAnimation { target: fieldBox; property: "shiftX"; to: 12; duration: 50 }
                        NumberAnimation { target: fieldBox; property: "shiftX"; to: -6; duration: 40 }
                        NumberAnimation { target: fieldBox; property: "shiftX"; to: 6; duration: 40 }
                        NumberAnimation { target: fieldBox; property: "shiftX"; to: 0; duration: 30 }
                    }
                }

                // Action row: Allow pill + plain Cancel word (notch20).
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 30
                    Layout.topMargin: 12
                    Layout.bottomMargin: 18
                    spacing: 12

                    AllowPill {
                        id: allowPill
                        label: root.checking ? Translation.tr("Checking…") : Translation.tr("Allow")
                        waiting: field.text.length === 0 || root.checking
                        checking: root.checking
                        onActivated: root.submit()
                    }

                    TextAction { label: Translation.tr("Cancel"); onClicked: PolkitService.cancel() }

                    Item { Layout.fillWidth: true }
                }
            }
        }
    }

    // Plain Cancel text action (shape preserved for lock.test.mjs).
    component TextAction: Item {
        id: ta
        property string label: ""
        signal clicked
        implicitWidth: tal.implicitWidth + 24
        implicitHeight: 34
        scale: tama.pressed ? 0.97 : 1.0
        Behavior on scale { NumberAnimation { duration: tama.pressed ? 0 : S.DS.dur(S.DS.msPress) } }

        S.MaterialSurface {
            anchors.fill: parent
            radius: S.DS.rControl
            role: 1
            fillColor: S.DS.washHover
            edgeColor: "transparent"
            hovered: tama.containsMouse
            pressed: tama.pressed
            opacity: tama.containsMouse || tama.pressed ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
        }
        S.TText {
            id: tal
            anchors.centerIn: parent
            anchors.verticalCenterOffset: opticalDy
            opticalCenter: true
            text: ta.label
            role: "row"
            size: 14
            wght: 480
            ink: tama.containsMouse ? "main" : "sec"
        }
        MouseArea {
            id: tama
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPressed: S.DS.markPointer()
            onClicked: ta.clicked()
        }
    }

    // Accent Allow pill (notch20 Pill: accent fill when ready, quiet when waiting for input).
    component AllowPill: Item {
        id: pill
        property string label: "Allow"
        property bool waiting: false
        property bool checking: false
        signal activated
        implicitWidth: pillRow.implicitWidth + 36
        implicitHeight: 34
        scale: (!pill.waiting && pillMa.pressed) ? 0.97 : 1.0
        Behavior on scale { NumberAnimation { duration: pillMa.pressed ? 0 : S.DS.dur(S.DS.msPress) } }

        S.MaterialSurface {
            anchors.fill: parent
            radius: S.DS.rControl
            role: pill.waiting ? 1 : 2
            fillColor: pill.waiting ? S.DS.washSubtle : S.DS.accent
            edgeColor: "transparent"
            hovered: !pill.waiting && pillMa.containsMouse
            pressed: !pill.waiting && pillMa.pressed
        }

        Row {
            id: pillRow
            anchors.centerIn: parent
            spacing: 6
            S.TGlyph {
                id: checkSpin
                visible: pill.checking
                anchors.verticalCenter: parent.verticalCenter
                text: "progress_activity"
                size: 16
                ink: "meta"
                RotationAnimation on rotation {
                    running: pill.checking && (checkSpin.Window.window?.visible ?? true)
                    loops: Animation.Infinite
                    from: 0
                    to: 360
                    duration: 900
                }
            }
            S.TText {
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: opticalDy
                opticalCenter: true
                text: pill.label
                role: "row"
                size: 14
                wght: pill.waiting ? 450 : 560
                ink: pill.waiting ? "meta" : "onAccent"
            }
        }
        MouseArea {
            id: pillMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: pill.waiting ? Qt.ArrowCursor : Qt.PointingHandCursor
            onPressed: S.DS.markPointer()
            onClicked: pill.activated()
        }
    }
}

pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.stratum as S

/**
 * The browser's sign-in in the notch (~/book4-edge/signin-notch-plan.md, IslandController's sign-in).
 * The page is the browser's own window under the sheet's hole (IslandContent); this draws a milled
 * hairline rim around the hole and, underneath it, a lifted Plane 0 warm Stratum band for any page
 * prompt or phone OTP code, plus the bottom flick-up grabber. Laid out to IslandController.signinBandFor.
 */
Item {
    id: sheet
    signal close()
    function focusInput() {}

    readonly property var ask: IslandController.signinAsk
    readonly property bool code: IslandController.signinCodeShown
    // under the 2 px gap and the page
    readonly property real pageBottom: 2 + IslandController.signinPageHeight
    readonly property var extraLines: sheet.ask ? (sheet.ask.lines ?? []).slice(1).map(l => l.text).concat(sheet.ask.notes ?? []) : []
    readonly property var choices: sheet.ask ? ((sheet.ask.buttons ?? []).length > 0 ? sheet.ask.buttons : (sheet.ask.actions ?? [])) : []
    property int picked: 0
    onAskChanged: {
        sheet.picked = 0;
        sheet.releaseKeys();
    }
    Component.onDestruction: sheet.releaseKeys()

    // a field takes the keyboard into the notch, and gives it back to the page once answered
    function takeKeys(input) {
        IslandController.keyboardScreen = IslandController.signinScreen;
        IslandController.keyboard = true;
        input.forceActiveFocus();
    }
    function releaseKeys() {
        if (IslandController.keyboard && IslandController.signinPhase === "open")
            IslandController.keyboard = false;
    }
    function answer(choice) {
        if (!sheet.ask || choice === "")
            return;
        const data = { "picked": sheet.picked };
        for (let i = 0; i < fieldRepeater.count; i++) {
            const f = fieldRepeater.itemAt(i);
            if (f)
                data[f.key] = f.text;
        }
        IslandController.signinAnswer(sheet.ask.id, choice, data);
        sheet.releaseKeys();
    }
    function glyphFor(kind) {
        switch (kind) {
        case "password":
        case "signin":
        case "proxy":
            return "lock";
        case "passkey":
            return "fingerprint";
        case "certificate":
            return "badge";
        case "permission":
        case "screen":
            return "shield";
        case "external":
            return "open_in_new";
        case "save":
            return "save";
        case "leave":
            return "warning";
        }
        return "info";
    }

    // Subtle milled hairline framing the embedded page hole (never covers the page itself).
    Rectangle {
        x: 10
        y: 2
        width: IslandController.signinPageWidth
        height: IslandController.signinPageHeight
        radius: 15
        color: "transparent"
        border.width: 1
        border.color: S.DS.hairlineSoft
    }

    // Prompt / phone code sit directly on the monolithic notch ground (zero nested card box).

    Column {
        id: askColumn
        visible: sheet.ask !== null
        x: 20
        y: sheet.pageBottom + 8
        width: parent.width - 40

        Item {
            width: parent.width
            height: 40
            S.TGlyph {
                id: askGlyph
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: sheet.glyphFor(sheet.ask?.kind ?? "")
                size: 16
                ink: "sec"
            }
            S.TText {
                id: askLine
                anchors.left: askGlyph.right
                anchors.leftMargin: 8
                anchors.right: askOf.left
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: opticalDy
                opticalCenter: true
                text: (sheet.ask?.lines ?? [])[0]?.text ?? ""
                elide: Text.ElideRight
                size: 14
                scalable: false
                wght: 500
                ink: "main"
            }
            S.TText {
                id: askOf
                anchors.right: choiceRow.left
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: opticalDy
                opticalCenter: true
                visible: IslandController.signinAskCount > 1
                width: visible ? implicitWidth : 0
                text: `1 of ${IslandController.signinAskCount}`
                role: "meta"
                size: 13
                scalable: false
                tabular: true
                ink: "meta"
            }
            Row {
                id: choiceRow
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                layoutDirection: Qt.RightToLeft
                spacing: 6
                Repeater {
                    model: sheet.choices
                    delegate: S.TButton {
                        required property var modelData
                        required property int index
                        text: modelData.label
                        variant: index === 0 ? "primary" : "subtle"
                        compact: true
                        pill: true
                        scalable: false
                        onClicked: sheet.answer(modelData.choice)
                    }
                }
            }
        }
        // its other lines and notes
        Repeater {
            model: sheet.extraLines
            delegate: S.TText {
                required property string modelData
                x: 24
                width: askColumn.width - 24
                height: 18
                text: modelData
                elide: Text.ElideRight
                role: "meta"
                size: 13
                scalable: false
                ink: "meta"
            }
        }
        Item {
            width: 1
            height: ((sheet.ask?.fields ?? []).length + (sheet.ask?.options ?? []).length) > 0 ? 6 : 0
        }
        // its fields: recessed Stratum washWell inputs; the keys come into the notch while typed in
        Repeater {
            id: fieldRepeater
            model: sheet.ask?.fields ?? []
            delegate: Item {
                id: fieldRow
                required property var modelData
                required property int index
                readonly property string key: modelData.key
                readonly property alias text: input.text
                width: askColumn.width
                height: 36
                S.TText {
                    id: fieldLabel
                    x: 24
                    width: 64
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: opticalDy
                    opticalCenter: true
                    text: fieldRow.modelData.label
                    role: "meta"
                    size: 13
                    scalable: false
                    ink: "meta"
                }
                Item {
                    anchors.left: fieldLabel.right
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    height: 30

                    S.MaterialSurface {
                        anchors.fill: parent
                        role: 0
                        radius: S.DS.rControl
                        fillColor: S.DS.washWell
                        edgeColor: input.activeFocus ? Qt.rgba(1, 1, 1, 0.16) : S.DS.hairlineSoft
                        hovered: input.activeFocus
                    }

                    S.TFocusRing {
                        shown: input.activeFocus
                        corner: S.DS.rControl
                    }

                    TextInput {
                        id: input
                        renderType: Text.NativeRendering
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        verticalAlignment: TextInput.AlignVCenter
                        echoMode: fieldRow.modelData.secret ? TextInput.Password : TextInput.Normal
                        font.family: S.DS.fontMain
                        font.pixelSize: 14
                        font.hintingPreference: Font.PreferNoHinting
                        color: S.DS.inkMain
                        selectionColor: Qt.alpha(S.DS.accent, 0.28)
                        selectedTextColor: S.DS.inkMain
                        clip: true
                        Keys.onReturnPressed: sheet.answer(sheet.ask?.submit || (sheet.choices[0]?.choice ?? ""))
                        Keys.onEnterPressed: sheet.answer(sheet.ask?.submit || (sheet.choices[0]?.choice ?? ""))
                        Keys.onEscapePressed: sheet.answer(sheet.ask?.negative ?? "cancel")
                    }
                    MouseArea {
                        anchors.fill: parent
                        visible: !input.activeFocus
                        cursorShape: Qt.IBeamCursor
                        onPressed: S.DS.markPointer()
                        onClicked: sheet.takeKeys(input)
                    }
                }
            }
        }
        // its options: borderless Stratum rows with washActive selection
        Repeater {
            model: sheet.ask?.options ?? []
            delegate: Item {
                id: optionRow
                required property string modelData
                required property int index
                readonly property bool chosen: sheet.picked === optionRow.index
                width: askColumn.width
                height: 30
                S.MaterialSurface {
                    anchors.fill: parent
                    anchors.leftMargin: 18
                    role: 1
                    radius: S.DS.rControl
                    hovered: optionArea.containsMouse || optionRow.chosen
                    pressed: optionArea.pressed
                    fillColor: optionRow.chosen ? S.DS.washActive
                        : optionArea.containsMouse ? S.DS.washHover : "transparent"
                }
                S.TGlyph {
                    id: optionGlyph
                    x: 26
                    anchors.verticalCenter: parent.verticalCenter
                    text: optionRow.chosen ? "radio_button_checked" : "radio_button_unchecked"
                    size: 15
                    ink: optionRow.chosen ? "accent" : "meta"
                }
                S.TText {
                    anchors.left: optionGlyph.right
                    anchors.leftMargin: 8
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: opticalDy
                    opticalCenter: true
                    text: optionRow.modelData
                    elide: Text.ElideRight
                    size: 14
                    scalable: false
                    wght: optionRow.chosen ? 520 : 450
                    ink: "main"
                }
                MouseArea {
                    id: optionArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onPressed: S.DS.markPointer()
                    onClicked: sheet.picked = optionRow.index
                }
            }
        }
    }

    // A code from your phone (KDE Connect), only while the page's code field has the keys; Fill types it there.
    Item {
        id: codeRow
        visible: sheet.code
        x: 20
        y: sheet.ask ? askColumn.y + askColumn.height : sheet.pageBottom + 8
        width: parent.width - 40
        height: 40
        readonly property string digits: IslandController.phoneCode?.code ?? ""
        S.TGlyph {
            id: phoneGlyph
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: "smartphone"
            size: 16
            ink: "accent"
        }
        S.TText {
            id: codeText
            anchors.left: phoneGlyph.right
            anchors.leftMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: opticalDy
            opticalCenter: true
            // grouped in threes, as a person reads it out
            text: codeRow.digits.length === 6 ? `${codeRow.digits.slice(0, 3)} ${codeRow.digits.slice(3)}` : codeRow.digits
            role: "mono"
            size: 15
            scalable: false
            wght: 600
            tabular: true
            ink: "main"
        }
        S.TText {
            anchors.left: codeText.right
            anchors.leftMargin: 10
            anchors.right: fill.left
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: opticalDy
            opticalCenter: true
            text: "from your phone, just now"
            elide: Text.ElideRight
            role: "meta"
            size: 13
            scalable: false
            ink: "meta"
        }
        S.TButton {
            id: fill
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: "Fill"
            variant: "primary"
            compact: true
            pill: true
            scalable: false
            onClicked: IslandController.signinFill()
        }
    }

    // The grabber on the bottom edge: flicked up, the sign-in closes (its page may still ask to leave).
    Item {
        id: grabber
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: 120
        height: 18
        property real lift: 0
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 7 + grabber.lift
            width: 36
            height: 4
            radius: 2
            color: grabArea.containsMouse || grabArea.pressed ? S.DS.inkSec : S.DS.inkFaint
            Behavior on color {
                ColorAnimation { duration: S.DS.dur(S.DS.msHover) }
            }
        }
        MouseArea {
            id: grabArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            property real startY: 0
            onPressed: mouse => { S.DS.markPointer(); grabArea.startY = mouse.y; }
            onPositionChanged: mouse => {
                if (grabArea.pressed)
                    grabber.lift = Math.max(-10, Math.min(0, (mouse.y - grabArea.startY) / 2));
            }
            onReleased: mouse => {
                const flicked = mouse.y - grabArea.startY < -16;
                grabber.lift = 0;
                if (flicked)
                    IslandController.signinClose();
            }
        }
        Behavior on lift {
            enabled: !grabArea.pressed
            NumberAnimation {
                duration: S.DS.dur(Appearance.animationCurves.expressiveFastSpatialDuration)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.expressiveFastSpatial
            }
        }
    }
}

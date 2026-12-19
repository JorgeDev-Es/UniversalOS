import QtQuick

// Feather-light Stratum search pill: whole pill focuses input, Escape clears/blurs, crisp focus edge.
Item {
    id: field

    property alias text: input.text
    property string placeholder: "Search"
    property string shortcutHint: ""
    readonly property alias activeFocusInput: input.activeFocus
    signal edited(string value)
    signal cleared()
    signal dismissed()
    signal submitted(string value)

    function focusField() {
        input.forceActiveFocus();
        input.selectAll();
    }

    implicitHeight: Math.round(32 * Math.max(1.0, DS.fontScale))
    implicitWidth: 200

    Accessible.role: Accessible.EditableText
    Accessible.name: placeholder

    MaterialSurface {
        anchors.fill: parent
        radius: DS.rControl
        role: 0
        fillColor: input.activeFocus ? DS.washSubtle : DS.washTray
        edgeColor: "transparent"
        hovered: input.activeFocus || bgMa.containsMouse
    }

    TFocusRing {
        shown: input.activeFocus
        corner: DS.rControl
    }

    MouseArea {
        id: bgMa
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.IBeamCursor
        onPressed: {
            DS.markPointer();
            input.forceActiveFocus();
        }
    }

    TGlyph {
        id: searchIcon
        x: 10
        anchors.verticalCenter: parent.verticalCenter
        text: "search"
        size: 15
        ink: input.activeFocus ? "main" : "meta"
    }

    TextInput {
        id: input
        renderType: Text.NativeRendering
        anchors.left: searchIcon.right
        anchors.leftMargin: 7
        anchors.right: clearBtn.visible ? clearBtn.left : (hintText.visible ? hintText.left : parent.right)
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        activeFocusOnTab: visible || activeFocus
        onTextEdited: field.edited(input.text)
        color: DS.inkMain
        selectionColor: Qt.rgba(Qt.color(DS.accent).r, Qt.color(DS.accent).g, Qt.color(DS.accent).b, 0.28)
        selectedTextColor: DS.inkMain
        font.family: DS.fontMain
        font.pixelSize: Math.max(13, Math.round(13 * DS.fontScale))
        font.hintingPreference: Font.PreferNoHinting
        clip: true

        Keys.onEscapePressed: event => {
            if (input.text.length > 0) {
                input.text = "";
                field.cleared();
            } else {
                input.focus = false;
                field.dismissed();
            }
            event.accepted = true;
        }
        Keys.onReturnPressed: event => { field.submitted(input.text); event.accepted = true; }
        Keys.onEnterPressed:  event => { field.submitted(input.text); event.accepted = true; }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.NoButton
            hoverEnabled: true
            cursorShape: Qt.IBeamCursor
        }

        TText {
            visible: input.text.length === 0
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: opticalDy
            opticalCenter: true
            text: field.placeholder
            role: "row"
            size: 13
            wght: 420
            ink: "meta"
        }
    }

    TText {
        id: hintText
        visible: field.shortcutHint.length > 0 && input.text.length === 0 && !input.activeFocus
        anchors.right: parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: opticalDy
        opticalCenter: true
        text: field.shortcutHint
        role: "meta"
        size: 13
        wght: 420
        ink: "faint"
    }

    Item {
        id: clearBtn
        visible: input.text.length > 0
        anchors.right: parent.right
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        width: 22
        height: 22

        TGlyph {
            anchors.centerIn: parent
            text: "close"
            size: 14
            ink: clearMa.containsMouse ? "main" : "meta"
        }

        MouseArea {
            id: clearMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPressed: DS.markPointer()
            onClicked: {
                input.text = "";
                field.cleared();
            }
        }
    }
}

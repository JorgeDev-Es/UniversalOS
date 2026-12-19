import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S

// A message you sent: Arena elevated warm stone prompt surface (calm contrast against the transparent outlined composer).
Item {
    id: bubble
    property string text: ""
    property bool mono: false
    property real maxWidth: 600
    property var images: []
    property var viewer: null

    width: Math.min(bubble.maxWidth, Math.max(bubble.text.length ? Math.ceil(measure.implicitWidth) + 48 : 0, bubble.images.length ? 240 : 0))
    height: (bubble.text.length ? body.implicitHeight : -8) + (bubble.images.length ? pics.height + 10 : 0) + 22

    Rectangle {
        anchors.fill: parent
        radius: 14
        color: S.DS.washBubble
    }

    StyledText {
        id: measure
        visible: false
        text: bubble.text
        textFormat: Text.PlainText
        font: body.font
    }
    Thumbs {
        id: pics
        visible: bubble.images.length > 0
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
        paths: bubble.images
        viewer: bubble.viewer
    }
    ClaudeText {
        id: body
        visible: bubble.text.length > 0
        anchors { left: parent.left; right: parent.right; top: bubble.images.length ? pics.bottom : parent.top; leftMargin: 18; rightMargin: 18; topMargin: bubble.images.length ? 8 : 11 }
        padding: 0
        leftPadding: 0
        rightPadding: 0
        topPadding: 0
        bottomPadding: 0
        markdown: bubble.text
        plainText: true
        color: S.DS.inkMain
        font.family: bubble.mono ? Appearance.font.family.monospace : Appearance.font.family.main
    }
}

import QtQuick
import QtMultimedia
import ".."

// Lazy-loaded video frame surface (only instantiated for video entries).
Item {
    id: pane
    property var fr: null

    Rectangle { anchors.fill: parent; color: "black" }
    Image {
        anchors.fill: parent
        source: pane.fr && pane.fr.e ? pane.fr.v.thumbOf(pane.fr.e.path) : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        smooth: true
    }
    VideoOutput {
        id: vo
        anchors.fill: parent
        fillMode: VideoOutput.PreserveAspectFit
        visible: pane.fr ? (pane.fr.isLanded && pane.fr.v.played) : false
        Binding {
            target: pane.fr ? pane.fr.v : null
            property: "videoSink"
            value: vo
            when: pane.fr !== null && pane.fr.isLanded
            restoreMode: Binding.RestoreNone
        }
    }
    VGlyph {
        visible: !(pane.fr && pane.fr.isLanded && pane.fr.v.playing)
        anchors.centerIn: parent
        text: "play_arrow"
        fill: 1
        iconSize: 40
        color: "white"
        opacity: pane.fr ? (1 - pane.fr.s) : 1
    }
}

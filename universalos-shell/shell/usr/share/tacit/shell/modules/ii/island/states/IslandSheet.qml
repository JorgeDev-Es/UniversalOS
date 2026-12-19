pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Services.Mpris
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.island
import qs.modules.stratum as S

/**
 * Hero Media Player for the Fluid Notch (Media-first Stratum Arena):
 * Lush 104x104 G2-squircle cover art (click raises the player, gently shrinks when paused),
 * crisp title/artist hierarchy, full-width scrubbable Matugen-accent seek track with tabular
 * elapsed/total times underneath, and centered tactile transport controls led by a 38px primary
 * Play/Pause pill.
 */
Item {
    id: root

    readonly property MprisPlayer player: MprisController.activePlayer
    readonly property bool hasPlayer: root.player !== null && IslandController.mediaPresent
    readonly property string title: root.player?.trackTitle || "Unknown track"
    readonly property string artist: root.player?.trackArtist ?? ""
    // Browsers often publish no length (Firefox: mpris:length absent, and MprisPlayer.length
    // then mirrors the position). Without one there is no total and no fill, only the elapsed.
    readonly property bool lengthKnown: (root.player?.lengthSupported ?? false) && (root.player?.length ?? 0) > 0
    readonly property real length: root.lengthKnown ? root.player.length : 0
    readonly property real position: root.player?.position ?? 0
    readonly property real progress: root.lengthKnown ? Math.max(0, Math.min(1, root.position / root.length)) : 0

    implicitWidth: 420
    implicitHeight: root.hasPlayer ? Math.max(140, infoColumn.implicitHeight + 12) : 0
    signal raise()
    property bool textDragOver: false

    readonly property bool windowVisible: Window.window?.visible ?? true

    // MprisPlayer.position only refreshes when asked; tick only while the sheet is up.
    Timer {
        running: (root.player?.isPlaying ?? false) && root.windowVisible
        interval: 1000
        repeat: true
        triggeredOnStart: true
        onTriggered: root.player?.positionChanged()
    }

    Item {
        id: playerArea
        anchors.fill: parent
        visible: root.hasPlayer

        Item {
            id: artBox
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: 104
            height: 104

            S.MediaSquircle {
                id: artSquircle
                anchors.fill: parent
                sourceUrl: root.player?.trackArtUrl ?? ""
                radius: 14
                rimAlpha: 0.10
                fallbackColor: S.DS.washWell
            }

            S.TGlyph {
                anchors.centerIn: parent
                visible: !artSquircle.ready
                text: "music_note"
                size: 32
                ink: "meta"
            }

            // Click raises the player window; shrinks gently when paused.
            scale: artArea.pressed ? 0.94 : (MprisController.isPlaying ? 1.0 : 0.93)
            Behavior on scale {
                NumberAnimation {
                    duration: artArea.pressed ? 0 : S.DS.dur(S.DS.msArrive)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: S.DS.easeArrive
                }
            }
            MouseArea {
                id: artArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPressed: S.DS.markPointer()
                onClicked: {
                    IslandController.raisePlayer();
                    root.raise();
                }
            }
        }

        Column {
            id: infoColumn
            anchors.left: artBox.right
            anchors.leftMargin: 16
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4

            S.TText {
                width: parent.width
                text: root.title
                elide: Text.ElideRight
                maximumLineCount: 1
                size: 16
                scalable: false
                wght: 580
                ink: "main"
            }

            S.TText {
                width: parent.width
                text: root.artist.length > 0 ? root.artist : " "
                visible: root.artist.length > 0
                elide: Text.ElideRight
                maximumLineCount: 1
                role: "row"
                size: 13
                scalable: false
                ink: "sec"
            }

            Item { width: 1; height: 2 }

            // Full-width recessed Stratum seek bar + Matugen accent fill & knob + tabular times below.
            Item {
                width: parent.width
                height: 30

                readonly property bool seekHot: (seekArea.containsMouse || seekArea.pressed) && seekArea.enabled

                MouseArea {
                    id: seekArea
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    height: 18
                    hoverEnabled: true
                    enabled: root.lengthKnown && (root.player?.canSeek ?? false)
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    function seekAt(px) {
                        if (enabled && width > 0)
                            root.player.position = Math.max(0, Math.min(1, px / width)) * root.length;
                    }
                    onPressed: event => { S.DS.markPointer(); seekAt(event.x); }
                    onPositionChanged: event => { if (pressed) seekAt(event.x); }
                }

                Item {
                    id: track
                    anchors.left: parent.left
                    anchors.right: parent.right
                    y: 6
                    height: parent.seekHot ? 5 : 3.5

                    Rectangle {
                        anchors.fill: parent
                        radius: height / 2
                        color: Qt.rgba(S.DS.inkMain.r, S.DS.inkMain.g, S.DS.inkMain.b, 0.32)
                    }

                    Rectangle {
                        id: fill
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: parent.width * root.progress
                        radius: height / 2
                        color: Tacit.accent
                        Behavior on width {
                            enabled: !seekArea.pressed
                            NumberAnimation {
                                duration: S.DS.dur(140)
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: S.DS.easeArrive
                            }
                        }
                    }

                    Rectangle {
                        visible: root.lengthKnown
                        x: Math.max(0, Math.min(parent.width - width, fill.width - width / 2))
                        anchors.verticalCenter: parent.verticalCenter
                        width: track.parent.seekHot ? 11 : 8
                        height: width
                        radius: width / 2
                        color: Tacit.accent
                        Behavior on width {
                            NumberAnimation { duration: S.DS.dur(S.DS.msHover) }
                        }
                    }
                }

                S.TText {
                    anchors.left: parent.left
                    anchors.bottom: parent.bottom
                    text: TimerService.formatSeconds(Math.round(root.position))
                    role: "meta"
                    size: 12
                    scalable: false
                    tabular: true
                    ink: "meta"
                }

                S.TText {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    visible: root.lengthKnown
                    text: TimerService.formatSeconds(Math.round(root.length))
                    role: "meta"
                    size: 12
                    scalable: false
                    tabular: true
                    ink: "meta"
                }
            }

            // Centered tactile transport strip led by a 38px primary Play/Pause pill
            Item {
                width: parent.width
                height: 38

                Row {
                    anchors.centerIn: parent
                    spacing: 8

                    IslandControlButton {
                        anchors.verticalCenter: parent.verticalCenter
                        implicitWidth: 28
                        implicitHeight: 28
                        visible: MprisController.shuffleSupported
                        glyph: "shuffle"
                        iconSize: 16
                        toggled: MprisController.hasShuffle
                        onActivated: MprisController.setShuffle(!MprisController.hasShuffle)
                    }
                    IslandControlButton {
                        anchors.verticalCenter: parent.verticalCenter
                        implicitWidth: 32
                        implicitHeight: 32
                        glyph: "skip_previous"
                        iconSize: 20
                        filledGlyph: true
                        enabled: MprisController.canGoPrevious
                        onActivated: MprisController.previous()
                    }
                    IslandControlButton {
                        anchors.verticalCenter: parent.verticalCenter
                        implicitWidth: 38
                        implicitHeight: 38
                        glyph: MprisController.isPlaying ? "pause" : "play_arrow"
                        iconSize: 22
                        primary: true
                        onActivated: MprisController.togglePlaying()
                    }
                    IslandControlButton {
                        anchors.verticalCenter: parent.verticalCenter
                        implicitWidth: 32
                        implicitHeight: 32
                        glyph: "skip_next"
                        iconSize: 20
                        filledGlyph: true
                        enabled: MprisController.canGoNext
                        onActivated: MprisController.next()
                    }
                    IslandControlButton {
                        anchors.verticalCenter: parent.verticalCenter
                        implicitWidth: 28
                        implicitHeight: 28
                        visible: MprisController.loopSupported
                        glyph: MprisController.loopState === MprisLoopState.Track ? "repeat_one" : "repeat"
                        iconSize: 16
                        toggled: MprisController.loopState !== MprisLoopState.None
                        onActivated: MprisController.setLoopState(
                            MprisController.loopState === MprisLoopState.None ? MprisLoopState.Playlist
                            : MprisController.loopState === MprisLoopState.Playlist ? MprisLoopState.Track
                            : MprisLoopState.None)
                    }
                }
            }
        }
    }
}

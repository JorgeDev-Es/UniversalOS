pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.overlay
import qs.modules.stratum as S

StyledOverlayWidget {
    id: root
    minimumWidth: 320
    minimumHeight: 132

    component CaptureTile: Item {
        id: tile
        property string glyph: ""
        property string label: ""
        property bool active: false
        signal clicked()

        implicitHeight: 34
        implicitWidth: tileRow.implicitWidth + 24

        Accessible.role: Accessible.Button
        Accessible.name: tile.label

        scale: tileArea.pressed ? 0.97 : 1.0
        Behavior on scale {
            NumberAnimation {
                duration: tileArea.pressed ? 0 : S.DS.dur(S.DS.msPress)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: S.DS.easeArrive
            }
        }

        S.MaterialSurface {
            anchors.fill: parent
            radius: S.DS.rPill
            role: 1
            fillColor: tile.active
                ? S.DS.washActive
                : tileArea.containsMouse ? S.DS.washHover : S.DS.washSubtle
            edgeColor: "transparent"
            hovered: tileArea.containsMouse
            pressed: tileArea.pressed
        }

        Row {
            id: tileRow
            anchors.centerIn: parent
            spacing: 6

            S.TGlyph {
                visible: tile.glyph.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: tile.glyph
                size: 16
                filled: tile.active
                ink: tile.active ? "risk" : (tileArea.containsMouse ? "main" : "sec")
            }

            S.TText {
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: opticalDy
                opticalCenter: true
                text: tile.label
                size: 13
                scalable: false
                wght: tile.active ? 540 : 480
                ink: tile.active ? "risk" : "main"
            }
        }

        MouseArea {
            id: tileArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPressed: S.DS.markPointer()
            onClicked: tile.clicked()
        }
    }

    contentItem: OverlayBackground {
        id: contentItem
        radius: root.contentRadius

        ColumnLayout {
            id: contentColumn
            anchors.fill: parent
            spacing: 0

            GridLayout {
                Layout.fillWidth: true
                columns: 2
                rowSpacing: 8
                columnSpacing: 8

                CaptureTile {
                    Layout.fillWidth: true
                    glyph: "screenshot_region"
                    label: Translation.tr("Screenshot region")
                    onClicked: {
                        GlobalStates.overlayOpen = false;
                        Quickshell.execDetached(["qs", "-p", Quickshell.shellPath(""), "ipc", "call", "region", "screenshot"]);
                    }
                }

                CaptureTile {
                    Layout.fillWidth: true
                    glyph: "photo_camera"
                    label: Translation.tr("Screenshot")
                    onClicked: {
                        GlobalStates.overlayOpen = false;
                        // grim reads the framebuffer, so the wait has to outlive this widget: the
                        // overlay surface is still mapped for a compositor round trip after closing,
                        // and its scrim would end up in the shot.
                        const settle = (Appearance.animation.elementMoveFast.duration + Config.options.hacks.arbitraryRaceConditionDelay) / 1000;
                        Quickshell.execDetached(["bash", "-c", `sleep ${settle} && grim - | wl-copy`]);
                    }
                }

                CaptureTile {
                    Layout.fillWidth: true
                    glyph: IslandController.recording ? "stop_circle" : "screen_record"
                    label: IslandController.recording ? Translation.tr("Stop recording") : Translation.tr("Record region")
                    active: IslandController.recording
                    onClicked: {
                        GlobalStates.overlayOpen = false;
                        Quickshell.execDetached(["qs", "-p", Quickshell.shellPath(""), "ipc", "call", "region", "recordWithSound"]);
                    }
                }

                CaptureTile {
                    Layout.fillWidth: true
                    glyph: IslandController.recording ? "stop_circle" : "capture"
                    label: IslandController.recording ? Translation.tr("Stop recording") : Translation.tr("Record screen")
                    active: IslandController.recording
                    onClicked: {
                        GlobalStates.overlayOpen = false;
                        Quickshell.execDetached([Directories.recordScriptPath, "--fullscreen", "--sound"]);
                    }
                }
            }

            Item {
                Layout.fillHeight: true
            }

            S.TButton {
                Layout.topMargin: 8
                Layout.alignment: Qt.AlignHCenter
                variant: "word"
                pill: true
                compact: true
                icon: "folder_open"
                text: Translation.tr("Open recordings folder")
                onClicked: {
                    GlobalStates.overlayOpen = false;
                    // each part encoded, so a # ? or % in the folder's name stays in the path; empty means the Videos folder
                    const rawSave = String(Config.options.screenRecord.savePath ?? "").trim();
                    const savePath = rawSave === "~" ? Quickshell.env("HOME") : (rawSave.startsWith("~/") ? `${Quickshell.env("HOME")}${rawSave.slice(1)}` : rawSave);
                    Qt.openUrlExternally(savePath ? "file://" + savePath.split("/").map(encodeURIComponent).join("/") : Directories.videos);
                }
            }
        }
    }
}

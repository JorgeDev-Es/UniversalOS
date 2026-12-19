import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.stratum as S
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: root
    property string protectionMessage: ""
    property var focusedScreen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name)
    // Stratum tokens exposed on root so columnLayout stays test-harness compatible (osd-one-size.test.mjs)
    readonly property color surfaceFill: Qt.alpha(S.DS.bgElevated, 0.94)
    readonly property color surfaceEdge: S.DS.hairlineSoft
    readonly property color riskInk: S.DS.risk
    readonly property color mainInk: S.DS.inkMain

    // The island draws its own volume/brightness meters, the gamma meter and the sink-protection
    // warning, so those triggers are muted while it owns them - but only while it can actually
    // answer: transients are suppressed on the lock and session screens, where the OSD takes over.
    // Nor on a screen Settings > Notch leaves without one (island.screenList): the OSD opens there.
    readonly property bool focusedHasNotch: Config.options.island.screenList.length === 0
        || Config.options.island.screenList.includes(Hyprland.focusedMonitor?.name)
    readonly property bool islandOwnsVolume: Config.options.island.enable
        && Config.options.island.states.volume
        && !IslandController.suppressed
        && root.focusedHasNotch
    readonly property bool islandOwnsBrightness: Config.options.island.enable
        && Config.options.island.states.brightness
        && !IslandController.suppressed
        && root.focusedHasNotch

    property string currentIndicator: "volume"
    property var indicators: [
        {
            id: "volume",
            sourceUrl: "indicators/VolumeIndicator.qml"
        },
        {
            id: "brightness",
            sourceUrl: "indicators/BrightnessIndicator.qml"
        },
        {
            id: "gamma",
            sourceUrl: "indicators/GammaIndicator.qml"
        },
    ]

    function triggerOsd() {
        GlobalStates.osdVolumeOpen = true;
        osdTimeout.restart();
    }

    Timer {
        id: osdTimeout
        interval: Config.options.osd.timeout
        repeat: false
        running: false
        onTriggered: {
            GlobalStates.osdVolumeOpen = false;
            root.protectionMessage = "";
        }
    }

    // Closed by the pointer or the timer: the next volume change must not show the old warning
    Connections {
        target: GlobalStates
        function onOsdVolumeOpenChanged() {
            if (!GlobalStates.osdVolumeOpen)
                root.protectionMessage = "";
        }
    }

    Connections {
        target: Brightness
        enabled: !root.islandOwnsBrightness
        function onBrightnessChanged() {
            root.protectionMessage = "";
            root.currentIndicator = "brightness";
            root.triggerOsd();
        }
    }

    Connections {
        target: Hyprsunset
        enabled: !root.islandOwnsBrightness
        function onGammaChangeAttempt() {
            root.protectionMessage = "";
            root.currentIndicator = "gamma";
            root.triggerOsd();
        }
    }

    Connections {
        // Listen to volume changes
        target: Audio.sink?.audio ?? null
        enabled: !root.islandOwnsVolume
        function onVolumeChanged() {
            if (!Audio.ready)
                return;
            root.currentIndicator = "volume";
            root.triggerOsd();
        }
        function onMutedChanged() {
            if (!Audio.ready)
                return;
            root.currentIndicator = "volume";
            root.triggerOsd();
        }
    }

    Connections {
        // Listen to protection triggers
        target: Audio
        function onSinkProtectionTriggered(reason) {
            // the notch says it when it shows volume (IslandController)
            if (root.islandOwnsVolume)
                return;
            root.protectionMessage = reason;
            root.currentIndicator = "volume";
            root.triggerOsd();
        }
    }

    Loader {
        id: osdLoader
        active: GlobalStates.osdVolumeOpen

        sourceComponent: PanelWindow {
            id: osdRoot
            color: "transparent"
            // A binding, not an assignment on change: the window is recreated per open and
            // would otherwise land on the default screen.
            screen: root.focusedScreen

            WlrLayershell.namespace: "quickshell:onScreenDisplay"
            WlrLayershell.layer: WlrLayer.Overlay
            anchors {
                top: !Config.options.bar.bottom
                bottom: Config.options.bar.bottom
            }
            mask: Region {
                item: osdValuesWrapper
            }

            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0
            // under the notch's reserved band, which starts its distance below the top edge (Island.qml)
            margins {
                top: Config.options.island.reservedHeight + Config.options.island.topMargin
                bottom: Config.options.island.reservedHeight
            }

            // One size while it is up, as a layer window keeps (Hyprland animates a resize): the pill's width, and room
            // under it for the protection message whether that shows or not; the mask is what shows
            implicitWidth: osdIndicatorLoader.implicitWidth
            implicitHeight: osdIndicatorLoader.implicitHeight + protectionMessageWrapper.implicitHeight
            visible: osdLoader.active

            ColumnLayout {
                id: columnLayout
                anchors.horizontalCenter: parent.horizontalCenter

                Item {
                    id: osdValuesWrapper
                    // Extra space for shadow
                    implicitHeight: contentColumnLayout.implicitHeight
                    implicitWidth: contentColumnLayout.implicitWidth
                    clip: true

                    // The pointer moving over it puts it away. Not its coming in: the window maps under a pointer
                    // resting there, which Qt enters and gives a position at once, so the meter closed as it opened;
                    // only a move from where the pointer came in counts
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        property point entry
                        onEntered: entry = Qt.point(mouseX, mouseY)
                        onPositionChanged: mouse => {
                            if (mouse.x !== entry.x || mouse.y !== entry.y)
                                GlobalStates.osdVolumeOpen = false
                        }
                    }

                    Column {
                        id: contentColumnLayout
                        anchors {
                            top: parent.top
                            left: parent.left
                            right: parent.right
                        }
                        spacing: 6

                        Loader {
                            id: osdIndicatorLoader
                            source: root.indicators.find(i => i.id === root.currentIndicator)?.sourceUrl
                        }

                        Item {
                            id: protectionMessageWrapper
                            anchors.horizontalCenter: parent.horizontalCenter
                            implicitHeight: protectionMessageBackground.implicitHeight
                            implicitWidth: protectionMessageBackground.implicitWidth
                            visible: root.protectionMessage !== ""

                            // Stratum elevated dark frosted surface + risk glyph/ink + subtle hairline (never a filled red box)
                            Rectangle {
                                id: protectionMessageBackground
                                anchors.centerIn: parent
                                color: root.surfaceFill ?? Qt.rgba(0.14, 0.13, 0.12, 0.94)
                                border.width: 1
                                border.color: root.surfaceEdge ?? Qt.rgba(1, 1, 1, 0.08)
                                property real padding: 10
                                implicitHeight: protectionMessageRowLayout.implicitHeight + padding * 2
                                implicitWidth: protectionMessageRowLayout.implicitWidth + padding * 2
                                radius: Appearance.rounding.normal

                                RowLayout {
                                    id: protectionMessageRowLayout
                                    anchors.centerIn: parent
                                    spacing: 8
                                    MaterialSymbol {
                                        id: protectionMessageIcon
                                        text: "warning"
                                        iconSize: 18
                                        color: root.riskInk ?? Qt.rgba(0.93, 0.62, 0.61, 1.0)
                                    }
                                    StyledText {
                                        id: protectionMessageTextWidget
                                        // one line, no wider than the pill, so the room kept for it is enough
                                        Layout.maximumWidth: osdIndicatorLoader.implicitWidth - 2 * protectionMessageBackground.padding
                                            - protectionMessageIcon.implicitWidth - protectionMessageRowLayout.spacing
                                        horizontalAlignment: Text.AlignHCenter
                                        color: root.mainInk ?? Qt.rgba(0.91, 0.89, 0.87, 1.0)
                                        font.pixelSize: 14
                                        elide: Text.ElideRight
                                        text: root.protectionMessage
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    IpcHandler {
        target: "osdVolume"

        function trigger() {
            root.triggerOsd();
        }

        function hide() {
            GlobalStates.osdVolumeOpen = false;
        }

        function toggle() {
            GlobalStates.osdVolumeOpen = !GlobalStates.osdVolumeOpen;
        }
    }
    CompositorGlobalShortcut {
        name: "osdVolumeTrigger"
        description: "Triggers volume OSD on press"

        onPressed: {
            root.triggerOsd();
        }
    }
    CompositorGlobalShortcut {
        name: "osdVolumeHide"
        description: "Hides volume OSD on press"

        onPressed: {
            GlobalStates.osdVolumeOpen = false;
        }
    }
}

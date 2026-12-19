pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.models
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Services.Mpris

// Standalone popup, opened only via the "equalizer" button inside the media
// popup's controls (PlayerControls.qml / PlayerControlsLyrics.qml) - there is
// no separate bar icon for it. Sized on its own terms - nothing here
// references Appearance.sizes.mediaControlsWidth.
//
// Visually styled on the unified Stratum Arena elevated surface with subtle
// blurred now-playing art and cava wave visualizer.
//
// Uses the same Loader-active pattern as modules/ii/mediaControls/MediaControls.qml:
// the PanelWindow is created/destroyed by the Loader in step with
// GlobalStates.equalizerOpen.
Scope {
    id: root

    readonly property real popupWidth: 720
    readonly property real popupHeight: 496
    readonly property real popupRounding: S.DS.rWindow

    // No standalone "equalizer" bar entry anymore - it only opens via the
    // button inside the media popup, so position it the same way the media
    // popup itself is positioned (wherever "media" sits in the bar layout).
    readonly property string equalizerPosition: {
        if (Config.options.bar.layouts.leftLayout.includes("media")) return "left"
        if (Config.options.bar.layouts.middleLayout.includes("media")) return "center"
        if (Config.options.bar.layouts.rightLayout.includes("media")) return "right"
        return "center"
    }

    // The notch sits its distance below the top edge (topMargin) and reserves this much height under it, which
    // ends where its exclusive zone does (Island.qml).
    readonly property real topReserved: Config.options.island.reservedHeight + Config.options.island.topMargin

    // Now-playing art, purely decorative here (same download-cache approach
    // Player.qml uses) - if nothing is playing this just stays blank and the
    // card falls back to the elevated Stratum surface.
    readonly property MprisPlayer activePlayer: MprisController.activePlayer
    readonly property var artUrl: activePlayer?.trackArtUrl ?? ""
    readonly property string artFilePath: `${Directories.coverArt}/${Qt.md5(root.artUrl)}`
    property bool artDownloaded: false
    readonly property string displayedArtFilePath: {
        if (!GlobalStates.equalizerOpen) return ""
        if (!root.artUrl || root.artUrl.length === 0) return ""
        if (!root.artDownloaded) return ""
        if (root.artUrl.startsWith("file://")) return root.artUrl
        return Qt.resolvedUrl(root.artFilePath)
    }
    readonly property color artDominantColor: ColorUtils.mix(
        (colorQuantizer?.colors[0] ?? S.DS.accent),
        S.DS.baseWarm,
        0.8) || S.DS.baseWarm
    readonly property QtObject blendedColors: AdaptedMaterialScheme {
        color: root.artDominantColor
    }

    onArtUrlChanged: {
        root.artDownloaded = (root.artUrl ?? "").startsWith("file://")
    }

    Process {
        id: coverArtDownloader
        property string targetFile: root.artUrl
        property string targetPath: root.artFilePath
        // This art is decoration inside the popup, so it is fetched only while the popup is up -
        // the media widget does the same download for the bar's own card.
        running: GlobalStates.equalizerOpen && !root.artDownloaded && (root.artUrl ?? "").length > 0
        // Download to a temp name and move it in, so a failed or cut-off download is never cached. The name is
        // this run's own: the bar, the media card, the desktop widget and the equalizer fetch the same cover at
        // once, and a run that failed counts as done when another one put the cover there.
        command: ["bash", "-c",
            `[ -f "$2" ] || { curl -4 -fsSL --max-time 15 "$1" -o "$2.$$.tmp" && mv -f "$2.$$.tmp" "$2"; } || { rm -f "$2.$$.tmp"; [ -f "$2" ]; }`,
            "_", targetFile, targetPath]
        onExited: (exitCode, exitStatus) => root.artDownloaded = exitCode === 0
    }

    ColorQuantizer {
        id: colorQuantizer
        source: root.displayedArtFilePath
        depth: 0
        rescaleSize: 1
    }

    Loader {
        id: equalizerLoader
        active: GlobalStates.equalizerOpen

        sourceComponent: PanelWindow {
            id: panelWindow
            visible: true
            // The monitor in use when the popup opened; the assignment in onCompleted ends
            // the binding so a focus change does not carry the open popup to another screen.
            property var openScreen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? null
            screen: openScreen

            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0
            implicitWidth: Math.min(root.popupWidth, Math.max(460, (panelWindow.screen?.width ?? 1280) - 32))
            implicitHeight: Math.min(root.popupHeight, Math.max(380, (panelWindow.screen?.height ?? 900) - root.topReserved - 24))
            color: "transparent"
            WlrLayershell.namespace: "quickshell:equalizer"
            // Without this the layer takes no keys, so the sliders and Escape did nothing; same
            // setting as the desktop menu and the overview.
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

            anchors {
                top: true
                left: true
            }
            margins {
                top: root.topReserved
                left: {
                    if (root.equalizerPosition === "left") return 0
                    if (root.equalizerPosition === "right") return panelWindow.screen.width - root.popupWidth
                    return (panelWindow.screen.width - root.popupWidth) / 2
                }
            }

            mask: Region {
                item: cardBackground
            }

            Component.onCompleted: {
                openScreen = openScreen;
                GlobalFocusGrab.addDismissable(panelWindow);
            }
            Component.onDestruction: GlobalFocusGrab.removeDismissable(panelWindow)
            Connections {
                target: GlobalFocusGrab
                function onDismissed() { GlobalStates.equalizerOpen = false }
            }
            // Esc: the compositor's island shortcut, which arrives even when this window has no keyboard focus
            Connections {
                target: IslandController
                function onCollapseExpansion() { GlobalStates.equalizerOpen = false }
            }

            StyledRectangularShadow {
                target: cardBackground
            }

            Item {
                id: cardBackground
                readonly property real radius: root.popupRounding
                anchors.fill: parent
                anchors.margins: Appearance.sizes.elevationMargin
                clip: true

                S.MaterialSurface {
                    anchors.fill: parent
                    radius: cardBackground.radius
                    role: 1
                    fillColor: S.DS.panelGround
                    edgeColor: S.DS.hairlineSoft
                }

                Item {
                    id: artLayer
                    anchors.fill: parent
                    visible: root.displayedArtFilePath.length > 0

                    Image {
                        id: blurredArt
                        anchors.fill: parent
                        source: root.displayedArtFilePath
                        sourceSize.width: cardBackground.width
                        sourceSize.height: cardBackground.height
                        fillMode: Image.PreserveAspectCrop
                        cache: false
                        antialiasing: true
                        asynchronous: true
                        visible: false
                    }

                    Rectangle {
                        id: cardMask
                        anchors.fill: parent
                        radius: cardBackground.radius
                        visible: false
                        layer.enabled: true
                    }

                    MultiEffect {
                        anchors.fill: parent
                        source: blurredArt
                        blurEnabled: true
                        blur: 0.85
                        blurMax: 48
                        maskEnabled: true
                        maskSource: cardMask
                        opacity: 0.12
                    }
                }

                WaveVisualizer {
                    anchors.fill: parent
                    live: root.activePlayer?.isPlaying ?? false
                    points: GlobalStates.visualizerPoints
                    maxVisualizerValue: 1000
                    smoothing: 2
                    color: Qt.alpha(S.DS.accent, 0.22)
                }

                EqualizerView {
                    anchors.fill: parent
                    blendedColors: root.blendedColors
                    onCloseRequested: GlobalStates.equalizerOpen = false
                }
            }
        }
    }
}

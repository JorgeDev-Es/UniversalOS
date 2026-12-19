import qs.modules.common
import qs.modules.stratum as S
import qs.services
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.Pipewire

/**
 * Per-application volume mixer entry (Stratum Arena): borderless tactile stone row,
 * mute icon button with tooltip & focus ring, and canonical S.TSlider volume control.
 */
Item {
    id: root
    required property PwNode node
    readonly property bool muted: root.node?.audio?.muted ?? false
    readonly property string displayLabel: {
        const app = Audio.appNodeDisplayName(root.node);
        const media = root.node?.properties["media.name"];
        return (media !== undefined && String(media).length > 0) ? `${app} · ${media}` : app;
    }

    PwObjectTracker {
        objects: [root.node]
    }

    implicitHeight: rowLayout.implicitHeight + 20

    S.MaterialSurface {
        anchors.fill: parent
        role: 1
        radius: S.DS.rCard
        fillColor: S.DS.washTray
        edgeColor: S.DS.hairlineSoft
    }

    RowLayout {
        id: rowLayout
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: 10
        anchors.rightMargin: 10
        spacing: 10

        Item {
            id: muteBtn
            Layout.alignment: Qt.AlignVCenter
            Layout.preferredWidth: 34
            Layout.preferredHeight: 34
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: root.muted ? Translation.tr("Unmute") : Translation.tr("Mute")

            Keys.onPressed: event => {
                S.DS.keyboardNavActive = true;
                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                    if (root.node?.audio) root.node.audio.muted = !root.node.audio.muted;
                    event.accepted = true;
                }
            }

            S.MaterialSurface {
                anchors.fill: parent
                role: 1
                radius: S.DS.rControl
                hovered: muteArea.containsMouse
                pressed: muteArea.pressed
                fillColor: muteArea.pressed ? S.DS.washActive : muteArea.containsMouse ? S.DS.washHover : S.DS.washSubtle
            }

            S.TFocusRing {
                shown: muteBtn.activeFocus
                corner: S.DS.rControl
            }

            MouseArea {
                id: muteArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPressed: S.DS.markPointer()
                onClicked: if (root.node?.audio) root.node.audio.muted = !root.node.audio.muted
            }

            S.TTooltip {
                text: root.muted ? Translation.tr("Click to unmute") : Translation.tr("Click to mute")
                hovered: muteArea.containsMouse && !muteArea.pressed
                below: true
            }

            IconImage {
                anchors.centerIn: parent
                visible: !root.muted
                implicitSize: 20
                source: {
                    let icon = AppSearch.guessIcon(root.node?.properties["application.icon-name"] ?? "");
                    if (!AppSearch.iconExists(icon))
                        icon = AppSearch.guessIcon(root.node?.properties["node.name"] ?? "");
                    return Quickshell.iconPath(icon, "image-missing");
                }
            }

            S.TGlyph {
                anchors.centerIn: parent
                visible: root.muted
                text: root.node?.isSink ? "volume_off" : "mic_off"
                size: 18
                ink: "meta"
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                S.TText {
                    Layout.fillWidth: true
                    text: root.displayLabel
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    role: "row"
                    size: 13
                    wght: 480
                    ink: root.muted ? "faint" : "sec"
                }

                S.TText {
                    text: `${Math.round((root.node?.audio?.volume ?? 0) * 100)}%`
                    role: "row"
                    size: 13
                    wght: 520
                    tabular: true
                    ink: root.muted ? "faint" : "main"
                }
            }

            S.TSlider {
                id: slider
                Layout.fillWidth: true
                from: 0
                to: 1
                value: Math.min(1, root.node?.audio?.volume ?? 0)
                accessibleLabel: root.displayLabel
                onMoved: newValue => {
                    if (root.node?.audio) {
                        root.node.audio.volume = newValue;
                        if (newValue > 0 && root.node.audio.muted)
                            root.node.audio.muted = false;
                    }
                }
            }
        }
    }
}

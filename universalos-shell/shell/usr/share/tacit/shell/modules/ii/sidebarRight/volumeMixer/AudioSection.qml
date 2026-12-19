pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.stratum as S
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.Pipewire

/**
 * Audio output or input sub-page inside the control panel (Stratum Arena): canonical
 * S.TSlider master & per-app volume controls, borderless tactile device selection rows,
 * and per-app mute toggles.
 */
Item {
    id: root
    property bool shown: false
    property bool displayed: shown
    property bool embedded: false
    required property bool input
    readonly property int rowHeight: 52
    readonly property int maxRows: 8
    readonly property list<var> devices: root.input ? Audio.inputDevices : Audio.outputDevices
    readonly property list<var> apps: (root.input ? Audio.inputAppNodes : Audio.outputAppNodes).filter(n => ((n?.properties?.["application.name"] ?? "") + "").length > 0)
    readonly property var current: root.input ? Pipewire.defaultAudioSource : Pipewire.defaultAudioSink
    readonly property bool activeVisual: root.embedded ? root.displayed : root.shown

    Layout.fillWidth: true
    implicitHeight: root.activeVisual ? body.implicitHeight : 0
    clip: !root.embedded
    opacity: root.activeVisual ? 1 : 0
    visible: root.embedded ? root.displayed : (root.shown || root.implicitHeight > 0)
    Behavior on implicitHeight {
        enabled: !root.embedded
        Anim {
            type: Anim.Emphasized
        }
    }
    Behavior on opacity {
        enabled: !root.embedded
        Anim {
            type: Anim.DefaultEffects
        }
    }

    PwObjectTracker {
        objects: root.shown ? Pipewire.nodes.values : []
    }

    ColumnLayout {
        id: body
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: 8

        RowLayout {
            visible: !root.embedded
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            spacing: 6
            S.TText {
                text: root.input ? Translation.tr("Input") : Translation.tr("Output")
                role: "meta"
                size: 13
                wght: 520
                ink: "meta"
            }
            Item { Layout.fillWidth: true }
            S.TText {
                text: (root.current?.audio?.muted ?? false) ? Translation.tr("Muted") : ""
                role: "meta"
                size: 13
                ink: "meta"
            }
            S.TSwitch {
                enabled: (root.current?.audio ?? null) !== null
                checked: !(root.current?.audio?.muted ?? true)
                onToggled: {
                    if (root.input)
                        Audio.toggleMicMute();
                    else
                        Audio.toggleMute();
                }
            }
        }

        // Master level tray when embedded as the Sound / Microphone sub-page
        Item {
            visible: root.embedded && (root.current?.audio ?? null) !== null
            Layout.fillWidth: true
            implicitHeight: masterCol.implicitHeight + 22

            S.MaterialSurface {
                anchors.fill: parent
                role: 1
                radius: S.DS.rCard
                fillColor: S.DS.washTray
                edgeColor: S.DS.hairlineSoft
            }

            ColumnLayout {
                id: masterCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                anchors.topMargin: 11
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    S.TGlyph {
                        text: root.input
                            ? ((root.current?.audio?.muted ?? false) ? "mic_off" : "mic")
                            : ((root.current?.audio?.muted ?? false) ? "volume_off" : ((root.current?.audio?.volume ?? 0) < 0.34 ? "volume_down" : "volume_up"))
                        size: 18
                        ink: (root.current?.audio?.muted ?? false) ? "faint" : "sec"
                    }
                    S.TText {
                        Layout.fillWidth: true
                        text: root.input ? Translation.tr("Input level") : Translation.tr("All sounds")
                        role: "row"
                        size: 14
                        wght: 500
                        ink: (root.current?.audio?.muted ?? false) ? "faint" : "sec"
                    }
                    S.TText {
                        text: `${Math.round((root.current?.audio?.volume ?? 0) * 100)}%`
                        role: "row"
                        size: 14
                        wght: 520
                        tabular: true
                        ink: (root.current?.audio?.muted ?? false) ? "faint" : "main"
                    }
                }

                S.TSlider {
                    Layout.fillWidth: true
                    from: 0
                    to: 1
                    value: Math.min(1, root.current?.audio?.volume ?? 0)
                    accessibleLabel: root.input ? Translation.tr("Input level") : Translation.tr("All sounds")
                    onMoved: newValue => {
                        if (root.input) {
                            if (Audio.source?.audio) {
                                Audio.source.audio.volume = newValue;
                                if (newValue > 0 && Audio.source.audio.muted)
                                    Audio.source.audio.muted = false;
                            }
                        } else if (Audio.sink?.audio) {
                            Audio.setVolume(newValue);
                            if (newValue > 0 && Audio.sink.audio.muted)
                                Audio.sink.audio.muted = false;
                        }
                    }
                }
            }
        }

        StyledFlickable {
            id: list
            Layout.fillWidth: true
            implicitHeight: root.embedded ? rows.implicitHeight : Math.min(rows.implicitHeight, root.maxRows * root.rowHeight + 16)
            contentHeight: rows.implicitHeight
            interactive: !root.embedded && contentHeight > height
            clip: !root.embedded

            Column {
                id: rows
                width: list.width
                spacing: 4

                S.TText {
                    visible: root.embedded
                    width: rows.width
                    leftPadding: 4
                    topPadding: 4
                    bottomPadding: 4
                    text: root.input ? Translation.tr("Microphone") : Translation.tr("Plays on")
                    role: "meta"
                    size: 13
                    wght: 520
                    ink: "meta"
                }

                Repeater {
                    model: ScriptModel {
                        values: root.devices
                    }
                    delegate: Item {
                        id: dev
                        required property var modelData
                        readonly property bool isDefault: dev.modelData?.id === root.current?.id
                        width: rows.width
                        implicitHeight: root.rowHeight
                        height: root.rowHeight
                        activeFocusOnTab: true
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: Audio.friendlyDeviceName(dev.modelData)
                        Accessible.checked: dev.isDefault

                        Keys.onPressed: event => {
                            S.DS.keyboardNavActive = true;
                            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                                if (root.input) Audio.setDefaultSource(dev.modelData);
                                else Audio.setDefaultSink(dev.modelData);
                                event.accepted = true;
                            }
                        }

                        S.MaterialSurface {
                            anchors.fill: parent
                            role: 1
                            radius: S.DS.rCard
                            hovered: devArea.containsMouse
                            pressed: devArea.pressed
                            fillColor: devArea.pressed ? S.DS.washActive
                                : dev.isDefault ? (devArea.containsMouse ? S.DS.washHover : S.DS.washActive)
                                : devArea.containsMouse ? S.DS.washHover
                                : "transparent"
                            edgeColor: dev.isDefault ? S.DS.hairlineSoft : "transparent"
                        }

                        S.TFocusRing {
                            shown: dev.activeFocus
                            corner: S.DS.rCard
                        }

                        MouseArea {
                            id: devArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onPressed: S.DS.markPointer()
                            onClicked: root.input ? Audio.setDefaultSource(dev.modelData) : Audio.setDefaultSink(dev.modelData)
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 10
                            S.TGlyph {
                                text: root.input ? "mic" : "speaker"
                                size: 19
                                ink: dev.isDefault ? "accent" : "meta"
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                S.TText {
                                    Layout.fillWidth: true
                                    text: Audio.friendlyDeviceName(dev.modelData)
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    role: "row"
                                    size: 14
                                    wght: dev.isDefault ? 540 : 460
                                    ink: dev.isDefault ? "main" : "sec"
                                }
                                S.TText {
                                    Layout.fillWidth: true
                                    text: dev.isDefault
                                        ? ((dev.modelData?.audio?.muted ?? false) ? Translation.tr("In use · muted") : Translation.tr("In use"))
                                        : Translation.tr("Ready")
                                    elide: Text.ElideRight
                                    role: "meta"
                                    size: 13
                                    ink: "meta"
                                }
                            }
                            S.TText {
                                visible: !dev.isDefault && devArea.containsMouse
                                text: Translation.tr("Use")
                                role: "row"
                                size: 13
                                wght: 520
                                ink: "accent"
                            }
                            S.TGlyph {
                                visible: dev.isDefault
                                text: "check"
                                size: 18
                                ink: "accent"
                            }
                        }
                    }
                }

                Item {
                    width: rows.width
                    height: 40
                    visible: root.devices.length === 0

                    S.TText {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 4
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.input ? Translation.tr("No input device") : Translation.tr("No output device")
                        role: "meta"
                        size: 13
                        ink: "meta"
                    }
                }

                S.TText {
                    width: rows.width
                    leftPadding: 4
                    topPadding: 14
                    bottomPadding: 4
                    text: root.apps.length === 0
                        ? (root.input ? Translation.tr("Nothing is listening") : Translation.tr("Nothing is playing"))
                        : (root.input ? Translation.tr("Listening") : Translation.tr("Apps"))
                    role: "meta"
                    size: 13
                    wght: 520
                    ink: "meta"
                }

                Repeater {
                    model: ScriptModel {
                        values: root.apps
                    }
                    delegate: AppRow {
                        required property var modelData
                        node: modelData
                        width: rows.width
                    }
                }
            }
        }
    }

    component AppRow: Item {
        id: app
        required property PwNode node
        readonly property bool muted: app.node?.audio?.muted ?? false
        implicitHeight: appCol.implicitHeight + 20

        PwObjectTracker {
            objects: [app.node]
        }

        S.MaterialSurface {
            anchors.fill: parent
            role: 1
            radius: S.DS.rCard
            fillColor: S.DS.washTray
            edgeColor: S.DS.hairlineSoft
        }

        ColumnLayout {
            id: appCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            anchors.topMargin: 10
            spacing: 6

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Item {
                    id: muteBtn
                    implicitWidth: 28
                    implicitHeight: 28
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: app.muted ? Translation.tr("Unmute") : Translation.tr("Mute")

                    Keys.onPressed: event => {
                        S.DS.keyboardNavActive = true;
                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                            if (app.node?.audio) app.node.audio.muted = !app.node.audio.muted;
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
                        onClicked: if (app.node?.audio) app.node.audio.muted = !app.node.audio.muted
                    }
                    S.TTooltip {
                        text: app.muted ? Translation.tr("Unmute") : Translation.tr("Mute")
                        hovered: muteArea.containsMouse && !muteArea.pressed
                        below: true
                    }
                    IconImage {
                        anchors.centerIn: parent
                        visible: !app.muted
                        implicitSize: 18
                        source: {
                            let icon = AppSearch.guessIcon(app.node?.properties["application.icon-name"] ?? "");
                            if (!AppSearch.iconExists(icon))
                                icon = AppSearch.guessIcon(app.node?.properties["node.name"] ?? "");
                            return Quickshell.iconPath(icon, "image-missing");
                        }
                    }
                    S.TGlyph {
                        anchors.centerIn: parent
                        visible: app.muted
                        text: root.input ? "mic_off" : "volume_off"
                        size: 16
                        ink: "meta"
                    }
                }
                S.TText {
                    Layout.fillWidth: true
                    text: Audio.appNodeDisplayName(app.node)
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    role: "row"
                    size: 14
                    wght: 480
                    ink: app.muted ? "faint" : "main"
                }
                S.TText {
                    text: `${Math.round((app.node?.audio?.volume ?? 0) * 100)}%`
                    role: "row"
                    size: 13
                    wght: 500
                    tabular: true
                    ink: app.muted ? "faint" : "sec"
                }
            }

            S.TSlider {
                Layout.fillWidth: true
                from: 0
                to: 1
                value: Math.min(1, app.node?.audio?.volume ?? 0)
                accessibleLabel: Audio.appNodeDisplayName(app.node)
                onMoved: newValue => {
                    if (app.node?.audio) {
                        app.node.audio.volume = newValue;
                        if (newValue > 0 && app.node.audio.muted)
                            app.node.audio.muted = false;
                    }
                }
            }
        }
    }
}

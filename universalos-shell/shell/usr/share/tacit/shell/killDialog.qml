//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

// Adjust this to make the app smaller or larger
//@ pragma Env QT_SCALE_FACTOR=1

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.stratum as S

ApplicationWindow {
    id: root
    property int conflictCount: 0
    // The pidof probe is a separate process seconds after ConflictKiller's own check, so
    // the conflict can be gone by now -- then no group ever becomes visible, the count never
    // changes, and an empty window used to sit there until it was closed by hand.
    property int pendingChecks: 0
    onConflictCountChanged: root.closeIfNothingToAsk()
    onPendingChecksChanged: root.closeIfNothingToAsk()
    function closeIfNothingToAsk() {
        if (root.pendingChecks === 0 && root.conflictCount === 0) {
            root.close();
        }
    }

    property real contentPadding: 20
    visible: true
    onClosing: {
        Qt.quit()
    }
    title: Translation.tr("Shell conflicts killer")

    Component.onCompleted: {
        Config.readWriteDelay = 0;
        Config.blockWrites = true;
        MaterialThemeLoader.reapplyTheme();
    }

    // Praxis's permission card (modules/claude/PermissionCard.qml) as the window: 420 px wide,
    // as tall as its content.
    minimumWidth: 420
    maximumWidth: 420
    width: 420
    // Bound to the card, not to `height`: the window's own height would pin the size it opens at.
    readonly property real cardHeight: contentColumn.implicitHeight + contentPadding * 2
    minimumHeight: cardHeight
    maximumHeight: cardHeight
    height: cardHeight
    color: "transparent"

    S.MaterialSurface {
        anchors.fill: parent
        radius: S.DS.rWindow
        role: 2
        fillColor: Qt.alpha(S.DS.bgElevated, 0.96)
        edgeColor: "transparent"
    }

    component ConflictingProgramGroup: ColumnLayout {
        id: conflictGroup
        required property list<string> programs
        required property string description
        property string icon: "notifications_off"
        visible: false
        spacing: 10
        onVisibleChanged: {
            conflictCount += visible ? 1 : -1
        }

        signal alwaysSelected()

        // Esc is "Leave it"
        Shortcut {
            sequence: "Escape"
            enabled: conflictGroup.visible
            onActivated: conflictGroup.visible = false
        }

        Process {
            running: true
            command: ["pidof", ...conflictGroup.programs]
            Component.onCompleted: root.pendingChecks++
            onExited: (exitCode, exitStatus) => {
                if (exitCode === 0) {
                    conflictGroup.visible = true
                }
                root.pendingChecks--
            }
        }

        RowLayout {
            spacing: 8
            S.TGlyph {
                text: conflictGroup.icon
                size: 18
                ink: "sec"
            }
            S.TText {
                Layout.fillWidth: true
                text: Translation.tr("Stop %1?").arg(conflictGroup.programs.join(Translation.tr(" or ")))
                role: "section"
                size: 16
                wght: 580
                ink: "main"
            }
        }
        S.TText {
            Layout.fillWidth: true
            text: conflictGroup.description
            wrapMode: Text.Wrap
            role: "row"
            size: 14
            lineHeight: 1.35
            ink: "sec"
        }
        Row {
            Layout.topMargin: 4
            spacing: 8
            Repeater {
                model: [
                    { label: Translation.tr("Stop it"), variant: "primary", always: false, stop: true },
                    { label: Translation.tr("Always stop it"), variant: "subtle", always: true, stop: true },
                    { label: Translation.tr("Leave it"), variant: "word", always: false, stop: false }
                ]
                delegate: S.TButton {
                    required property var modelData
                    text: modelData.label
                    variant: modelData.variant
                    pill: true
                    onClicked: {
                        if (modelData.stop) {
                            Quickshell.execDetached(["killall", ...conflictGroup.programs])
                        }
                        if (modelData.always) {
                            conflictGroup.alwaysSelected()
                        }
                        conflictGroup.visible = false
                    }
                }
            }
        }
    }

    ColumnLayout {
        id: contentColumn
        x: contentPadding
        y: contentPadding
        width: parent.width - contentPadding * 2

        ConflictingProgramGroup {
            id: notificationDaemons
            Layout.fillWidth: true
            programs: ["mako", "dunst"]
            description: Translation.tr("Conflicts with the shell's notification implementation")
            onAlwaysSelected: {
                Config.options.conflictKiller.autoKillNotificationDaemons = true
                Config.writeNow()
            }
        }
    }
}

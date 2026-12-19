import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.primitives
import qs.modules.tacit
import qs.modules.stratum as S
// factory-allow: legacy-widget-regression — modules/settings/* primitives are migrated to Stratum
import ".."

Item {
    id: notchPage
    property var root
    property var pageScroll
    property var pageColumn
    property var faceCopy
    property alias viewing: nt.viewing
    implicitHeight: nt.implicitHeight

    ColumnLayout {
        id: nt
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 0
        // the notch's own few settings stay on the page; the longer sections open as pages
        property string viewing: ""
        onViewingChanged: root.revealPage()
        // notch:<section>; the link is spent once the page has taken it, so choosing the page again opens its list.
        // notch:advanced: Advanced, the page's last group, opens scrolled into view, as About's Updates group does.
        // The page is placed only once it is laid out, so the scroll is kept there for two seconds, unless the page
        // is scrolled by hand.
        property bool toAdvanced: false
        function takeAnchor(anchor) {
            if (["tells", "reminders", "music"].includes(anchor)) nt.viewing = anchor;
            else if (anchor === "advanced") {
                notchAdvanced.open = true;
                nt.toAdvanced = true;
                toAdvancedEnd.restart();
                Qt.callLater(nt.showAdvanced);
            }
            root.pageAnchor = "";
        }
        function showAdvanced() {
            if (!nt.toAdvanced || !notchAdvanced.visible)
                return;
            const y = notchAdvanced.mapToItem(pageColumn, 0, 0).y + pageColumn.y;
            pageScroll.contentY = Math.max(0, Math.min(pageScroll.contentHeight - pageScroll.height, y - 20));
        }
        onImplicitHeightChanged: Qt.callLater(nt.showAdvanced)
        Timer { id: toAdvancedEnd; interval: 2000; onTriggered: nt.toAdvanced = false }
        Component.onCompleted: nt.takeAnchor(root.pageAnchor)
        Connections {
            target: root
            function onAnchorAsked(anchor) { nt.takeAnchor(anchor); }
        }
        Connections {
            target: pageScroll
            function onMovementStarted() { nt.toAdvanced = false; }
        }
        readonly property var tellKeys: ["power", "network", "workspace", "focus", "download", "activity"]
        readonly property int tellsOn: nt.tellKeys.filter(k => Config.options.island.states[k]).length

        Group {
            visible: nt.viewing === ""
            title: "The notch"
            // No "Show the notch" switch: the notch is always on in Tacit (the shell holds
            // island.enable true, panelFamilies/IllogicalImpulseFamily.qml).
            ChoiceRow {
                label: "Opens"
                enabled: Config.options.island.enable
                options: [{ value: true, label: "When you point at it" }, { value: false, label: "When you click it" }]
                current: Config.options.island.hoverExpand
                onPicked: value => Config.options.island.hoverExpand = value
            }
            SwitchRow {
                label: "Scroll over it to change the volume"
                enabled: Config.options.island.enable
                checked: Config.options.island.scrollVolume
                onToggled: value => Config.options.island.scrollVolume = value
            }
            SwitchRow {
                label: "Stay over full-screen windows while music plays"
                enabled: Config.options.island.enable
                checked: Config.options.island.showInFullscreenWhilePlaying
                onToggled: value => Config.options.island.showInFullscreenWhilePlaying = value
            }
            SwitchRow {
                label: "Say hello when you log in"
                enabled: Config.options.island.enable
                checked: Config.options.island.greeting.enable
                onToggled: value => Config.options.island.greeting.enable = value
            }
        }

        Group {
            visible: nt.viewing === ""
            OpenRow {
                label: "What it tells you about"
                value: `${nt.tellsOn} of ${nt.tellKeys.length} on`
                description: "Battery, network and more, shown briefly as they happen"
                onActivated: nt.viewing = "tells"
            }
            OpenRow {
                label: "Reminders"
                readonly property int watched: Config.options.island.unsavedRepos.length + Config.options.island.prRepos.length
                value: watched > 0 ? `${watched} watched` : ""
                description: "Uncommitted work in your folders, and pull requests"
                onActivated: nt.viewing = "reminders"
            }
            OpenRow {
                label: "Music"
                value: Config.options.island.media.enable ? "On" : "Off"
                description: "What is playing, and how long a paused song stays"
                onActivated: nt.viewing = "music"
            }
        }
        BackLine {
            visible: nt.viewing !== ""
            text: "Notch"
            onClicked: nt.viewing = ""
        }
        Group {
            visible: nt.viewing === "tells"
            title: "What it tells you about"
            note: "Each of these shows briefly in the notch when it happens, then gets out of the way."
            EyeRow {
                glyph: "battery_charging_full"
                label: "Battery and charging"
                checked: Config.options.island.states.power
                onToggled: value => Config.options.island.states.power = value
            }
            EyeRow {
                glyph: "wifi"
                label: "Network changes"
                checked: Config.options.island.states.network
                onToggled: value => Config.options.island.states.network = value
            }
            EyeRow {
                glyph: "space_dashboard"
                label: "Workspace switches"
                checked: Config.options.island.states.workspace
                onToggled: value => Config.options.island.states.workspace = value
            }
            EyeRow {
                glyph: "timer"
                label: "Timers"
                checked: Config.options.island.states.focus
                onToggled: value => Config.options.island.states.focus = value
            }
            EyeRow {
                glyph: "download"
                label: "New downloads and screenshots"
                checked: Config.options.island.states.download
                onToggled: value => Config.options.island.states.download = value
            }
            EyeRow {
                glyph: "smart_toy"
                label: "Agents and long jobs"
                description: "An agent session or a build at work, waiting for you, or done"
                checked: Config.options.island.states.activity
                onToggled: value => Config.options.island.states.activity = value
            }
        }

        // Watched folders and pull requests (IslandController): a quiet glyph for work left
        // uncommitted, a peek when a pull request is merged, fails or wants a review.
        Group {
            visible: nt.viewing === "reminders"
            title: "Reminders"
            note: "The folders your agent works in are always watched. Pull request reminders only work when GitHub is signed in on this computer."
            Repeater {
                model: Config.options.island.unsavedRepos
                SettingRow {
                    required property var modelData
                    required property int index
                    readonly property string parentFolder: {
                        const parts = String(modelData ?? "").split("/").filter(s => s.length > 0);
                        return parts.length >= 2 ? parts[parts.length - 2] : "";
                    }
                    clickable: false
                    glyph: "folder_managed"
                    label: modelData.split("/").pop()
                    description: parentFolder.length > 0 ? `Uncommitted work · in ${parentFolder}` : "Uncommitted work"
                    control: RowMenu {
                        items: [{ label: "Stop watching", run: () => Config.options.island.unsavedRepos = Config.options.island.unsavedRepos.filter((r, i) => i !== index) }]
                    }
                }
            }
            SettingRow {
                glyph: "create_new_folder"
                label: "Watch a folder for uncommitted work"
                onActivated: root.pickFolder("A folder to watch for uncommitted work", Quickshell.env("HOME"), path => {
                    if (!Config.options.island.unsavedRepos.includes(path))
                        Config.options.island.unsavedRepos = [...Config.options.island.unsavedRepos, path];
                })
            }
            ChoiceRow {
                glyph: "hourglass_bottom"
                label: "Remind after"
                options: root.minuteOptions([30, 60, 120, 240], Config.options.island.unsavedAfterMinutes)
                current: Config.options.island.unsavedAfterMinutes
                onPicked: value => Config.options.island.unsavedAfterMinutes = value
            }
            Repeater {
                model: Config.options.island.prRepos
                SettingRow {
                    required property var modelData
                    required property int index
                    clickable: false
                    glyph: "merge"
                    label: modelData
                    description: "Pull requests"
                    control: RowMenu {
                        items: [{ label: "Stop watching", run: () => Config.options.island.prRepos = Config.options.island.prRepos.filter((r, i) => i !== index) }]
                    }
                }
            }
            SettingRow {
                id: repoRow
                property string said: ""
                clickable: false
                glyph: "add"
                label: "Watch pull requests"
                description: repoRow.said
                control: RowLayout {
                    spacing: 6
                    LineField {
                        id: newRepo
                        placeholder: "GitHub project"
                        onAccepted: addRepo.pressed()
                        onTextChanged: repoRow.said = ""
                    }
                    TextButton {
                        id: addRepo
                        label: "Add"
                        // a refused entry stays in the box, with the reason under the label
                        onPressed: {
                            const r = newRepo.text.trim();
                            if (!/^[\w.-]+\/[\w.-]+$/.test(r)) {
                                repoRow.said = "Enter a GitHub project, like acme/app";
                                return;
                            }
                            if (Config.options.island.prRepos.includes(r)) {
                                repoRow.said = "Already watched";
                                return;
                            }
                            Config.options.island.prRepos = [...Config.options.island.prRepos, r];
                            newRepo.text = "";
                        }
                    }
                }
            }
        }

        Group {
            visible: nt.viewing === "music"
            title: "Music"
            SwitchRow {
                label: "Show what is playing"
                checked: Config.options.island.media.enable
                onToggled: value => Config.options.island.media.enable = value
            }
            SwitchRow {
                label: "Moving waveform while it plays"
                enabled: Config.options.island.media.enable
                checked: Config.options.island.media.waveform
                onToggled: value => Config.options.island.media.waveform = value
            }
            SwitchRow {
                label: "Keep a paused song in the notch"
                enabled: Config.options.island.media.enable
                checked: Config.options.island.media.keepWhenPaused
                onToggled: value => Config.options.island.media.keepWhenPaused = value
            }
            ChoiceRow {
                label: "For how long"
                visible: Config.options.island.media.keepWhenPaused
                enabled: Config.options.island.media.enable
                options: root.minuteOptions([5, 15, 30, 60], Config.options.island.media.keepPausedMinutes)
                current: Config.options.island.media.keepPausedMinutes
                onPicked: value => Config.options.island.media.keepPausedMinutes = value
            }
        }

        // how long the notch shows things, and where it sits
        Advanced {
            id: notchAdvanced
            visible: nt.viewing === ""
            StepperRow {
                label: "Volume and brightness"
                value: Config.options.island.hold.meter
                from: 500
                to: 5000
                stepSize: 250
                format: v => `${v / 1000} s`
                onMoved: value => Config.options.island.hold.meter = value
            }
            StepperRow {
                label: "A job that finished"
                value: Config.options.island.hold.activityDone
                from: 1000
                to: 15000
                stepSize: 500
                format: v => `${v / 1000} s`
                onMoved: value => Config.options.island.hold.activityDone = value
            }
            StepperRow {
                label: "A new download"
                value: Config.options.island.hold.download
                from: 1000
                to: 15000
                stepSize: 500
                format: v => `${v / 1000} s`
                onMoved: value => Config.options.island.hold.download = value
            }
            StepperRow {
                label: "Notch distance from the top edge"
                description: "Raise it to sit below a camera cut into the screen"
                value: Config.options.island.topMargin
                from: 0
                to: 80
                stepSize: 2
                suffix: " px"
                onMoved: value => Config.options.island.topMargin = value
            }
            StepperRow {
                label: "Peeks kept waiting behind another"
                value: Config.options.island.notificationQueueDepth
                from: 0
                to: 10
                onMoved: value => Config.options.island.notificationQueueDepth = value
            }
        }
    }
}

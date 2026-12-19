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
    id: updatesPage
    property var root
    property var pageScroll
    property var pageColumn
    property var faceCopy
    implicitHeight: updatesGroup.implicitHeight

    property string releaseFileText: ""
    property string osReleaseFileText: ""
    FileView {
        path: "/usr/share/tacit/release"
        printErrors: false
        onLoaded: updatesPage.releaseFileText = text()
    }
    FileView {
        path: "/usr/lib/tacit/os-release"
        printErrors: false
        onLoaded: updatesPage.osReleaseFileText = text()
    }
    readonly property string tacitVersion: root.resolveTacitVersion(
        Updates.currentVersion,
        updatesPage.releaseFileText,
        updatesPage.osReleaseFileText
    )
    readonly property string tacitDisplayVersion: updatesPage.tacitVersion.split("-")[0]

    ColumnLayout {
        id: updatesGroup
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 0

        property var state: ({})
        readonly property bool tonight: Updates.tonightSet
        readonly property string restartFailed: Updates.restartFailed === "prepare" && updatesGroup.state.ready === true
            && (updatesGroup.state.checked ?? 0) > Updates.restartFailedAt ? "" : Updates.restartFailed
        readonly property bool restarting: Updates.restarting
        readonly property bool busy: Updates.phase !== ""
        readonly property bool ready: !busy && (updatesGroup.state.ready === true || Updates.ready === true)
        readonly property string tacitReadyVersion: Updates.tacitVersion || updatesGroup.state.tacitVersion || ""

        function causeLine(cause) {
            return ({
                "busy": "The package manager is busy, try again once it is done",
                "conflict": "The waiting updates conflict with what is installed; nothing was changed",
                "live": "Updates come once Tacit is installed, not on the live USB",
                "disk_full": "Not enough free disk space; free up space, then try again",
                "offline": "Check that this computer is online, then try again"
            })[cause] ?? "Try again later";
        }

        readonly property int waiting: Updates.available ? (updatesGroup.state.count ?? Updates.count ?? 0) : Updates.count
        readonly property var systemList: (Updates.detailsLoaded === true && Updates.systemUpdates && Updates.systemUpdates.length > 0)
            ? Updates.systemUpdates
            : ((updatesGroup.state.systemUpdates && updatesGroup.state.systemUpdates.length > 0)
                ? updatesGroup.state.systemUpdates : Updates.systemUpdates)
        readonly property var systemGroups: (Updates.detailsLoaded === true && Updates.systemGroups && Updates.systemGroups.length > 0)
            ? Updates.systemGroups : []
        readonly property var pacmanApps: (Updates.detailsLoaded === true && Updates.appUpdates && Updates.appUpdates.length > 0)
            ? Updates.appUpdates
            : ((updatesGroup.state.appUpdates && updatesGroup.state.appUpdates.length > 0)
                ? updatesGroup.state.appUpdates : Updates.appUpdates)
        readonly property var flatpakApps: Updates.flatpakUpdates ?? []
        readonly property var appList: updatesGroup.pacmanApps.concat(updatesGroup.flatpakApps)
        readonly property var heldNames: Updates.heldPackages ?? []
        readonly property int heldCount: updatesGroup.heldNames.length
        readonly property bool hasCompatiblePath: Updates.safeUpdateCount > 0
        readonly property int compatibleWaitingCount: updatesGroup.hasCompatiblePath
            ? Math.max(0, updatesGroup.waiting - updatesGroup.heldCount)
            : 0
        readonly property int totalAllCount: updatesGroup.waiting + updatesGroup.flatpakApps.length
        readonly property bool hasAnyUpdates: updatesGroup.totalAllCount > 0 || updatesGroup.ready
        readonly property var restorePoint: updatesGroup.state.restorePoint ?? Updates.restorePoint

        // Interactive state: filter tab, search, domain chip, expanded row, user skips, live log drawer
        property string activeTab: "apps"
        property string selectedDomain: ""
        property string expandedPkg: ""
        property var userSkipped: ({})
        property string pkgFilter: ""
        property bool showAllItems: false
        property bool showTechnicalNames: false
        property bool showLiveLog: false
        property bool confirmPrimary: false
        property bool confirmOrphans: false
        property bool confirmChannel: false

        readonly property var userSkippedList: {
            const out = [];
            for (const k in updatesGroup.userSkipped) {
                if (updatesGroup.userSkipped[k] === true)
                    out.push(k);
            }
            return out;
        }
        readonly property var effectiveIgnores: {
            const merged = {};
            for (let i = 0; i < updatesGroup.heldNames.length; i++)
                merged[updatesGroup.heldNames[i]] = true;
            for (const k in updatesGroup.userSkipped) {
                if (updatesGroup.userSkipped[k] === true)
                    merged[k] = true;
            }
            return Object.keys(merged).sort();
        }
        function isUserSkipped(pkgName) {
            return updatesGroup.userSkipped[pkgName] === true;
        }
        function toggleUserSkip(pkgName) {
            const next = Object.assign({}, updatesGroup.userSkipped);
            if (next[pkgName])
                delete next[pkgName];
            else
                next[pkgName] = true;
            updatesGroup.userSkipped = next;
        }

        readonly property var tabEntries: {
            const list = [];
            if (updatesGroup.appList.length > 0)
                list.push({ key: "apps", label: `Apps (${updatesGroup.appList.length})` });
            if (updatesGroup.systemList.length > 0)
                list.push({ key: "system", label: `System (${updatesGroup.systemList.length})` });
            if (updatesGroup.heldCount > 0)
                list.push({ key: "held", label: `Held (${updatesGroup.heldCount})` });
            if (updatesGroup.totalAllCount > 0)
                list.push({ key: "all", label: `All (${updatesGroup.totalAllCount})` });
            return list;
        }
        readonly property int activeTabIndex: {
            for (let i = 0; i < updatesGroup.tabEntries.length; i++) {
                if (updatesGroup.tabEntries[i].key === updatesGroup.activeTab)
                    return i;
            }
            return 0;
        }
        readonly property string effectiveTab: updatesGroup.tabEntries.length > 0
            ? updatesGroup.tabEntries[updatesGroup.activeTabIndex].key
            : "all"

        readonly property var allCombinedItems: updatesGroup.appList.concat(updatesGroup.systemList)
        readonly property var heldItems: updatesGroup.allCombinedItems.filter(p => p.held === true)

        readonly property var tabSourceItems: {
            if (updatesGroup.effectiveTab === "apps")
                return updatesGroup.appList;
            if (updatesGroup.effectiveTab === "held")
                return updatesGroup.heldItems;
            if (updatesGroup.effectiveTab === "system") {
                if (updatesGroup.selectedDomain.length > 0)
                    return updatesGroup.systemList.filter(p => p.group === updatesGroup.selectedDomain);
                return updatesGroup.systemList;
            }
            return updatesGroup.allCombinedItems;
        }

        readonly property var visibleItems: {
            const q = updatesGroup.pkgFilter.trim().toLowerCase();
            if (!q) return updatesGroup.tabSourceItems;
            return updatesGroup.tabSourceItems.filter(p =>
                String(p.label ?? "").toLowerCase().includes(q)
                || String(p.name ?? "").toLowerCase().includes(q)
                || String(p.summary ?? "").toLowerCase().includes(q)
                || String(p.source ?? "").toLowerCase().includes(q)
            );
        }

        property real now: Date.now()
        Timer {
            interval: 60000
            running: root.visible && updatesPage.visible
            repeat: true
            triggeredOnStart: true
            onTriggered: updatesGroup.now = Date.now()
        }
        Timer {
            id: confirmResetTimer
            interval: Tacit.motion.confirmWait.ms
            onTriggered: {
                updatesGroup.confirmPrimary = false;
                updatesGroup.confirmOrphans = false;
                updatesGroup.confirmChannel = false;
            }
        }
        Connections {
            target: Updates
            function onLastCheckedChanged() { updatesGroup.now = Date.now(); }
        }

        readonly property string checkedText: {
            const t = Updates.lastChecked || updatesGroup.state.checked || 0;
            if (!t)
                return "";
            const m = Math.round((updatesGroup.now - t) / 60000);
            const days = Voice.daysAgo(t, updatesGroup.now), at = Qt.formatTime(new Date(t), "hh:mm");
            return m < 1 ? "Checked just now" : m < 60 ? `Checked ${m} min ago`
                : days <= 0 ? `Checked at ${at}` : days === 1 ? `Checked yesterday at ${at}`
                : days < 7 ? `Checked ${Voice.weekdays[new Date(t).getDay()]} at ${at}` : `Checked on ${Voice.when(t, updatesGroup.now)}`;
        }
        readonly property bool notesWaiting: updatesGroup.ready && Updates.nextNotes.length > 0
        readonly property var shownNotes: updatesGroup.notesWaiting ? Updates.nextNotes : Updates.installedNotes

        readonly property string plainSummary: {
            const a = updatesGroup.appList.length;
            const s = updatesGroup.systemList.length;
            const dlBytes = (updatesGroup.holdActive && updatesGroup.hasCompatiblePath && Updates.safeDownloadBytes > 0)
                ? Updates.safeDownloadBytes
                : (Updates.downloadTotalBytes ?? 0);
            const size = dlBytes > 0 ? Updates.formatSizeMB(dlBytes) : "";
            let lead = "";
            if (updatesGroup.holdActive && updatesGroup.hasCompatiblePath) {
                const compat = updatesGroup.compatibleWaitingCount + updatesGroup.flatpakApps.length;
                lead = `${compat} compatible ready · ${updatesGroup.heldCount} held by window manager pin`;
            } else if (a > 0 && s > 0) {
                lead = `${a} ${a === 1 ? "app" : "apps"} and ${s} system updates`;
            } else if (a > 0) {
                lead = `${a} ${a === 1 ? "app update" : "app updates"}`;
            } else if (s > 0) {
                lead = `${s} system updates`;
            } else if (updatesGroup.waiting > 0) {
                lead = `${updatesGroup.waiting} ${updatesGroup.waiting === 1 ? "update" : "updates"}`;
            }
            return [lead, size ? `${size} download` : ""].filter(Boolean).join(" · ");
        }

        readonly property bool holdActive: updatesGroup.waiting > 0 && (Updates.conflictWarning?.length ?? 0) > 0

        readonly property string statusDescription: Updates.phase === "looking" ? "Asking for the newest list"
            : Updates.phase === "downloading" ? (Updates.totalMB > 0 ? `${Updates.doneMB} of ${Updates.totalMB} MB` : "Starting")
            : Updates.liveInstalling === true ? `${Math.round((Updates.liveInstallProgress ?? 0) * 100)}% complete · keep this computer on`
            : Updates.detailsLoading === true && !updatesGroup.hasAnyUpdates ? "Checking what is installed"
            : Updates.lastCheckFailed ? updatesGroup.causeLine(Updates.checkCause)
            : (Updates.liveInstallError?.length ?? 0) > 0 ? Updates.liveInstallError
            : Updates.restartDue ? "Core updates were installed · restart when ready to finish"
            : updatesGroup.restarting ? "Getting ready to restart"
            : Updates.restartWarning.length > 0 ? `${Updates.restartWarning} · restart anyway, or wait`
            : updatesGroup.restartFailed === "battery" ? `Plug in to restart: the battery is at ${Updates.restartBattery}%`
            : updatesGroup.restartFailed === "disk_full" || Updates.diskLow === true ? "Not enough free disk space · nothing changed"
            : updatesGroup.restartFailed === "prepare" ? `Couldn't finish the download · ${updatesGroup.causeLine(Updates.restartCause).replace(/^./, c => c.toLowerCase())}`
            : updatesGroup.restartFailed === "reboot" ? "Couldn't restart · someone else may be signed in on this computer"
            : Updates.tonightFailed === "set" ? "Couldn't set the update for tonight"
            : Updates.tonightFailed === "cancel" ? "Couldn't cancel tonight's update"
            : updatesGroup.tonight ? (Updates.nightSkipped.length > 0 ? `Didn't install last night: ${Updates.nightSkipped}`
                : "Tonight at 03:00 if it's left on, plugged in and locked, with Caffeine off")
            : updatesGroup.holdActive
                ? (updatesGroup.showTechnicalNames ? Updates.conflictWarning : (updatesGroup.plainSummary || "Some updates wait on a matching system release"))
            : updatesGroup.ready ? `${updatesGroup.plainSummary || `${updatesGroup.waiting} ${updatesGroup.waiting === 1 ? "update" : "updates"}`} · they install while the computer restarts`
            : updatesGroup.hasAnyUpdates ? (updatesGroup.plainSummary || `${updatesGroup.totalAllCount} updates ready`)
            : (Updates.liveInstallNotice?.length ?? 0) > 0 ? Updates.liveInstallNotice
            : updatesGroup.checkedText.length > 0 ? updatesGroup.checkedText : "Everything is up to date"

        readonly property bool hasError: Updates.lastCheckFailed
            || (Updates.liveInstallError?.length ?? 0) > 0
            || updatesGroup.restartFailed.length > 0
            || Updates.diskLow === true

        function runPrimaryUpdate() {
            if (Updates.restartDue && !updatesGroup.hasAnyUpdates) {
                Updates.rebootAfterUpdate();
                return;
            }
            if (Updates.available !== false) {
                Updates.restartNow();
                return;
            }
            if (updatesGroup.waiting === 0 && updatesGroup.flatpakApps.length > 0) {
                Updates.updateFlatpak("");
                return;
            }
            if (updatesGroup.holdActive && !updatesGroup.hasCompatiblePath) {
                Updates.openTerminalUpdater(updatesGroup.effectiveIgnores);
                return;
            }
            if (updatesGroup.effectiveIgnores.length > 0)
                Updates.installLiveNow(updatesGroup.effectiveIgnores, true);
            else
                Updates.installLiveNow();
        }

        function syncRailBadge() {
            if (!root) return;
            if (Updates.liveInstalling) {
                root.updatesLiveBadge = "Updating";
                root.updatesLiveSummary = Updates.liveInstallPhase || "Installing updates";
            } else if (Updates.restartDue) {
                root.updatesLiveBadge = "Restart";
                root.updatesLiveSummary = "Restart to finish updating";
            } else if (updatesGroup.hasAnyUpdates) {
                root.updatesLiveBadge = "Ready";
                root.updatesLiveSummary = updatesGroup.plainSummary || "Updates ready";
            } else if (Updates.detailsLoaded || updatesGroup.state.checked) {
                root.updatesLiveBadge = "";
                root.updatesLiveSummary = "Up to date";
            }
        }
        onWaitingChanged: updatesGroup.syncRailBadge()
        onReadyChanged: updatesGroup.syncRailBadge()
        onHoldActiveChanged: updatesGroup.syncRailBadge()
        onPlainSummaryChanged: updatesGroup.syncRailBadge()
        Connections {
            target: Updates
            function onLiveInstallingChanged() { updatesGroup.syncRailBadge(); }
            function onDetailsLoadedChanged() { updatesGroup.syncRailBadge(); }
            function onRestartDueChanged() { updatesGroup.syncRailBadge(); }
        }

        FileView {
            path: `${Directories.userStateDir}/updates.json`
            watchChanges: true
            printErrors: false
            onFileChanged: reload()
            onLoaded: {
                try {
                    updatesGroup.state = JSON.parse(text());
                } catch (e) {
                    updatesGroup.state = ({});
                }
                updatesGroup.syncRailBadge();
            }
        }
        Component.onCompleted: {
            Updates.follow();
            Updates.refreshDetails();
            updatesGroup.syncRailBadge();
        }

        // ── Pure Arena Borderless Hero Status & Action Band (ALWAYS actionable, never read-only) ──
        ColumnLayout {
            id: statusHero
            Layout.fillWidth: true
            Layout.topMargin: 18
            Layout.bottomMargin: 8
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                spacing: 18

                Rectangle {
                    id: updatesEmblem
                    Layout.preferredWidth: 52
                    Layout.preferredHeight: 52
                    Layout.alignment: Qt.AlignVCenter
                    radius: 14
                    color: updatesGroup.hasError ? Qt.alpha(S.DS.risk, 0.18)
                        : (updatesGroup.ready || updatesGroup.hasAnyUpdates) ? Qt.alpha(S.DS.accent, 0.18)
                        : S.DS.washActive

                    S.TGlyph {
                        anchors.centerIn: parent
                        text: Updates.liveInstalling || updatesGroup.busy || (Updates.detailsLoading && !updatesGroup.hasAnyUpdates) ? "sync"
                            : updatesGroup.hasError ? "error"
                            : Updates.restartDue && !updatesGroup.hasAnyUpdates ? "restart_alt"
                            : updatesGroup.ready || updatesGroup.hasAnyUpdates ? "system_update"
                            : "check"
                        size: 22
                        ink: updatesGroup.hasError ? "risk"
                            : (updatesGroup.ready || updatesGroup.hasAnyUpdates) ? "accent"
                            : "main"
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 4

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        S.TText {
                            Layout.fillWidth: true
                            text: Updates.liveInstalling ? (Updates.liveInstallPhase.length > 0 ? Updates.liveInstallPhase : "Installing updates")
                                : Updates.phase === "looking" || (Updates.detailsLoading && !updatesGroup.hasAnyUpdates) ? "Checking for updates…"
                                : Updates.phase === "downloading" ? "Downloading updates…"
                                : Updates.lastCheckFailed ? "Couldn't check for updates"
                                : Updates.liveInstallError.length > 0 ? "Couldn't install updates"
                                : Updates.restartDue && !updatesGroup.hasAnyUpdates ? "Restart to finish updating"
                                : !updatesGroup.hasAnyUpdates ? "Your computer is up to date"
                                : updatesGroup.ready ? (updatesGroup.tacitReadyVersion ? `Tacit ${updatesGroup.tacitReadyVersion} is ready` : "Updates are ready")
                                : updatesGroup.holdActive && updatesGroup.hasCompatiblePath ? "Compatible updates ready"
                                : updatesGroup.holdActive ? "Updates need terminal review"
                                : "Updates ready to install"
                            role: "display"
                            size: 24
                            wght: 350
                            ink: "main"
                            elide: Text.ElideRight
                        }

                        Rectangle {
                            visible: updatesPage.tacitDisplayVersion.length > 0
                            Layout.alignment: Qt.AlignVCenter
                            implicitWidth: verLabel.implicitWidth + 16
                            implicitHeight: 24
                            radius: S.DS.rChip
                            color: S.DS.washSubtle

                            S.TText {
                                id: verLabel
                                anchors.centerIn: parent
                                text: Updates.channel === "beta"
                                    ? `Tacit ${updatesPage.tacitDisplayVersion} · Beta`
                                    : `Tacit ${updatesPage.tacitDisplayVersion}`
                                role: "meta"
                                size: 12
                                wght: 480
                                ink: "sec"
                            }
                        }
                    }

                    S.TText {
                        Layout.fillWidth: true
                        text: updatesGroup.statusDescription
                        role: "meta"
                        size: 13.5
                        ink: updatesGroup.hasError ? "risk" : "sec"
                        wrapMode: Text.Wrap
                        lineHeight: 1.3
                    }
                }
            }

            // Live progress bar + expandable streaming log toggle (cachy-update style transparency)
            ColumnLayout {
                readonly property bool looking: updatesGroup.busy || (Updates.detailsLoading && !updatesGroup.hasAnyUpdates)
                visible: looking || Updates.liveInstalling || Updates.liveInstallLog.length > 0
                Layout.fillWidth: true
                Layout.topMargin: 14
                spacing: 8

                Item {
                    visible: parent.looking || Updates.liveInstalling
                    Layout.fillWidth: true
                    implicitHeight: 4

                    Rectangle {
                        id: track
                        anchors.fill: parent
                        radius: 2
                        color: Qt.rgba(S.DS.inkMain.r, S.DS.inkMain.g, S.DS.inkMain.b, S.DS.darkMode ? 0.36 : 0.24)
                        clip: true

                        Rectangle {
                            id: bar
                            height: parent.height
                            radius: 2
                            color: S.DS.accent
                            width: Updates.liveInstalling ? Math.max(12, parent.width * Updates.liveInstallProgress)
                                : Updates.phase === "downloading" ? Math.max(12, parent.width * Updates.progress)
                                : parent.width * 0.24
                            Behavior on width { NumberAnimation { duration: S.DS.dur(360); easing.type: Easing.OutCubic } }
                            SequentialAnimation on x {
                                running: (Updates.phase === "looking" || (Updates.detailsLoading && !updatesGroup.hasAnyUpdates)) && !Updates.liveInstalling && (bar.Window.window?.visible ?? true)
                                loops: Animation.Infinite
                                NumberAnimation { from: -track.width * 0.24; to: track.width; duration: 1350; easing.type: Easing.InOutQuad }
                            }
                            onVisibleChanged: x = 0
                            Connections { target: Updates; function onPhaseChanged() { if (Updates.phase !== "looking") bar.x = 0; } }
                        }
                    }
                }

                RowLayout {
                    visible: Updates.liveInstallLog.length > 0
                    Layout.fillWidth: true
                    spacing: 8

                    S.TButton {
                        variant: "word"
                        compact: true
                        icon: updatesGroup.showLiveLog ? "expand_less" : "terminal"
                        text: updatesGroup.showLiveLog ? "Hide live log" : `Show live log (${Updates.liveInstallLog.length})`
                        onClicked: updatesGroup.showLiveLog = !updatesGroup.showLiveLog
                    }
                    Item { Layout.fillWidth: true }
                }

                Rectangle {
                    visible: updatesGroup.showLiveLog && Updates.liveInstallLog.length > 0
                    Layout.fillWidth: true
                    implicitHeight: Math.min(200, Math.max(72, logText.implicitHeight + 20))
                    radius: S.DS.rControl
                    color: S.DS.washWell
                    clip: true

                    Flickable {
                        id: logFlick
                        anchors.fill: parent
                        anchors.margins: 10
                        contentWidth: width
                        contentHeight: logText.implicitHeight
                        clip: true
                        onContentHeightChanged: {
                            if (contentHeight > height)
                                contentY = contentHeight - height;
                        }

                        S.TText {
                            id: logText
                            width: logFlick.width
                            text: Updates.liveInstallLog.join("\n")
                            role: "mono"
                            size: 11.5
                            ink: "sec"
                            wrapMode: Text.WrapAnywhere
                            lineHeight: 1.35
                        }
                    }
                }
            }

            // One-click Action Row (never self-locks on child visibility; Check for updates stays reachable)
            Row {
                id: heroActions
                visible: !Updates.liveInstalling
                Layout.fillWidth: true
                Layout.topMargin: 18
                spacing: 10

                S.TButton {
                    id: primaryUpdateBtn
                    visible: (Updates.restartDue && !updatesGroup.hasAnyUpdates)
                        || (Updates.available !== false && updatesGroup.ready && !Updates.restarting)
                        || (Updates.available === false && updatesGroup.hasAnyUpdates && !Updates.liveInstalling)
                    enabled: !Updates.maintenanceBusy && !Updates.liveInstalling && !updatesGroup.busy
                    variant: updatesGroup.confirmPrimary ? "risk" : "primary"
                    icon: {
                        if (updatesGroup.confirmPrimary) return "warning";
                        if (Updates.restartDue && !updatesGroup.hasAnyUpdates) return "restart_alt";
                        if (Updates.available !== false) return "";
                        if (updatesGroup.holdActive && !updatesGroup.hasCompatiblePath) return "terminal";
                        return "download";
                    }
                    text: {
                        if (Updates.restartDue && !updatesGroup.hasAnyUpdates)
                            return "Restart now";
                        if (Updates.available !== false) {
                            if (Updates.restartWarning.length > 0)
                                return "Restart anyway";
                            return updatesGroup.confirmPrimary ? "Press again to restart" : "Restart to update";
                        }
                        if (updatesGroup.waiting === 0 && updatesGroup.flatpakApps.length > 0)
                            return `Update ${updatesGroup.flatpakApps.length} Flatpak ${updatesGroup.flatpakApps.length === 1 ? "app" : "apps"}`;
                        if (updatesGroup.holdActive && updatesGroup.hasCompatiblePath) {
                            const n = Math.max(1, updatesGroup.compatibleWaitingCount - updatesGroup.userSkippedList.length + updatesGroup.flatpakApps.length);
                            return `Update ${n} compatible`;
                        }
                        if (updatesGroup.holdActive)
                            return "Update in terminal";
                        if (updatesGroup.userSkippedList.length > 0) {
                            const n = Math.max(1, updatesGroup.totalAllCount - updatesGroup.userSkippedList.length);
                            return `Update ${n} selected`;
                        }
                        return "Update now";
                    }
                    onActiveFocusChanged: {
                        if (!activeFocus && updatesGroup.confirmPrimary) {
                            updatesGroup.confirmPrimary = false;
                            confirmResetTimer.stop();
                        }
                    }
                    Keys.onEscapePressed: event => {
                        if (updatesGroup.confirmPrimary) {
                            updatesGroup.confirmPrimary = false;
                            confirmResetTimer.stop();
                            event.accepted = true;
                        } else {
                            event.accepted = false;
                        }
                    }
                    onClicked: {
                        if (Updates.available !== false) {
                            if (Updates.restartWarning.length > 0) {
                                updatesGroup.confirmPrimary = false;
                                confirmResetTimer.stop();
                                Updates.restartNow();
                                return;
                            }
                            if (!updatesGroup.confirmPrimary) {
                                updatesGroup.confirmPrimary = true;
                                confirmResetTimer.restart();
                                return;
                            }
                            updatesGroup.confirmPrimary = false;
                            confirmResetTimer.stop();
                            Updates.restartNow();
                            return;
                        }
                        updatesGroup.runPrimaryUpdate();
                    }
                }

                S.TButton {
                    visible: updatesGroup.confirmPrimary
                    variant: "word"
                    text: "Cancel"
                    onClicked: {
                        updatesGroup.confirmPrimary = false;
                        confirmResetTimer.stop();
                    }
                }

                S.TButton {
                    visible: Updates.restartDue && updatesGroup.hasAnyUpdates && !Updates.liveInstalling
                    enabled: !Updates.maintenanceBusy
                    variant: "subtle"
                    icon: "restart_alt"
                    text: "Restart now"
                    onClicked: Updates.rebootAfterUpdate()
                }

                S.TButton {
                    id: tonightActionBtn
                    visible: Updates.available !== false && (updatesGroup.ready || updatesGroup.tonight) && !Updates.restarting
                    variant: "subtle"
                    text: updatesGroup.tonight ? "Cancel tonight" : "Update tonight"
                    onClicked: updatesGroup.tonight ? Updates.cancelTonight() : Updates.tonight()
                }

                S.TButton {
                    id: terminalUpdateBtn
                    visible: Updates.available === false && updatesGroup.hasAnyUpdates && !Updates.liveInstalling
                        && !(updatesGroup.holdActive && !updatesGroup.hasCompatiblePath)
                    enabled: !Updates.maintenanceBusy
                    variant: "subtle"
                    icon: "terminal"
                    text: "Update in terminal"
                    onClicked: Updates.openTerminalUpdater(updatesGroup.effectiveIgnores)
                }

                S.TButton {
                    visible: Updates.available === false && updatesGroup.flatpakApps.length > 0 && updatesGroup.waiting > 0
                        && updatesGroup.holdActive && !updatesGroup.hasCompatiblePath && !Updates.liveInstalling
                    enabled: !Updates.maintenanceBusy
                    variant: "subtle"
                    text: `Update Flatpaks (${updatesGroup.flatpakApps.length})`
                    onClicked: Updates.updateFlatpak("")
                }

                S.TButton {
                    id: checkUpdatesBtn
                    visible: !Updates.liveInstalling
                    variant: primaryUpdateBtn.visible ? "subtle" : "primary"
                    enabled: !updatesGroup.busy && !Updates.detailsLoading && !Updates.maintenanceBusy
                    icon: (updatesGroup.busy || Updates.detailsLoading) ? "sync" : "refresh"
                    text: Updates.phase === "downloading" ? "Downloading…"
                        : (updatesGroup.busy || Updates.detailsLoading) ? "Checking…"
                        : "Check for updates"
                    onClicked: {
                        if (Updates.available)
                            Updates.checkNow();
                        Updates.refreshDetails(!Updates.available);
                    }
                }
            }
        }

        // Release notes when a new Tacit version is waiting
        TonalGroup {
            visible: updatesGroup.notesWaiting && updatesGroup.shownNotes.length > 0 && !updatesGroup.busy
            title: ""
            ColumnLayout {
                Layout.fillWidth: true
                Layout.topMargin: 4
                Layout.bottomMargin: 6
                spacing: 12
                Repeater {
                    model: updatesGroup.shownNotes
                    delegate: ColumnLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 6
                        S.TText {
                            text: updatesGroup.notesWaiting ? `What's new in Tacit ${modelData.version}` : `New in Tacit ${modelData.version}`
                            role: "row"
                            size: 14.5
                            wght: 540
                            ink: "main"
                        }
                        Repeater {
                            model: modelData.changes ?? []
                            delegate: RowLayout {
                                required property string modelData
                                Layout.fillWidth: true
                                spacing: 10
                                Rectangle {
                                    Layout.alignment: Qt.AlignTop
                                    Layout.topMargin: 7
                                    width: 4
                                    height: 4
                                    radius: 2
                                    color: S.DS.inkMeta
                                }
                                S.TText {
                                    Layout.fillWidth: true
                                    text: modelData
                                    role: "meta"
                                    size: 13.5
                                    ink: "sec"
                                    wrapMode: Text.Wrap
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── Interactive Updates Browser (Segmented Filter + Search + Expandable Rows + Per-App Actions) ──
        ColumnLayout {
            visible: updatesGroup.hasAnyUpdates && !updatesGroup.busy
            Layout.fillWidth: true
            Layout.topMargin: 20
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                S.TSegmented {
                    visible: updatesGroup.tabEntries.length > 1
                    model: updatesGroup.tabEntries.map(e => e.label)
                    currentIndex: updatesGroup.activeTabIndex
                    onActivated: idx => {
                        if (idx >= 0 && idx < updatesGroup.tabEntries.length) {
                            updatesGroup.activeTab = updatesGroup.tabEntries[idx].key;
                            updatesGroup.selectedDomain = "";
                            updatesGroup.showAllItems = false;
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                S.TButton {
                    visible: updatesGroup.userSkippedList.length > 0
                    variant: "word"
                    compact: true
                    text: `Clear ${updatesGroup.userSkippedList.length} skipped`
                    onClicked: updatesGroup.userSkipped = ({})
                }
            }

            S.SearchInput {
                visible: updatesGroup.tabSourceItems.length > 6 || updatesGroup.pkgFilter.trim().length > 0
                Layout.fillWidth: true
                placeholder: updatesGroup.effectiveTab === "apps" ? "Search app updates…"
                    : updatesGroup.effectiveTab === "held" ? "Search held updates…"
                    : "Search waiting updates…"
                text: updatesGroup.pkgFilter
                onEdited: value => {
                    updatesGroup.pkgFilter = value;
                    updatesGroup.showAllItems = false;
                }
                onCleared: updatesGroup.pkgFilter = ""
            }

            // Explicit section headings for Apps and System views
            TonalGroup {
                visible: updatesGroup.effectiveTab === "apps" && updatesGroup.appList.length > 0
                title: "Apps"
                aside: `${updatesGroup.appList.length} ${updatesGroup.appList.length === 1 ? "app" : "apps"}`
            }

            // Domain summary rows when browsing the System tab (click any domain to narrow list)
            TonalGroup {
                visible: updatesGroup.effectiveTab === "system" && updatesGroup.systemGroups.length > 0 && updatesGroup.pkgFilter.trim().length === 0
                title: "System"
                aside: `${updatesGroup.systemList.length} items`

                Repeater {
                    model: updatesGroup.systemGroups
                    delegate: Item {
                        id: domRow
                        required property var modelData
                        required property int index
                        readonly property bool selected: updatesGroup.selectedDomain === modelData.key
                        Layout.fillWidth: true
                        implicitHeight: 40

                        Rectangle {
                            anchors { fill: parent; leftMargin: -10; rightMargin: -10 }
                            radius: S.DS.rControl
                            color: domRow.selected ? S.DS.washActive : S.DS.washSubtle
                            opacity: (domRow.selected || domMa.containsMouse) ? 1.0 : 0.0
                            Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                        }

                        MouseArea {
                            id: domMa
                            anchors { fill: parent; leftMargin: -8; rightMargin: -8 }
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                updatesGroup.selectedDomain = domRow.selected ? "" : modelData.key;
                                updatesGroup.showAllItems = false;
                            }
                        }

                        RowLayout {
                            anchors.fill: parent
                            spacing: 10
                            S.TGlyph {
                                text: modelData.glyph || "extension"
                                size: 16
                                ink: domRow.selected ? "accent" : "meta"
                            }
                            S.TText {
                                Layout.fillWidth: true
                                text: `${modelData.label ?? ""} · ${modelData.count ?? 0}`
                                role: "meta"
                                size: 13
                                wght: domRow.selected ? 520 : 450
                                ink: domRow.selected ? "main" : "sec"
                                elide: Text.ElideRight
                            }
                            S.TText {
                                visible: (modelData.downloadBytes ?? 0) > 0
                                text: Updates.formatSizeMB(modelData.downloadBytes)
                                role: "meta"
                                size: 12.5
                                tabular: true
                                ink: "meta"
                            }
                        }
                    }
                }
            }

            // Helpful plain explanation when browsing Held tab
            RowLayout {
                visible: updatesGroup.effectiveTab === "held" && updatesGroup.heldCount > 0
                Layout.fillWidth: true
                spacing: 12

                S.TText {
                    Layout.fillWidth: true
                    text: updatesGroup.showTechnicalNames
                        ? Updates.conflictWarning
                        : "These items stay on their current version until a matching Tacit system release is ready. Everything else can update safely now."
                    role: "meta"
                    size: 13
                    ink: "sec"
                    wrapMode: Text.Wrap
                }

                S.TButton {
                    visible: Updates.available === false
                    variant: "subtle"
                    compact: true
                    icon: "terminal"
                    text: "Resolve in terminal"
                    onClicked: Updates.openTerminalUpdater([])
                }
            }

            // Interactive Package List (clickable rows -> inline inspect + Flatpak Update + Skip toggle)
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                S.TText {
                    visible: updatesGroup.visibleItems.length === 0
                    Layout.fillWidth: true
                    Layout.topMargin: 12
                    Layout.bottomMargin: 12
                    text: "No matching updates"
                    role: "meta"
                    size: 13.5
                    ink: "meta"
                }

                Repeater {
                    model: updatesGroup.showAllItems
                        ? updatesGroup.visibleItems.slice(0, 120)
                        : updatesGroup.visibleItems.slice(0, 16)
                    delegate: ColumnLayout {
                        id: pkgRow
                        required property var modelData
                        required property int index
                        readonly property int shownCount: updatesGroup.showAllItems
                            ? Math.min(120, updatesGroup.visibleItems.length)
                            : Math.min(16, updatesGroup.visibleItems.length)
                        readonly property bool isFlatpak: modelData.kind === "flatpak"
                        readonly property bool isHeld: modelData.held === true
                        readonly property bool isSkipped: !pkgRow.isFlatpak && updatesGroup.isUserSkipped(modelData.name)
                        readonly property bool expanded: updatesGroup.expandedPkg === modelData.name
                        readonly property string resolvedIcon: {
                            const raw = String(modelData.icon ?? "").trim();
                            const nm = String(modelData.name ?? "").replace(/^tacit-/, "");
                            const ic = raw.length > 0 ? raw : AppSearch.guessIcon(nm);
                            if (!ic || ic === "image-missing" || ic === "application-x-executable")
                                return "";
                            return Quickshell.iconPath(ic, "");
                        }
                        Layout.fillWidth: true
                        spacing: 0

                        Item {
                            Layout.fillWidth: true
                            implicitHeight: 54

                            Rectangle {
                                anchors { fill: parent; leftMargin: -10; rightMargin: -10 }
                                radius: S.DS.rControl
                                color: S.DS.washSubtle
                                opacity: (rowMa.containsMouse || pkgRow.expanded) ? 1.0 : 0.0
                                Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                            }

                            MouseArea {
                                id: rowMa
                                anchors { fill: parent; leftMargin: -8; rightMargin: -8 }
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: updatesGroup.expandedPkg = pkgRow.expanded ? "" : (modelData.name ?? "")
                            }

                            RowLayout {
                                anchors.fill: parent
                                spacing: 12

                                Item {
                                    Layout.preferredWidth: 26
                                    Layout.preferredHeight: 26
                                    Layout.alignment: Qt.AlignVCenter

                                    IconImage {
                                        anchors.centerIn: parent
                                        visible: pkgRow.resolvedIcon.length > 0
                                        source: pkgRow.resolvedIcon
                                        implicitSize: 26
                                    }
                                    S.TGlyph {
                                        anchors.centerIn: parent
                                        visible: pkgRow.resolvedIcon.length === 0
                                        text: pkgRow.isHeld ? "lock_clock"
                                            : pkgRow.isFlatpak ? "deployed_code"
                                            : modelData.group === "kernel" ? "memory"
                                            : modelData.group === "desktop" ? "desktop_windows"
                                            : modelData.group === "security" ? "shield"
                                            : "extension"
                                        size: 19
                                        ink: pkgRow.isHeld ? "accent" : "sec"
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                    spacing: 2

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        S.TText {
                                            text: updatesGroup.showTechnicalNames && modelData.name
                                                ? `${modelData.label ?? modelData.name} (${modelData.name})`
                                                : (modelData.label ?? modelData.name ?? "")
                                            role: "row"
                                            size: 14
                                            wght: 500
                                            ink: (pkgRow.isHeld || pkgRow.isSkipped) ? "sec" : "main"
                                            elide: Text.ElideRight
                                            Layout.maximumWidth: 340
                                        }
                                        S.TText {
                                            visible: pkgRow.isHeld || pkgRow.isSkipped || pkgRow.isFlatpak || modelData.external === true
                                            text: pkgRow.isHeld ? "· Held"
                                                : pkgRow.isSkipped ? "· Skipped"
                                                : pkgRow.isFlatpak ? "· Flatpak"
                                                : "· Outside Tacit"
                                            role: "meta"
                                            size: 12
                                            wght: 480
                                            ink: pkgRow.isHeld ? "accent" : "meta"
                                        }
                                        Item { Layout.fillWidth: true }
                                    }

                                    S.TText {
                                        Layout.fillWidth: true
                                        text: {
                                            const ver = modelData.versionChange
                                                || (modelData.to && modelData.from !== modelData.to ? `${modelData.from} → ${modelData.to}` : "Maintenance update");
                                            return modelData.summary ? `${modelData.summary} · ${ver}` : ver;
                                        }
                                        role: "meta"
                                        size: 12.5
                                        ink: "meta"
                                        elide: Text.ElideRight
                                    }
                                }

                                S.TText {
                                    visible: (modelData.downloadBytes ?? 0) > 0 || modelData.cached === true
                                    Layout.alignment: Qt.AlignVCenter
                                    text: modelData.cached === true && (modelData.downloadBytes ?? 0) === 0
                                        ? "Ready"
                                        : Updates.formatSizeMB(modelData.downloadBytes)
                                    role: "meta"
                                    size: 12.5
                                    tabular: true
                                    ink: "sec"
                                }

                                // Direct 1-click update right on Flatpak rows
                                S.TButton {
                                    visible: pkgRow.isFlatpak && !Updates.liveInstalling
                                    enabled: !Updates.maintenanceBusy
                                    variant: "subtle"
                                    compact: true
                                    text: "Update"
                                    onClicked: Updates.updateFlatpak(modelData.id ?? "")
                                }

                                S.TGlyph {
                                    Layout.alignment: Qt.AlignVCenter
                                    text: pkgRow.expanded ? "expand_less" : "expand_more"
                                    size: 16
                                    ink: "faint"
                                }
                            }
                        }

                        // Inline expanded inspector + real interactive actions
                        RowLayout {
                            visible: pkgRow.expanded
                            Layout.fillWidth: true
                            Layout.leftMargin: 38
                            Layout.bottomMargin: 12
                            spacing: 10

                            S.TText {
                                Layout.fillWidth: true
                                text: {
                                    const bits = [];
                                    if (modelData.name) bits.push(modelData.name);
                                    if (modelData.repo) bits.push(`repo: ${modelData.repo}`);
                                    else if (modelData.source) bits.push(`source: ${modelData.source}`);
                                    if (modelData.cached === true) bits.push("downloaded");
                                    if (pkgRow.isHeld) bits.push("held by Tacit compositor pin");
                                    return bits.join(" · ");
                                }
                                role: "meta"
                                size: 12
                                ink: "meta"
                                wrapMode: Text.Wrap
                            }

                            S.TButton {
                                visible: !pkgRow.isFlatpak && !pkgRow.isHeld && Updates.available === false && !Updates.liveInstalling
                                variant: "word"
                                compact: true
                                text: pkgRow.isSkipped ? "Include in update" : "Skip this run"
                                onClicked: updatesGroup.toggleUserSkip(modelData.name)
                            }

                            S.TButton {
                                visible: pkgRow.isHeld && Updates.available === false && !Updates.liveInstalling
                                variant: "word"
                                compact: true
                                icon: "terminal"
                                text: "Resolve in terminal"
                                onClicked: Updates.openTerminalUpdater([])
                            }
                        }
                    }
                }

                Item {
                    visible: updatesGroup.visibleItems.length > 16
                    Layout.fillWidth: true
                    implicitHeight: 38
                    S.TButton {
                        anchors.left: parent.left
                        anchors.leftMargin: 30
                        anchors.verticalCenter: parent.verticalCenter
                        variant: "word"
                        compact: true
                        text: updatesGroup.showAllItems
                            ? "Show fewer"
                            : `Show more (${Math.min(120, updatesGroup.visibleItems.length)} of ${updatesGroup.visibleItems.length})`
                        onClicked: updatesGroup.showAllItems = !updatesGroup.showAllItems
                    }
                }
            }
        }

        // ── Schedule & Safety ──
        TonalGroup {
            title: "Schedule & safety"

            SettingRow {
                visible: Updates.available && Updates.lastChangeSummary.length > 0 && updatesGroup.waiting === 0 && !updatesGroup.busy
                clickable: false
                glyph: "check_circle"
                label: "Last update"
                description: Updates.lastChangeSummary
            }
            SwitchRow {
                visible: Updates.available
                label: "Update automatically tonight"
                description: "At 03:00 when plugged in, locked, idle, and no agent is working"
                checked: Updates.autoTonight
                onToggled: value => Updates.setAutoTonight(value)
            }
            SwitchRow {
                visible: Updates.available
                label: "Notify when updates are ready"
                description: "Once, in the notch"
                checked: Config.options.updates.enableCheck
                onToggled: value => Config.options.updates.enableCheck = value
            }
            S.TSpecRow {
                Layout.fillWidth: true
                softDivider: false
                divider: false
                label: "Restore points"
                description: {
                    const rp = updatesGroup.restorePoint;
                    if (!rp)
                        return "No restore point yet · one is saved automatically before each update.";
                    const ver = rp.version ? `Tacit ${`${rp.version}`.split("-")[0]}` : "Previous system";
                    const kind = rp.snapshotOk
                        ? (Updates.rollbackBootEntry ? "System snapshot ready in startup menu" : "System snapshot saved")
                        : "System list saved";
                    return `${ver} · ${kind}. Choose it from the startup menu if you ever need to go back.`;
                }
            }
        }

        // ── System Care (CachyOS-style maintenance: interactive terminal, cache cleanup, named orphans) ──
        TonalGroup {
            visible: Updates.detailsLoaded
            title: "System care"

            S.TSpecRow {
                Layout.fillWidth: true
                visible: Updates.available === false
                softDivider: true
                divider: Updates.cacheReclaimableBytes > 0 || (Updates.cacheNotice?.length ?? 0) > 0 || Updates.orphanCount > 0 || (Updates.orphanNotice?.length ?? 0) > 0
                icon: "terminal"
                label: "Interactive terminal updater"
                description: "Guided update with conflict choices, Flatpak, AUR, and config checks"
                S.TButton {
                    enabled: !Updates.maintenanceBusy && !Updates.liveInstalling
                    variant: "subtle"
                    compact: true
                    text: "Open terminal"
                    onClicked: Updates.openTerminalUpdater(updatesGroup.effectiveIgnores)
                }
            }

            S.TSpecRow {
                Layout.fillWidth: true
                visible: Updates.cacheReclaimableBytes > 0 || (Updates.cacheNotice?.length ?? 0) > 0
                softDivider: true
                divider: Updates.orphanCount > 0 || (Updates.orphanNotice?.length ?? 0) > 0
                icon: "cleaning_services"
                label: "Old update files"
                description: (Updates.cacheNotice?.length ?? 0) > 0
                    ? Updates.cacheNotice
                    : `${Updates.formatSizeMB(Updates.cacheReclaimableBytes)} of older update copies can be freed safely`
                S.TButton {
                    visible: Updates.cacheReclaimableBytes > 0
                    enabled: !Updates.maintenanceBusy && !Updates.liveInstalling
                    variant: "subtle"
                    compact: true
                    text: "Free space"
                    onClicked: Updates.cleanPackageCache()
                }
            }

            S.TSpecRow {
                Layout.fillWidth: true
                visible: Updates.orphanCount > 0 || (Updates.orphanNotice?.length ?? 0) > 0
                softDivider: true
                divider: false
                icon: "inventory_2"
                label: "Unused helper items"
                description: {
                    if ((Updates.orphanNotice?.length ?? 0) > 0)
                        return Updates.orphanNotice;
                    const names = (Updates.orphans ?? []).slice(0, 4).join(", ");
                    const base = `${Updates.orphanCount} ${Updates.orphanCount === 1 ? "item is" : "items are"} no longer needed`;
                    return names ? `${base} (${names}${Updates.orphanCount > 4 ? "…" : ""})` : base;
                }
                S.TButton {
                    visible: Updates.orphanCount > 0
                    enabled: !Updates.maintenanceBusy && !Updates.liveInstalling
                    variant: updatesGroup.confirmOrphans ? "risk" : "subtle"
                    icon: updatesGroup.confirmOrphans ? "warning" : ""
                    compact: true
                    text: updatesGroup.confirmOrphans ? "Press again" : "Clean up"
                    onActiveFocusChanged: if (!activeFocus && updatesGroup.confirmOrphans) updatesGroup.confirmOrphans = false
                    Keys.onEscapePressed: event => {
                        if (updatesGroup.confirmOrphans) { updatesGroup.confirmOrphans = false; event.accepted = true; }
                        else event.accepted = false;
                    }
                    onClicked: {
                        if (!updatesGroup.confirmOrphans) {
                            updatesGroup.confirmOrphans = true;
                            confirmResetTimer.restart();
                            return;
                        }
                        updatesGroup.confirmOrphans = false;
                        confirmResetTimer.stop();
                        Updates.removeOrphanPackages();
                    }
                }
            }
        }

        // ── Advanced (Release channel + technical package names + recent update history + installed release notes) ──
        TonalAdvanced {
            visible: (Updates.channel === "stable" || Updates.channel === "beta")
                || updatesGroup.hasAnyUpdates
                || (Updates.recentHistory?.length ?? 0) > 0
                || (!updatesGroup.notesWaiting && updatesGroup.shownNotes.length > 0 && !updatesGroup.busy)

            SwitchRow {
                visible: updatesGroup.hasAnyUpdates || (Updates.recentHistory?.length ?? 0) > 0
                label: "Show technical package names"
                description: "Display underlying package IDs and raw conflict details"
                checked: updatesGroup.showTechnicalNames
                onToggled: value => updatesGroup.showTechnicalNames = value
            }

            S.TSpecRow {
                Layout.fillWidth: true
                visible: Updates.channel === "stable" || Updates.channel === "beta"
                softDivider: true
                divider: (Updates.recentHistory?.length ?? 0) > 0 || (!updatesGroup.notesWaiting && updatesGroup.shownNotes.length > 0 && !updatesGroup.busy)
                icon: "tune"
                label: "Release channel"
                description: (Updates.channelNotice?.length ?? 0) > 0
                    ? Updates.channelNotice
                    : (Updates.channel === "beta"
                        ? "Beta · early previews before stable release"
                        : "Stable · tested updates for everyday use")
                S.TButton {
                    enabled: !Updates.maintenanceBusy && !Updates.liveInstalling
                    variant: updatesGroup.confirmChannel ? "risk" : "subtle"
                    icon: updatesGroup.confirmChannel ? "warning" : ""
                    compact: true
                    text: updatesGroup.confirmChannel
                        ? (Updates.channel === "beta" ? "Confirm Stable" : "Confirm Beta")
                        : (Updates.channel === "beta" ? "Switch to Stable" : "Try Beta")
                    onActiveFocusChanged: if (!activeFocus && updatesGroup.confirmChannel) updatesGroup.confirmChannel = false
                    Keys.onEscapePressed: event => {
                        if (updatesGroup.confirmChannel) { updatesGroup.confirmChannel = false; event.accepted = true; }
                        else event.accepted = false;
                    }
                    onClicked: {
                        if (!updatesGroup.confirmChannel) {
                            updatesGroup.confirmChannel = true;
                            confirmResetTimer.restart();
                            return;
                        }
                        updatesGroup.confirmChannel = false;
                        confirmResetTimer.stop();
                        Updates.setUpdateChannel(Updates.channel === "beta" ? "stable" : "beta");
                    }
                }
            }

            ColumnLayout {
                visible: (Updates.recentHistory?.length ?? 0) > 0
                Layout.fillWidth: true
                Layout.topMargin: 10
                Layout.bottomMargin: 8
                spacing: 6

                S.TText {
                    text: "Recent updates"
                    role: "row"
                    size: 14
                    wght: 520
                    ink: "main"
                }

                Repeater {
                    model: (Updates.recentHistory ?? []).slice(0, 8)
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 10
                        S.TText {
                            Layout.fillWidth: true
                            text: updatesGroup.showTechnicalNames && modelData.name
                                ? `${modelData.label ?? modelData.name} (${modelData.name})`
                                : (modelData.label ?? modelData.name ?? "")
                            role: "meta"
                            size: 12.5
                            ink: "sec"
                            elide: Text.ElideRight
                        }
                        S.TText {
                            text: modelData.versionChange ?? ""
                            role: "meta"
                            size: 12
                            tabular: true
                            ink: "meta"
                        }
                        S.TText {
                            text: modelData.date ?? ""
                            role: "meta"
                            size: 12
                            tabular: true
                            ink: "meta"
                        }
                    }
                }
            }

            ColumnLayout {
                visible: !updatesGroup.notesWaiting && updatesGroup.shownNotes.length > 0 && !updatesGroup.busy
                Layout.fillWidth: true
                Layout.topMargin: 8
                Layout.bottomMargin: 8
                spacing: 10
                Repeater {
                    model: updatesGroup.shownNotes
                    delegate: ColumnLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 5
                        S.TText {
                            text: `New in Tacit ${modelData.version}`
                            role: "row"
                            size: 14
                            wght: 520
                            ink: "main"
                        }
                        Repeater {
                            model: modelData.changes ?? []
                            delegate: RowLayout {
                                required property string modelData
                                Layout.fillWidth: true
                                spacing: 10
                                Rectangle {
                                    Layout.alignment: Qt.AlignTop
                                    Layout.topMargin: 7
                                    width: 4
                                    height: 4
                                    radius: 2
                                    color: S.DS.inkMeta
                                }
                                S.TText {
                                    Layout.fillWidth: true
                                    text: modelData
                                    role: "meta"
                                    size: 13
                                    ink: "sec"
                                    wrapMode: Text.Wrap
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

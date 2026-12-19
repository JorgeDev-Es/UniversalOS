import QtQuick
import QtQuick.Window
import Quickshell
import qs.modules.stratum as S
import "../.." as ClaudeRoot
import "../state" as AState
import "." as AChrome

// Embedded host adapter for mounting the unified Matte Stratum Complete Assistant
// (AssistantShell + AssistantStore + live Host + live PraxisClient) directly inside
// claude.qml's Assistant mode while preserving Projects mode and all claudeapp IPC hooks.
Item {
    id: hostRoot

    property string homeDir: String(Quickshell.env("HOME") ?? "").trim() || "."
    property int railTopClearance: S.DS.cornerTopInset
    property string externalRailPref: "auto"
    property real externalInspectorWidth: 0
    property bool externalOverlayOpen: false
    property bool projectsHasWaiting: false
    readonly property bool hasUnsavedChanges: liveShell.hasUnsavedChanges
    readonly property string unsavedSummary: liveShell.unsavedSummary
    property string netConnectivity: "full"
    property var sharedHost: null
    property var sharedAccounts: null

    readonly property var activeHost: sharedHost ? sharedHost : fallbackHostLoader.item
    readonly property alias store: liveStore
    readonly property alias shell: liveShell
    readonly property string openTaskId: liveStore.activeTaskId || ""

    signal switchToProjects()
    signal openSessionInProjects(string sid)
    signal chooseFilesRequested(string startDir)
    signal chooseFolderRequested(string startDir)
    signal settingsRequested()
    signal settingsAnchorRequested(string anchor)
    signal toggleRailPreferenceRequested(string nextPref)

    function focusInput() {
        if (liveShell.composerItem && typeof liveShell.composerItem.focusInput === "function")
            liveShell.composerItem.focusInput();
        else
            liveShell.forceActiveFocus();
    }

    function newAsk() {
        liveStore.startNewAsk();
        focusInput();
    }

    function toggleRail() {
        if (liveShell.halfTile)
            liveShell.railHalfTilePeek = !liveShell.railHalfTilePeek;
        else
            hostRoot.toggleRailPreferenceRequested(liveShell.railFolded ? "full" : "compact");
    }

    function openComposerMenu(kind) {
        liveShell.openComposerMenu(kind);
    }

    function openTasksSearch() {
        liveStore.openPlace("tasks");
        Qt.callLater(() => {
            if (liveShell.currentViewItem && typeof liveShell.currentViewItem.focusSearch === "function")
                liveShell.currentViewItem.focusSearch();
        });
    }

    function prefill(text) {
        const s = String(text ?? "");
        if (liveShell.composerItem && typeof liveShell.composerItem.setText === "function")
            liveShell.composerItem.setText(s);
        focusInput();
    }

    function resetToAssistant() {
        liveShell.mode = "assistant";
    }

    function flushPendingSaves() {
        if (typeof liveShell.flushPendingSaves === "function")
            return liveShell.flushPendingSaves();
        return false;
    }

    function attachPaths(paths, scopeDir) {
        const dir = String(scopeDir ?? "").trim();
        if (dir.length > 0)
            liveStore.workingDir = dir;
        if (!Array.isArray(paths))
            return;
        for (let i = 0; i < paths.length; i++) {
            const clean = String(paths[i] ?? "").trim().replace(/^file:\/\//, "");
            if (clean.length === 0)
                continue;
            const base = clean.split("/").filter(seg => seg.length > 0).pop() || clean;
            const uri = clean.startsWith("/") ? ("file://" + clean) : clean;
            const isImg = /\.(png|jpe?g|webp|gif|bmp|avif)$/i.test(base);
            liveStore.attachExternalFile(base, uri, isImg);
        }
    }

    function openTask(taskId) {
        const clean = String(taskId ?? "").trim();
        if (clean.length > 0)
            liveStore.openTask(clean, "");
    }

    function openWebClip(clip) {
        if (!clip || typeof clip !== "object")
            return;
        if (clip.offTheRecord === true || clip.private === true || clip.privateTab === true)
            return;
        const url = String(clip.url ?? "").replace(/[\r\n\x00-\x1f]+/g, "").trim().slice(0, 512);
        const title = String(clip.title ?? "").replace(/[\r\n\x00-\x1f]+/g, " ").trim().slice(0, 140);
        const prompt = String(clip.prompt ?? "").trim();
        if (url.length > 0 && /^https?:\/\//i.test(url)) {
            let domain = "";
            const m = /^https?:\/\/([^\/:?#]+)/i.exec(url);
            if (m) domain = m[1].replace(/^www\./i, "");
            liveStore.openStage("browser", title || domain || "Web page", url, {
                pagePath: url,
                allowedOrigin: domain,
                state: "active",
                clipText: String(clip.text ?? "").trim()
            });
        }
        if (prompt.length > 0)
            prefill(prompt);
        else
            focusInput();
    }

    Loader {
        id: fallbackHostLoader
        active: hostRoot.sharedHost === null
        sourceComponent: Component {
            ClaudeRoot.Host {
                roster: false
                wantItems: false
            }
        }
    }

    Connections {
        target: hostRoot.activeHost
        ignoreUnknownSignals: true
        function onConnectedChanged() {
            if (hostRoot.activeHost && !hostRoot.activeHost.connected)
                liveStore.handleHostDisconnected();
        }
        function onGreetedChanged() {
            if (hostRoot.activeHost && hostRoot.activeHost.greeted)
                liveStore.hydrateFromHost();
        }
        function onLiveChanged() {
            if (hostRoot.activeHost)
                liveStore.syncHostLive(hostRoot.activeHost.live);
        }
        function onItems(id, list) { liveStore.applyHostItems(id, list); }
        function onEvent(id, seq, data) { liveStore.applyHostEvent(id, seq, data); }
        function onExited(id, reason, stderr, ended) { liveStore.handleHostExited(id, reason, stderr, ended); }
        function onPushed(m) { liveStore.dispatchEvent(m); }
    }

    Component.onCompleted: {
        if (hostRoot.activeHost && hostRoot.activeHost.greeted) {
            liveStore.hydrateFromHost();
            liveStore.syncHostLive(hostRoot.activeHost.live);
        }
    }

    onActiveHostChanged: {
        if (hostRoot.activeHost && hostRoot.activeHost.greeted) {
            liveStore.hydrateFromHost();
            liveStore.syncHostLive(hostRoot.activeHost.live);
        }
    }

    AState.PraxisClient {
        id: livePraxis
        role: "assistant"
        clientName: "praxis-assistant-app"
        property bool _rehydratedOnConnect: false
        onReady: {
            _rehydratedOnConnect = true;
            liveStore.hydrateFromPraxis();
        }
        onConnectedChanged: {
            if (!connected) {
                _rehydratedOnConnect = false;
            } else if (greeted && !_rehydratedOnConnect) {
                _rehydratedOnConnect = true;
                liveStore.hydrateFromPraxis();
            }
        }
        onPushed: m => liveStore.dispatchEvent(m)
    }

    AState.AssistantStore {
        id: liveStore
        windowVisible: hostRoot.visible && (hostRoot.Window.window ? hostRoot.Window.window.visible : true)
        workingDir: hostRoot.homeDir
        netConnectivity: hostRoot.netConnectivity
        hostBridge: hostRoot.activeHost
        accountsModel: hostRoot.sharedAccounts
        praxisBridge: livePraxis
        onFilePickerRequested: hostRoot.chooseFilesRequested(liveStore.workingDir || hostRoot.homeDir)
        onFolderPickerRequested: hostRoot.chooseFolderRequested(liveStore.workingDir || hostRoot.homeDir)
    }

    AChrome.AssistantShell {
        id: liveShell
        anchors.fill: parent
        focus: true
        embeddedInHost: true
        ownsGlobalNewShortcut: false
        railTopClearance: hostRoot.railTopClearance
        useExternalRailState: true
        externalRailPref: hostRoot.externalRailPref
        externalInspectorWidth: hostRoot.externalInspectorWidth
        externalOverlayOpen: hostRoot.externalOverlayOpen
        projectsHasWaiting: hostRoot.projectsHasWaiting
        store: liveStore
        mode: "assistant"
        onModeRequested: nextMode => {
            if (nextMode === "projects") {
                liveShell.mode = "assistant";
                hostRoot.switchToProjects();
            } else {
                liveShell.mode = "assistant";
            }
        }
        onOpenReversibleRequested: (appLabel, sessionId) => {
            liveStore.flipLens();
        }
        onOpenInProjectsRequested: sessionId => {
            const sid = String(sessionId ?? "").trim();
            if (sid.length > 0)
                hostRoot.openSessionInProjects(sid);
        }
        onSettingsRequested: hostRoot.settingsRequested()
        onSettingsAnchorRequested: anchor => hostRoot.settingsAnchorRequested(anchor)
        onToggleRailPreferenceRequested: nextPref => hostRoot.toggleRailPreferenceRequested(nextPref)
    }
}

//@ pragma UseQApplication
//@ pragma AppId praxis
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env MALLOC_ARENA_MAX=2
import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S
import "modules/claude" as ClaudeRoot
import "modules/claude/assistant/state" as AState
import "modules/claude/assistant/chrome" as AChrome

// Real standalone Matte Stratum Complete Assistant window wired live to BOTH
// agent-host.sock (Host.qml) and praxisd.sock (PraxisClient.qml) with zero fixture seeding.
ApplicationWindow {
    id: appWin
    visible: true
    minimumWidth: 480
    minimumHeight: 420
    width: 1440
    height: 860
    color: "transparent"
    title: liveShell.mode === "projects" ? "Praxis Projects" : "Praxis Assistant"

    readonly property alias store: liveStore
    readonly property alias shell: liveShell
    readonly property alias host: liveHost
    readonly property alias praxis: livePraxis

    Component.onCompleted: {
        MaterialThemeLoader.reapplyTheme();
        liveShell.forceActiveFocus();
    }

    function attachCapturedPaths(pathsJson, scopeDir) {
        let parsed = [];
        try {
            const raw = JSON.parse(String(pathsJson ?? "[]"));
            if (Array.isArray(raw))
                parsed = raw;
            else if (typeof raw === "string" && raw.trim().length > 0)
                parsed = [raw];
        } catch (e) {
            const single = String(pathsJson ?? "").trim();
            if (single.length > 0)
                parsed = [single];
        }
        const dir = String(scopeDir ?? "").trim();
        if (dir.length > 0)
            liveStore.workingDir = dir;
        liveShell.mode = "assistant";
        for (let i = 0; i < parsed.length; i++) {
            const clean = String(parsed[i] ?? "").trim().replace(/^file:\/\//, "");
            if (clean.length === 0)
                continue;
            const base = clean.split("/").filter(s => s.length > 0).pop() || clean;
            const uri = clean.startsWith("/") ? ("file://" + clean) : clean;
            const isImg = /\.(png|jpe?g|webp|gif)$/i.test(base);
            liveStore.attachExternalFile(base, uri, isImg);
        }
        appWin.visible = true;
        appWin.raise();
        appWin.requestActivate();
        if (liveShell.composerItem && typeof liveShell.composerItem.focusInput === "function")
            liveShell.composerItem.focusInput();
    }

    IpcHandler {
        target: "assistantAttach"
        function attach(pathsJson: string, scopeDir: string): void {
            appWin.attachCapturedPaths(pathsJson, scopeDir);
        }
        function assistantAttach(pathsJson: string, scopeDir: string): void {
            appWin.attachCapturedPaths(pathsJson, scopeDir);
        }
    }

    property string _pickingFor: ""
    readonly property string _homeDir: String(Quickshell.env("HOME") ?? "").trim() || "."

    function _launchPinaxPicker(verb, startDir, titleText) {
        const dir = (startDir && startDir.startsWith("/")) ? startDir : appWin._homeDir;
        const selfPath = FileUtils.trimFileProtocol(Quickshell.shellPath("praxis-assistant.qml"));
        Quickshell.execDetached(["qs", "-p", Directories.shellFile, "ipc", "call", "files", verb, dir, selfPath, "praxis", titleText]);
    }

    function _handlePickedJson(jsonStr) {
        const purpose = appWin._pickingFor;
        appWin._pickingFor = "";
        let parsed = [];
        try {
            const raw = JSON.parse(String(jsonStr ?? "[]"));
            if (Array.isArray(raw)) parsed = raw;
            else if (typeof raw === "string" && raw.trim().length > 0) parsed = [raw];
        } catch (e) {
            const s = String(jsonStr ?? "").trim();
            if (s.length > 0) parsed = [s];
        }
        if (parsed.length === 0)
            return;
        if (purpose === "folder") {
            const dir = String(parsed[0] ?? "").trim().replace(/^file:\/\//, "");
            if (dir.length > 0 && typeof liveStore.setWorkingDirectory === "function")
                liveStore.setWorkingDirectory(dir);
            return;
        }
        appWin.attachCapturedPaths(JSON.stringify(parsed), "");
    }

    IpcHandler {
        target: "praxis"
        function present(): void {
            appWin.visible = true;
            appWin.raise();
            appWin.requestActivate();
        }
        function assistantAttach(pathsJson: string, scopeDir: string): void {
            appWin.attachCapturedPaths(pathsJson, scopeDir);
        }
        function picked(json: string): void {
            appWin._handlePickedJson(json);
        }
    }

    ClaudeRoot.Host {
        id: liveHost
        roster: false
        wantItems: true
        onConnectedChanged: {
            if (!connected) liveStore.handleHostDisconnected();
        }
        onGreetedChanged: {
            if (greeted) liveStore.hydrateFromHost();
        }
        onLiveChanged: liveStore.syncHostLive(live)
        onItems: (id, list) => liveStore.applyHostItems(id, list)
        onEvent: (id, seq, data) => liveStore.applyHostEvent(id, seq, data)
        onExited: (id, reason, stderr, ended) => liveStore.handleHostExited(id, reason, stderr, ended)
        onPushed: m => liveStore.dispatchEvent(m)
    }

    AState.PraxisClient {
        id: livePraxis
        clientName: "praxis-assistant-app"
        onReady: liveStore.hydrateFromPraxis()
        onPushed: m => liveStore.dispatchEvent(m)
    }

    AState.AssistantStore {
        id: liveStore
        workingDir: appWin._homeDir
        hostBridge: liveHost
        praxisBridge: livePraxis
        onFilePickerRequested: {
            appWin._pickingFor = "files";
            appWin._launchPinaxPicker("pick", liveStore.workingDir, "Attach to Assistant");
        }
        onFolderPickerRequested: {
            appWin._pickingFor = "folder";
            appWin._launchPinaxPicker("pickdir", liveStore.workingDir, "Choose working folder");
        }
    }

    AChrome.AssistantShell {
        id: liveShell
        anchors.fill: parent
        focus: true
        store: liveStore
        onModeRequested: nextMode => {
            liveShell.mode = nextMode;
        }
        onOpenReversibleRequested: (appLabel, sessionId) => {
            liveStore.flipLens();
        }
        onOpenInProjectsRequested: sessionId => {
            liveShell.mode = "projects";
        }
    }
}

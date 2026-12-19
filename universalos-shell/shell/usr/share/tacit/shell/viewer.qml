//@ pragma UseQApplication
//@ pragma AppId viewer
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

// The viewer: pictures, PDFs, video and audio in one window, its own process
// (`qs -p ~/.config/quickshell/tacit/viewer.qml`), so a fault here never reaches the shell.
// VIEWER_OPEN picks the file at start; later opens come over IPC (`viewer-open`).

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions
import qs.modules.stratum as S
import "modules/viewer"

ApplicationWindow {
    id: root

    visible: true
    // An app does not reload itself when a file in the shared config changes: a reload rebuilt the
    // window as visible, so every deploy (even one only for the shell) popped a closed app back up.
    // New code arrives the next time the app starts.
    Binding { target: Quickshell; property: "watchFiles"; value: false }
    title: viewer.entry ? `${viewer.entry.name} — Viewer` : "Viewer"
    minimumWidth: 640
    minimumHeight: 400
    width: 1280
    height: 820
    color: "transparent"

    // Shared Tacit window ground (eliminates synchronous startup disk read)
    readonly property color base: Tacit.windowGround

    Component.onCompleted: {
        MaterialThemeLoader.reapplyTheme();
        const f = Quickshell.env("VIEWER_OPEN");
        if (f && f.length) viewer.open(f);
    }

    // hidden, it stops playing and lets go of the pictures/files immediately
    onVisibleChanged: if (!visible) viewer.release()
    // Warm hide-on-close: re-opening via viewer-open IPC takes ~15 ms; auto-quit after 10 min idle.
    onClosing: close => {
        close.accepted = false;
        root.visible = false;
    }
    Timer {
        id: idleQuit
        interval: 600000
        running: !root.visible
        onTriggered: Qt.quit()
    }

    S.MaterialWindow {
        id: canvas
        anchors.fill: parent
        railWidth: 0
        inspectorWidth: viewer.leafShownW
        topHeaderHeight: viewer.fullscreen ? 0 : S.DS.sheetTopInset
        radius: 0
        shadowStrength: 0.0

        Viewer {
            id: viewer
            anchors.fill: parent
            externalInspectorSheet: true
            ground: S.DS.baseWarm
            fullscreen: root.visibility === Window.FullScreen
            onToggleFullscreenRequested: root.visibility = root.visibility === Window.FullScreen ? Window.Windowed : Window.FullScreen
            onCloseRequested: root.close()
        }
    }

    IpcHandler {
        target: "viewer"
        function open(path: string): void { viewer.open(path); root.visible = true; root.raise(); root.requestActivate(); }
        function present(): void { root.visible = true; root.raise(); root.requestActivate(); }   // viewer-open: the window, when it was hidden by a start in the background
        function quit(): void { Qt.quit(); }   // the dock's and Activity's Quit
        function state(): string { return viewer.state(); }
    }
}

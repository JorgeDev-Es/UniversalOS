//@ pragma UseQApplication
//@ pragma AppId welcome
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.stratum as S

ApplicationWindow {
    id: root

    visible: true
    Binding { target: Quickshell; property: "watchFiles"; value: false }

    title: Translation.tr("Move into Tacit")
    minimumWidth: 580
    minimumHeight: 480
    width: 780
    height: 660
    color: "transparent"

    property bool drivesLoading: false
    property var detectedDrives: []
    property bool migrateBusy: false
    property bool lastWasDryRun: false
    property string migrateSummary: ""
    property string migrateError: ""
    property string migrateSource: ""
    property string migrateBookmarks: ""
    property string migratePasswords: ""
    property bool showManualPath: false
    property bool showBrowserImports: false
    property string activePickKind: ""

    readonly property bool sourceFromDrive: root.detectedDrives.some(d => (d.path ?? "") === root.migrateSource && root.migrateSource.length > 0)
    readonly property bool sourceFromFolder: root.migrateSource.length > 0 && !root.sourceFromDrive
    readonly property string selfPath: FileUtils.trimFileProtocol(Quickshell.shellPath("welcome.qml"))
    readonly property string migrateScript: FileUtils.trimFileProtocol(Quickshell.shellPath("scripts/migrate/migrate.py"))

    Component.onCompleted: {
        MaterialThemeLoader.reapplyTheme();
        root.refreshDrives();
    }

    onClosing: {
        if (root.activePickKind.length > 0)
            Quickshell.execDetached(["qs", "-p", Directories.shellFile, "ipc", "call", "files", "cancelpick", "welcomeApp"]);
        Qt.quit();
    }

    // Receive folder or file picks from Pinax (services/Files.qml pick / pickdir)
    IpcHandler {
        target: "welcomeApp"
        function picked(json: string): void {
            root.receivePick(json);
        }
    }

    function selectSource(path) {
        if (root.migrateBusy || migrateProc.running)
            return;
        const clean = (path ?? "").trim();
        root.migrateSource = clean;
        root.migrateError = "";
        root.migrateSummary = "";
        if (clean.length > 0)
            root.runMigrate(true);
    }

    function receivePick(json) {
        let paths;
        try {
            paths = JSON.parse(json);
        } catch (e) {
            paths = json;
        }
        if (typeof paths === "string")
            paths = paths.split("\n");
        const picked = (paths ?? []).map(p => String(p).trim()).find(p => p.length > 0) ?? "";
        const kind = root.activePickKind;
        root.activePickKind = "";
        if (!picked.length || root.migrateBusy || migrateProc.running)
            return;
        if (kind === "source") {
            root.selectSource(picked);
        } else if (kind === "bookmarks") {
            root.migrateBookmarks = picked;
        } else if (kind === "passwords") {
            root.migratePasswords = picked;
        }
    }

    function pickSourceFolder() {
        if (root.migrateBusy || migrateProc.running)
            return;
        root.activePickKind = "source";
        Quickshell.execDetached([
            "qs", "-p", Directories.shellFile, "ipc", "call", "files", "pickdir",
            root.migrateSource || Quickshell.env("HOME"),
            root.selfPath, "welcomeApp",
            "Choose your backup folder · select it, then Choose"
        ]);
    }

    function pickImportFile(kind, label) {
        if (root.migrateBusy || migrateProc.running)
            return;
        root.activePickKind = kind;
        Quickshell.execDetached([
            "qs", "-p", Directories.shellFile, "ipc", "call", "files", "pick",
            root.migrateSource || Quickshell.env("HOME"),
            root.selfPath, "welcomeApp", label
        ]);
    }

    Process {
        id: drivesProc
        property string buf: ""
        stdout: SplitParser { onRead: data => { drivesProc.buf += data + "\n"; } }
        onExited: exitCode => {
            root.drivesLoading = false;
            const raw = drivesProc.buf.trim();
            drivesProc.buf = "";
            if (exitCode !== 0 || !raw.length) {
                root.detectedDrives = [];
                return;
            }
            try {
                const parsed = JSON.parse(raw.split("\n").pop());
                if (parsed.ok && Array.isArray(parsed.drives)) {
                    root.detectedDrives = parsed.drives;
                    if (root.migrateSource.length === 0 && parsed.drives.length === 1)
                        root.selectSource(parsed.drives[0].path ?? "");
                } else {
                    root.detectedDrives = [];
                }
            } catch (e) {
                root.detectedDrives = [];
            }
        }
    }

    function refreshDrives() {
        if (drivesProc.running)
            return;
        root.drivesLoading = true;
        drivesProc.buf = "";
        drivesProc.command = ["python3", root.migrateScript, "--list-drives"];
        drivesProc.running = true;
    }

    Process {
        id: migrateProc
        property string buf: ""
        stdout: SplitParser { onRead: data => { migrateProc.buf += data + "\n"; } }
        onExited: exitCode => {
            root.migrateBusy = false;
            const raw = migrateProc.buf.trim();
            migrateProc.buf = "";
            if (!raw.length) {
                root.migrateSummary = "";
                root.migrateError = exitCode !== 0
                    ? "Could not read that folder. Check that the drive is plugged in."
                    : "Could not read a result from that folder. Check that the drive is plugged in.";
                return;
            }
            try {
                const parsed = JSON.parse(raw.split("\n").pop());
                if (parsed.ok) {
                    root.migrateError = "";
                    root.migrateSummary = parsed.summary ?? "";
                } else {
                    root.migrateSummary = "";
                    root.migrateError = parsed.error ?? "Could not move files from that folder.";
                }
            } catch (e) {
                root.migrateSummary = "";
                root.migrateError = "Could not move files from that folder.";
            }
        }
    }

    function runMigrate(dryRun) {
        if (root.migrateBusy || migrateProc.running)
            return;
        const src = root.migrateSource.trim();
        if (!src.length) {
            root.migrateError = "Choose a drive or folder first.";
            root.migrateSummary = "";
            return;
        }
        root.migrateBusy = true;
        root.lastWasDryRun = dryRun;
        root.migrateError = "";
        root.migrateSummary = dryRun ? "Checking what can be copied…" : "Moving your files into Tacit…";
        const cmd = ["python3", root.migrateScript, "--source", src, "--json"];
        if (dryRun) cmd.push("--dry-run");
        if (root.migrateBookmarks.trim().length > 0) cmd.push("--bookmarks", root.migrateBookmarks.trim());
        if (root.migratePasswords.trim().length > 0) cmd.push("--passwords", root.migratePasswords.trim());
        migrateProc.buf = "";
        migrateProc.command = cmd;
        migrateProc.running = true;
    }

    function openAgentsSettings() {
        const openSh = FileUtils.trimFileProtocol(Quickshell.shellPath("scripts/settings/open.sh"));
        Quickshell.execDetached(["bash", openSh, "agents"]);
    }

    function openHelp() {
        const binDir = Quickshell.env("TACIT_BIN") || `${Quickshell.env("HOME")}/.local/bin`;
        const devBin = FileUtils.trimFileProtocol(Quickshell.shellPath("bin/tacit-help"));
        const helpQml = FileUtils.trimFileProtocol(Quickshell.shellPath("help.qml"));
        Quickshell.execDetached(["sh", "-c",
            'if [ -x "$1/tacit-help" ]; then exec "$1/tacit-help"; elif [ -x "$2" ]; then exec "$2"; else exec qs -p "$3"; fi',
            "tacit-help", binDir, devBin, helpQml]);
    }

    function folderLabel(path) {
        if (!path || !path.length)
            return "";
        const clean = path.replace(/\/+$/, "");
        const base = clean.split("/").pop();
        return base && base.length > 0 ? base : clean;
    }

    S.MaterialWindow {
        id: canvas
        anchors.fill: parent
        railWidth: 0
        inspectorWidth: 0
        radius: 0

        Flickable {
            id: scroll
            anchors.fill: parent
            anchors.leftMargin: S.DS.sheetInset
            anchors.rightMargin: S.DS.sheetInset
            anchors.bottomMargin: S.DS.sheetInset
            anchors.topMargin: canvas.sheetTop
            contentWidth: width
            contentHeight: mainColumn.implicitHeight + 60
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: mainColumn
                x: Math.max(32, Math.floor((scroll.width - width) / 2))
                y: 28
                width: Math.min(620, scroll.width - 64)
                spacing: 28

                // ── Calm Arena editorial opening header ───────────────────────
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    S.TText {
                        Layout.fillWidth: true
                        text: Translation.tr("Move into Tacit")
                        role: "display"
                        size: 36
                        wght: 380
                        ink: "main"
                        wrapMode: Text.Wrap
                    }

                    S.TText {
                        Layout.fillWidth: true
                        text: Translation.tr("Bring your files, bookmarks, and saved passwords from Windows or a Mac. Existing files in Tacit are never overwritten.")
                        role: "row"
                        size: 14
                        wght: 420
                        ink: "meta"
                        wrapMode: Text.Wrap
                        lineHeight: 1.38
                    }
                }

                // ── Side-by-side Source Choices: USB Drive | Choose a Folder ──
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    S.TText {
                        text: Translation.tr("Choose a source")
                        role: "meta"
                        size: 13
                        wght: 520
                        ink: "meta"
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 14

                        // Left choice: USB drive
                        Item {
                            id: usbCard
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.preferredWidth: 1
                            Layout.minimumHeight: 132
                            implicitHeight: Math.max(132, usbCol.implicitHeight + 28)

                            S.MaterialSurface {
                                anchors.fill: parent
                                radius: S.DS.rGroup
                                role: 1
                                fillColor: root.sourceFromDrive
                                    ? Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.14)
                                    : S.DS.washTray
                                edgeColor: "transparent"
                            }

                            ColumnLayout {
                                id: usbCol
                                anchors.fill: parent
                                anchors.margins: 14
                                spacing: 8

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 24
                                    spacing: 8
                                    S.TGlyph {
                                        text: "usb"
                                        size: 18
                                        ink: root.sourceFromDrive ? "accent" : "sec"
                                    }
                                    S.TText {
                                        Layout.fillWidth: true
                                        text: Translation.tr("USB drive")
                                        role: "section"
                                        size: 14.5
                                        wght: 540
                                        ink: "main"
                                    }
                                }

                                // Detected drives list
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    visible: root.detectedDrives.length > 0
                                    spacing: 6

                                    Repeater {
                                        model: root.detectedDrives
                                        delegate: Item {
                                            id: driveRow
                                            required property var modelData
                                            readonly property bool chosen: root.migrateSource === (modelData.path ?? "")
                                            Layout.fillWidth: true
                                            implicitHeight: driveInner.implicitHeight + 14
                                            opacity: root.migrateBusy ? 0.55 : 1.0

                                            S.MaterialSurface {
                                                anchors.fill: parent
                                                radius: S.DS.rControl
                                                role: 1
                                                fillColor: driveRow.chosen
                                                    ? Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.14)
                                                    : (driveArea.containsMouse ? S.DS.washHover : S.DS.washSubtle)
                                                edgeColor: driveRow.chosen ? S.DS.accent : "transparent"
                                            }
                                            RowLayout {
                                                id: driveInner
                                                anchors.left: parent.left
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                anchors.leftMargin: 10
                                                anchors.rightMargin: 10
                                                spacing: 8

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 1
                                                    S.TText {
                                                        Layout.fillWidth: true
                                                        text: driveRow.modelData.name ?? ""
                                                        role: "row"
                                                        size: 13
                                                        wght: 520
                                                        ink: "main"
                                                        elide: Text.ElideRight
                                                    }
                                                    S.TText {
                                                        Layout.fillWidth: true
                                                        text: (driveRow.modelData.folders && driveRow.modelData.folders.length > 0)
                                                            ? driveRow.modelData.folders.join(" · ")
                                                            : Translation.tr("Removable drive")
                                                        role: "meta"
                                                        size: 12
                                                        ink: "meta"
                                                        elide: Text.ElideRight
                                                    }
                                                }

                                                S.TGlyph {
                                                    visible: driveRow.chosen
                                                    text: "check_circle"
                                                    size: 18
                                                    ink: "accent"
                                                }
                                            }
                                            MouseArea {
                                                id: driveArea
                                                anchors.fill: parent
                                                enabled: !root.migrateBusy
                                                hoverEnabled: true
                                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                onClicked: root.selectSource(driveRow.modelData.path ?? "")
                                            }
                                        }
                                    }
                                }

                                // No drive plugged in
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    visible: root.detectedDrives.length === 0
                                    spacing: 4

                                    S.TText {
                                        Layout.fillWidth: true
                                        text: root.drivesLoading ? Translation.tr("Looking for plugged-in drives…") : Translation.tr("No drive detected")
                                        role: "row"
                                        size: 13
                                        wght: 480
                                        ink: "sec"
                                        wrapMode: Text.Wrap
                                    }
                                    S.TText {
                                        Layout.fillWidth: true
                                        text: Translation.tr("Plug in a USB drive or external disk and it will appear here.")
                                        role: "meta"
                                        size: 12
                                        ink: "meta"
                                        wrapMode: Text.Wrap
                                        lineHeight: 1.3
                                    }
                                    Item { Layout.fillHeight: true }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    S.TButton {
                                        text: root.drivesLoading ? Translation.tr("Checking…") : Translation.tr("Check again")
                                        icon: "refresh"
                                        variant: "subtle"
                                        compact: true
                                        enabled: !root.drivesLoading && !root.migrateBusy
                                        onClicked: root.refreshDrives()
                                    }
                                    Item { Layout.fillWidth: true }
                                }
                            }
                        }

                        // Right choice: Choose a folder
                        Item {
                            id: folderCard
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.preferredWidth: 1
                            Layout.minimumHeight: 132
                            implicitHeight: Math.max(132, folderCol.implicitHeight + 28)

                            S.MaterialSurface {
                                anchors.fill: parent
                                radius: S.DS.rGroup
                                role: 1
                                fillColor: root.sourceFromFolder
                                    ? Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.14)
                                    : S.DS.washTray
                                edgeColor: "transparent"
                            }

                            ColumnLayout {
                                id: folderCol
                                anchors.fill: parent
                                anchors.margins: 14
                                spacing: 8

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 24
                                    spacing: 8
                                    S.TGlyph {
                                        text: "folder_open"
                                        size: 18
                                        ink: root.sourceFromFolder ? "accent" : "sec"
                                    }
                                    S.TText {
                                        Layout.fillWidth: true
                                        text: Translation.tr("Backup folder")
                                        role: "section"
                                        size: 14.5
                                        wght: 540
                                        ink: "main"
                                    }
                                    S.TGlyph {
                                        visible: root.sourceFromFolder
                                        text: "check_circle"
                                        size: 18
                                        ink: "accent"
                                    }
                                }

                                S.TText {
                                    Layout.fillWidth: true
                                    text: root.sourceFromFolder
                                        ? Translation.tr("Selected: %1").arg(root.folderLabel(root.migrateSource))
                                        : Translation.tr("Pick a folder on this computer or a network share.")
                                    role: root.sourceFromFolder ? "row" : "meta"
                                    size: root.sourceFromFolder ? 13 : 12
                                    wght: root.sourceFromFolder ? 500 : 420
                                    ink: root.sourceFromFolder ? "main" : "meta"
                                    wrapMode: Text.Wrap
                                    lineHeight: 1.3
                                }

                                Item { Layout.fillHeight: true }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    S.TButton {
                                        text: root.sourceFromFolder ? Translation.tr("Change folder…") : Translation.tr("Choose folder…")
                                        icon: "folder_open"
                                        variant: root.migrateSource.trim().length === 0 ? "primary" : "subtle"
                                        compact: true
                                        enabled: !root.migrateBusy
                                        onClicked: root.pickSourceFolder()
                                    }
                                    S.TButton {
                                        text: root.showManualPath ? Translation.tr("Hide path") : Translation.tr("Type path")
                                        variant: "word"
                                        compact: true
                                        enabled: !root.migrateBusy
                                        onClicked: root.showManualPath = !root.showManualPath
                                    }
                                }
                            }
                        }
                    }

                    // Optional manual path field (revealed only when "Type path" is toggled)
                    Item {
                        Layout.fillWidth: true
                        visible: root.showManualPath
                        implicitHeight: 40

                        S.MaterialSurface {
                            anchors.fill: parent
                            radius: S.DS.rControl
                            role: 1
                            fillColor: srcInput.activeFocus ? S.DS.washHover : S.DS.washWell
                            edgeColor: srcInput.activeFocus ? Qt.alpha(S.DS.accent, 0.55) : "transparent"
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 8
                            spacing: 8

                            Item {
                                Layout.fillWidth: true
                                Layout.fillHeight: true

                                TextInput {
                                    id: srcInput
                                    renderType: Text.NativeRendering
                                    anchors.fill: parent
                                    verticalAlignment: TextInput.AlignVCenter
                                    font.pixelSize: 13
                                    font.family: Appearance.font.family.main
                                    color: S.DS.inkMain
                                    selectionColor: S.DS.accent
                                    clip: true
                                    enabled: !root.migrateBusy
                                    readOnly: root.migrateBusy
                                    text: root.migrateSource
                                    onTextEdited: {
                                        root.migrateSource = text;
                                        root.migrateError = "";
                                        root.migrateSummary = "";
                                    }
                                    onAccepted: if (text.trim().length > 0 && !root.migrateBusy) root.runMigrate(true)
                                }

                                S.TText {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: srcInput.text.length === 0
                                    text: Translation.tr("Folder path on your drive or backup disk")
                                    role: "meta"
                                    size: 13
                                    ink: "meta"
                                }
                            }

                            S.TButton {
                                text: Translation.tr("Check")
                                variant: "subtle"
                                compact: true
                                enabled: root.migrateSource.trim().length > 0 && !root.migrateBusy
                                onClicked: root.runMigrate(true)
                            }
                        }
                    }

                    // Inline auto-preview summary or error feedback
                    S.TStratumBanner {
                        Layout.fillWidth: true
                        inset: 0
                        shown: root.migrateError.length > 0
                        tone: "risk"
                        text: root.migrateError
                    }

                    Item {
                        Layout.fillWidth: true
                        visible: root.migrateError.length === 0 && root.migrateSummary.length > 0
                        implicitHeight: summaryRow.implicitHeight + 24

                        S.MaterialSurface {
                            anchors.fill: parent
                            radius: S.DS.rCard
                            role: 1
                            fillColor: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.09)
                            edgeColor: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.22)
                        }

                        RowLayout {
                            id: summaryRow
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 14
                            anchors.rightMargin: 12
                            spacing: 10

                            S.TGlyph {
                                text: root.migrateBusy ? "hourglass_top" : (root.lastWasDryRun ? "inventory_2" : "check_circle")
                                size: 18
                                ink: "accent"
                            }

                            S.TText {
                                Layout.fillWidth: true
                                text: root.migrateSummary
                                role: "row"
                                size: 13
                                wght: 470
                                ink: "main"
                                wrapMode: Text.Wrap
                                lineHeight: 1.3
                            }
                        }
                    }
                }

                // ── Borderless collapsible row for browser bookmarks & passwords ──
                ColumnLayout {
                    id: browserCol
                    Layout.fillWidth: true
                    spacing: 12

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 1
                        color: S.DS.hairlineSoft
                    }

                    Item {
                        Layout.fillWidth: true
                        implicitHeight: 38

                        RowLayout {
                            anchors.fill: parent
                            spacing: 10

                            S.TGlyph {
                                text: "public"
                                size: 17
                                ink: "meta"
                            }

                            S.TText {
                                Layout.fillWidth: true
                                text: Translation.tr("Also import browser bookmarks or passwords")
                                role: "row"
                                size: 14
                                wght: 490
                                ink: "main"
                                elide: Text.ElideRight
                            }

                            S.TGlyph {
                                text: root.showBrowserImports ? "expand_less" : "expand_more"
                                size: 19
                                ink: "meta"
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.showBrowserImports = !root.showBrowserImports
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: root.showBrowserImports
                        spacing: 10

                        S.TText {
                            Layout.fillWidth: true
                            text: Translation.tr("Export from Chrome, Safari, or Edge, then choose those files to bring them into Tacit Browser.")
                            role: "meta"
                            size: 13
                            ink: "meta"
                            wrapMode: Text.Wrap
                            lineHeight: 1.3
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Item {
                                Layout.fillWidth: true
                                implicitHeight: 36
                                S.MaterialSurface {
                                    anchors.fill: parent
                                    radius: S.DS.rControl
                                    role: 1
                                    fillColor: bmInput.activeFocus ? S.DS.washHover : S.DS.washSubtle
                                    edgeColor: bmInput.activeFocus ? S.DS.accent : S.DS.hairlineSoft
                                }
                                TextInput {
                                    id: bmInput
                                    renderType: Text.NativeRendering
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    verticalAlignment: TextInput.AlignVCenter
                                    font.pixelSize: 13
                                    font.family: Appearance.font.family.main
                                    color: S.DS.inkMain
                                    selectionColor: S.DS.accent
                                    clip: true
                                    enabled: !root.migrateBusy
                                    readOnly: root.migrateBusy
                                    text: root.migrateBookmarks
                                    onTextEdited: root.migrateBookmarks = text
                                }
                                S.TText {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: bmInput.text.length === 0
                                    text: Translation.tr("Exported bookmarks file")
                                    role: "meta"
                                    size: 13
                                    ink: "meta"
                                }
                            }

                            S.TButton {
                                text: Translation.tr("Choose…")
                                variant: "subtle"
                                compact: true
                                enabled: !root.migrateBusy
                                onClicked: root.pickImportFile("bookmarks", "Choose your exported bookmarks file")
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Item {
                                Layout.fillWidth: true
                                implicitHeight: 36
                                S.MaterialSurface {
                                    anchors.fill: parent
                                    radius: S.DS.rControl
                                    role: 1
                                    fillColor: pwInput.activeFocus ? S.DS.washHover : S.DS.washSubtle
                                    edgeColor: pwInput.activeFocus ? S.DS.accent : S.DS.hairlineSoft
                                }
                                TextInput {
                                    id: pwInput
                                    renderType: Text.NativeRendering
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    verticalAlignment: TextInput.AlignVCenter
                                    font.pixelSize: 13
                                    font.family: Appearance.font.family.main
                                    color: S.DS.inkMain
                                    selectionColor: S.DS.accent
                                    clip: true
                                    enabled: !root.migrateBusy
                                    readOnly: root.migrateBusy
                                    text: root.migratePasswords
                                    onTextEdited: root.migratePasswords = text
                                }
                                S.TText {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: pwInput.text.length === 0
                                    text: Translation.tr("Exported passwords file")
                                    role: "meta"
                                    size: 13
                                    ink: "meta"
                                }
                            }

                            S.TButton {
                                text: Translation.tr("Choose…")
                                variant: "subtle"
                                compact: true
                                enabled: !root.migrateBusy
                                onClicked: root.pickImportFile("passwords", "Choose your exported passwords file")
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 1
                        color: S.DS.hairlineSoft
                    }
                }

                // ── Single clear primary CTA ──────────────────────────────────
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 14
                    readonly property bool ready: root.migrateSource.trim().length > 0 && !root.migrateBusy

                    S.TButton {
                        text: root.migrateBusy ? Translation.tr("Working…") : Translation.tr("Move files into Tacit")
                        variant: "primary"
                        enabled: parent.ready
                        onClicked: root.runMigrate(false)
                    }

                    S.TText {
                        Layout.fillWidth: true
                        text: Translation.tr("Copies Documents, Pictures, Music, Downloads, and Desktop.")
                        role: "meta"
                        size: 12.5
                        ink: "faint"
                        wrapMode: Text.Wrap
                    }
                }

                // ── Calm "Or start fresh" footer ──────────────────────────────
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 8
                    spacing: 10

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 1
                        color: S.DS.hairlineSoft
                    }

                    S.TText {
                        text: Translation.tr("Or start fresh")
                        role: "meta"
                        size: 12
                        wght: 520
                        ink: "faint"
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        S.TButton {
                            Layout.leftMargin: -10
                            text: Translation.tr("Set up an AI agent")
                            icon: "diamond"
                            variant: "word"
                            onClicked: root.openAgentsSettings()
                        }

                        S.TButton {
                            text: Translation.tr("Open Tacit Help")
                            icon: "help"
                            variant: "word"
                            onClicked: root.openHelp()
                        }

                        Item { Layout.fillWidth: true }

                        S.TButton {
                            Layout.rightMargin: -14
                            text: Translation.tr("Skip for now")
                            variant: "word"
                            onClicked: root.close()
                        }
                    }
                }
            }
        }
    }
}

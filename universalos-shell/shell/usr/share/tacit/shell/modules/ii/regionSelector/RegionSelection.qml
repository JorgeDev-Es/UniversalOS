pragma ComponentBehavior: Bound
import qs.modules.common
import qs.modules.common.utils
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.stratum as S
import qs.modules.tacit.capture
import qs.services
import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// factory-allow: eager-hidden-panelwindow — instantiated by RegionSelector Loader; waits for temp screenshot capture before showing
PanelWindow {
    id: root
    visible: false
    color: "transparent"
    WlrLayershell.namespace: "quickshell:regionSelector"
    WlrLayershell.layer: WlrLayer.Overlay
    // a recording's frame (Post) takes no keys: the person goes on typing in what is being recorded
    WlrLayershell.keyboardFocus: root.phase === RegionSelection.Phase.Post ? WlrKeyboardFocus.None : WlrKeyboardFocus.Exclusive
    exclusionMode: ExclusionMode.Ignore
    anchors {
        left: true
        right: true
        top: true
        bottom: true
    }

    // Modes
    enum SnipAction { Copy, Edit, Search, CharRecognition, Record, RecordWithSound, Claude, Lasso }
    enum SelectionMode { RectCorners, Circle }
    enum Phase { Select, Post }
    property var action: RegionSelection.SnipAction.Copy
    property var selectionMode: RegionSelection.SelectionMode.RectCorners
    property var phase: RegionSelection.Phase.Select
    // recording (the notch's choice, IslandController): a window only, the window under the hand lit with "Record
    // <App>"; else an area, held after the drag with its size and Cancel · Record until one is pressed
    property bool recordWindow: false
    property bool recordReady: false
    signal dismiss()

    // Styles (Stratum Arena darkroom scrim + Ceramic Alabaster precision selection grammar)
    property string screenshotDir: Directories.screenshotTemp
    property color overlayColor: Qt.rgba(0.03, 0.03, 0.04, 0.46)
    property color selectionBorderColor: S.DS.accent
    property color windowBorderColor: S.DS.accent
    property color quietBorderColor: Qt.rgba(S.DS.inkMain.r, S.DS.inkMain.g, S.DS.inkMain.b, 0.22)
    property color imageBorderColor: S.DS.inkSec
    property color stripGround: S.DS.panelGround
    property real targetRegionOpacity: Config.options.regionSelector.targetRegions.opacity
    property bool contentRegionOpacity: Config.options.regionSelector.targetRegions.contentRegionOpacity

    // Vars for indicators
    readonly property var windows: [...HyprlandData.windowList].sort((a, b) => {
        // Sort floating=true windows before others
        if (a.floating === b.floating) return 0;
        return a.floating ? -1 : 1;
    })
    readonly property var layers: HyprlandData.layers
    readonly property real falsePositivePreventionRatio: 0.5

    // Screen & interaction vars
    readonly property var monitor: WM.monitorFor(screen)
    readonly property var monitorGeometry: WM.monitorGeometry(screen)
    readonly property real monitorScale: monitorGeometry.scale
    readonly property real monitorOffsetX: monitorGeometry.x
    readonly property real monitorOffsetY: monitorGeometry.y
    property int activeWorkspaceId: WM.activeWorkspaceForMonitor(root.monitor?.name)?.id ?? 0
    // Unique per selection: an OCR or search capture reads its file for seconds after the
    // selector is gone, so the next capture must not write over it.
    readonly property string screenshotNonce: `${Date.now()}`
    property string screenshotPath: `${root.screenshotDir}/image-${screen.name}-${root.screenshotNonce}`
    property real dragStartX: 0
    property real dragStartY: 0
    property real draggingX: 0
    property real draggingY: 0
    property real dragDiffX: 0
    property real dragDiffY: 0
    property bool draggedAway: Math.hypot(dragDiffX, dragDiffY) >= 6
    property bool dragging: false
    property list<point> points: []
    property var mouseButton: null
    property var imageRegions: []
    readonly property var windowsHere: root.windows.filter(w => w.workspace.id === root.activeWorkspaceId)
    readonly property list<var> windowRegions: (root.enableLayerRegions //
        ? RegionFunctions.filterWindowRegionsByLayers(root.windowsHere, root.layerRegions)
        : root.windowsHere
    ).map(window => {
        return {
            at: [window.at[0] - root.monitorOffsetX, window.at[1] - root.monitorOffsetY],
            size: [window.size[0], window.size[1]],
            class: window.class,
            title: window.title,
        }
    })
    // Layer surfaces whose box says nothing about what they paint: the island's surface spans the
    // top third of the screen, the frame and the corners hug the edges. Left in, they outline empty
    // space and, through filterWindowRegionsByLayers, delete every window underneath.
    readonly property list<string> ignoredLayerNamespaces: [":bar", ":verticalBar", ":dock", //
        ":island", ":screenframe", ":screenCorners", ":regionSelector"]
    readonly property list<var> layerRegions: {
        const layersOfThisMonitor = root.layers[root.monitor?.name]
        const topLayers = layersOfThisMonitor?.levels["2"]
        if (!topLayers) return [];
        const nonBarTopLayers = topLayers
            .filter(layer => layer.namespace !== "quickshell" // The shell's 1x1 anchor surface
                && !root.ignoredLayerNamespaces.some(namespace => layer.namespace.includes(namespace)))
            .map(layer => {
            return {
                at: [layer.x, layer.y],
                size: [layer.w, layer.h],
                namespace: layer.namespace,
            }
        })
        const offsetAdjustedLayers = nonBarTopLayers.map(layer => {
            return {
                at: [layer.at[0] - root.monitorOffsetX, layer.at[1] - root.monitorOffsetY],
                size: layer.size,
                namespace: layer.namespace,
            }
        });
        return offsetAdjustedLayers;
    }

    // Config
    property bool isCircleSelection: (root.selectionMode === RegionSelection.SelectionMode.Circle)
    property bool enableWindowRegions: (Config.options.regionSelector.targetRegions.windows || root.recordWindow) && !isCircleSelection
    property bool enableLayerRegions: Config.options.regionSelector.targetRegions.layers && !isCircleSelection && !root.isRecording
    property bool enableContentRegions: Config.options.regionSelector.targetRegions.content && !root.isRecording

    // Target
    property real targetedRegionX: -1
    property real targetedRegionY: -1
    property real targetedRegionWidth: 0
    property real targetedRegionHeight: 0
    function targetedRegionValid() {
        return (root.targetedRegionX >= 0 && root.targetedRegionY >= 0)
    }
    // exact: the target's own box, for a recording, which has no borders to cut off
    function setRegionToTargeted(exact) {
        const padding = exact ? 0 : Config.options.regionSelector.targetRegions.selectionPadding; // Make borders not cut off n stuff
        root.regionX = root.targetedRegionX - padding;
        root.regionY = root.targetedRegionY - padding;
        root.regionWidth = root.targetedRegionWidth + padding * 2;
        root.regionHeight = root.targetedRegionHeight + padding * 2;
    }

    function regionAt(regions, x, y) {
        return regions.find(region => {
            return region.at[0] <= x && x <= region.at[0] + region.size[0] && region.at[1] <= y && y <= region.at[1] + region.size[1];
        });
    }

    // Each kind is only consulted when its outlines are drawn, or a click would snap to a
    // rectangle the user was never shown.
    function updateTargetedRegion(x, y) {
        // Image regions
        const clickedRegion = root.enableContentRegions ? root.regionAt(root.imageRegions, x, y) : undefined;
        if (clickedRegion) {
            root.targetedRegionX = clickedRegion.at[0];
            root.targetedRegionY = clickedRegion.at[1];
            root.targetedRegionWidth = clickedRegion.size[0];
            root.targetedRegionHeight = clickedRegion.size[1];
            return;
        }

        // Layer regions
        const clickedLayer = root.enableLayerRegions ? root.regionAt(root.layerRegions, x, y) : undefined;
        if (clickedLayer) {
            root.targetedRegionX = clickedLayer.at[0];
            root.targetedRegionY = clickedLayer.at[1];
            root.targetedRegionWidth = clickedLayer.size[0];
            root.targetedRegionHeight = clickedLayer.size[1];
            return;
        }

        // Window regions
        const clickedWindow = root.enableWindowRegions ? root.regionAt(root.windowRegions, x, y) : undefined;
        if (clickedWindow) {
            root.targetedRegionX = clickedWindow.at[0];
            root.targetedRegionY = clickedWindow.at[1];
            root.targetedRegionWidth = clickedWindow.size[0];
            root.targetedRegionHeight = clickedWindow.size[1];
            return;
        }

        root.targetedRegionX = -1;
        root.targetedRegionY = -1;
        root.targetedRegionWidth = 0;
        root.targetedRegionHeight = 0;
    }

    property real regionWidth: Math.abs(draggingX - dragStartX)
    property real regionHeight: Math.abs(draggingY - dragStartY)
    property real regionX: Math.min(dragStartX, draggingX)
    property real regionY: Math.min(dragStartY, draggingY)

    // What the notch strip says: a whole phrase for each way of drawing, as a translation needs.
    readonly property string stripGlyph: switch (root.action) {
    case RegionSelection.SnipAction.Copy:
    case RegionSelection.SnipAction.Edit:
        return "content_cut";
    case RegionSelection.SnipAction.Search:
        return "image_search";
    case RegionSelection.SnipAction.CharRecognition:
        return "document_scanner";
    case RegionSelection.SnipAction.Record:
    case RegionSelection.SnipAction.RecordWithSound:
        return "videocam";
    case RegionSelection.SnipAction.Claude:
        return "chat";
    case RegionSelection.SnipAction.Lasso:
        return "crop_free";
    default:
        return "";
    }
    readonly property string stripHint: switch (root.action) {
    case RegionSelection.SnipAction.Copy:
    case RegionSelection.SnipAction.Edit:
        return root.isCircleSelection ? Translation.tr("Draw to copy, right-draw to annotate") : Translation.tr("Drag to copy, right-drag to annotate");
    case RegionSelection.SnipAction.Search:
        return root.isCircleSelection ? Translation.tr("Draw to search with Google Lens") : Translation.tr("Drag to search with Google Lens");
    case RegionSelection.SnipAction.CharRecognition:
        return root.isCircleSelection ? Translation.tr("Draw over text to copy it") : Translation.tr("Drag over text to copy it");
    case RegionSelection.SnipAction.Record:
        return root.isCircleSelection ? Translation.tr("Draw to record this region") : Translation.tr("Drag to record this region");
    case RegionSelection.SnipAction.RecordWithSound:
        return root.isCircleSelection ? Translation.tr("Draw to record this region, with sound") : Translation.tr("Drag to record this region, with sound");
    case RegionSelection.SnipAction.Claude:
        return root.isCircleSelection ? Translation.tr("Draw to ask Claude about it") : Translation.tr("Drag to ask Claude about it");
    case RegionSelection.SnipAction.Lasso:
        return root.isCircleSelection
            ? Translation.tr("Point at screen · Draw to capture an area for Assistant")
            : Translation.tr("Point at screen · Drag to capture an area for Assistant");
    default:
        return "";
    }
    readonly property string stripRelease: switch (root.action) {
    case RegionSelection.SnipAction.Copy:
    case RegionSelection.SnipAction.Edit:
        return root.mouseButton === Qt.RightButton ? Translation.tr("Release to annotate") : Translation.tr("Release to copy");
    case RegionSelection.SnipAction.Search:
        return Translation.tr("Release to search");
    case RegionSelection.SnipAction.CharRecognition:
        return Translation.tr("Release to copy the text");
    case RegionSelection.SnipAction.Record:
    case RegionSelection.SnipAction.RecordWithSound:
        return Translation.tr("Release to start recording");
    case RegionSelection.SnipAction.Claude:
        return Translation.tr("Release to ask Claude");
    case RegionSelection.SnipAction.Lasso:
        return Translation.tr("Release to attach");
    default:
        return "";
    }
    // A drag's box; a bare press shows the box it would snap to. A circle has no box until release.
    readonly property string stripSize: {
        if (root.isCircleSelection) return "";
        const sized = root.draggedAway ? [root.regionWidth, root.regionHeight]
            : (root.targetedRegionValid() ? [root.targetedRegionWidth, root.targetedRegionHeight] : null);
        return sized ? `${Math.round(sized[0])} × ${Math.round(sized[1])}` : "";
    }
    // The dim's hole: the selection while one is drawn, else the window or region the pointer is over.
    readonly property rect litRect: {
        if (root.isCircleSelection) return Qt.rect(0, 0, 0, 0);
        if (root.phase === RegionSelection.Phase.Post || root.draggedAway || root.recordReady)
            return Qt.rect(root.regionX, root.regionY, root.regionWidth, root.regionHeight);
        if (root.targetedRegionValid())
            return Qt.rect(root.targetedRegionX, root.targetedRegionY, root.targetedRegionWidth, root.targetedRegionHeight);
        return Qt.rect(0, 0, 0, 0);
    }

    // Screenshot stuff
    TempScreenshotProcess {
        id: screenshotProc
        uncompressed: true
        running: true
        screen: root.screen
        screenshotDir: root.screenshotDir
        screenshotPath: root.screenshotPath
        onExited: (exitCode, exitStatus) => {
            if (root.enableContentRegions) imageDetectionProcess.running = true;
            root.preparationDone = !checkRecordingProc.running;
        }
    }
    property bool isRecording: root.action === RegionSelection.SnipAction.Record || root.action === RegionSelection.SnipAction.RecordWithSound
    property bool recordingShouldStop: false
    Process {
        id: checkRecordingProc
        running: isRecording
        command: ["pidof", "wf-recorder"]
        onExited: (exitCode, exitStatus) => {
            root.preparationDone = !screenshotProc.running
            root.recordingShouldStop = (exitCode === 0);
        }
    }
    // Only the crop commands read the capture and remove it afterwards. Every other capture -
    // the other monitors', a cancelled selection's, a recording's - is ours to drop, or each
    // selection leaves a full-resolution shot of every monitor behind in /tmp.
    property bool tempCaptureConsumed: false
    Component.onDestruction: {
        if (!root.tempCaptureConsumed) Quickshell.execDetached(["rm", "-f", root.screenshotPath]);
    }

    property bool preparationDone: false
    onPreparationDoneChanged: {
        if (!preparationDone) return;
        if (root.isRecording && root.recordingShouldStop) {
            Quickshell.execDetached([Directories.recordScriptPath]);
            root.dismiss();
            return;
        }
        root.visible = true;
    }

    // record.sh exits without setting enable when the folder cannot be made or the state cannot be written;
    // without this every selector would stay up
    Timer {
        id: recordStartWatch
        interval: 3000
        onTriggered: if (!Persistent.states.record.enable) root.dismiss()
    }

    Connections {
        target: Persistent.states.record
        function onEnableChanged() {
            if (!Persistent.states.record.enable && root.isRecording) {
                root.dismiss();
            } else if (Persistent.states.record.enable && root.phase === RegionSelection.Phase.Select) {
                // another screen's selection is being recorded: this one's frozen picture goes
                root.visible = false;
            }
        }
    }

    Process {
        id: imageDetectionProcess
        command: ["bash", "-c", `${Directories.scriptPath}/images/find-regions-venv.sh ` 
            + `--hyprctl ` 
            + `--image '${StringUtils.shellSingleQuoteEscape(root.screenshotPath)}' ` 
            + `--max-width ${Math.round(root.screen.width * root.monitorScale * root.falsePositivePreventionRatio)} ` 
            + `--max-height ${Math.round(root.screen.height * root.monitorScale * root.falsePositivePreventionRatio)} `]
        stdout: StdioCollector {
            id: imageDimensionCollector
            onStreamFinished: {
                // The script measures the grim capture, so its boxes are in device pixels while
                // everything drawn here is logical. A finder that failed (OpenCV without its contrib part, as
                // installs had until 2026-10-29) prints no list: no picture regions then, the rest works.
                let found = [];
                try { found = JSON.parse(imageDimensionCollector.text); } catch (e) { return; }
                const detected = found.map(region => {
                    return {
                        at: [region.at[0] / root.monitorScale, region.at[1] / root.monitorScale],
                        size: [region.size[0] / root.monitorScale, region.size[1] / root.monitorScale],
                    }
                });
                root.imageRegions = RegionFunctions.filterImageRegions(
                    detected,
                    root.windowRegions
                );
            }
        }
    }

    function getScreenshotAction() {
        switch(root.action) {
            case RegionSelection.SnipAction.Copy:
                return ScreenshotAction.Action.Copy;
            case RegionSelection.SnipAction.Edit:
                return ScreenshotAction.Action.Edit;
            case RegionSelection.SnipAction.Search:
                return ScreenshotAction.Action.Search;
            case RegionSelection.SnipAction.CharRecognition:
                return ScreenshotAction.Action.CharRecognition;
            case RegionSelection.SnipAction.Record:
                return ScreenshotAction.Action.Record;
            case RegionSelection.SnipAction.RecordWithSound:
                return ScreenshotAction.Action.RecordWithSound;
            case RegionSelection.SnipAction.Claude:
                return ScreenshotAction.Action.Claude;
            default:
                console.warn("[Region Selector] Unknown snip action, skipping snip.");
                root.dismiss();
                return;
        }
    }

    // A recording's area: the drag's box follows the hand again after a click snapped it to a window
    function followDrag() {
        root.regionWidth = Qt.binding(() => Math.abs(root.draggingX - root.dragStartX));
        root.regionHeight = Qt.binding(() => Math.abs(root.draggingY - root.dragStartY));
        root.regionX = Qt.binding(() => Math.min(root.dragStartX, root.draggingX));
        root.regionY = Qt.binding(() => Math.min(root.dragStartY, root.draggingY));
    }
    function recordReleased() {
        root.dragging = false;
        const click = Math.hypot(root.draggingX - root.dragStartX, root.draggingY - root.dragStartY) < 6;
        if (click) {
            if (!root.targetedRegionValid())
                return;
            if (root.recordWindow) {
                root.recordTargeted();
                return;
            }
            root.setRegionToTargeted(true);
        }
        root.recordReady = root.regionWidth > 20 && root.regionHeight > 20;
    }
    // a window as it is, without the padding a screenshot gets
    function recordTargeted() {
        root.regionX = root.targetedRegionX;
        root.regionY = root.targetedRegionY;
        root.regionWidth = root.targetedRegionWidth;
        root.regionHeight = root.targetedRegionHeight;
        root.record();
    }
    // Starts it: wf-recorder takes the box in the layout's logical coordinates, and an even size (yuv420p)
    function record() {
        const x = Math.max(0, Math.min(root.regionX, root.screen.width - 2));
        const y = Math.max(0, Math.min(root.regionY, root.screen.height - 2));
        const w = Math.floor(Math.min(root.regionWidth, root.screen.width - x) / 2) * 2;
        const h = Math.floor(Math.min(root.regionHeight, root.screen.height - y) / 2) * 2;
        root.regionX = x;
        root.regionY = y;
        root.regionWidth = w;
        root.regionHeight = h;
        IslandController.startRecording(["--region", `${Math.round(root.monitorOffsetX + x)},${Math.round(root.monitorOffsetY + y)} ${w}x${h}`]);
        root.recordReady = false;
        recordStartWatch.restart();
        root.phase = RegionSelection.Phase.Post;
        root.selectionMode = RegionSelection.SelectionMode.RectCorners;
    }

    // Point at screen (INV-13): crop locally, mask private windows & secrets before attach,
    // and hand the masked image to Assistant Composer without auto-sending.
    function capturePointAtScreen() {
        const rx = Math.round(root.regionX * root.monitorScale);
        const ry = Math.round(root.regionY * root.monitorScale);
        const rw = Math.round(root.regionWidth * root.monitorScale);
        const rh = Math.round(root.regionHeight * root.monitorScale);
        if (rw <= 0 || rh <= 0) {
            root.dismiss();
            return;
        }
        const windowsPayload = (root.windowsHere ?? []).map(w => ({
            "class": String(w.class ?? ""),
            "title": String(w.title ?? ""),
            "at": [
                Math.round(((w.at?.[0] ?? 0) - root.monitorOffsetX) * root.monitorScale),
                Math.round(((w.at?.[1] ?? 0) - root.monitorOffsetY) * root.monitorScale)
            ],
            "size": [
                Math.round((w.size?.[0] ?? 0) * root.monitorScale),
                Math.round((w.size?.[1] ?? 0) * root.monitorScale)
            ],
            "workspace_id": Number(w.workspace?.id ?? root.activeWorkspaceId ?? 0)
        }));
        const cfg = {
            "screenshot_path": root.screenshotPath,
            "out_dir": Directories.agentHostRegion,
            "crop": [rx, ry, rw, rh],
            "monitor": String(root.monitor?.name ?? root.screen?.name ?? ""),
            "workspace_id": Number(root.activeWorkspaceId ?? 0),
            "windows": windowsPayload,
            "sock_path": `${Quickshell.env("XDG_RUNTIME_DIR")}/agent-host.sock`,
            "app_runner": Claude.appRunner,
            "qs_path": Quickshell.shellPath("")
        };
        const pyHelper = [
            "import json, os, socket, subprocess, sys, time",
            "cfg = json.loads(sys.argv[1])",
            "os.umask(0o077)",
            "out_dir = cfg['out_dir']",
            "os.makedirs(out_dir, mode=0o700, exist_ok=True)",
            "now = time.time()",
            "for name in os.listdir(out_dir):",
            "    p = os.path.join(out_dir, name)",
            "    try:",
            "        if os.path.isfile(p) and now - os.path.getmtime(p) > 86400: os.unlink(p)",
            "    except OSError: pass",
            "stamp = f'{int(now * 1000)}-{os.getpid()}'",
            "raw_crop = os.path.join(out_dir, f'.raw-capture-{stamp}.png')",
            "masked_out = os.path.join(out_dir, f'point-{stamp}.png')",
            "rx, ry, rw, rh = [int(v) for v in cfg['crop']]",
            "def note(icon, msg):",
            "    subprocess.run(['qs', '-p', cfg['qs_path'], 'ipc', 'call', 'island', 'note', icon, msg], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)",
            "try:",
            "    r = subprocess.run(['magick', cfg['screenshot_path'], '-crop', f'{rw}x{rh}+{rx}+{ry}', '+repage', raw_crop], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)",
            "    try: os.unlink(cfg['screenshot_path'])",
            "    except OSError: pass",
            "    if r.returncode != 0 or not os.path.isfile(raw_crop):",
            "        note('error', \"Couldn't capture area safely\")",
            "        sys.exit(1)",
            "    sock_path = os.environ.get('AGENT_HOST_SOCK') or cfg['sock_path']",
            "    res = None",
            "    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)",
            "    s.settimeout(20.0)",
            "    try:",
            "        s.connect(sock_path)",
            "        f = s.makefile('rw', encoding='utf-8')",
            "        f.readline()",
            "        req = {'op': 'lasso_scrub_capture', 'tag': 'point-at-screen', 'image_path': raw_crop, 'output_path': masked_out, 'monitor': cfg['monitor'], 'workspace_id': cfg['workspace_id'], 'crop': [rx, ry, rw, rh], 'windows': cfg['windows']}",
            "        f.write(json.dumps(req) + '\\n')",
            "        f.flush()",
            "        deadline = time.monotonic() + 20.0",
            "        while time.monotonic() < deadline:",
            "            s.settimeout(max(0.2, deadline - time.monotonic()))",
            "            line = f.readline()",
            "            if not line: break",
            "            msg = json.loads(line)",
            "            if msg.get('tag') == 'point-at-screen' or msg.get('ev') == 'lasso_capture_ready':",
            "                res = msg",
            "                break",
            "    except Exception:",
            "        res = None",
            "    finally:",
            "        s.close()",
            "    if not res or not res.get('ok'):",
            "        note('error', \"Couldn't capture area safely\")",
            "        sys.exit(1)",
            "    png_path = str(res.get('png_path') or masked_out)",
            "    if not os.path.isfile(png_path):",
            "        note('error', \"Couldn't capture area safely\")",
            "        sys.exit(1)",
            "    mw = int(res.get('masked_window_count') or 0)",
            "    sc = int(res.get('scrubbed_secret_count') or 0)",
            "    if mw == 1:",
            "        note('visibility_off', 'Hid 1 private window')",
            "    elif mw > 1:",
            "        note('visibility_off', f'Hid {mw} private windows')",
            "    elif sc == 1:",
            "        note('visibility_off', 'Hid 1 private detail')",
            "    elif sc > 1:",
            "        note('visibility_off', f'Hid {sc} private details')",
            "    runner = cfg['app_runner']",
            "    if os.path.isfile(runner) and os.access(runner, os.X_OK):",
            "        subprocess.run([runner, 'ensure', 'praxis'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)",
            "        subprocess.run([runner, 'call', 'praxis', 'assistantAttach', json.dumps([png_path]), ''], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)",
            "        subprocess.run([runner, 'focus', 'praxis'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)",
            "finally:",
            "    try: os.unlink(raw_crop)",
            "    except OSError: pass"
        ].join("\n");
        root.tempCaptureConsumed = true;
        Quickshell.execDetached(["python3", "-I", "-c", pyHelper, JSON.stringify(cfg)]);
        root.dismiss();
    }

    // Execution after selection
    function snip() {
        // A click that snapped to no region at all: there is nothing to crop (a 0 in an
        // ImageMagick -crop geometry means "the rest of the image", not "nothing"), and the
        // overlay stays up so a slip costs a click instead of the whole capture. Escape and the
        // Cancel button still close it.
        if (root.regionWidth <= 0 || root.regionHeight <= 0) {
            root.dragging = false;
            root.points = [];
            root.dragDiffX = 0;
            root.dragDiffY = 0;
            return;
        }

        // Clamp region to screen bounds
        root.regionX = Math.max(0, Math.min(root.regionX, root.screen.width - root.regionWidth));
        root.regionY = Math.max(0, Math.min(root.regionY, root.screen.height - root.regionHeight));
        root.regionWidth = Math.max(0, Math.min(root.regionWidth, root.screen.width - root.regionX));
        root.regionHeight = Math.max(0, Math.min(root.regionHeight, root.screen.height - root.regionY));

        // Masked Point at screen capture (INV-13) runs locally before attaching to Assistant Composer
        switch (root.action) {
        case RegionSelection.SnipAction.Lasso:
            root.capturePointAtScreen();
            return;
        default:
            break;
        }

        // Adjust action
        if (root.action === RegionSelection.SnipAction.Copy || root.action === RegionSelection.SnipAction.Edit) {
            root.action = root.mouseButton === Qt.RightButton ? RegionSelection.SnipAction.Edit : RegionSelection.SnipAction.Copy;
        }
        
        const screenshotDir = Config.options.screenSnip.savePath !== "" ? //
            Config.options.screenSnip.savePath : "";
        var screenshotAction = root.getScreenshotAction();
        const command = ScreenshotAction.getCommand(
            root.regionX * root.monitorScale, //
            root.regionY * root.monitorScale, //
            root.regionWidth * root.monitorScale,// 
            root.regionHeight * root.monitorScale, //
            root.screenshotPath, //
            screenshotAction, //
            screenshotDir
        )
        if (!command) {
            root.dismiss();
            return;
        }
        root.tempCaptureConsumed = !root.isRecording;
        Quickshell.execDetached(command);
        if (root.action == RegionSelection.SnipAction.Record || root.action == RegionSelection.SnipAction.RecordWithSound) {
            root.phase = RegionSelection.Phase.Post
            root.selectionMode = RegionSelection.SelectionMode.RectCorners
        } else {
            root.dismiss();
        }
    }

    // Only clickable in Selection phase
    mask: Region {
        item: switch(root.phase) {
            case RegionSelection.Phase.Select: return mouseArea;
            case RegionSelection.Phase.Post: return null;
        }
    }

    ScreencopyView { // For freezing
        anchors.fill: parent
        live: false
        captureSource: root.screen
        visible: root.phase === RegionSelection.Phase.Select

        focus: root.visible
        Keys.onPressed: (event) => { // Esc to close
            if (event.key === Qt.Key_Escape) {
                Qt.callLater(root.dismiss);
            } else if (root.recordReady && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
                root.record();
            }
        }
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        cursorShape: Qt.CrossCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        hoverEnabled: true

        // Controls
        onPressed: (mouse) => {
            root.dragDiffX = 0;
            root.dragDiffY = 0;
            if (root.isRecording) {
                root.recordReady = false;
                if (root.recordWindow) {
                    // a click picks a window; nothing is drawn
                    root.dragStartX = root.draggingX = mouse.x;
                    root.dragStartY = root.draggingY = mouse.y;
                    return;
                }
                root.followDrag();
            }
            root.dragStartX = mouse.x;
            root.dragStartY = mouse.y;
            root.draggingX = mouse.x;
            root.draggingY = mouse.y;
            root.dragging = true;
            root.mouseButton = mouse.button;
        }
        onReleased: (mouse) => {
            if (root.isRecording) {
                root.recordReleased();
                return;
            }
            // Detect if it was a click (< 6px jitter) -> Try to select targeted region
            if (Math.hypot(root.draggingX - root.dragStartX, root.draggingY - root.dragStartY) < 6) {
                if (root.targetedRegionValid()) {
                    root.setRegionToTargeted();
                } else {
                    root.dragging = false;
                    root.draggingX = root.dragStartX;
                    root.draggingY = root.dragStartY;
                    root.points = [];
                    root.dragDiffX = 0;
                    root.dragDiffY = 0;
                    return;
                }
            }
            // Circle dragging?
            else if (root.selectionMode === RegionSelection.SelectionMode.Circle) {
                const padding = Config.options.regionSelector.circle.padding + Config.options.regionSelector.circle.strokeWidth / 2;
                const dragPoints = (root.points.length > 0) ? root.points : [{ x: mouseArea.mouseX, y: mouseArea.mouseY }];
                const maxX = Math.max(...dragPoints.map(p => p.x));
                const minX = Math.min(...dragPoints.map(p => p.x));
                const maxY = Math.max(...dragPoints.map(p => p.y));
                const minY = Math.min(...dragPoints.map(p => p.y));
                root.regionX = minX - padding;
                root.regionY = minY - padding;
                root.regionWidth = maxX - minX + padding * 2;
                root.regionHeight = maxY - minY + padding * 2;
            }
            root.snip();
        }
        onPositionChanged: (mouse) => {
            root.updateTargetedRegion(mouse.x, mouse.y);
            if (!root.dragging) return;
            root.draggingX = mouse.x;
            root.draggingY = mouse.y;
            root.dragDiffX = mouse.x - root.dragStartX;
            root.dragDiffY = mouse.y - root.dragStartY;
            root.points.push({ x: mouse.x, y: mouse.y });
        }
        
        Loader {
            z: 2
            anchors.fill: parent
            active: root.selectionMode === RegionSelection.SelectionMode.RectCorners
            sourceComponent: RectCornersSelectionDetails {
                regionX: root.regionX
                regionY: root.regionY
                regionWidth: root.regionWidth
                regionHeight: root.regionHeight
                mouseX: mouseArea.mouseX
                mouseY: mouseArea.mouseY
                topClipY: strip.visible ? (strip.y + strip.height) : 0
                showAimLines: Config.options.regionSelector.rect.showAimLines && !root.isRecording
                color: root.selectionBorderColor
                overlayColor: root.overlayColor
                lit: root.litRect
                litRadius: (root.draggedAway || root.phase === RegionSelection.Phase.Post) ? 0 : Appearance.rounding.windowRounding
                animateLit: !root.draggedAway
                breathingBorderOnly: root.phase === RegionSelection.Phase.Post
            }
        }

        Loader {
            z: 2
            anchors.fill: parent
            active: root.selectionMode === RegionSelection.SelectionMode.Circle
            sourceComponent: CircleSelectionDetails {
                color: root.selectionBorderColor
                overlayColor: root.overlayColor
                points: root.points
            }
        }

        // Window regions
        Repeater {
            model: ScriptModel {
                values: {
                    if (root.phase === RegionSelection.Phase.Select && root.enableWindowRegions && !root.recordReady) {
                        return root.windowRegions
                    } else {
                        return []
                    }
                }
            }
            delegate: TargetRegion {
                z: 2
                required property var modelData
                clientDimensions: modelData
                showIcon: true
                targeted: !root.draggedAway && //
                    (root.targetedRegionX === modelData.at[0]  //
                    && root.targetedRegionY === modelData.at[1] //
                    && root.targetedRegionWidth === modelData.size[0] //
                    && root.targetedRegionHeight === modelData.size[1])

                opacity: root.draggedAway ? 0 : root.targetRegionOpacity
                borderColor: targeted ? root.windowBorderColor : root.quietBorderColor
                text: `${modelData.class}`
                radius: Appearance.rounding.windowRounding
            }
        }

        // Layer regions
        Repeater {
            model: ScriptModel {
                values: {
                    if (root.phase === RegionSelection.Phase.Select && root.enableLayerRegions) {
                        return root.layerRegions
                    } else {
                        return []
                    }
                }
            }
            delegate: TargetRegion {
                z: 3
                required property var modelData
                clientDimensions: modelData
                targeted: !root.draggedAway &&
                    (root.targetedRegionX === modelData.at[0] 
                    && root.targetedRegionY === modelData.at[1]
                    && root.targetedRegionWidth === modelData.size[0]
                    && root.targetedRegionHeight === modelData.size[1])

                opacity: root.draggedAway ? 0 : root.targetRegionOpacity
                borderColor: targeted ? root.windowBorderColor : root.quietBorderColor
                text: `${modelData.namespace}`
                radius: Appearance.rounding.windowRounding
            }
        }

        // Content regions
        Repeater {
            model: ScriptModel {
                values: {
                    if (root.phase === RegionSelection.Phase.Select && root.enableContentRegions) {
                        return root.imageRegions
                    } else {
                        return []
                    }
                }
            }
            delegate: TargetRegion {
                z: 4
                required property var modelData
                clientDimensions: modelData
                targeted: !root.draggedAway &&
                    (root.targetedRegionX === modelData.at[0] 
                    && root.targetedRegionY === modelData.at[1]
                    && root.targetedRegionWidth === modelData.size[0]
                    && root.targetedRegionHeight === modelData.size[1])

                opacity: root.draggedAway ? 0 : root.contentRegionOpacity
                borderColor: root.imageBorderColor
                text: Translation.tr("Content region")
            }
        }

        // Live frosted dimension badge under the drawn area (during drag and when recording area is ready),
        // paired with Cancel and Record pills when ready. Kept >=16px off every screen edge so rounded displays
        // never clip controls.
        Item {
            id: readyBar
            z: 10
            readonly property bool showBar: root.phase === RegionSelection.Phase.Select
                && !root.isCircleSelection
                && (root.recordReady || (!strip.visible && root.dragging && root.draggedAway && root.regionWidth >= 12 && root.regionHeight >= 12))
            visible: readyBar.showBar
            readonly property int edge: 16
            readonly property real barHeight: root.recordReady ? 34 : 28
            readonly property bool below: root.regionY + root.regionHeight + 10 + readyBar.barHeight + readyBar.edge <= root.height
            readonly property bool above: !readyBar.below && root.regionY - 10 - readyBar.barHeight >= readyBar.edge
            readonly property real idealX: root.recordReady
                ? (root.regionX + root.regionWidth - readyRow.width - (readyBar.below || readyBar.above ? 0 : 8))
                : (root.regionX + (root.regionWidth - readyRow.width) * 0.5)
            x: Math.max(readyBar.edge, Math.min(readyBar.idealX, root.width - readyBar.edge - readyRow.width))
            y: Math.max(readyBar.edge,
                readyBar.below ? root.regionY + root.regionHeight + 10
                : readyBar.above ? root.regionY - 10 - readyBar.barHeight
                : Math.min(root.regionY + root.regionHeight - readyBar.barHeight - 10, root.height - readyBar.edge - readyBar.barHeight))
            width: readyRow.width
            height: readyBar.barHeight

            Row {
                id: readyRow
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                Item {
                    id: dimBadge
                    anchors.verticalCenter: parent.verticalCenter
                    implicitWidth: dimLabel.implicitWidth + 22
                    implicitHeight: readyBar.barHeight

                    S.MaterialSurface {
                        anchors.fill: parent
                        radius: S.DS.rPill
                        role: 1
                        fillColor: S.DS.panelGround
                        edgeColor: S.DS.hairlineSoft
                    }

                    S.TText {
                        id: dimLabel
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: opticalDy
                        opticalCenter: true
                        text: `${Math.round(root.regionWidth)} × ${Math.round(root.regionHeight)}`
                        role: "meta"
                        size: 13
                        scalable: false
                        wght: 520
                        tabular: true
                        ink: "main"
                    }
                }

                RecordPill {
                    visible: root.recordReady
                    anchors.verticalCenter: parent.verticalCenter
                    label: Translation.tr("Cancel")
                    onPicked: root.dismiss()
                }

                RecordPill {
                    visible: root.recordReady
                    anchors.verticalCenter: parent.verticalCenter
                    label: Translation.tr("Record")
                    glyph: "fiber_manual_record"
                    strong: true
                    onPicked: root.record()
                }
            }
        }

        // a window to record: the one under the hand, with its name on the way forward
        Item {
            z: 10
            visible: root.isRecording && root.recordWindow && root.phase === RegionSelection.Phase.Select && root.targetedRegionValid()
            x: root.targetedRegionX
            y: root.targetedRegionY
            width: root.targetedRegionWidth
            height: root.targetedRegionHeight
            RecordPill {
                anchors.centerIn: parent
                glyph: "fiber_manual_record"
                strong: true
                label: {
                    const w = root.windowRegions.find(r => r.at[0] === root.targetedRegionX && r.at[1] === root.targetedRegionY);
                    const cls = w?.class ?? "";
                    const e = DesktopEntries.byId(cls) ?? DesktopEntries.heuristicLookup(cls);
                    return Translation.tr("Record %1").arg(e?.name || cls || Translation.tr("this window"));
                }
                onPicked: root.recordTargeted()
            }
        }

        // Compact pointer-accessible Cancel pill while selecting a recording area or window
        RecordPill {
            z: 10
            visible: root.isRecording && root.phase === RegionSelection.Phase.Select && !root.recordReady
            anchors.horizontalCenter: parent.horizontalCenter
            y: Config.options.island.topMargin + 44
            glyph: "close"
            label: Translation.tr("Cancel")
            onPicked: root.dismiss()
        }

        CaptureStrip {
            id: strip
            z: 10
            visible: root.phase === RegionSelection.Phase.Select && !root.isRecording
            shown: root.visible && root.phase === RegionSelection.Phase.Select && !root.isRecording
            dragging: root.dragging
            glyph: root.stripGlyph
            hint: root.stripHint
            releaseText: root.stripRelease
            sizeText: root.stripSize
            timeText: DateTime.time
            shapeIndex: root.selectionMode === RegionSelection.SelectionMode.RectCorners ? 0 : 1
            closedWidth: IslandController.geometryFor(IslandController.transientShowing ? IslandController.transientState : "idle").w
            topMargin: Config.options.island.topMargin
            ground: root.stripGround
            onShapeChosen: index => {
                root.selectionMode = index === 0 ? RegionSelection.SelectionMode.RectCorners : RegionSelection.SelectionMode.Circle;
            }
            onCloseRequested: root.dismiss()
        }
    }
}

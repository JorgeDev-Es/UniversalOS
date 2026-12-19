import QtQuick
import QtQuick.Layouts
import QtMultimedia
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.stratum as S

/**
 * Pinax Minimal Live Inspector (Plane 0-R, 296px):
 * Strictly two elements — the live interactive file (inline audio play/scrub, PDF page flip,
 * archive contents peek, uncropped photo, scrollable text/code, or calm multi-select stack)
 * plus quiet TSpecRow facts and a clean single-row footer. Zero dashboard bloat.
 */
Item {
    id: preview

    property string path: ""
    property string folder: ""
    property bool isDir: false
    property double size: 0
    property date modified: new Date(0)
    property int count: 0
    property double folderBytes: 0
    property var actions: []
    property int many: 0
    property double manyBytes: 0
    property string selectedSummary: ""
    property string selectedThumb: ""
    property string twinName: ""
    property int folderTwinCount: 0
    property double folderTwinBytes: 0
    signal trashTwin()
    signal reviewTwin()
    signal parkCurrent()
    signal compressMany()
    signal open()
    signal more(Item at)

    readonly property bool hasFile: preview.path.length > 0
    readonly property string trashRoot: {
        const f = preview.folder ?? "";
        if (f === Files.trashDir || f.startsWith(Files.trashDir + "/"))
            return Files.trashDir;
        return /^(.*\/\.Trash(?:-\d+|\/\d+)\/files)(\/|$)/.exec(f)?.[1] ?? "";
    }
    readonly property bool inTrash: preview.trashRoot.length > 0

    function plainLocation(p, isFile) {
        const raw = (p ?? "").length > 1 ? (p ?? "").replace(/\/+$/, "") : (p ?? "");
        const dir = isFile ? Files.parent(raw) : raw;
        if (preview.inTrash) {
            const tr = preview.trashRoot ?? "";
            const head = tr === Files.trashDir ? "Trash" : (() => {
                const dev = Files.driveOf ? Files.driveOf(tr) : null;
                return "Trash › " + (dev ? Devices.nameFor(dev) : Files.placeName(tr.replace(/\/\.Trash.*$/, "")));
            })();
            const rel = dir.length > tr.length && dir.startsWith(tr + "/") ? dir.substring(tr.length + 1).split("/") : [];
            return rel.length > 0 ? head + " › " + rel.join(" › ") : head;
        }
        if (dir === Files.home) return "Home";
        if (Files.home.length > 0 && dir.startsWith(Files.home + "/")) {
            const rel = dir.substring(Files.home.length + 1).split("/").filter(s => s.length > 0);
            if (rel.length === 1) return Files.placeName(dir) + ", in Home";
            return [Files.placeName(Files.home + "/" + rel[0])].concat(rel.slice(1)).join(" › ");
        }
        const drv = /^\/(?:run\/media\/[^/]+|media\/[^/]+|mnt)\/([^/]+)(?:\/(.*))?$/.exec(dir);
        if (drv) return drv[2] ? `${drv[1]} › ${drv[2].split("/").join(" › ")}` : drv[1];
        if (dir === "/") return "Computer";
        const parts = dir.replace(/^\//, "").split("/").filter(s => s.length > 0);
        if (parts.length >= 3 && preview.width < 248)
            return `… › ${parts[parts.length - 1]}`;
        if (parts.length >= 4)
            return `${parts[0]} › … › ${parts[parts.length - 1]}`;
        return parts.join(" › ");
    }

    readonly property string kind: preview.hasFile && preview.many === 0 ? preview.thing.kind : ""
    readonly property bool looks: preview.kind === "image" || preview.kind === "audio" || preview.kind === "video" || preview.kind === "pdf"
    readonly property bool isArchive: preview.kind === "archive"
    readonly property bool reads: preview.kind === "text" || preview.kind === "code" || preview.kind === "file"
    readonly property var facts: preview.probed[preview.path] ?? null
    readonly property var pdfPages: preview.kind === "pdf" ? (preview.facts?.pages ?? []) : []
    property int pdfPageIndex: 0
    readonly property var archiveData: preview.isArchive ? (preview.probed[preview.path] ?? null) : null
    property var probed: ({})
    property string headPath: ""
    property var head: []
    readonly property string probeScript: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/viewer/probe.py`
    readonly property bool windowUp: preview.Window.window?.visible ?? true

    // Inline audio player: strictly active while visible on the selected audio file; unloads immediately otherwise.
    readonly property bool audioActive: preview.kind === "audio" && preview.visible && preview.windowUp && preview.many === 0 && preview.hasFile
    readonly property bool audioPlaying: audioPlayer.playbackState === MediaPlayer.PlayingState
    readonly property real audioDurationSec: audioPlayer.duration > 0 ? audioPlayer.duration / 1000 : (preview.facts?.duration ?? 0)
    readonly property real audioPositionSec: audioPlayer.position > 0 ? audioPlayer.position / 1000 : 0
    readonly property real audioProgress: preview.audioDurationSec > 0 ? Math.max(0, Math.min(1, preview.audioPositionSec / preview.audioDurationSec)) : 0

    function stopAudio() {
        if (audioPlayer.playbackState !== MediaPlayer.StoppedState)
            audioPlayer.stop();
        if (audioPlayer.source.toString().length > 0)
            audioPlayer.source = "";
    }
    function toggleAudio() {
        if (!preview.audioActive)
            return;
        const target = FileUtils.fileUrl(preview.path);
        if (audioPlayer.source.toString() !== target) {
            audioPlayer.source = target;
            audioPlayer.play();
            return;
        }
        if (preview.audioPlaying)
            audioPlayer.pause();
        else {
            if (audioPlayer.mediaStatus === MediaPlayer.EndOfMedia)
                audioPlayer.position = 0;
            audioPlayer.play();
        }
    }
    function seekAudio(frac) {
        if (!preview.audioActive)
            return;
        const clamped = Math.max(0, Math.min(1, frac));
        const target = FileUtils.fileUrl(preview.path);
        if (audioPlayer.source.toString() !== target)
            audioPlayer.source = target;
        const durMs = audioPlayer.duration > 0 ? audioPlayer.duration : Math.round((preview.facts?.duration ?? 0) * 1000);
        if (durMs > 0)
            audioPlayer.position = Math.round(clamped * durMs);
    }

    MediaPlayer {
        id: audioPlayer
        audioOutput: AudioOutput {}
    }

    onAudioActiveChanged: if (!audioActive) preview.stopAudio()
    Component.onDestruction: preview.stopAudio()

    function ask() {
        if (!preview.visible || !preview.windowUp || preview.many > 0 || !preview.hasFile)
            return;
        if ((preview.looks || preview.isArchive) && preview.probed[preview.path] === undefined && !probe.running) {
            probe.target = preview.path;
            probe.mode = preview.kind === "pdf" ? "pages" : (preview.isArchive ? "archive" : "facts");
            probe.running = true;
        }
        if (preview.reads && preview.headPath !== preview.path && !headProc.running) {
            headProc.target = preview.path;
            headProc.running = true;
        }
    }
    Timer { id: settle; interval: 110; onTriggered: preview.ask() }
    onPathChanged: {
        preview.pdfPageIndex = 0;
        preview.stopAudio();
        settle.restart();
    }
    onVisibleChanged: {
        if (!visible) preview.stopAudio();
        settle.restart();
    }

    Process {
        id: probe
        property string target: ""
        property string mode: "facts"
        command: ["nice", "-n", "10", "python3", preview.probeScript, probe.mode, probe.target]
            .concat(probe.mode === "pages" ? ["24"] : probe.mode === "archive" ? ["10"] : [])
        stdout: StdioCollector {
            onStreamFinished: {
                let r = null;
                try { r = JSON.parse(text); } catch (e) {}
                if (r && r.pages) r = { "thumb": r.pages[0] ?? "", "pages": r.pages };
                preview.probed = Object.assign({}, preview.probed, { [probe.target]: r ?? {} });
            }
        }
        onExited: preview.ask()
    }
    Process {
        id: headProc
        property string target: ""
        command: ["head", "-c", "8192", "--", headProc.target]
        stdout: StdioCollector {
            onStreamFinished: {
                preview.headPath = headProc.target;
                const bad = text.indexOf("\u0000") >= 0 || (text.match(/\uFFFD/g) ?? []).length > text.length / 20 + 1;
                preview.head = bad ? [] : text.replace(/\r/g, "").replace(/\t/g, "    ").split("\n");
            }
        }
        onExited: preview.ask()
    }

    function clock(sec) {
        const s = Math.max(0, Math.round(sec)), h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60), r = String(s % 60).padStart(2, "0");
        return h > 0 ? `${h}:${String(m).padStart(2, "0")}:${r}` : `${m}:${r}`;
    }
    function dims(f) { return f && f.w > 0 && f.h > 0 ? `${f.w} × ${f.h}` : ""; }
    function taken(t) {
        const m = /^(\d{4}):(\d{2}):(\d{2}) (\d{2}):(\d{2})/.exec(t ?? "");
        if (!m) return "";
        const month = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][Number(m[2]) - 1] ?? "";
        return `${Number(m[3])} ${month} ${m[1]}, ${m[4]}:${m[5]}`;
    }
    function friendlyCodec(raw) {
        const c = (raw ?? "").toLowerCase();
        if (!c) return "";
        const isWav = preview.path.toLowerCase().endsWith(".wav");
        if (c === "pcm_s16le" || c === "pcm_s16be") return isWav ? "16-bit WAV" : "16-bit PCM";
        if (c === "pcm_s24le" || c === "pcm_s24be") return isWav ? "24-bit WAV" : "24-bit PCM";
        if (c === "pcm_s32le" || c === "pcm_s32be") return isWav ? "32-bit WAV" : "32-bit PCM";
        if (c === "pcm_f32le" || c === "pcm_f32be") return "32-bit float";
        if (c === "pcm_u8") return "8-bit WAV";
        if (c === "mp3") return "MP3";
        if (c === "aac") return "AAC";
        if (c === "flac") return "FLAC";
        if (c === "opus") return "Opus";
        if (c === "vorbis") return "Vorbis";
        if (c === "alac") return "ALAC";
        return c.replace(/^pcm_/, "PCM ").toUpperCase();
    }
    function audioSpec(f) {
        if (!f) return "";
        const parts = [];
        const label = preview.friendlyCodec(f.acodec || f.codec || "");
        if (label.length > 0)
            parts.push(label);
        if ((f.bitrate ?? 0) > 0)
            parts.push(`${Math.round(f.bitrate / 1000)} kbps`);
        return parts.join(" · ");
    }

    readonly property string lookSource: preview.many > 0 || !preview.showLook ? ""
        : preview.kind === "image" ? FileUtils.fileUrl(preview.path)
        : preview.kind === "pdf" && preview.pdfPages.length > 0
            ? FileUtils.fileUrl(preview.pdfPages[Math.max(0, Math.min(preview.pdfPageIndex, preview.pdfPages.length - 1))])
        : preview.looks && (preview.facts?.thumb ?? "").length > 0 ? FileUtils.fileUrl(preview.facts.thumb) : ""
    property bool showLook: true
    readonly property var thing: Things.describe(preview.hasFile ? preview.path + (preview.isDir ? "/" : "") : preview.folder + "/")
    readonly property bool picture: preview.lookSource.length > 0
    readonly property string name: preview.many > 0 ? Voice.count(preview.many, "item")
        : preview.hasFile ? preview.thing.name
        : preview.inTrash && preview.folder === Files.trashDir ? "Trash"
        : preview.inTrash && preview.folder === preview.trashRoot ? ((Files.driveOf && Files.driveOf(preview.folder)) ? Devices.nameFor(Files.driveOf(preview.folder)) : "Trash")
        : Files.placeName(preview.folder)

    function kindWord(k) {
        switch (k) {
        case "folder": return "Folder";
        case "image": return "Picture";
        case "video": return "Video";
        case "audio": return "Audio";
        case "pdf": return "PDF";
        case "doc": return "Document";
        case "archive": return "Archive";
        case "code": return "Code";
        case "text": return "Text";
        }
        return "File";
    }
    function when(d) {
        const t = d.getTime();
        if (t <= 0) return "";
        return Qt.formatDateTime(d, "d MMM yyyy, HH:mm");
    }

    readonly property var allActions: (preview.actions ?? []).filter(a => !a.rule)
    readonly property var plainActions: allActions.filter(a => a.id !== "more")
    readonly property var moreAct: allActions.find(a => a.id === "more") ?? null
    readonly property var primaryAct: {
        if (preview.many > 1)
            return plainActions.find(a => a.id === "renamemany" || a.id === "restore") ?? plainActions[0] ?? null;
        if (preview.isArchive)
            return plainActions.find(a => a.id === "extract") ?? plainActions.find(a => a.id === "open") ?? null;
        return plainActions.find(a => a.id === "open" || a.id === "restore") ?? null;
    }
    readonly property var quickSecondaryAct: {
        if (preview.many > 1) {
            if (preview.inTrash) return null;
            return { "id": "compress", "label": "Compress", "run": () => preview.compressMany() };
        }
        if (preview.kind === "image")
            return plainActions.find(a => a !== primaryAct && a.id === "wallpaper") ?? null;
        if (preview.hasFile && !preview.isDir && !preview.inTrash)
            return { "id": "_park", "label": "Park on Notch", "run": () => preview.parkCurrent() };
        return plainActions.find(a => a !== primaryAct && (a.id === "rename" || a.id === "newfolder"))
            ?? plainActions.find(a => a !== primaryAct) ?? null;
    }
    readonly property var overflowActs: {
        const rest = plainActions.filter(a => a !== primaryAct && a !== quickSecondaryAct);
        if (!moreAct) return rest;
        return rest.length > 0 ? rest.concat([{ "rule": true }, moreAct]) : [moreAct];
    }

    // Scrollable upper content (Live Preview + Quiet Facts)
    Flickable {
        id: inspFlick
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: footerBar.top
        anchors.leftMargin: 16
        anchors.rightMargin: 16
        anchors.topMargin: 16
        contentWidth: width
        contentHeight: column.implicitHeight + 16
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: column
            width: inspFlick.width
            spacing: 14

            // 1. Multi-select calm stacked preview
            Item {
                visible: preview.many > 1
                Layout.fillWidth: true
                implicitHeight: visible ? 146 : 0

                Item {
                    id: fanBox
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    anchors.topMargin: 8
                    width: 120
                    height: 80

                    Rectangle {
                        x: 2; y: 10; width: 64; height: 64
                        radius: S.DS.rCard
                        color: Qt.lighter(S.DS.baseWarm, 1.18)
                        border.width: 1
                        border.color: S.DS.hairlineSoft
                    }
                    Rectangle {
                        x: 54; y: 10; width: 64; height: 64
                        radius: S.DS.rCard
                        color: Qt.lighter(S.DS.baseWarm, 1.18)
                        border.width: 1
                        border.color: S.DS.hairlineSoft
                    }
                    S.MediaSquircle {
                        id: multiThumb
                        visible: preview.selectedThumb.length > 0
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 4; width: 82; height: 74
                        sourceUrl: preview.selectedThumb.length > 0 ? FileUtils.fileUrl(preview.selectedThumb) : ""
                        radius: S.DS.rCard
                        rimAlpha: 0.14
                        fallbackColor: Qt.lighter(S.DS.baseWarm, 1.38)
                    }
                    Rectangle {
                        visible: !multiThumb.visible || !multiThumb.ready
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 4; width: 82; height: 74
                        radius: S.DS.rCard
                        color: Qt.lighter(S.DS.baseWarm, 1.38)
                        border.width: 1
                        border.color: S.DS.hairlineSoft
                        S.TGlyph {
                            anchors.centerIn: parent
                            text: "select_all"
                            size: 25
                            ink: "accent"
                        }
                    }
                }

                S.TText {
                    anchors.top: fanBox.bottom
                    anchors.topMargin: 12
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: preview.name
                    role: "section"; size: 17; wght: 560; ink: "main"
                }
                S.TText {
                    anchors.top: fanBox.bottom
                    anchors.topMargin: 34
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: preview.selectedSummary.length > 0 ? preview.selectedSummary : "Selected items"
                    role: "meta"; size: 12.5; ink: "meta"
                }
            }

            // 2. Visual preview frame (exact-aspect uncropped G2 MediaSquircle for images, audio art, video, PDF)
            Item {
                id: picBox
                Layout.fillWidth: true
                visible: preview.many <= 1 && preview.picture && preview.showLook
                Image {
                    id: dimProbe
                    visible: false
                    asynchronous: true
                    cache: false
                    autoTransform: true
                    source: preview.picture && preview.showLook && !(preview.facts?.w > 0 && preview.facts?.h > 0) ? preview.lookSource : ""
                    sourceSize.width: 256
                }
                readonly property real natRatio: (preview.facts?.w > 0 && preview.facts?.h > 0)
                    ? Math.max(0.42, Math.min(1.5, preview.facts.h / preview.facts.w))
                    : (dimProbe.status === Image.Ready && dimProbe.implicitWidth > 0 && dimProbe.implicitHeight > 0)
                        ? Math.max(0.42, Math.min(1.5, dimProbe.implicitHeight / dimProbe.implicitWidth))
                        : (preview.kind === "pdf" ? 1.38 : 0.625)
                readonly property real maxH: preview.kind === "pdf" ? 236 : 196
                readonly property real fitH: Math.round(Math.min(width * natRatio, maxH))
                readonly property real fitW: Math.round(Math.min(width, fitH / natRatio))
                implicitHeight: visible ? fitH : 0

                S.MediaSquircle {
                    anchors.centerIn: parent
                    width: Math.max(48, picBox.fitW)
                    height: Math.max(48, picBox.fitH)
                    sourceUrl: preview.lookSource
                    fillMode: preview.kind === "pdf" ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                    radius: preview.kind === "pdf" ? 6 : S.DS.rGroup
                    rimAlpha: preview.kind === "pdf" ? 0.10 : 0.12
                    fallbackColor: S.DS.washWell
                }
            }

            // Quiet centered PDF page stepper (‹ 1 / N ›) directly below page preview
            RowLayout {
                visible: preview.many <= 1 && preview.kind === "pdf" && preview.pdfPages.length > 1
                Layout.fillWidth: true
                Layout.topMargin: -6
                spacing: 6

                Item { Layout.fillWidth: true }
                S.TButton {
                    icon: "chevron_left"
                    variant: "word"
                    compact: true
                    pill: true
                    enabled: preview.pdfPageIndex > 0
                    onClicked: if (preview.pdfPageIndex > 0) preview.pdfPageIndex--
                }
                S.TText {
                    text: `${preview.pdfPageIndex + 1} / ${preview.pdfPages.length}`
                    role: "meta"; size: 12.5; tabular: true; wght: 500; ink: "meta"
                }
                S.TButton {
                    icon: "chevron_right"
                    variant: "word"
                    compact: true
                    pill: true
                    enabled: preview.pdfPageIndex < preview.pdfPages.length - 1
                    onClicked: if (preview.pdfPageIndex < preview.pdfPages.length - 1) preview.pdfPageIndex++
                }
                Item { Layout.fillWidth: true }
            }

            // 3. Header lockup (hidden for multi-select which has its own centered lockup)
            RowLayout {
                visible: preview.many <= 1
                Layout.fillWidth: true
                spacing: 12

                Item {
                    visible: !preview.picture || !preview.showLook
                    implicitWidth: 42; implicitHeight: 42
                    S.MaterialSurface {
                        anchors.fill: parent
                        radius: S.DS.rCard
                        role: 1
                        fillColor: S.DS.washSubtle
                        edgeColor: S.DS.hairlineSoft
                    }
                    S.TGlyph {
                        anchors.centerIn: parent
                        text: preview.thing.glyph
                        filled: preview.thing.kind === "folder"
                        size: 22
                        ink: preview.thing.kind === "folder" ? "accent" : "sec"
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    S.TText {
                        Layout.fillWidth: true
                        text: preview.name
                        role: "section"
                        size: 16.5
                        wght: 550
                        ink: "main"
                        wrapMode: Text.WrapAnywhere
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                    S.TText {
                        Layout.fillWidth: true
                        text: {
                            if (preview.hasFile && preview.kind === "audio" && (preview.facts?.tags?.artist ?? "").length > 0) {
                                const alb = preview.facts?.tags?.album ?? "";
                                return alb.length > 0 ? `${preview.facts.tags.artist} · ${alb}` : preview.facts.tags.artist;
                            }
                            if (preview.hasFile && preview.kind === "pdf" && preview.pdfPages.length > 0)
                                return `PDF · ${Voice.count(preview.pdfPages.length, "page")}`;
                            if (preview.hasFile && preview.isArchive && (preview.archiveData?.totalFiles ?? 0) > 0)
                                return `Archive · ${Voice.count(preview.archiveData.totalFiles, "file")}`;
                            if (preview.hasFile && preview.thing.from.length > 0)
                                return preview.thing.from;
                            return preview.hasFile
                                ? (preview.kindWord(preview.thing.kind) + (!preview.isDir && preview.size > 0 ? " · " + Voice.size(preview.size) : ""))
                                : "Folder";
                        }
                        role: "meta"
                        size: 13
                        ink: "meta"
                        elide: Text.ElideRight
                    }
                }
            }

            // 4. Inline borderless Audio Play / Scrub control (zero extra card chrome!)
            Item {
                visible: preview.audioActive
                Layout.fillWidth: true
                implicitHeight: visible ? 38 : 0

                Item {
                    id: playCircle
                    anchors.left: parent.left
                    anchors.top: parent.top
                    width: 30; height: 30
                    scale: playMa.pressed ? 0.93 : 1.0
                    Behavior on scale { NumberAnimation { duration: playMa.pressed ? 0 : S.DS.dur(S.DS.msPress) } }

                    S.MaterialSurface {
                        anchors.fill: parent
                        role: 2
                        radius: S.DS.rPill
                        fillColor: S.DS.accent
                        hovered: playMa.containsMouse
                        pressed: playMa.pressed
                    }
                    S.TGlyph {
                        anchors.centerIn: parent
                        text: preview.audioPlaying ? "pause" : "play_arrow"
                        filled: true
                        size: 17
                        ink: "onAccent"
                    }
                    MouseArea {
                        id: playMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onPressed: S.DS.markPointer()
                        onClicked: preview.toggleAudio()
                    }
                }

                Item {
                    id: scrubBox
                    anchors.left: playCircle.right
                    anchors.leftMargin: 10
                    anchors.right: parent.right
                    anchors.top: parent.top
                    height: 36

                    readonly property bool hot: scrubMa.containsMouse || scrubMa.pressed

                    Rectangle {
                        id: scrubTrack
                        anchors.left: parent.left
                        anchors.right: parent.right
                        y: 13
                        height: scrubBox.hot ? 5 : 3.5
                        radius: height / 2
                        color: Qt.rgba(S.DS.inkMain.r, S.DS.inkMain.g, S.DS.inkMain.b, 0.30)

                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            width: parent.width * preview.audioProgress
                            radius: height / 2
                            color: S.DS.accent
                        }
                        Rectangle {
                            visible: preview.audioDurationSec > 0
                            x: Math.max(0, Math.min(parent.width - width, parent.width * preview.audioProgress - width / 2))
                            anchors.verticalCenter: parent.verticalCenter
                            width: scrubBox.hot ? 10 : 7
                            height: width
                            radius: width / 2
                            color: S.DS.accent
                        }
                    }

                    MouseArea {
                        id: scrubMa
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        height: 24
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onPressed: event => { S.DS.markPointer(); preview.seekAudio(event.x / Math.max(1, width)); }
                        onPositionChanged: event => { if (pressed) preview.seekAudio(event.x / Math.max(1, width)); }
                    }

                    S.TText {
                        anchors.left: parent.left
                        anchors.bottom: parent.bottom
                        text: preview.clock(preview.audioPositionSec)
                        role: "meta"; size: 11.5; tabular: true; ink: "meta"
                    }
                    S.TText {
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        visible: preview.audioDurationSec > 0
                        text: preview.clock(preview.audioDurationSec)
                        role: "meta"; size: 11.5; tabular: true; ink: "meta"
                    }
                }
            }

            // 5. Archive contents peek (reserved immediately to avoid post-slide layout jump;
            // strips shared root folder prefix and elides path prefixes so basenames stay legible)
            Item {
                id: archiveBox
                visible: preview.many <= 1 && preview.isArchive
                readonly property var entries: (preview.archiveData?.entries ?? []).slice(0, 6)
                readonly property string sharedRoot: {
                    if (entries.length < 2) return "";
                    const firstSlash = (entries[0]?.name ?? "").indexOf("/");
                    if (firstSlash <= 0) return "";
                    const pref = entries[0].name.slice(0, firstSlash + 1);
                    for (let i = 1; i < entries.length; i++) {
                        if (!(entries[i]?.name ?? "").startsWith(pref))
                            return "";
                    }
                    return pref;
                }
                readonly property int extraCount: Math.max(0, (preview.archiveData?.totalFiles ?? 0) - entries.filter(e => !e.isDir).length)
                readonly property string err: preview.archiveData?.error ?? ""
                Layout.fillWidth: true
                implicitHeight: visible ? Math.max(preview.archiveData === null ? 148 : 0, archiveCol.implicitHeight + 22) : 0

                S.MaterialSurface {
                    anchors.fill: parent
                    radius: S.DS.rCard
                    role: 0
                    fillColor: S.DS.washWell
                    edgeColor: S.DS.hairlineSoft
                }

                ColumnLayout {
                    id: archiveCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 11
                    spacing: 5

                    S.TText {
                        visible: preview.archiveData === null
                        Layout.fillWidth: true
                        text: "Reading archive…"
                        role: "meta"; size: 12; ink: "faint"
                    }

                    S.TText {
                        visible: preview.archiveData !== null && archiveBox.sharedRoot.length > 0
                        Layout.fillWidth: true
                        Layout.bottomMargin: 2
                        text: archiveBox.sharedRoot
                        elide: Text.ElideRight
                        role: "mono"; size: 11; wght: 500; ink: "faint"
                    }

                    S.TText {
                        visible: preview.archiveData !== null && (archiveBox.err.length > 0 || archiveBox.entries.length === 0)
                        Layout.fillWidth: true
                        text: archiveBox.err.length > 0
                            ? (archiveBox.err.toLowerCase().indexOf("password") >= 0 ? "Password-protected archive" : "Can't peek inside this archive")
                            : "Archive is empty"
                        role: "meta"; size: 12; ink: "meta"
                    }

                    Repeater {
                        model: archiveBox.entries
                        delegate: RowLayout {
                            required property var modelData
                            readonly property string displayName: archiveBox.sharedRoot.length > 0 && modelData.name.startsWith(archiveBox.sharedRoot)
                                ? modelData.name.slice(archiveBox.sharedRoot.length)
                                : modelData.name
                            Layout.fillWidth: true
                            spacing: 12
                            S.TText {
                                Layout.fillWidth: true
                                text: displayName
                                elide: Text.ElideLeft
                                role: modelData.isDir ? "row" : "mono"
                                size: 11
                                wght: modelData.isDir ? 520 : 440
                                ink: modelData.isDir ? "main" : "sec"
                            }
                            S.TText {
                                text: modelData.isDir ? "folder" : (modelData.sizeUnknown === true ? "" : Voice.size(modelData.size))
                                role: "mono"; size: 11; tabular: true; ink: "faint"
                            }
                        }
                    }

                    RowLayout {
                        visible: archiveBox.extraCount > 0
                        Layout.fillWidth: true
                        Layout.topMargin: 2
                        S.TText {
                            Layout.fillWidth: true
                            text: `+ ${Voice.count(archiveBox.extraCount, "more file")}`
                            role: "meta"; size: 11; ink: "faint"
                        }
                        S.TText {
                            visible: (preview.archiveData?.totalSize ?? 0) > 0
                            text: Voice.size(preview.archiveData?.totalSize ?? 0)
                            role: "mono"; size: 11; tabular: true; ink: "faint"
                        }
                    }
                }
            }

            // 5b. Code / Text preview well ABOVE metadata (consistent Preview -> Facts hierarchy;
            // non-wrapping lines preserve indentation cleanly with right-edge elision)
            Item {
                id: codeBox
                Layout.fillWidth: true
                visible: preview.many <= 1 && preview.reads && preview.headPath === preview.path && preview.head.length > 0
                implicitHeight: visible ? Math.min(236, codeLinesCol.implicitHeight + 24) : 0

                S.MaterialSurface {
                    anchors.fill: parent
                    radius: S.DS.rCard
                    role: 0
                    fillColor: S.DS.washWell
                    edgeColor: S.DS.hairlineSoft
                }
                Flickable {
                    anchors.fill: parent
                    anchors.margins: 12
                    contentWidth: width
                    contentHeight: codeLinesCol.implicitHeight
                    interactive: contentHeight > height
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    Column {
                        id: codeLinesCol
                        width: parent.width
                        spacing: 3

                        Repeater {
                            model: preview.head.slice(0, 28)
                            delegate: StyledText {
                                required property string modelData
                                width: codeLinesCol.width
                                text: modelData.length > 0 ? modelData : " "
                                font.family: S.DS.fontCode
                                font.pixelSize: 11
                                color: S.DS.inkSec
                                wrapMode: Text.NoWrap
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }

            // 6. Duplicate notice (single file copy OR folder-level copies when no selection)
            Item {
                Layout.fillWidth: true
                readonly property bool singleDup: preview.hasFile && preview.many === 0 && preview.twinName.length > 0
                readonly property bool folderDup: !preview.hasFile && preview.many === 0 && preview.folderTwinCount > 0
                visible: singleDup || folderDup
                implicitHeight: visible ? dupCol.implicitHeight + 16 : 0
                S.MaterialSurface {
                    anchors.fill: parent
                    radius: S.DS.rCard
                    role: 1
                    fillColor: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.10)
                    edgeColor: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.24)
                }
                ColumnLayout {
                    id: dupCol
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 6
                    S.TText {
                        Layout.fillWidth: true
                        text: parent.parent.singleDup
                            ? `Exact copy of ${preview.twinName}`
                            : `${Voice.count(preview.folderTwinCount, "exact copy")} · ${Voice.size(preview.folderTwinBytes)}`
                        role: "meta"; size: 12.5; wght: 500; ink: "main"; wrapMode: Text.Wrap
                    }
                    S.TButton {
                        text: parent.parent.singleDup ? "Move copy to Trash" : "Review copies"
                        icon: parent.parent.singleDup ? "delete" : "find_in_page"
                        variant: "subtle"
                        compact: true
                        onClicked: parent.parent.singleDup ? preview.trashTwin() : preview.reviewTwin()
                    }
                }
            }

            // 7. Borderless quiet TSpecRow facts directly on the sheet
            ColumnLayout {
                id: factsCol
                Layout.fillWidth: true
                spacing: 0

                S.TSpecRow {
                    Layout.fillWidth: true
                    compact: true; quietKey: true; softDivider: true
                    readonly property string v: preview.kind === "image" || preview.kind === "video" ? preview.dims(preview.facts) : ""
                    visible: v.length > 0
                    label: "Dimensions"
                    value: v
                }
                S.TSpecRow {
                    Layout.fillWidth: true
                    compact: true; quietKey: true; softDivider: true
                    readonly property string v: preview.many > 0 ? (preview.manyBytes > 0 ? Voice.size(preview.manyBytes) : "")
                        : preview.hasFile ? (preview.isDir ? ""
                            : (preview.isArchive && (preview.archiveData?.totalSize ?? 0) > 0
                                ? `${Voice.size(preview.size)} (${Voice.size(preview.archiveData.totalSize)} unpacked)`
                                : Voice.size(preview.size)))
                        : Voice.facts([Voice.count(preview.count, "item"), preview.folderBytes > 0 ? Voice.size(preview.folderBytes) : ""])
                    visible: v.length > 0
                    label: preview.many > 0 ? "Total size" : "Size"
                    value: v
                }
                S.TSpecRow {
                    Layout.fillWidth: true
                    compact: true; quietKey: true; softDivider: true
                    readonly property string v: preview.kind === "audio" ? preview.audioSpec(preview.facts) : ""
                    visible: v.length > 0
                    label: "Audio"
                    value: v
                }
                S.TSpecRow {
                    Layout.fillWidth: true
                    compact: true; quietKey: true; softDivider: true
                    readonly property string v: preview.many === 0 && preview.hasFile ? preview.when(preview.modified) : ""
                    visible: v.length > 0
                    label: "Modified"
                    value: v
                }
                S.TSpecRow {
                    Layout.fillWidth: true
                    compact: true; quietKey: true; softDivider: true
                    readonly property var ex: preview.facts?.exif ?? ({})
                    readonly property string v: preview.kind === "image" ? preview.taken(ex.taken) : ""
                    visible: v.length > 0
                    label: "Taken"
                    value: v
                }
                S.TSpecRow {
                    Layout.fillWidth: true
                    compact: true; quietKey: true; softDivider: true
                    readonly property string v: preview.kind === "video" && (preview.facts?.duration ?? 0) > 0 ? preview.clock(preview.facts.duration) : ""
                    visible: v.length > 0
                    label: "Length"
                    value: v
                }
                S.TSpecRow {
                    Layout.fillWidth: true
                    compact: true; quietKey: true; divider: false
                    label: "Location"
                    value: preview.plainLocation(preview.many > 0 ? preview.folder : (preview.hasFile ? preview.path : preview.folder), preview.many === 0 && preview.hasFile)
                }
            }
        }
    }

    // Clean single-row footer (Primary + Contextual Secondary + ⋯ overflow menu)
    Item {
        id: footerBar
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: (preview.primaryAct !== null || preview.quickSecondaryAct !== null || preview.overflowActs.length > 0) ? 46 : 0
        visible: height > 0

        Rectangle {
            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
            anchors.leftMargin: 16; anchors.rightMargin: 16
            height: 1; color: S.DS.hairlineSoft
        }

        RowLayout {
            id: footerRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            spacing: 8

            S.TButton {
                visible: preview.primaryAct !== null
                readonly property string actId: preview.primaryAct?.id ?? ""
                text: actId === "extract" ? "Extract" : actId === "renamemany" ? "Rename" : (preview.primaryAct?.label ?? "Open")
                variant: "primary"
                compact: true
                onClicked: if (preview.primaryAct) preview.primaryAct.run()
            }

            S.TButton {
                visible: preview.quickSecondaryAct !== null
                readonly property string secId: preview.quickSecondaryAct?.id ?? ""
                text: secId === "wallpaper" ? "Set wallpaper" : secId === "compress" ? "Compress" : (preview.quickSecondaryAct?.label ?? "")
                variant: (preview.quickSecondaryAct?.risky === true || secId === "delete") ? "risk" : "subtle"
                compact: true
                onClicked: if (preview.quickSecondaryAct) preview.quickSecondaryAct.run()
            }

            Item { Layout.fillWidth: true }

            S.TButton {
                id: moreBtn
                visible: preview.overflowActs.length > 0
                icon: "more_horiz"
                variant: "subtle"
                compact: true
                tooltip: "More actions"
                onClicked: preview.more(moreBtn)
            }
        }
    }
}

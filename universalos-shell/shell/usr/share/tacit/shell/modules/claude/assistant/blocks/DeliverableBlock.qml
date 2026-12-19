import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S

// Inline deliverables block: generated files, spreadsheets, decks, custom tools, and optional audio summary.
Item {
    id: root

    property var store: null
    property var blockData: ({})
    property bool compactColumns: false

    property string title: "Files created"
    property var files: null
    property string audioTitle: "Audio summary"
    property string audioPath: ""
    property string audioPosition: ""
    property string audioDuration: ""
    property real audioProgress: 0.0
    property bool audioPlaying: false
    property var audioPeaks: null
    property string audioNotice: ""

    signal fileActivated(string fileId, var fileData)
    signal peekRequested(var objectHandle)
    signal audioToggleRequested()

    readonly property var d: (root.blockData && typeof root.blockData === "object") ? root.blockData : ({})
    readonly property string resolvedTitle: String(d.title ?? root.title)
    readonly property string resolvedAudioPath: root.audioPath.length > 0 ? root.audioPath : String(d.audioPath ?? d.audio_path ?? d.path ?? "")
    readonly property string resolvedAudioPos: root.audioPosition.length > 0 ? root.audioPosition : String(d.audioPosition ?? "")
    readonly property string resolvedAudioDur: root.audioDuration.length > 0 ? root.audioDuration : String(d.audioDuration ?? "")
    readonly property real resolvedAudioProg: d.audioProgress !== undefined ? Number(d.audioProgress) : root.audioProgress
    readonly property var resolvedRawPeaks: {
        var src = d.peaks_120 !== undefined ? d.peaks_120
                : (d.peaks120 !== undefined ? d.peaks120
                : (d.audioPeaks !== undefined ? d.audioPeaks
                : (d.peaks !== undefined ? d.peaks : root.audioPeaks)));
        var parsed = root.parseVal(src, []);
        return Array.isArray(parsed) ? parsed : [];
    }
    readonly property bool hasAudio: resolvedAudioDur.length > 0 || resolvedAudioPos.length > 0 || resolvedAudioPath.length > 0 || resolvedRawPeaks.length > 0
    readonly property var waveBars: {
        var targetCount = root.compactColumns ? 24 : 36;
        var src = root.resolvedRawPeaks;
        if (!Array.isArray(src) || src.length === 0) {
            return [6, 10, 14, 10, 16, 12, 8, 14, 12, 10, 8, 14, 16, 12, 10, 6, 12, 10, 14, 12, 10, 8, 12, 10];
        }
        var maxPeak = 0.0;
        for (var k = 0; k < src.length; k++) {
            var v0 = Number(src[k]);
            if (Number.isFinite(v0) && v0 > maxPeak)
                maxPeak = v0;
        }
        var denom = maxPeak > 1.01 ? maxPeak : 1.0;
        var bars = [];
        for (var b = 0; b < targetCount; b++) {
            var start = Math.floor((b * src.length) / targetCount);
            var end = Math.max(start + 1, Math.min(src.length, Math.floor(((b + 1) * src.length) / targetCount)));
            var peak = 0.0;
            for (var idx = start; idx < end; idx++) {
                var val = Number(src[idx]);
                if (Number.isFinite(val) && val > peak)
                    peak = val;
            }
            var norm = denom > 0 ? Math.max(0.0, Math.min(1.0, peak / denom)) : 0.0;
            bars.push(Math.max(4, Math.min(26, Math.round(4 + norm * 22))));
        }
        return bars;
    }

    function triggerAudioPlayback() {
        root.audioNotice = "";
        root.audioToggleRequested();
        var rawPath = String(root.resolvedAudioPath ?? "").trim();
        if (rawPath.length === 0) {
            root.audioNotice = "Audio file is not available yet.";
            return;
        }
        var opened = false;
        if (root.store && typeof root.store.openAudioPath === "function") {
            opened = Boolean(root.store.openAudioPath(rawPath));
        } else {
            var clean = rawPath.replace(/^file:\/\//i, "");
            if (clean.startsWith("/") && clean.indexOf("\0") < 0 && clean.indexOf("\\") < 0 && clean.split("/").indexOf("..") < 0)
                opened = Boolean(Qt.openUrlExternally("file://" + clean));
        }
        root.audioNotice = opened ? "Opened in audio player" : "Could not open audio file.";
    }

    implicitWidth: parent ? parent.width : 640
    implicitHeight: col.implicitHeight

    ListModel { id: fileModel }

    function parseVal(raw, fallback) {
        if (typeof raw === "string" && raw.length > 0) {
            try { return JSON.parse(raw); } catch (e) { return fallback; }
        }
        return (raw !== null && raw !== undefined) ? raw : fallback;
    }

    function iconForFile(name, explicitIcon) {
        if (explicitIcon && explicitIcon.length > 0) return explicitIcon;
        var low = String(name ?? "").toLowerCase();
        if (/\.pptx?$/.test(low)) return "slideshow";
        if (/\.xlsx?$|\.csv$/.test(low)) return "table_chart";
        if (/\.pdf$/.test(low)) return "picture_as_pdf";
        if (/\.(png|jpg|jpeg|webp|svg)$/.test(low)) return "image";
        if (/\.(mp3|opus|wav|m4a)$/.test(low)) return "audio_file";
        return "description";
    }

    function syncFiles() {
        var data = (root.blockData && typeof root.blockData === "object") ? root.blockData : ({});
        var raw = root.parseVal(root.files !== null ? root.files : (data.files ?? data.items ?? []), []);
        var src = Array.isArray(raw) ? raw : [];
        for (var i = 0; i < src.length; i++) {
            var f = src[i] || {};
            var fname = String(f.title ?? f.name ?? "");
            var entry = {
                fileId: String(f.id ?? f.entityId ?? ("file_" + i)),
                fileIcon: iconForFile(fname, f.icon),
                fileTitle: fname,
                fileFacts: String(f.beside ?? f.factsLine ?? f.subtitle ?? ""),
                fileTrailing: String(f.trailingText ?? f.trailing ?? "Space to preview"),
                fileSelected: Boolean(f.selected ?? false),
                fileStageKind: String(f.stageKind ?? ""),
                fileHandleJson: JSON.stringify(f.objectHandle ?? f)
            };
            if (i < fileModel.count) {
                var cur = fileModel.get(i);
                for (var k in entry) {
                    if (cur[k] !== entry[k]) fileModel.setProperty(i, k, entry[k]);
                }
            } else {
                fileModel.append(entry);
            }
        }
        while (fileModel.count > src.length) fileModel.remove(fileModel.count - 1, 1);
    }

    function openFile(fileId, fileTitle, fileFacts, stageKind, handleObj) {
        root.fileActivated(fileId, handleObj);
        var h = handleObj || {};
        if (stageKind === "interactive_app" && root.store && typeof root.store.openStage === "function") {
            root.store.openStage("interactive_app", fileTitle, fileFacts, {
                appId: fileId,
                installed: Boolean(h.installed ?? false),
                sliders: h.sliders ?? [],
                formula: h.formula ?? null,
                totalLabel: String(h.totalLabel ?? "Estimated total"),
                unit: String(h.unit ?? "SEK")
            });
            return;
        }
        var rawPath = String(h.path ?? h.uri ?? "").trim();
        if (rawPath.length > 0 && (rawPath.startsWith("/") || rawPath.startsWith("file://"))
                && root.store && typeof root.store.openPanelDocument === "function") {
            var cleanPath = rawPath.replace(/^file:\/\/(?:localhost)?/i, "");
            try { cleanPath = decodeURIComponent(cleanPath); } catch (e) {}
            if (cleanPath.startsWith("/")) {
                root.store.openPanelDocument(cleanPath, fileTitle, 0, true);
                return;
            }
        }
        root.peekRequested(handleObj);
        if (root.store && typeof root.store.peekObject === "function" && handleObj) {
            root.store.peekObject(handleObj);
        }
    }

    Component.onCompleted: syncFiles()
    onBlockDataChanged: syncFiles()
    onFilesChanged: syncFiles()

    ColumnLayout {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 18

        ColumnLayout {
            visible: fileModel.count > 0
            Layout.fillWidth: true
            spacing: 4

            S.TText {
                visible: root.resolvedTitle.length > 0
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                text: root.resolvedTitle
                role: "section"
                size: 16
                wght: 600
                ink: "main"
                elide: Text.ElideRight
            }

            ListView {
                Layout.fillWidth: true
                Layout.preferredHeight: contentHeight
                implicitHeight: contentHeight
                interactive: false
                reuseItems: true
                cacheBuffer: 320
                boundsBehavior: Flickable.StopAtBounds
                spacing: 2
                model: fileModel

                delegate: Item {
                    id: fDel
                    required property string fileId
                    required property string fileIcon
                    required property string fileTitle
                    required property string fileFacts
                    required property string fileTrailing
                    required property bool fileSelected
                    required property string fileStageKind
                    required property string fileHandleJson

                    width: ListView.view ? ListView.view.width : root.width
                    implicitHeight: fRow.implicitHeight
                    height: implicitHeight

                    S.TEntityRow {
                        id: fRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        entityId: fDel.fileId
                        icon: fDel.fileIcon
                        title: fDel.fileTitle
                        beside: fDel.fileFacts
                        trailingText: fDel.fileTrailing
                        selected: fDel.fileSelected
                        peekable: true
                        objectHandle: root.parseVal(fDel.fileHandleJson, null)
                        compactColumns: root.compactColumns
                        onActivated: root.openFile(fDel.fileId, fDel.fileTitle, fDel.fileFacts, fDel.fileStageKind, objectHandle)
                        onPeekRequested: obj => {
                            root.peekRequested(obj);
                            if (root.store && typeof root.store.peekObject === "function" && obj) {
                                root.store.peekObject(obj);
                            }
                        }
                    }
                }
            }
        }

        ColumnLayout {
            visible: root.hasAudio
            Layout.fillWidth: true
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                spacing: 12

                S.TText {
                    Layout.fillWidth: true
                    text: String(d.audioTitle ?? root.audioTitle)
                    role: "section"
                    size: 16
                    wght: 600
                    ink: "main"
                }

                S.TText {
                    text: root.resolvedAudioPos.length > 0 && root.resolvedAudioDur.length > 0
                        ? (root.resolvedAudioPos + " / " + root.resolvedAudioDur)
                        : (root.resolvedAudioDur || root.resolvedAudioPos)
                    role: "meta"
                    size: 13
                    wght: 450
                    ink: "meta"
                    tabular: true
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                spacing: 12

                S.TButton {
                    variant: "elevated"
                    compact: true
                    icon: root.audioPlaying ? "pause" : "play_arrow"
                    text: root.audioPlaying ? "Pause" : "Play"
                    tooltip: root.resolvedAudioPath.length > 0 ? "Play audio summary" : "Audio file unavailable"
                    onClicked: root.triggerAudioPlayback()
                }

                Row {
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 3
                    height: 28

                    Repeater {
                        model: root.waveBars

                        Rectangle {
                            required property int modelData
                            required property int index
                            readonly property bool played: (index / Math.max(1, root.waveBars.length)) <= root.resolvedAudioProg
                            anchors.verticalCenter: parent.verticalCenter
                            width: 3
                            height: modelData
                            radius: 2
                            color: played ? S.DS.inkMain : Qt.alpha(S.DS.inkMain, 0.22)
                        }
                    }
                }

                Item { Layout.fillWidth: true }
            }

            S.TText {
                visible: root.audioNotice.length > 0
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                text: root.audioNotice
                textFormat: Text.PlainText
                role: "meta"
                size: 13
                wght: 430
                ink: "meta"
            }
        }
    }
}

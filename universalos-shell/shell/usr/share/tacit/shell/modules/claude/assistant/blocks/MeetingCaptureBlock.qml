import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.stratum as S

// Local-first meeting capture, live plain-text notes, and post-call decisions block.
// Records audio locally on this computer and runs transcription after you finish.
Item {
    id: root

    property var store: null
    property var blockData: ({})
    property bool compactColumns: false

    property string meetingId: ""
    property string title: "Meeting notes"
    property string mode: "local"
    property bool recording: false
    property bool paused: false
    property string pausedReason: ""
    property int elapsedSec: 0
    property string elapsedText: ""
    property bool captureFirst: true
    property bool keepAudio: false
    property bool _keepAudioTouched: false
    property string notesText: ""
    property var decisions: null

    signal finishRequested(string notes)
    signal pauseToggleRequested()
    signal keepAudioToggled(bool keep)
    signal pointAtScreenRequested()
    signal notesEdited(string notes)

    function parseVal(raw, fallback) {
        if (typeof raw === "string" && raw.length > 0) {
            try { return JSON.parse(raw); } catch (e) { return fallback; }
        }
        return (raw !== null && raw !== undefined) ? raw : fallback;
    }

    function formatTimer(sec) {
        var total = Math.max(0, Math.floor(Number(sec || 0)));
        var hh = Math.floor(total / 3600);
        var mm = String(Math.floor(total / 60) % 60).padStart(2, "0");
        var ss = String(total % 60).padStart(2, "0");
        return hh > 0 ? (hh + ":" + mm + ":" + ss) : (mm + ":" + ss);
    }

    readonly property var d: (root.blockData && typeof root.blockData === "object") ? root.blockData : ({})
    readonly property string resolvedMeetingId: root.meetingId.length > 0 ? root.meetingId : String(d.meeting_id ?? d.meetingId ?? "")
    readonly property string resolvedTitle: String(d.title ?? root.title)
    readonly property string resolvedMode: {
        var m = String(d.mode ?? root.mode ?? "local");
        return m === "cloud" ? "cloud" : "local";
    }
    readonly property string resolvedState: String(d.state ?? "")
    readonly property bool stateIsPaused: resolvedState === "paused"
        || resolvedState === "paused_user"
        || resolvedState === "paused_silence"
        || resolvedState === "paused_indicator_lost"
        || resolvedState.indexOf("paused_") === 0
    readonly property bool isRecording: d.recording !== undefined
        ? Boolean(d.recording)
        : (resolvedState === "recording" || stateIsPaused || root.recording)
    readonly property bool isPaused: d.paused !== undefined
        ? Boolean(d.paused)
        : (stateIsPaused || root.paused)
    readonly property string resolvedPausedReason: String(d.paused_reason ?? d.pausedReason ?? root.pausedReason ?? (resolvedState === "paused_user" ? "user" : ""))
    readonly property int resolvedElapsedSec: {
        if (d.elapsed_sec !== undefined && Number.isFinite(Number(d.elapsed_sec)))
            return Math.max(0, Math.floor(Number(d.elapsed_sec)));
        if (d.elapsedSec !== undefined && Number.isFinite(Number(d.elapsedSec)))
            return Math.max(0, Math.floor(Number(d.elapsedSec)));
        if (d.elapsed_ms !== undefined && Number.isFinite(Number(d.elapsed_ms)))
            return Math.max(0, Math.floor(Number(d.elapsed_ms) / 1000));
        return Math.max(0, root.elapsedSec);
    }
    readonly property string resolvedTimerText: {
        if (root.elapsedText.length > 0)
            return root.elapsedText;
        var explicit = String(d.elapsedText ?? d.elapsed ?? "").trim();
        if (explicit.length > 0)
            return explicit;
        return root.formatTimer(root.resolvedElapsedSec);
    }
    readonly property bool resolvedCaptureFirst: d.capture_first !== undefined
        ? Boolean(d.capture_first)
        : (d.captureFirst !== undefined
            ? Boolean(d.captureFirst)
            : (d.capture_mode !== undefined ? String(d.capture_mode) === "capture_first" : root.captureFirst))
    readonly property bool resolvedKeepAudio: root._keepAudioTouched
        ? root.keepAudio
        : (root.keepAudio || Boolean(d.keep_audio ?? d.keepAudio ?? false))
    readonly property string statusHeaderText: {
        var explicit = String(d.statusLabel ?? d.status_label ?? "").trim();
        if (explicit.length > 0)
            return explicit;
        if (root.isRecording) {
            if (root.isPaused) {
                if (root.resolvedPausedReason === "indicator_lost")
                    return "Recording paused · top indicator needed";
                if (root.resolvedPausedReason === "user")
                    return "Recording paused";
                return "Recording paused · 3m silence";
            }
            return root.resolvedMode === "cloud" ? "Recording · Cloud" : "Recording · Local";
        }
        return "Notes saved";
    }
    readonly property string captureFirstNote: {
        var explicit = String(d.captureNote ?? d.capture_note ?? "").trim();
        if (explicit.length > 0)
            return explicit;
        return "Saving audio locally · transcript runs right after you stop";
    }

    implicitWidth: parent ? parent.width : 640
    implicitHeight: col.implicitHeight

    ListModel { id: decisionModel }

    function syncDecisions() {
        var data = (root.blockData && typeof root.blockData === "object") ? root.blockData : ({});
        var raw = root.parseVal(root.decisions !== null ? root.decisions : (data.decisions ?? []), []);
        var src = Array.isArray(raw) ? raw : [];
        for (var i = 0; i < src.length; i++) {
            var it = src[i] || {};
            var entry = {
                decId: String(it.id ?? ("dec_" + i)),
                decTitle: String(it.title ?? it.summary ?? ""),
                decOwner: String(it.owner ?? it.beside ?? ""),
                decDue: String(it.due ?? it.trailingText ?? "")
            };
            if (i < decisionModel.count) {
                var cur = decisionModel.get(i);
                for (var k in entry) {
                    if (cur[k] !== entry[k]) decisionModel.setProperty(i, k, entry[k]);
                }
            } else {
                decisionModel.append(entry);
            }
        }
        while (decisionModel.count > src.length) decisionModel.remove(decisionModel.count - 1, 1);
    }

    function dispatchStoreOp(op, payload) {
        if (root.store && typeof root.store.commandDispatched === "function") {
            root.store.commandDispatched(op, payload);
        }
    }

    Component.onCompleted: {
        var data = (root.blockData && typeof root.blockData === "object") ? root.blockData : ({});
        if (d.keep_audio !== undefined || d.keepAudio !== undefined) {
            root.keepAudio = Boolean(d.keep_audio ?? d.keepAudio);
        }
        if (root.notesText.length === 0 && data.notes) {
            notesArea.text = String(data.notes);
        } else if (root.notesText.length > 0) {
            notesArea.text = root.notesText;
        }
        syncDecisions();
    }
    onBlockDataChanged: syncDecisions()
    onDecisionsChanged: syncDecisions()
    onResolvedMeetingIdChanged: root._keepAudioTouched = false
    onNotesTextChanged: {
        if (notesArea.text !== root.notesText)
            notesArea.text = root.notesText;
    }

    ColumnLayout {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 12

        ColumnLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            spacing: 4

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                S.TText {
                    Layout.fillWidth: true
                    text: root.resolvedTitle
                    role: "section"
                    size: 16
                    wght: 600
                    ink: "main"
                    elide: Text.ElideRight
                }

                S.TGlyph {
                    visible: root.isRecording
                    text: root.isPaused ? "pause_circle" : "fiber_manual_record"
                    size: root.isPaused ? 14 : 11
                    filled: !root.isPaused
                    ink: root.isPaused ? "meta" : "risk"
                }

                S.TText {
                    text: root.statusHeaderText
                    role: "meta"
                    size: 13
                    wght: 500
                    ink: root.isRecording && !root.isPaused ? "main" : "meta"
                }

                S.TText {
                    visible: root.isRecording || root.resolvedElapsedSec > 0 || root.elapsedText.length > 0
                    text: root.resolvedTimerText
                    role: "meta"
                    size: 13
                    wght: 500
                    ink: "meta"
                    tabular: true
                }
            }

            S.TText {
                visible: root.isRecording && root.resolvedCaptureFirst
                Layout.fillWidth: true
                text: root.captureFirstNote
                role: "meta"
                size: 13
                wght: 430
                ink: "meta"
                wrapMode: Text.Wrap
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            implicitHeight: Math.max(120, notesArea.contentHeight + 24)

            Rectangle {
                anchors.fill: parent
                radius: S.DS.rThumb
                color: notesArea.activeFocus ? S.DS.washSubtle : S.DS.washTray
                Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
            }

            S.TFocusRing {
                shown: notesArea.activeFocus
                corner: S.DS.rThumb
            }

            TextArea {
                id: notesArea
                anchors.fill: parent
                padding: 12
                wrapMode: TextArea.Wrap
                textFormat: TextEdit.PlainText
                renderType: Text.NativeRendering
                color: S.DS.inkMain
                placeholderTextColor: S.DS.inkFaint
                selectionColor: S.DS.washActive
                selectedTextColor: S.DS.inkMain
                font.family: S.DS.fontMain
                font.pixelSize: Math.max(14, Math.round(14 * S.DS.fontScale))
                font.letterSpacing: S.DS.darkOpticalTracking(14)
                placeholderText: "Jot down key points while recording stays local..."
                activeFocusOnTab: visible || activeFocus
                background: Item {}
                onTextChanged: {
                    if (root.notesText !== text) {
                        root.notesText = text;
                        root.notesEdited(text);
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.NoButton
                    hoverEnabled: true
                    cursorShape: Qt.IBeamCursor
                }
            }
        }

        Flow {
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            spacing: 8

            S.TButton {
                variant: "primary"
                text: root.isRecording ? "Finish" : "Organize notes"
                onClicked: {
                    const currentNotes = notesArea.text.length > 0 ? notesArea.text : root.notesText;
                    root.finishRequested(currentNotes);
                    if (root.isRecording) {
                        root.dispatchStoreOp("meeting_finish", {
                            "meeting_id": root.resolvedMeetingId,
                            "notes": currentNotes,
                            "keep_audio": root.resolvedKeepAudio,
                            "delete_audio_after_notes": !root.resolvedKeepAudio
                        });
                    }
                }
            }

            S.TButton {
                visible: root.isRecording
                variant: "elevated"
                text: root.isPaused ? "Resume" : "Pause"
                onClicked: {
                    root.pauseToggleRequested();
                    root.dispatchStoreOp(root.isPaused ? "meeting_resume" : "meeting_pause", {
                        "meeting_id": root.resolvedMeetingId
                    });
                }
            }

            S.TButton {
                variant: "elevated"
                text: root.resolvedKeepAudio ? "Keeping audio" : "Keep audio"
                onClicked: {
                    const nextKeep = !root.resolvedKeepAudio;
                    root._keepAudioTouched = true;
                    root.keepAudio = nextKeep;
                    root.keepAudioToggled(nextKeep);
                }
            }

            S.TButton {
                variant: "elevated"
                text: "Point at screen"
                onClicked: root.pointAtScreenRequested()
            }
        }

        ColumnLayout {
            visible: decisionModel.count > 0
            Layout.fillWidth: true
            spacing: 4

            S.TText {
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                text: "Decisions"
                role: "section"
                size: 15
                wght: 600
                ink: "main"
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
                model: decisionModel

                delegate: Item {
                    id: dDel
                    required property string decId
                    required property string decTitle
                    required property string decOwner
                    required property string decDue

                    width: ListView.view ? ListView.view.width : root.width
                    implicitHeight: dRow.implicitHeight
                    height: implicitHeight

                    S.TEntityRow {
                        id: dRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        entityId: dDel.decId
                        icon: "check"
                        title: dDel.decTitle
                        beside: dDel.decOwner
                        trailingText: dDel.decDue
                        compactColumns: root.compactColumns
                    }
                }
            }
        }
    }
}

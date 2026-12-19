import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S
import "ActivityWords.js" as Words

/**
 * Arena Proof-of-Work & Checkpoint Card:
 * Summarizes what a turn changed on a calm Stratum washTray surface with clickable inline file-diff
 * chips (+add / -del), Review diff action, and 1-click confirmable Put back (Undo).
 */
Item {
    id: card
    property var files: []            // [{ path, add, del, kind }]
    property int add: 0
    property int del: 0
    property string cwd: ""
    property bool canUndo: false
    property bool open: false
    property string undo: ""          // "" | "ask" | "busy" | "done"
    property var fs: null
    property bool onCopy: false
    readonly property bool fsMode: card.fs !== null
    readonly property bool undone: card.undo === "done" || (card.fs?.undone ?? false)
    readonly property var fsCount: card.fsMode ? ["moved", "made", "deleted", "replaced"].reduce((a, k) => a + (card.fs[k] ?? []).length, 0) : 0
    readonly property string fsWords: {
        if (!card.fsMode) return "";
        const n = (k) => (card.fs[k] ?? []).length;
        const said = (c, verb, one, many) => c ? `${verb} ${c} ${c === 1 ? one : many}` : "";
        return [said(n("moved"), "Moved", "file", "files"), said(n("deleted"), "Deleted", "file", "files"), said(n("madeDirs"), "Made", "folder", "folders"),
                said(n("made"), "Made", "file", "files"), said(n("replaced"), "Replaced", "file", "files"),
                said(n("inplace"), "Changed", "file in place", "files in place")].filter(x => x).slice(0, 3).join(" · ");
    }
    readonly property var fsRows: !card.fsMode ? [] : [].concat(
        (card.fs.moved ?? []).map(m => ({ label: `${m[0]} → ${m[1]}` })),
        (card.fs.made ?? []).map(p => ({ label: `${p}  ·  new` })),
        (card.fs.deleted ?? []).map(p => ({ label: `${p}  ·  deleted` })),
        (card.fs.replaced ?? []).map(p => ({ label: `${p}  ·  replaced` })),
        (card.fs.inplace ?? []).map(p => ({ label: card.onCopy ? `${p}  ·  changed in place, not kept yet` : `${p}  ·  changed in place, can't be undone` })))
    readonly property var rows: card.fsMode ? card.fsRows : card.files
    signal viewChanges()
    signal undoAsked(var done)        // done(ok)
    onUndoChanged: if (card.undo === "ask") askLapse.restart(); else askLapse.stop()
    Timer { id: askLapse; interval: 5000; onTriggered: if (card.undo === "ask") card.undo = "" }

    readonly property var shown: card.open ? card.rows : card.rows.slice(0, 4)
    readonly property int sumAdd: card.files.length > 0 ? card.files.reduce((a, f) => a + (f.add ?? 0), 0) : card.add
    readonly property int sumDel: card.files.length > 0 ? card.files.reduce((a, f) => a + (f.del ?? 0), 0) : card.del
    readonly property int displayAdd: card.files.length > 0 && card.sumAdd > 0 ? card.sumAdd : card.add
    readonly property int displayDel: card.files.length > 0 && card.sumDel > 0 ? card.sumDel : card.del
    function rel(p) {
        const home = Quickshell.env("HOME");
        if (card.cwd.length && p.startsWith(card.cwd + "/")) return p.substring(card.cwd.length + 1);
        return p.startsWith(home + "/") ? "~" + p.substring(home.length) : p;
    }

    readonly property bool singleFile: !card.fsMode && !card.undone && card.files.length === 1
    readonly property string singleFileName: card.singleFile ? (String(card.files[0].path ?? "").split("/").pop() || card.rel(card.files[0].path ?? "")) : ""

    implicitHeight: bodyCol.implicitHeight + (card.singleFile ? 16 : 20)

    Rectangle {
        anchors.fill: parent
        radius: 10
        color: S.DS.washTray
    }

    Column {
        id: bodyCol
        anchors { left: parent.left; right: parent.right; leftMargin: 14; rightMargin: 10; verticalCenter: parent.verticalCenter }
        spacing: 6

        RowLayout {
            width: parent.width
            spacing: 8

            S.TGlyph {
                text: card.undone ? "undo" : card.fsMode ? "drive_file_move" : "check_circle"
                size: 15
                ink: card.undone ? "meta" : "success"
            }

            S.TText {
                Layout.fillWidth: true
                text: card.undone ? "Changes put back · workspace restored"
                    : card.fsMode ? (card.fs.cant ? (card.onCopy ? "Changed on the copy, not kept yet" : "Files changed here can't be undone") : card.fsWords)
                    : card.singleFile ? card.singleFileName
                    : `${card.files.length} files changed`
                role: card.singleFile ? "mono" : "meta"; size: 13; wght: card.singleFile ? 480 : 500; ink: "main"
                elide: Text.ElideMiddle
            }

            Row {
                visible: !card.undone && !card.fsMode && (card.displayAdd > 0 || card.displayDel > 0)
                spacing: 6
                S.TText { visible: card.displayAdd > 0; text: `+${card.displayAdd}`; role: "mono"; size: 12; tabular: true; wght: 480; ink: "success" }
                S.TText { visible: card.displayDel > 0; text: `−${card.displayDel}`; role: "mono"; size: 12; tabular: true; wght: 480; ink: "risk" }
            }

            S.TButton {
                visible: !card.fsMode || (card.rows.length > 4 && !card.undone)
                text: card.fsMode ? (card.open ? "Show fewer" : "View all") : "Review diff"
                variant: "word"
                compact: true
                onClicked: card.fsMode ? card.open = !card.open : card.viewChanges()
            }

            S.TButton {
                visible: card.canUndo && !card.undone && !(card.fsMode && (card.fs.undone || card.fs.cant || card.fsCount === 0))
                text: card.undo === "ask"
                    ? (card.fsMode ? `Put back ${card.fsCount}?` : `Put back ${card.files.length === 1 ? "file" : card.files.length + " files"}?`)
                    : card.undo === "busy" ? "Restoring…" : "Put back"
                variant: card.undo === "ask" ? "primary" : "subtle"
                compact: true
                onClicked: {
                    if (card.undo === "") card.undo = "ask";
                    else if (card.undo === "ask") {
                        card.undo = "busy";
                        card.undoAsked(ok => card.undo = ok ? "done" : "");
                    }
                }
            }
        }

        // Clickable inline file list when multiple files changed (no box-in-box pill clutter)
        Flow {
            visible: !card.fsMode && !card.undone && card.files.length > 1
            width: parent.width
            spacing: 4

            Repeater {
                model: card.shown
                delegate: Item {
                    id: diffChip
                    required property var modelData
                    readonly property string fileName: String(modelData.path ?? "").split("/").pop() || card.rel(modelData.path ?? "")
                    width: chipRow.implicitWidth + 14
                    height: 24

                    Rectangle {
                        anchors.fill: parent
                        radius: 6
                        color: S.DS.washHover
                        visible: chipMa.containsMouse
                    }

                    Row {
                        id: chipRow
                        anchors.centerIn: parent
                        spacing: 5
                        S.TText { text: diffChip.fileName; role: "mono"; size: 12; wght: 440; ink: chipMa.containsMouse ? "main" : "sec" }
                        S.TText { visible: (diffChip.modelData.add ?? 0) > 0; text: `+${diffChip.modelData.add}`; role: "mono"; size: 12; tabular: true; wght: 440; ink: "success" }
                        S.TText { visible: (diffChip.modelData.del ?? 0) > 0; text: `−${diffChip.modelData.del}`; role: "mono"; size: 12; tabular: true; wght: 440; ink: "risk" }
                    }

                    MouseArea {
                        id: chipMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: card.viewChanges()
                    }
                    S.TTooltip { text: card.rel(diffChip.modelData.path ?? ""); hovered: chipMa.containsMouse; below: true }
                }
            }

            S.TButton {
                visible: card.rows.length > 4
                text: card.open ? "Show fewer" : `+${card.rows.length - 4} more`
                variant: "word"
                compact: true
                onClicked: card.open = !card.open
            }
        }

        // Filesystem command changes list
        Column {
            visible: card.fsMode && card.rows.length > 0 && !card.undone
            width: parent.width
            spacing: 2

            Repeater {
                model: card.shown
                delegate: S.TText {
                    required property var modelData
                    width: parent.width
                    text: modelData.label ?? ""
                    role: "mono"; size: 12; ink: "sec"
                    elide: Text.ElideMiddle
                }
            }
        }
    }
}

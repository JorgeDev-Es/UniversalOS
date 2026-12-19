import QtQuick
import QtQuick.Controls
import qs.modules.common.functions
import qs.modules.tacit
import qs.modules.stratum as S

// What an edit changed, line by line: calm translucent Stratum washes with a 2 px change rail
// beside added and removed lines, quiet unchanged context, and tabular file line numbers.
// An Edit gives both sides, a Write only the new text, a Codex apply_patch its own +/- lines under
// per-file headers.
Item {
    id: diff
    // calm: Tacit's quiet reading for the side panel's trail — accent tint for added lines,
    // dimmed well for removed lines; default uses calibrated Stratum translucent success/risk washes.
    property bool calm: false
    readonly property color addFill: diff.calm ? ColorUtils.transparentize(S.DS.accent, 0.91) : Qt.rgba(108 / 255, 186 / 255, 134 / 255, 0.12)
    readonly property color delFill: diff.calm ? S.DS.washWell : Qt.rgba(218 / 255, 102 / 255, 96 / 255, 0.13)
    readonly property color addInk: S.DS.inkMain
    readonly property color delInk: diff.calm ? S.DS.inkFaint : S.DS.inkMain
    readonly property color addMark: diff.calm ? S.DS.accent : S.DS.success
    readonly property color delMark: diff.calm ? S.DS.inkFaint : S.DS.risk
    property var item: ({})
    // Review: a line can be commented on. startLine is the new file's line of the first row
    // (the hunk's start), so each row knows its line; a removed line reports where it was.
    property bool commentable: false
    property int startLine: 0
    signal commentRequested(int line, string text)
    // the file's line for each row of a patch (0 where there is none)
    function numbered(rows) {
        let n = diff.startLine;
        for (const r of rows) {
            if (r.kind === "same" || r.kind === "add") r.line = n++;
            else if (r.kind === "del") r.line = n;
            else r.line = 0;
        }
        return rows;
    }
    readonly property var rows: diff.numbered((() => {
        const it = diff.item;
        const out = [];
        if (it.patch) {
            for (const l of it.patch.split("\n")) {
                if (l.startsWith("*** Begin Patch") || l.startsWith("*** End Patch")) continue;
                const file = /^\*\*\* (Update|Add|Delete) File: (.*)$/.exec(l);
                if (file) out.push({ kind: "file", text: file[2] });
                else if (l.startsWith("@@")) out.push({ kind: "gap", text: l.substring(2).trim() });
                else if (l.startsWith("+")) out.push({ kind: "add", text: l.substring(1) });
                else if (l.startsWith("-")) out.push({ kind: "del", text: l.substring(1) });
                else out.push({ kind: "same", text: l.startsWith(" ") ? l.substring(1) : l });
            }
            return out;
        }
        const a = (it.old ?? "").length ? it.old.split("\n") : [];
        const b = (it.new ?? "").split("\n");
        let p = 0;
        while (p < a.length && p < b.length && a[p] === b[p]) p++;
        let q = 0;
        while (q < a.length - p && q < b.length - p && a[a.length - 1 - q] === b[b.length - 1 - q]) q++;
        for (const l of a.slice(Math.max(0, p - 2), p)) out.push({ kind: "same", text: l });
        for (const l of a.slice(p, a.length - q)) out.push({ kind: "del", text: l });
        for (const l of b.slice(p, b.length - q)) out.push({ kind: "add", text: l });
        for (const l of b.slice(b.length - q, Math.min(b.length, b.length - q + 2))) out.push({ kind: "same", text: l });
        return out;
    })())
    property real maxHeight: 360
    // Cap synchronous delegate count when a caller passes an unbounded maxHeight (e.g. 1e6) on a
    // huge Write/Edit, while bounded boxes stay fully virtualized via ListView.
    property int rowLimit: 240
    property bool showAll: false
    onItemChanged: diff.showAll = false
    readonly property int totalRows: diff.rows.length
    readonly property bool truncated: !diff.showAll && diff.maxHeight >= 1e5 && diff.rows.length > diff.rowLimit
    readonly property var shownRows: diff.truncated ? diff.rows.slice(0, diff.rowLimit) : diff.rows
    readonly property int hiddenRows: Math.max(0, diff.rows.length - diff.shownRows.length)
    readonly property real footerHeight: diff.hiddenRows > 0 ? 36 : 0
    implicitHeight: diff.shownRows.length === 0 ? 0
        : Math.min(diff.maxHeight, list.contentHeight > 0 ? list.contentHeight : diff.shownRows.length * 24 + diff.footerHeight)

    Component {
        id: commentBtnC
        Rectangle {
            property int rowLine: 0
            property string rowText: ""
            width: 22
            height: 22
            radius: S.DS.rChip
            color: commentArea.pressed ? S.DS.washActive : commentArea.containsMouse ? S.DS.washHover : S.DS.washSubtle
            S.TGlyph {
                anchors.centerIn: parent
                text: "add_comment"
                size: 14
                ink: commentArea.containsMouse ? "main" : "sec"
            }
            MouseArea { id: commentArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: diff.commentRequested(parent.rowLine, parent.rowText) }
        }
    }

    ListView {
        id: list
        anchors.fill: parent
        clip: true
        model: diff.shownRows
        cacheBuffer: 320
        reuseItems: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
        // its own touchpad scroll, as the conversation has: Qt's leaves a pad's gesture to the
        // conversation under it, so a long Write could not be scrolled in place
        GlideWheel { view: list; chain: true; gain: 1.6; gainPerSpeed: 3; gainMax: 6 }
        footer: Item {
            width: list.width
            height: diff.hiddenRows > 0 ? 36 : 0
            visible: diff.hiddenRows > 0
            Rectangle {
                anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                width: moreRow.implicitWidth + 16
                height: 28
                radius: S.DS.rControl
                color: moreArea.pressed ? S.DS.washActive : moreArea.containsMouse ? S.DS.washHover : "transparent"
                Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                Row {
                    id: moreRow
                    x: 8
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 5
                    S.TGlyph { anchors.verticalCenter: parent.verticalCenter; text: "expand_more"; size: 15; ink: moreArea.containsMouse ? "main" : "sec" }
                    S.TText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: `Show ${diff.hiddenRows} more ${diff.hiddenRows === 1 ? "line" : "lines"}`
                        role: "meta"
                        size: 13
                        wght: 500
                        tabular: true
                        ink: moreArea.containsMouse ? "main" : "sec"
                    }
                }
                MouseArea { id: moreArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: diff.showAll = true }
            }
        }
        delegate: Rectangle {
            id: row
            required property var modelData
            width: ListView.view ? ListView.view.width : diff.width
            height: Math.max(24, line.implicitHeight + 4)
            color: modelData.kind === "add" ? diff.addFill
                : modelData.kind === "del" ? diff.delFill : "transparent"
            HoverHandler { id: rowHover; enabled: diff.commentable && row.modelData.line > 0 }
            Loader {
                z: 1
                anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                active: diff.commentable && rowHover.hovered
                sourceComponent: commentBtnC
                onLoaded: {
                    item.rowLine = Qt.binding(() => row.modelData.line);
                    item.rowText = Qt.binding(() => row.modelData.text);
                }
            }
            Rectangle {
                visible: modelData.kind === "add" || modelData.kind === "del"
                anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                width: 2
                color: modelData.kind === "add" ? diff.addMark : diff.delMark
            }
            S.TText {
                id: number
                visible: diff.startLine > 0
                anchors { left: parent.left; leftMargin: 4; top: parent.top; topMargin: 2 }
                width: visible ? 38 : 0
                horizontalAlignment: Text.AlignRight
                textFormat: Text.PlainText
                text: modelData.line > 0 && modelData.kind !== "del" ? `${modelData.line}` : ""
                role: "mono"
                size: 13
                tabular: true
                ink: "faint"
            }
            S.TText {
                id: sign
                anchors { left: number.right; leftMargin: 6; top: parent.top; topMargin: 2 }
                width: 14
                textFormat: Text.PlainText
                text: modelData.kind === "add" ? "+" : modelData.kind === "del" ? "−" : modelData.kind === "gap" ? "⋯" : ""
                role: "mono"
                size: 13
                color: modelData.kind === "add" ? diff.addMark : modelData.kind === "del" ? diff.delMark : S.DS.inkFaint
            }
            S.TText {
                id: line
                anchors { left: sign.right; leftMargin: 4; right: parent.right; rightMargin: diff.commentable ? 32 : 10; top: parent.top; topMargin: 2 }
                textFormat: Text.PlainText
                text: modelData.text.length ? modelData.text : " "
                wrapMode: Text.Wrap
                role: "mono"
                size: 13
                wght: modelData.kind === "file" ? 600 : 450
                color: modelData.kind === "add" ? diff.addInk
                    : modelData.kind === "del" ? diff.delInk
                    : modelData.kind === "same" ? S.DS.inkSec : modelData.kind === "gap" ? S.DS.inkFaint : S.DS.inkMain
            }
        }
    }
}

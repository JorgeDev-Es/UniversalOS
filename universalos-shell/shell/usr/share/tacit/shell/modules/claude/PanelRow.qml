import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.modules.stratum as S

/**
 * A row in the side panel's trail: one mark (breathing accent halo dot while running, check when
 * done, stop_circle when stopped, risk error icon, clock while waiting), title, optional wrapped
 * second line, right-side meta or diff counts aligned to line 1, and trailing chevron.
 */
Item {
    id: row
    property string mark: "done"         // running | done | failed | waiting | stopped | none
    property string glyph: ""             // a glyph in place of the state's mark
    property string title: ""
    property string line: ""
    property string tone: ""              // "live" | "bad" | ""
    property string meta: ""
    property int add: -1                  // a file's lines added and removed, in place of meta
    property int del: -1
    property bool cursor: false
    property bool cameFrom: false
    property bool chevron: true
    property int indent: 0
    property bool compact: false
    property color lineInk: row.tone === "bad" ? S.DS.risk : row.compact ? S.DS.inkMeta : S.DS.inkSec
    property color metaInk: S.DS.inkMeta
    property int metaSize: 13
    property bool metaTabular: true
    property int titleSize: 15
    property int titleWeight: Font.Medium
    property int lineSize: 13
    property alias extra: extraSlot.data
    signal clicked()

    readonly property color riskWash: Qt.rgba(Qt.color(S.DS.risk).r, Qt.color(S.DS.risk).g, Qt.color(S.DS.risk).b, 0.10)
    readonly property color riskHover: Qt.rgba(Qt.color(S.DS.risk).r, Qt.color(S.DS.risk).g, Qt.color(S.DS.risk).b, 0.14)

    implicitHeight: Math.max(44, col.implicitHeight + 16) + (lineText.lineCount > 1 ? 4 : 0)
    width: parent ? parent.width : 0

    S.MaterialSurface {
        anchors {
            fill: parent
            leftMargin: row.tone === "bad" ? -6 + row.indent : -8 + row.indent
            rightMargin: row.tone === "bad" ? -6 : -8
            topMargin: row.tone === "bad" ? 2 : 0
            bottomMargin: row.tone === "bad" ? 2 : 0
        }
        radius: S.DS.rCard
        role: 1
        fillColor: row.cameFrom ? S.DS.washActive
                 : row.tone === "bad" ? ((area.containsMouse || row.cursor) ? row.riskHover : row.riskWash)
                 : (area.containsMouse || row.cursor) ? S.DS.washHover : "transparent"
        hovered: area.containsMouse || row.cursor
        pressed: area.pressed
    }

    Item {
        id: markBox
        x: row.indent
        width: 22
        height: 18
        y: row.line.length > 0 ? col.y + titleText.y + (titleText.height - height) / 2 : (row.height - height) / 2
        // Breathing accent halo dot for running subagents
        Item {
            visible: row.glyph.length === 0 && row.mark === "running"
            anchors.centerIn: parent
            width: 13; height: 13
            Rectangle {
                anchors.centerIn: parent
                width: 13; height: 13; radius: 6.5
                color: ColorUtils.transparentize(S.DS.accent, 0.72)
            }
            Rectangle {
                anchors.centerIn: parent
                width: 7; height: 7; radius: 3.5
                color: S.DS.accent
                SequentialAnimation on opacity {
                    running: row.mark === "running" && row.visible && (row.Window.window?.visible ?? true) && Appearance.agentsMoving
                    loops: Animation.Infinite
                    alwaysRunToEnd: true
                    NumberAnimation { to: 0.45; duration: 1300; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 1; duration: 1300; easing.type: Easing.InOutSine }
                }
            }
        }
        S.TGlyph {
            visible: row.glyph.length > 0 || ["done", "failed", "waiting", "stopped"].includes(row.mark)
            anchors.centerIn: parent
            text: row.glyph.length ? row.glyph : row.mark === "failed" ? "error" : row.mark === "waiting" ? "schedule" : row.mark === "stopped" ? "stop_circle" : "check"
            anchors.verticalCenterOffset: text === "check" ? -2 : 0
            size: 17
            ink: row.mark === "failed" ? "risk"
               : row.glyph.length && row.tone === "live" ? "accent"
               : row.glyph.length ? "sec"
               : row.mark === "waiting" || row.mark === "stopped" || row.compact ? "meta" : "sec"
        }
    }

    Column {
        id: col
        anchors { left: markBox.right; leftMargin: 10; right: row.add >= 0 ? diffNums.left : metaText.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
        spacing: 2
        S.TText {
            id: titleText
            width: parent.width
            textFormat: Text.PlainText
            text: row.title
            elide: Text.ElideRight
            role: "row"
            size: Math.max(13, row.titleSize)
            wght: row.compact ? 430 : (row.titleWeight >= Font.DemiBold ? 580 : 500)
            ink: !row.compact || area.containsMouse || row.cursor ? "main" : "sec"
        }
        S.TText {
            id: lineText
            visible: row.line.length > 0
            readonly property bool canWrap: row.mark === "failed" || row.mark === "stopped" || row.tone === "bad"
            width: row.compact || canWrap ? parent.width + (row.add >= 0 ? diffNums.width : metaText.width) + 10 : parent.width
            wrapMode: canWrap ? Text.Wrap : Text.NoWrap
            maximumLineCount: canWrap ? 2 : 1
            textFormat: Text.PlainText
            text: row.line
            elide: Text.ElideRight
            role: "meta"
            size: Math.max(13, row.lineSize)
            color: row.lineInk
        }
        Item { id: extraSlot; width: parent.width; height: childrenRect.height; visible: children.length > 0 && !row.compact }
    }

    S.TText {
        id: metaText
        visible: row.add < 0
        anchors { right: chev.left; rightMargin: row.chevron ? 6 : 0 }
        y: row.line.length > 0 ? col.y + titleText.y + titleText.baselineOffset - metaText.baselineOffset : (row.height - height) / 2
        text: row.meta
        role: "meta"
        size: Math.max(13, row.metaSize)
        tabular: row.metaTabular
        color: row.metaInk
    }

    Row {
        id: diffNums
        visible: row.add >= 0
        anchors { right: chev.left; rightMargin: row.chevron ? 6 : 0 }
        y: row.line.length > 0 ? col.y + titleText.y + (titleText.height - height) / 2 : (row.height - height) / 2
        spacing: 6
        S.TText { visible: row.add > 0; text: `+${row.add}`; role: "meta"; size: 13; tabular: true; ink: "success" }
        S.TText { visible: row.del > 0; text: `−${row.del}`; role: "meta"; size: 13; tabular: true; ink: "risk" }
    }

    S.TGlyph {
        id: chev
        anchors { right: parent.right }
        y: row.line.length > 0 ? col.y + titleText.y + (titleText.height - height) / 2 : (row.height - height) / 2
        width: row.chevron ? 17 : 0
        text: "chevron_right"
        size: 17
        ink: area.containsMouse || row.cursor ? "sec" : "faint"
        opacity: row.chevron ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: S.DS.dur(140) } }
    }

    MouseArea {
        id: area
        anchors { fill: parent; leftMargin: -8 + row.indent; rightMargin: -8 }
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: row.clicked()
    }
}

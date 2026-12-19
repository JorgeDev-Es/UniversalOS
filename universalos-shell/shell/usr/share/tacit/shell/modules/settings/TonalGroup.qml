import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.primitives
import qs.modules.stratum as S

ColumnLayout {
    id: tg
    property string title: ""
    property string note: ""
    property string aside: ""
    property bool asideAttention: false
    property string asideTip: ""
    property real maxWidth: 620
    default property alias rows: tgHolder.data

    readonly property bool hasRows: tgHolder.implicitHeight > 0

    Layout.fillWidth: true
    Layout.maximumWidth: tg.maxWidth
    Layout.topMargin: (tg.hasRows || tg.note.length > 0) ? (tg.title.length > 0 ? 32 : 16) : 0
    spacing: 0

    RowLayout {
        visible: tg.title.length > 0 && (tg.hasRows || tg.note.length > 0)
        Layout.fillWidth: true
        Layout.bottomMargin: 8
        S.TText {
            Layout.fillWidth: true
            text: tg.title
            role: "meta"
            size: 13
            wght: 520
            ink: "meta"
            wrapMode: Text.Wrap
        }
        S.TText {
            visible: tg.aside.length > 0
            Layout.alignment: Qt.AlignVCenter
            text: tg.aside
            role: "meta"
            size: 13
            wght: tg.asideAttention ? 520 : 420
            ink: tg.asideAttention ? "accent" : "meta"
            HoverHandler { id: tgAsideHover }
            StyledToolTip { text: tg.asideTip; extraVisibleCondition: tgAsideHover.hovered && tg.asideTip.length > 0 }
        }
    }
    Item {
        Layout.fillWidth: true
        implicitHeight: tg.hasRows ? tgHolder.implicitHeight : 0
        ColumnLayout {
            id: tgHolder
            readonly property bool hasLeadRows: {
                for (const c of tgHolder.children) if (c.visible && c.hasLead) return true;
                return false;
            }
            readonly property Item firstRow: {
                let top = null;
                for (const c of tgHolder.children)
                    if (c.visible && c.implicitHeight > 0 && (top === null || c.y < top.y)) top = c;
                return top;
            }
            y: 0
            width: parent.width
            spacing: 0
        }
    }
    S.TText {
        visible: tg.note.length > 0
        Layout.fillWidth: true
        Layout.topMargin: 10
        text: tg.note
        role: "meta"
        size: 13
        wght: 420
        ink: "meta"
        wrapMode: Text.Wrap
        lineHeight: 1.3
    }
}

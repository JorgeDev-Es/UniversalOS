import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.primitives
import qs.modules.stratum as S

// Borderless Stratum Editorial Settings Section — rows sit directly on Plane 0 matte reading sheet
// with quiet section headings and soft typographic hairlines (zero box-in-box clutter).
ColumnLayout {
    id: group
    property string title: ""
    property string note: ""
    property string aside: ""
    property bool asideAttention: false
    property string asideTip: ""
    property alias actions: headerActions.data
    default property alias rows: holder.data

    readonly property bool hasRows: holder.implicitHeight > 0

    Layout.fillWidth: true
    Layout.topMargin: (group.hasRows || group.note.length > 0) ? (group.title.length > 0 ? 32 : 16) : 0
    spacing: 0

    RowLayout {
        visible: group.title.length > 0 && (group.hasRows || group.note.length > 0)
        Layout.fillWidth: true
        Layout.bottomMargin: 8
        S.TText {
            id: heading
            Layout.fillWidth: true
            text: group.title
            role: "meta"
            size: 13
            wght: 520
            ink: "meta"
            wrapMode: Text.Wrap
        }
        S.TText {
            visible: group.aside.length > 0
            Layout.alignment: Qt.AlignVCenter
            text: group.aside
            role: "meta"
            size: 13
            wght: group.asideAttention ? 520 : 420
            ink: group.asideAttention ? "accent" : "meta"
            HoverHandler { id: asideHover }
            StyledToolTip { text: group.asideTip; extraVisibleCondition: asideHover.hovered && group.asideTip.length > 0 }
        }
        Row {
            id: headerActions
            visible: children.length > 0
            Layout.alignment: Qt.AlignVCenter
            spacing: 4
        }
    }

    Item {
        Layout.fillWidth: true
        implicitHeight: group.hasRows ? holder.implicitHeight : 0

        ColumnLayout {
            id: holder
            readonly property bool hasLeadRows: {
                for (const c of holder.children) if (c.visible && c.hasLead) return true;
                return false;
            }
            readonly property Item firstRow: {
                let top = null;
                for (const c of holder.children)
                    if (c.visible && c.implicitHeight > 0 && (top === null || c.y < top.y)) top = c;
                return top;
            }
            y: 0
            width: parent.width
            spacing: 0
        }
    }

    S.TText {
        visible: group.note.length > 0
        Layout.fillWidth: true
        Layout.topMargin: group.hasRows ? 10 : 0
        text: group.note
        role: "meta"
        size: 13
        wght: 420
        ink: "meta"
        wrapMode: Text.Wrap
        lineHeight: 1.3
    }
}

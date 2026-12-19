import QtQuick
import Quickshell
import qs.modules.stratum as S

// Quiet section heading + typographic Stratum row list with critically damped motion.
Item {
    id: band
    property string label: ""
    property var items: []
    property int maxRows: 12
    property bool wrap: true
    property bool foldHot: false
    property var foldWord: rest => ""
    property string foldKey: ""
    property bool foldOpens: false
    property string expandedKey: ""
    property bool reserveLane: false
    property bool showDividers: false
    property int c1Width: 0
    property int c2Width: 0
    property int rowHeight: 40
    signal toggleExpand(string key)
    signal opened(var item)
    signal act(var item, string what)

    readonly property var shown: {
        const list = band.items ?? [];
        if (band.wrap || list.length <= band.maxRows)
            return list;
        const rest = list.slice(band.maxRows - 1);
        return list.slice(0, band.maxRows - 1).concat([{
            key: band.foldKey, n: `and ${rest.length} more`, c1: band.foldWord(rest),
            fold: true, hot: band.foldHot, open: band.foldOpens
        }]);
    }
    readonly property real labelRoom: band.label !== "" ? 30 : 0
    implicitWidth: 240
    implicitHeight: band.labelRoom + rows.height
    height: implicitHeight

    S.TText {
        visible: band.label !== ""
        x: 0
        text: band.label
        height: 24
        verticalAlignment: Text.AlignVCenter
        role: "section"
        size: 15
        wght: 560
        ink: "main"
    }
    Column {
        id: rows
        y: band.labelRoom
        width: band.width
        spacing: band.showDividers ? 0 : 2
        Repeater {
            model: band.shown
            Line {
                required property var modelData
                required property int index
                width: rows.width
                item: modelData
                expanded: band.expandedKey !== "" && band.expandedKey === (modelData.key ?? "")
                reserveLane: band.reserveLane
                showDivider: band.showDividers && index < (band.shown.length - 1)
                c1Width: band.c1Width
                c2Width: band.c2Width
                baseHeight: band.rowHeight
                onToggleExpand: k => band.toggleExpand(k)
                onOpened: it => band.opened(it)
                onAct: (it, what) => band.act(it, what)
            }
        }
    }
}

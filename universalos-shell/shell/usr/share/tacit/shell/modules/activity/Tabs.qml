import QtQuick
import qs.modules.stratum as S

// Quiet typographic word tabs with a razor-thin underline (zero pill capsule slop).
Item {
    id: nav
    property string at: "Overview"
    property string powerBadge: ""
    property string storageBadge: ""
    property bool storageWarn: false
    property bool powerWarn: false
    signal picked(string tab)

    readonly property var tabModel: [
        { key: "Overview", label: "Overview", warn: false },
        { key: "Processes", label: "Processes", warn: false },
        { key: "Storage & I/O", label: "Storage", warn: nav.storageWarn },
        { key: "Power", label: "Power", warn: nav.powerWarn }
    ]
    readonly property int currentIndex: Math.max(0, tabModel.findIndex(t => t.key === nav.at))
    readonly property Item activeItem: {
        const _n = rep.count;
        const _w = row.width;
        if (_n <= 0 || currentIndex < 0 || currentIndex >= _n) return null;
        return rep.itemAt(currentIndex);
    }

    implicitHeight: 32
    implicitWidth: row.implicitWidth
    width: implicitWidth
    height: implicitHeight

    activeFocusOnTab: visible
    Accessible.role: Accessible.PageTabList
    Keys.onLeftPressed: event => {
        nav.picked(nav.tabModel[(nav.currentIndex - 1 + nav.tabModel.length) % nav.tabModel.length].key);
        event.accepted = true;
    }
    Keys.onRightPressed: event => {
        nav.picked(nav.tabModel[(nav.currentIndex + 1) % nav.tabModel.length].key);
        event.accepted = true;
    }

    Row {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        spacing: 26

        Repeater {
            id: rep
            model: nav.tabModel

            Item {
                id: tabItem
                required property var modelData
                required property int index
                readonly property bool active: index === nav.currentIndex

                height: nav.height
                width: innerRow.implicitWidth

                Row {
                    id: innerRow
                    anchors.centerIn: parent
                    spacing: 6

                    S.TText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: tabItem.modelData.label
                        role: "row"
                        size: 14
                        wght: tabItem.active ? 560 : 440
                        ink: tabItem.active ? "main" : (tabMa.containsMouse ? "sec" : "meta")
                    }

                    Rectangle {
                        visible: tabItem.modelData.warn
                        width: 5
                        height: 5
                        radius: 2.5
                        anchors.verticalCenter: parent.verticalCenter
                        color: S.DS.attention
                    }
                }

                MouseArea {
                    id: tabMa
                    anchors.fill: parent
                    anchors.leftMargin: -6
                    anchors.rightMargin: -6
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onPressed: S.DS.markPointer()
                    onClicked: nav.picked(tabItem.modelData.key)
                }
            }
        }
    }

    // Crisp 1.5px accent underline gliding cleanly under the active word
    Rectangle {
        visible: nav.activeItem !== null && width > 2
        y: nav.height - 2
        height: 1.5
        radius: 0.75
        color: S.DS.accent
        x: nav.activeItem ? nav.activeItem.x : 0
        width: nav.activeItem ? nav.activeItem.width : 0
        Behavior on x {
            enabled: width > 2
            NumberAnimation {
                duration: S.DS.keyboardNavActive ? 0 : S.DS.dur(200)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: S.DS.easeArrive
            }
        }
        Behavior on width {
            enabled: width > 2
            NumberAnimation {
                duration: S.DS.keyboardNavActive ? 0 : S.DS.dur(200)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: S.DS.easeArrive
            }
        }
    }
}

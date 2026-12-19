import QtQuick
import qs.modules.stratum as S

// Stratum Plane 0-R Inspector tab bar (Review | Files | Results | Agents).
Item {
    id: tabs
    property var names: []            // [{ key, label }]
    property string current: ""
    signal picked(string key)

    implicitWidth: seg.implicitWidth
    implicitHeight: seg.implicitHeight

    S.TSegmented {
        id: seg
        anchors.verticalCenter: parent.verticalCenter
        model: tabs.names.map(x => x.label)
        currentIndex: Math.max(0, tabs.names.findIndex(x => x.key === tabs.current))
        onActivated: idx => {
            if (idx >= 0 && idx < tabs.names.length)
                tabs.picked(tabs.names[idx].key);
        }
    }
}

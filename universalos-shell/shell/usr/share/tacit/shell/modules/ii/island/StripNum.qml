import QtQuick
import qs.modules.common
import qs.modules.stratum as S

// Numbers in the notch's strip: the time's own face and size, tabular, so they do not shift as they change.
S.TText {
    property bool point: false
    font.family: Appearance.font.family.numbers
    size: 16
    scalable: false
    wght: point ? 560 : 500
    tabular: true
    ink: point ? "main" : "meta"
    opticalCenter: true
    anchors.verticalCenterOffset: opticalDy
}

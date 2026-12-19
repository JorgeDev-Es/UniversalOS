import QtQuick
import qs.modules.common
import qs.modules.stratum as S

// Words in the notch's strip: condensed 15; the point at weight 560 in main ink, the rest at 450 in meta.
S.TText {
    property bool point: false
    font.family: Appearance.font.family.condensed
    size: 15
    scalable: false
    wght: point ? 560 : 450
    ink: point ? "main" : "meta"
    opticalCenter: true
    anchors.verticalCenterOffset: opticalDy
    elide: Text.ElideRight
    maximumLineCount: 1   // one line; a text with line breaks (a script Claude asks to run) painted all of them
}

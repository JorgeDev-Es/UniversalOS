import QtQuick
import qs.modules.stratum as S

// Stratum segmented choice picker (replaces floating underline words with tactile recessed well + lifted thumb).
Item {
    id: words
    property var options: []          // [{ value, label }]
    property var current: ""
    signal picked(var value)

    readonly property int curIdx: Math.max(0, words.options.findIndex(o => o.value === words.current))
    implicitWidth: seg.implicitWidth
    implicitHeight: seg.implicitHeight

    S.TSegmented {
        id: seg
        model: words.options.map(o => ({ label: o.label }))
        currentIndex: words.curIdx
        onActivated: idx => {
            if (idx >= 0 && idx < words.options.length)
                words.picked(words.options[idx].value);
        }
    }
}

import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S

// Calm Stratum Hairline Gauge: supports single-bar OR harmonized multi-segment composition bar + right tabular label.
Item {
    id: g
    property real value: 0
    property string word: ""
    property bool warn: false
    property string freeWord: ""
    property var segments: []       // optional: [{ frac: 0.4, tone: "accent"|"attention"|"sec"|"meta" }]

    readonly property string rightLabel: g.word.length > 0 ? g.word : g.freeWord
    readonly property bool isSegmented: (g.segments?.length ?? 0) > 0
    implicitHeight: 20
    height: implicitHeight

    function toneColor(tone) {
        if (tone === "accent") return S.DS.accent;
        if (tone === "attention") return S.DS.attention;
        if (tone === "sec") return Qt.rgba(Qt.color(S.DS.inkMain).r, Qt.color(S.DS.inkMain).g, Qt.color(S.DS.inkMain).b, 0.44);
        if (tone === "meta") return Qt.rgba(Qt.color(S.DS.inkMeta).r, Qt.color(S.DS.inkMeta).g, Qt.color(S.DS.inkMeta).b, 0.34);
        if (tone === "tint") return Qt.rgba(Qt.color(S.DS.inkMeta).r, Qt.color(S.DS.inkMeta).g, Qt.color(S.DS.inkMeta).b, 0.17);
        return S.DS.inkSec;
    }

    RowLayout {
        anchors.fill: parent
        spacing: 14

        Item {
            Layout.fillWidth: true
            height: g.isSegmented ? 6 : 5

            Rectangle {
                anchors.fill: parent
                radius: height * 0.5
                color: S.DS.washWell
            }

            // Multi-segment composition fill
            Row {
                id: segRow
                visible: g.isSegmented
                anchors.fill: parent
                spacing: 2

                Repeater {
                    model: g.isSegmented ? (g.segments ?? []) : []

                    Rectangle {
                        required property var modelData
                        readonly property real f: Math.max(0, Math.min(1, Number(modelData.frac) || 0))
                        visible: f > 0.004
                        height: parent.height
                        width: visible ? Math.max(4, Math.floor((segRow.width - 4) * f)) : 0
                        radius: parent.height * 0.5
                        color: g.toneColor(modelData.tone)

                        Behavior on width {
                            NumberAnimation {
                                duration: S.DS.dur(220)
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: S.DS.easeArrive
                            }
                        }
                    }
                }
            }

            // Single-value fill
            Rectangle {
                visible: !g.isSegmented
                width: g.value > 0.005 ? Math.max(8, parent.width * Math.max(0, Math.min(1, g.value))) : 0
                height: parent.height
                radius: height * 0.5
                color: g.warn ? S.DS.attention : S.DS.accent
                opacity: g.warn ? 0.92 : 0.86
                Behavior on width {
                    NumberAnimation {
                        duration: S.DS.dur(220)
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: S.DS.easeArrive
                    }
                }
            }
        }

        S.TText {
            visible: g.rightLabel.length > 0
            text: g.rightLabel
            role: "meta"
            size: 13
            tabular: true
            wght: 500
            ink: g.warn ? "attention" : "sec"
        }
    }
}

pragma ComponentBehavior: Bound
import qs.modules.common
import qs.modules.stratum as S
import qs.services
import QtQuick
import QtQuick.Layouts
import Quickshell.Io

// 10-band live Stratum Equalizer talking to EasyEffects via scripts/eq/equalizer.sh.
// Monolithic frosted glass sheet (zero nested SectionCards, zero Material-3 sliders),
// hairline-divided sections, slender Ceramic Alabaster vertical faders, and scrollable
// body so smaller displays never clip or overflow.
Item {
    id: root

    // Kept for caller API compatibility; styling derives strictly from Stratum tokens.
    property QtObject blendedColors: Appearance.colors
    signal closeRequested()

    focus: true
    Keys.onEscapePressed: root.closeRequested()

    // b1..b10 gains in dB, mirrors eq_state.json written by equalizer.sh
    property var bands: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property string presetName: "Flat"
    property bool pending: false
    property string lastError: ""
    readonly property string statusMessage: root.lastError !== "" ? root.lastError
        : !EasyEffects.available ? Translation.tr("EasyEffects is not installed, so nothing is applied")
        : ""
    readonly property var bandLabels: ["32", "63", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
    readonly property real bandRange: 12

    readonly property var presetValues: ({
        "Flat":    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        "Bass":    [5, 7, 5, 2, 1, 0, 0, 0, 1, 2],
        "Treble":  [-2, -1, 0, 1, 2, 3, 4, 5, 6, 6],
        "Vocal":   [-2, -1, 1, 3, 5, 5, 4, 2, 1, 0],
        "Pop":     [2, 4, 2, 0, 1, 2, 4, 2, 1, 2],
        "Rock":    [5, 4, 2, -1, -2, -1, 2, 4, 5, 6],
        "Jazz":    [3, 3, 1, 1, 1, 1, 2, 1, 2, 3],
        "Classic": [0, 1, 2, 2, 2, 2, 1, 2, 3, 4]
    })
    readonly property var presetIcons: ({
        "Flat": "horizontal_rule", "Bass": "graphic_eq", "Treble": "trending_up",
        "Vocal": "mic", "Pop": "star", "Rock": "bolt", "Jazz": "headphones", "Classic": "music_note"
    })

    function refresh() {
        eqGetProc.running = false
        eqGetProc.running = true
    }

    function setBand(index, value) {
        const clamped = Math.max(-root.bandRange, Math.min(root.bandRange, Math.round(value)))
        const same = Math.round(root.bands[index] ?? 0) === clamped && root.presetName === "Custom" && root.pending
        root.bands[index] = clamped
        root.bandsChanged()
        root.presetName = "Custom"
        root.pending = true
        if (same) return
        root.runEq(["set_band", String(index + 1), String(clamped)])
    }

    function applyPending() {
        root.runEq(["apply"])
        root.pending = false
    }

    function applyPreset(name) {
        const vals = root.presetValues[name]
        if (vals) root.bands = vals.slice()
        root.presetName = name
        root.pending = false
        root.runEq(["preset", name])
    }

    function runEq(args) {
        const proc = eqProcComponent.createObject(root, {
            "command": ["bash", Directories.eqScriptPath, Directories.eqStateDir].concat(args)
        })
        proc.running = true
    }

    Component {
        id: eqProcComponent
        Process {
            id: proc
            stderr: StdioCollector { id: eqErrCollector }
            onExited: (exitCode, exitStatus) => {
                if (exitCode === 0) {
                    root.lastError = ""
                } else {
                    const said = eqErrCollector.text.trim().split("\n").pop().replace(/^equalizer\.sh: /, "")
                    root.lastError = said.length > 0 ? said : Translation.tr("The equalizer backend failed")
                }
                proc.destroy()
            }
        }
    }

    Component.onCompleted: root.refresh()

    Process {
        id: eqGetProc
        command: ["bash", Directories.eqScriptPath, Directories.eqStateDir, "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text)
                    root.bands = [
                        Number(data.b1), Number(data.b2), Number(data.b3), Number(data.b4), Number(data.b5),
                        Number(data.b6), Number(data.b7), Number(data.b8), Number(data.b9), Number(data.b10)
                    ]
                    root.presetName = data.preset ?? "Custom"
                    root.pending = !!data.pending
                } catch (e) {
                }
            }
        }
    }

    // Precision vertical Stratum fader (4px track, center-zero Ceramic Alabaster fill, 12px round thumb)
    component VerticalFader: Item {
        id: vf
        property real value: 0
        property real from: -12
        property real to: 12
        signal moved(real v)

        readonly property real span: Math.max(0.001, vf.to - vf.from)
        readonly property real norm: Math.max(0, Math.min(1, (vf.value - vf.from) / vf.span))
        readonly property real zeroNorm: Math.max(0, Math.min(1, (0 - vf.from) / vf.span))
        readonly property real thumbD: dragMa.pressed ? 14 : (dragMa.containsMouse ? 13 : 11)
        readonly property real padY: 8
        readonly property real trackH: Math.max(24, vf.height - vf.padY * 2)
        readonly property real thumbCy: vf.padY + (1 - vf.norm) * vf.trackH
        readonly property real zeroY: vf.padY + (1 - vf.zeroNorm) * vf.trackH

        implicitWidth: 32
        implicitHeight: 170
        activeFocusOnTab: true
        Accessible.role: Accessible.Slider
        Accessible.name: `${Math.round(vf.value)} dB`

        function setFromY(py) {
            const f = Math.max(0, Math.min(1, 1 - (py - vf.padY) / vf.trackH))
            vf.moved(Math.round(vf.from + f * vf.span))
        }

        Keys.onUpPressed: vf.moved(Math.min(vf.to, Math.round(vf.value) + 1))
        Keys.onDownPressed: vf.moved(Math.max(vf.from, Math.round(vf.value) - 1))

        // Subtle 0 dB tick mark
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.round(vf.zeroY)
            width: 14
            height: 1
            color: S.DS.hairlineSoft
        }

        // Unfilled vertical groove
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: vf.padY
            width: 4
            height: vf.trackH
            radius: 2
            color: S.DS.darkMode ? Qt.rgba(1, 1, 1, 0.13) : Qt.rgba(0, 0, 0, 0.12)
        }

        // Active fill anchored from 0 dB center line toward thumb
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.min(vf.thumbCy, vf.zeroY)
            width: 4
            height: Math.max(2, Math.abs(vf.thumbCy - vf.zeroY))
            radius: 2
            color: S.DS.accent
        }

        // Crisp circular Ceramic Alabaster thumb
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: vf.thumbCy - height / 2
            width: vf.thumbD
            height: vf.thumbD
            radius: height / 2
            color: S.DS.accent
            border.width: dragMa.containsMouse || dragMa.pressed ? 2 : 0
            border.color: Qt.alpha(S.DS.baseCool, 0.55)
            Behavior on width { NumberAnimation { duration: S.DS.dur(90) } }
            Behavior on height { NumberAnimation { duration: S.DS.dur(90) } }
        }

        MouseArea {
            id: dragMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPressed: mouse => { S.DS.markPointer(); vf.setFromY(mouse.y) }
            onPositionChanged: mouse => { if (pressed) vf.setFromY(mouse.y) }
            onWheel: wheel => {
                const step = wheel.angleDelta.y > 0 ? 1 : -1
                vf.moved(Math.max(vf.from, Math.min(vf.to, Math.round(vf.value) + step)))
                wheel.accepted = true
            }
        }
    }

    Item {
        anchors.fill: parent
        anchors.margins: 20

        // ── Top editorial header (pinned)
        RowLayout {
            id: eqHeader
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            spacing: 12

            Column {
                Layout.fillWidth: true
                spacing: 2

                Row {
                    spacing: 8
                    S.TGlyph {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "equalizer"
                        size: 18
                        ink: "accent"
                    }
                    S.TText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Translation.tr("Equalizer")
                        role: "section"
                        size: 18
                        wght: 560
                        ink: "main"
                    }
                }

                S.TText {
                    width: parent.width
                    elide: Text.ElideRight
                    text: `${Translation.tr("Preset")}: ${Translation.tr(root.presetName)}`
                    role: "meta"
                    size: 13
                    wght: 440
                    ink: "meta"
                }
            }

            S.TButton {
                icon: "close"
                variant: "word"
                compact: true
                pill: true
                tooltip: Translation.tr("Close")
                onClicked: root.closeRequested()
            }
        }

        // ── Scrollable monolithic body (zero nested cards, never overflows on short displays)
        Flickable {
            id: eqFlick
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: eqHeader.bottom
            anchors.topMargin: 14
            anchors.bottom: eqFooter.top
            anchors.bottomMargin: 14
            contentWidth: width
            contentHeight: eqCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height

            ColumnLayout {
                id: eqCol
                width: eqFlick.width
                spacing: 12

                // Quiet borderless inline notice directly on monolithic glass (zero boxed wrapper)
                RowLayout {
                    Layout.fillWidth: true
                    visible: root.statusMessage !== ""
                    spacing: 8
                    S.TGlyph {
                        text: "info"
                        size: 16
                        ink: "accent"
                    }
                    S.TText {
                        Layout.fillWidth: true
                        text: root.statusMessage
                        role: "meta"
                        size: 13
                        wght: 460
                        ink: "sec"
                        wrapMode: Text.Wrap
                    }
                }

                // Hairline separator above Bands
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: S.DS.hairlineSoft
                }

                // 10-band precision fader bank directly on monolithic glass
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        S.TText {
                            text: Translation.tr("Bands")
                            role: "meta"
                            size: 13
                            wght: 520
                            ink: "meta"
                        }
                        Item { Layout.fillWidth: true }
                        S.TText {
                            text: "+12 dB  ·  0 dB  ·  −12 dB"
                            role: "meta"
                            size: 12
                            tabular: true
                            ink: "faint"
                        }
                    }

                    RowLayout {
                        id: bandRow
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.max(128, Math.min(156, eqFlick.height - (root.statusMessage !== "" ? 204 : 168)))
                        spacing: 6

                        Repeater {
                            model: root.bandLabels.length

                            delegate: ColumnLayout {
                                required property int index
                                Layout.fillWidth: true
                                Layout.preferredWidth: 0
                                Layout.fillHeight: true
                                spacing: 6

                                S.TText {
                                    Layout.alignment: Qt.AlignHCenter
                                    role: "meta"
                                    size: 12
                                    wght: Math.round(root.bands[index] ?? 0) !== 0 ? 540 : 440
                                    tabular: true
                                    ink: Math.round(root.bands[index] ?? 0) !== 0 ? "main" : "meta"
                                    text: `${Math.round(root.bands[index] ?? 0) > 0 ? "+" : ""}${Math.round(root.bands[index] ?? 0)}`
                                }

                                VerticalFader {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    from: -root.bandRange
                                    to: root.bandRange
                                    value: root.bands[index] ?? 0
                                    onMoved: v => root.setBand(index, v)
                                }

                                S.TText {
                                    Layout.alignment: Qt.AlignHCenter
                                    role: "meta"
                                    size: 12
                                    tabular: true
                                    ink: "meta"
                                    text: root.bandLabels[index]
                                }
                            }
                        }
                    }
                }

                // Hairline separator above Presets
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: S.DS.hairlineSoft
                }

                // Presets directly on monolithic glass (4x2 Stratum tonal grid)
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    S.TText {
                        text: Translation.tr("Presets")
                        role: "meta"
                        size: 13
                        wght: 520
                        ink: "meta"
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 4
                        columnSpacing: 8
                        rowSpacing: 8

                        Repeater {
                            model: Object.keys(root.presetValues)

                            delegate: Item {
                                id: presetChip
                                required property string modelData
                                readonly property bool active: root.presetName === modelData
                                Layout.fillWidth: true
                                Layout.preferredHeight: 34

                                S.MaterialSurface {
                                    anchors.fill: parent
                                    role: presetChip.active ? 2 : 1
                                    radius: S.DS.rControl
                                    fillColor: presetChip.active ? S.DS.accent
                                        : presetMa.containsMouse ? S.DS.washHover
                                        : S.DS.washSubtle
                                    edgeColor: presetChip.active ? "transparent" : S.DS.hairlineSoft
                                    hovered: presetMa.containsMouse
                                    pressed: presetMa.pressed
                                }

                                Row {
                                    anchors.centerIn: parent
                                    spacing: 6
                                    S.TGlyph {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: root.presetIcons[presetChip.modelData] ?? "tune"
                                        size: 15
                                        ink: presetChip.active ? "onAccent" : (presetMa.containsMouse ? "main" : "sec")
                                    }
                                    S.TText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: Translation.tr(presetChip.modelData)
                                        role: "row"
                                        size: 13
                                        wght: presetChip.active ? 560 : 460
                                        ink: presetChip.active ? "onAccent" : (presetMa.containsMouse ? "main" : "sec")
                                    }
                                }

                                MouseArea {
                                    id: presetMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onPressed: S.DS.markPointer()
                                    onClicked: root.applyPreset(presetChip.modelData)
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── Bottom actions (pinned, flush with 20px left/right rails, exact symmetric 44px footer band)
        Column {
            id: eqFooter
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.bottomMargin: -20
            spacing: 0

            Rectangle {
                width: parent.width
                height: 1
                color: S.DS.hairlineSoft
            }

            RowLayout {
                width: parent.width
                height: 44
                spacing: 10

                S.TButton {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.leftMargin: -10
                    text: Translation.tr("Reset")
                    variant: "word"
                    compact: true
                    onClicked: root.applyPreset("Flat")
                }

                Item { Layout.fillWidth: true }

                S.TText {
                    Layout.alignment: Qt.AlignVCenter
                    visible: !EasyEffects.available
                    opticalCenter: true
                    text: Translation.tr("Backend unavailable")
                    role: "meta"
                    size: 13
                    wght: 460
                    ink: "sec"
                }

                S.TButton {
                    Layout.alignment: Qt.AlignVCenter
                    visible: EasyEffects.available
                    text: root.pending ? Translation.tr("Apply") : Translation.tr("Applied")
                    variant: root.pending ? "primary" : "subtle"
                    compact: true
                    enabled: root.pending
                    onClicked: root.applyPending()
                }
            }
        }
    }
}

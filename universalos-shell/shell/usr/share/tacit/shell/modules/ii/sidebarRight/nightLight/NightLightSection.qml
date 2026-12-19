import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.stratum as S
import QtQuick
import QtQuick.Layouts

/**
 * Night light sub-page inside the control panel (Stratum Arena): canonical S.TSlider
 * warmth & gamma controls inside a sculpted stone tray, plus automatic schedule and
 * dim-bright-content switches.
 */
Item {
    id: root
    property bool shown: false
    property bool displayed: shown
    property bool embedded: false
    readonly property int rowHeight: 46
    property bool pending: false
    property bool pendingOn: false
    readonly property bool activeVisual: root.embedded ? root.displayed : root.shown

    onShownChanged: if (root.shown) Hyprsunset.fetchState()
    Timer {
        id: settleTimer
        interval: 400
        onTriggered: {
            root.pending = false;
            Hyprsunset.fetchState();
        }
    }

    function toggleNightLight() {
        root.pendingOn = !Hyprsunset.temperatureActive;
        root.pending = true;
        settleTimer.restart();
        Hyprsunset.toggleTemperature(!Hyprsunset.temperatureActive);
    }

    Layout.fillWidth: true
    implicitHeight: root.activeVisual ? body.implicitHeight : 0
    clip: !root.embedded
    opacity: root.activeVisual ? 1 : 0
    visible: root.embedded ? root.displayed : (root.shown || root.implicitHeight > 0)
    Behavior on implicitHeight {
        enabled: !root.embedded
        Anim {
            type: Anim.Emphasized
        }
    }
    Behavior on opacity {
        enabled: !root.embedded
        Anim {
            type: Anim.DefaultEffects
        }
    }

    ColumnLayout {
        id: body
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: 8

        RowLayout {
            visible: !root.embedded
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            spacing: 6
            S.TText {
                text: Translation.tr("Night light")
                role: "meta"
                size: 13
                wght: 520
                ink: "meta"
            }
            Item { Layout.fillWidth: true }
            S.TText {
                visible: root.pending
                text: root.pendingOn ? Translation.tr("Turning on") : Translation.tr("Turning off")
                role: "meta"
                size: 13
                ink: "meta"
            }
            S.TSwitch {
                checked: Hyprsunset.temperatureActive
                onToggled: root.toggleNightLight()
            }
        }

        SwitchLine {
            glyph: "night_sight_auto"
            label: Translation.tr("Automatic, by the time of day")
            detail: Config.options.light.night.automatic
                ? Translation.tr("From %1 to %2").arg(Hyprsunset.from).arg(Hyprsunset.to)
                : ""
            active: Config.options.light.night.automatic
            onSwitchToggled: Config.options.light.night.automatic = !Config.options.light.night.automatic
        }

        // Warmth & Gamma precision sliders grouped inside a sculpted stone tray
        Item {
            Layout.fillWidth: true
            implicitHeight: slidersCol.implicitHeight + 24

            S.MaterialSurface {
                anchors.fill: parent
                role: 1
                radius: S.DS.rCard
                fillColor: S.DS.washTray
                edgeColor: S.DS.hairlineSoft
            }

            ColumnLayout {
                id: slidersCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                anchors.topMargin: 12
                spacing: 12

                SliderLine {
                    glyph: "thermostat"
                    label: Translation.tr("Warmth")
                    from: 6500
                    to: 1200
                    value: Config.options.light.night.colorTemperature
                    valueText: `${Math.round(Config.options.light.night.colorTemperature)} K`
                    onMoved: v => Config.options.light.night.colorTemperature = v
                }

                SliderLine {
                    glyph: "contrast"
                    label: Translation.tr("Gamma")
                    from: Hyprsunset.gammaLowerLimit / 100
                    to: 1
                    value: Hyprsunset.gamma / 100
                    valueText: `${Math.round(Hyprsunset.gamma)}%`
                    onMoved: v => Hyprsunset.setGamma(v * 100)
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4

            SwitchLine {
                glyph: "filter"
                label: Translation.tr("Dim bright content")
                detail: Translation.tr("Screen shader · GPU tint")
                active: HyprlandAntiFlashbangShader.enabled
                onSwitchToggled: {
                    if (HyprlandAntiFlashbangShader.enabled)
                        HyprlandAntiFlashbangShader.disable();
                    else
                        HyprlandAntiFlashbangShader.enable();
                }
            }

            SwitchLine {
                glyph: "light_mode"
                label: Translation.tr("Dim by backlight")
                detail: Translation.tr("Keeps colours · a step behind")
                active: Config.options.light.antiFlashbang.enable
                onSwitchToggled: Config.options.light.antiFlashbang.enable = !Config.options.light.antiFlashbang.enable
            }
        }
    }

    component SwitchLine: Item {
        id: sw
        property string glyph: ""
        property string label: ""
        property string detail: ""
        property bool active: false
        signal switchToggled()
        Layout.fillWidth: true
        implicitHeight: sw.detail.length > 0 ? 54 : root.rowHeight
        activeFocusOnTab: true

        S.MaterialSurface {
            anchors.fill: parent
            role: 1
            radius: S.DS.rCard
            hovered: swArea.containsMouse
            pressed: swArea.pressed
            fillColor: swArea.pressed ? S.DS.washActive
                : swArea.containsMouse ? S.DS.washHover
                : sw.active ? S.DS.washTray
                : "transparent"
            edgeColor: sw.active ? S.DS.hairlineSoft : "transparent"
        }

        S.TFocusRing {
            shown: sw.activeFocus
            corner: S.DS.rCard
        }

        MouseArea {
            id: swArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPressed: S.DS.markPointer()
            onClicked: sw.switchToggled()
        }

        Keys.onPressed: event => {
            S.DS.keyboardNavActive = true;
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                sw.switchToggled();
                event.accepted = true;
            }
        }
        Accessible.role: Accessible.CheckBox
        Accessible.name: sw.label
        Accessible.checked: sw.active

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 10
            S.TGlyph {
                text: sw.glyph
                size: 19
                ink: sw.active ? "accent" : "meta"
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                S.TText {
                    Layout.fillWidth: true
                    text: sw.label
                    elide: Text.ElideRight
                    role: "row"
                    size: 14
                    wght: sw.active ? 520 : 460
                    ink: sw.active ? "main" : "sec"
                }
                S.TText {
                    Layout.fillWidth: true
                    visible: sw.detail.length > 0
                    text: sw.detail
                    elide: Text.ElideRight
                    role: "meta"
                    size: 13
                    ink: "meta"
                }
            }
            S.TSwitch {
                checked: sw.active
                accessibleLabel: sw.label
                onToggled: sw.switchToggled()
            }
        }
    }

    component SliderLine: ColumnLayout {
        id: sl
        property string glyph: ""
        property string label: ""
        property real from: 0
        property real to: 1
        property real value: 0
        property string valueText: ""
        signal moved(real v)

        readonly property real span: sl.to - sl.from
        readonly property real normValue: Math.abs(sl.span) > 0.0001
            ? Math.max(0, Math.min(1, (sl.value - sl.from) / sl.span))
            : 0
        property real _pendingVal: 0
        property bool _hasPending: false

        Layout.fillWidth: true
        spacing: 4

        Timer {
            id: applyThrottle
            interval: 60
            onTriggered: {
                if (sl._hasPending) {
                    sl._hasPending = false;
                    sl.moved(sl._pendingVal);
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            S.TGlyph {
                text: sl.glyph
                size: 18
                ink: "sec"
            }
            S.TText {
                Layout.fillWidth: true
                text: sl.label
                role: "row"
                size: 14
                wght: 500
                ink: "sec"
            }
            S.TText {
                text: sl.valueText
                role: "row"
                size: 14
                wght: 520
                tabular: true
                ink: "main"
            }
        }

        S.TSlider {
            Layout.fillWidth: true
            from: 0
            to: 1
            value: sl.normValue
            accessibleLabel: sl.label
            onMoved: norm => {
                const mapped = sl.from + norm * sl.span;
                if (applyThrottle.running) {
                    sl._pendingVal = mapped;
                    sl._hasPending = true;
                    return;
                }
                sl._hasPending = false;
                sl.moved(mapped);
                applyThrottle.restart();
            }
        }
    }
}

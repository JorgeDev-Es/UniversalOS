pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.stratum as S
import QtQuick
import QtQuick.Layouts

/**
 * Power mode sub-page inside the control panel (Stratum Arena): sculpted stone cards for
 * Saves battery, Balanced, and Fastest with plain everyday descriptions.
 */
Item {
    id: root
    property bool shown: false
    property bool displayed: shown
    property bool embedded: false
    readonly property bool activeVisual: root.embedded ? root.displayed : root.shown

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
        spacing: 6

        RowLayout {
            visible: !root.embedded
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            spacing: 6
            S.TText {
                text: Translation.tr("Power mode")
                role: "meta"
                size: 13
                wght: 520
                ink: "meta"
            }
            Item { Layout.fillWidth: true }
            S.TText {
                text: PowerMode.charging ? Translation.tr("On charger") : Translation.tr("On battery")
                role: "meta"
                size: 13
                ink: "meta"
            }
        }

        S.TText {
            visible: !PowerMode.available
            Layout.fillWidth: true
            Layout.topMargin: 6
            text: Translation.tr("Power mode isn't available on this computer.")
            wrapMode: Text.WordWrap
            role: "meta"
            size: 13
            ink: "meta"
        }

        S.TText {
            visible: PowerMode.refused
            Layout.fillWidth: true
            Layout.topMargin: 4
            text: Translation.tr("Couldn't change power mode. Nothing changed.")
            wrapMode: Text.WordWrap
            role: "meta"
            size: 13
            ink: "risk"
        }

        Column {
            visible: PowerMode.available
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: PowerMode.modes
                delegate: Item {
                    id: modeRow
                    required property var modelData
                    readonly property bool active: PowerMode.current === modeRow.modelData.value
                    width: parent.width
                    implicitHeight: 60
                    height: 60
                    activeFocusOnTab: true

                    S.MaterialSurface {
                        anchors.fill: parent
                        role: 1
                        radius: S.DS.rCard
                        hovered: modeArea.containsMouse
                        pressed: modeArea.pressed
                        fillColor: modeArea.pressed ? S.DS.washActive
                            : modeRow.active ? (modeArea.containsMouse ? S.DS.washHover : S.DS.washActive)
                            : modeArea.containsMouse ? S.DS.washHover
                            : S.DS.washTray
                        edgeColor: modeRow.active ? S.DS.hairlineSoft : "transparent"
                    }

                    S.TFocusRing {
                        shown: modeRow.activeFocus
                        corner: S.DS.rCard
                    }

                    MouseArea {
                        id: modeArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onPressed: S.DS.markPointer()
                        onClicked: PowerMode.setCurrent(modeRow.modelData.value)
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 12

                        S.TGlyph {
                            text: modeRow.modelData.glyph
                            size: 19
                            ink: modeRow.active ? "accent" : "meta"
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            S.TText {
                                Layout.fillWidth: true
                                text: Translation.tr(modeRow.modelData.label)
                                role: "row"
                                size: 14
                                wght: modeRow.active ? 540 : 460
                                ink: modeRow.active ? "main" : "sec"
                                elide: Text.ElideRight
                            }

                            S.TText {
                                Layout.fillWidth: true
                                text: Translation.tr(PowerMode.say(modeRow.modelData.value))
                                role: "meta"
                                size: 13
                                ink: "meta"
                                wrapMode: Text.WordWrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }
                        }

                        S.TGlyph {
                            visible: modeRow.active
                            text: "check"
                            size: 18
                            ink: "accent"
                        }
                    }

                    Keys.onPressed: event => {
                        S.DS.keyboardNavActive = true;
                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                            PowerMode.setCurrent(modeRow.modelData.value);
                            event.accepted = true;
                        }
                    }
                    Accessible.role: Accessible.RadioButton
                    Accessible.name: Translation.tr(modeRow.modelData.label)
                    Accessible.checked: modeRow.active
                }
            }
        }
    }
}

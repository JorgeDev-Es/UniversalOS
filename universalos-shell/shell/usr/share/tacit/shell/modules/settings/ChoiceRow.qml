import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common
import qs.modules.stratum as S

/**
 * One of a few. Up to four choices sit side by side in a Stratum segmented control;
 * longer lists open a calm Stratum elevated menu sized to fit its choices without truncation.
 */
SettingRow {
    id: root
    property var options: []          // [{ value, label, glyph }]
    property var current: ""
    signal picked(var value)
    clickable: !root.inline && root.safeOptions.length > 0
    activeFocusOnTab: root.enabled && !root.inline && root.safeOptions.length > 0

    property bool asList: false
    FontMetrics {
        id: optionMetrics
        font.pixelSize: Math.round(14 * S.DS.fontScale)
        font.family: S.DS.fontMain
    }
    readonly property var safeOptions: Array.isArray(root.options) ? root.options : []
    readonly property real inlineWidth: root.safeOptions.reduce((w, o) => w + optionMetrics.advanceWidth(String(o.label)) + 24 + ((o.glyph ?? "").length > 0 ? 21 : 0), 0)
    readonly property real widestOption: {
        let w = 0;
        const cap = Math.min(root.safeOptions.length, 40);
        for (let i = 0; i < cap; i++) {
            const o = root.safeOptions[i];
            if (o && o.label !== undefined)
                w = Math.max(w, optionMetrics.advanceWidth(String(o.label)));
        }
        return w;
    }
    readonly property bool inline: !root.asList && root.safeOptions.length > 0 && root.safeOptions.length <= 4
        && root.inlineWidth <= root.width - 72
    readonly property bool inlineFitsRight: root.inline && inlineRow.implicitWidth <= Math.max(280, root.width * 0.58)
    readonly property bool crowded: !root.inline && root.width - root.edge - 20 - 16 - dropButton.implicitWidth < 160
    stacked: (root.inline && !root.inlineFitsRight) || root.crowded
    readonly property var currentOption: root.safeOptions.find(o => o.value === root.current) ?? null

    onActivated: if (!root.inline && root.safeOptions.length > 0) menu.open()
    function step(by) {
        const i = root.safeOptions.findIndex(o => o.value === root.current);
        const j = Math.max(0, Math.min(root.safeOptions.length - 1, i < 0 ? 0 : i + by));
        if (j !== i)
            root.picked(root.safeOptions[j].value);
    }
    Keys.onLeftPressed: if (root.inline) root.step(-1)
    Keys.onRightPressed: if (root.inline) root.step(1)

    control: Item {
        x: root.inline ? (root.stacked ? -10 : 0) : root.stacked ? -10 : 0
        implicitWidth: root.inline ? inlineRow.implicitWidth : dropButton.implicitWidth
        implicitHeight: root.inline ? inlineRow.implicitHeight : dropButton.implicitHeight

        // Original Tacit 1.2 signature borderless editorial underline choices (zero dark pill boxes, zero white outlines)
        Row {
            id: inlineRow
            visible: root.inline
            spacing: 2
            Repeater {
                model: root.inline ? root.safeOptions : []
                Item {
                    id: opt
                    required property var modelData
                    readonly property bool isCurrent: root.current === modelData.value
                    implicitHeight: 32
                    implicitWidth: optRow.implicitWidth + 20

                    S.MaterialSurface {
                        anchors.fill: parent
                        radius: S.DS.rControl
                        role: 1
                        fillColor: optArea.pressed ? S.DS.washActive : S.DS.washHover
                        edgeColor: "transparent"
                        hovered: optArea.containsMouse
                        pressed: optArea.pressed
                        opacity: (optArea.containsMouse || optArea.pressed) ? 1.0 : 0.0
                        Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                    }

                    Rectangle {
                        visible: opt.isCurrent
                        anchors {
                            horizontalCenter: parent.horizontalCenter
                            bottom: parent.bottom
                            bottomMargin: 2
                        }
                        width: optRow.implicitWidth
                        height: 2
                        radius: 1
                        color: S.DS.accent
                    }

                    Row {
                        id: optRow
                        anchors.centerIn: parent
                        spacing: 5
                        S.TGlyph {
                            visible: (opt.modelData.glyph ?? "").length > 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: opt.modelData.glyph ?? ""
                            size: 15
                            ink: opt.isCurrent || optArea.containsMouse ? "main" : "meta"
                        }
                        S.TText {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.verticalCenterOffset: opticalDy
                            opticalCenter: true
                            text: String(opt.modelData.label)
                            role: "row"
                            size: 14
                            wght: opt.isCurrent ? 560 : 450
                            ink: opt.isCurrent ? "main" : (optArea.containsMouse ? "sec" : "meta")
                        }
                    }

                    MouseArea {
                        id: optArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onPressed: S.DS.markPointer()
                        onClicked: {
                            if (opt.modelData.value !== root.current)
                                root.picked(opt.modelData.value);
                        }
                    }
                }
            }
        }

        Item {
            id: dropButton
            visible: !root.inline
            implicitHeight: 32
            implicitWidth: Math.min(340, dropRow.implicitWidth + 20)

            S.MaterialSurface {
                anchors.fill: parent
                radius: S.DS.rControl
                role: 1
                fillColor: menu.opened ? S.DS.washActive : S.DS.washSubtle
                hovered: dropArea.containsMouse
                pressed: dropArea.pressed
                opacity: (dropArea.containsMouse || dropArea.pressed || menu.opened) ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
            }

            RowLayout {
                id: dropRow
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 6
                spacing: 4
                S.TText {
                    Layout.fillWidth: true
                    Layout.maximumWidth: 300
                    text: root.currentOption?.label ?? (String(root.current ?? "").length > 0 ? String(root.current) : "Choose")
                    role: "row"
                    size: 14
                    wght: 460
                    ink: dropArea.containsMouse || menu.opened ? "main" : "sec"
                    elide: Text.ElideRight
                }
                S.TGlyph {
                    visible: root.safeOptions.length > 0
                    text: "expand_more"
                    size: 16
                    ink: "meta"
                }
            }
            MouseArea {
                id: dropArea
                anchors.fill: parent
                enabled: root.safeOptions.length > 0
                hoverEnabled: true
                cursorShape: root.safeOptions.length > 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                onPressed: S.DS.markPointer()
                onClicked: if (root.safeOptions.length > 0) { menu.opened ? menu.close() : menu.open(); }
            }

            Popup {
                id: menu
                y: dropButton.height + 6
                x: root.stacked ? 0 : dropButton.width - width
                width: Math.max(dropButton.width, Math.min(380, Math.max(240, Math.ceil(root.widestOption) + 56)))
                padding: 6
                modal: false
                focus: true
                closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

                enter: Transition {
                    NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: S.DS.dur(120); easing.type: Easing.OutCubic }
                    NumberAnimation { property: "scale"; from: 0.96; to: 1.0; duration: S.DS.dur(140); easing.type: Easing.OutCubic }
                }
                exit: Transition {
                    NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: S.DS.dur(90); easing.type: Easing.InCubic }
                }

                background: S.MaterialSurface {
                    radius: S.DS.rGroup
                    role: 2
                    fillColor: Qt.alpha(S.DS.bgElevated, 0.97)
                    edgeColor: "transparent"
                }

                readonly property bool isLong: root.safeOptions.length > 12
                property string filter: ""
                onOpened: {
                    filterInput.text = "";
                    const at = Math.max(0, root.safeOptions.findIndex(o => o.value === root.current));
                    list.currentIndex = at;
                    if (menu.isLong)
                        filterInput.forceActiveFocus();
                    else
                        list.forceActiveFocus();
                    Qt.callLater(() => list.positionViewAtIndex(at, ListView.Center));
                }
                onClosed: root.forceActiveFocus()

                contentItem: Column {
                    spacing: 6

                    S.MaterialSurface {
                        visible: menu.isLong
                        width: parent.width
                        height: 32
                        radius: S.DS.rControl
                        role: 0
                        fillColor: S.DS.washWell
                        edgeColor: filterInput.activeFocus ? Qt.alpha(S.DS.accent, 0.55) : "transparent"

                        S.TGlyph {
                            id: filterGlyph
                            anchors.left: parent.left
                            anchors.leftMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            text: "search"
                            size: 15
                            ink: "meta"
                        }
                        TextInput {
                            id: filterInput
                            anchors.left: filterGlyph.right
                            anchors.leftMargin: 8
                            anchors.right: parent.right
                            anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            font.pixelSize: Math.round(14 * S.DS.fontScale)
                            font.family: S.DS.fontMain
                            color: S.DS.inkMain
                            selectionColor: S.DS.accent
                            selectedTextColor: S.DS.accentInk
                            renderType: Text.NativeRendering
                            clip: true
                            onTextChanged: {
                                menu.filter = text.trim().toLowerCase();
                                list.currentIndex = 0;
                            }
                            Keys.onDownPressed: list.forceActiveFocus()
                            Keys.onReturnPressed: {
                                const first = list.model[0];
                                if (first) {
                                    root.picked(first.value);
                                    menu.close();
                                }
                            }
                        }
                        S.TText {
                            anchors.left: filterInput.left
                            anchors.verticalCenter: parent.verticalCenter
                            visible: filterInput.text.length === 0
                            text: "Filter"
                            role: "meta"
                            size: 13
                            ink: "meta"
                        }
                    }

                    ListView {
                        id: list
                        width: parent.width
                        height: Math.min(contentHeight, 320)
                        clip: true
                        spacing: 2
                        boundsBehavior: Flickable.StopAtBounds
                        model: menu.filter.length === 0 ? root.safeOptions
                            : root.safeOptions.filter(o => String(o.label).toLowerCase().includes(menu.filter))
                        keyNavigationEnabled: true
                        function pickCurrent() {
                            const o = list.model[list.currentIndex];
                            if (o) {
                                root.picked(o.value);
                                menu.close();
                            }
                        }
                        Keys.onReturnPressed: list.pickCurrent()
                        Keys.onEnterPressed: list.pickCurrent()
                        Keys.onUpPressed: event => {
                            if (list.currentIndex === 0 && menu.isLong)
                                filterInput.forceActiveFocus();
                            else
                                event.accepted = false;
                        }
                        delegate: Item {
                            id: item
                            required property var modelData
                            readonly property bool isCurrent: root.current === item.modelData.value
                            readonly property bool lit: itemArea.containsMouse || (item.ListView.isCurrentItem && list.activeFocus)
                            width: ListView.view ? ListView.view.width : 0
                            height: 36

                            S.MaterialSurface {
                                anchors.fill: parent
                                radius: S.DS.rControl
                                role: 1
                                fillColor: item.isCurrent ? S.DS.washActive : S.DS.washSubtle
                                hovered: itemArea.containsMouse
                                pressed: itemArea.pressed
                                opacity: (item.isCurrent || item.lit) ? 1.0 : 0.0
                                Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                            }
                            S.TText {
                                anchors.left: parent.left
                                anchors.leftMargin: 12
                                anchors.right: tick.visible ? tick.left : parent.right
                                anchors.rightMargin: tick.visible ? 8 : 12
                                anchors.verticalCenter: parent.verticalCenter
                                text: item.modelData.label
                                role: "row"
                                size: 14
                                wght: item.isCurrent ? 540 : 460
                                ink: (item.isCurrent || item.lit) ? "main" : "sec"
                                elide: Text.ElideRight
                            }
                            S.TGlyph {
                                id: tick
                                anchors.right: parent.right
                                anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                visible: item.isCurrent
                                text: "check"
                                size: 16
                                ink: "accent"
                            }
                            MouseArea {
                                id: itemArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onPressed: S.DS.markPointer()
                                onClicked: {
                                    root.picked(item.modelData.value);
                                    menu.close();
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

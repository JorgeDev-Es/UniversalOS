pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland

import qs.modules.common
import qs.modules.common.utils
import qs.modules.common.widgets
import qs.services
import qs.modules.stratum as S

Scope {
    id: root

    // Interface
    property var screen: null
    signal dismiss

    // Config
    readonly property string screenshotDir: Directories.screenshotTemp
    readonly property string screenshotPath: `${root.screenshotDir}/image-${root.screen?.name ?? "screen"}`

    // Preparation: capture before mapping the PanelWindow so the overlay never captures itself
    property bool screenshotReady: false

    function performTranslation() {
        screenshotReady = true;
    }

    TempScreenshotProcess {
        id: screenshotProc
        running: true
        screen: root.screen
        screenshotDir: root.screenshotDir
        screenshotPath: root.screenshotPath
        onExited: (_, __) => {
            root.performTranslation();
        }
    }

    LazyLoader {
        active: root.screenshotReady

        PanelWindow {
            id: win
            screen: root.screen
            visible: true
            color: Appearance.colors.colScrim
            WlrLayershell.namespace: "quickshell:regionSelector"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
            exclusionMode: ExclusionMode.Ignore
            anchors {
                left: true
                right: true
                top: true
                bottom: true
            }

            // Actual content
            property real scale: 1.0
            property real contentX: 0
            property real contentY: 0
            property bool keyEditorOpen: false

            MouseArea {
                anchors.fill: parent
                clip: true

                property real lastX: 0
                property real lastY: 0

                cursorShape: Qt.SizeAllCursor

                onPressed: mouse => {
                    lastX = mouse.x;
                    lastY = mouse.y;
                }

                onPositionChanged: mouse => {
                    if (pressed) {
                        win.contentX += (mouse.x - lastX);
                        win.contentY += (mouse.y - lastY);
                        lastX = mouse.x;
                        lastY = mouse.y;
                    }
                }

                onWheel: event => {
                    const zoomFactor = event.angleDelta.y > 0 ? 1.1 : 0.9;
                    const oldScale = win.scale;
                    const newScale = Math.min(Math.max(0.1, oldScale * zoomFactor), 5);

                    if (newScale !== oldScale) {
                        // Determine mouse position relative to the content's unscaled origin
                        const localX = (event.x - win.contentX) / oldScale;
                        const localY = (event.y - win.contentY) / oldScale;

                        // Apply zoom
                        win.scale = newScale;

                        // Shift offsets to keep the same local point under the cursor
                        win.contentX = event.x - (localX * newScale);
                        win.contentY = event.y - (localY * newScale);
                    }
                }

                ScreencopyView { // Freeze screen
                    id: screencopy
                    width: parent.width
                    height: parent.height

                    x: win.contentX
                    y: win.contentY
                    scale: win.scale
                    transformOrigin: Item.TopLeft

                    live: false
                    captureSource: win.screen
                }

                Loader {
                    width: parent.width * win.scale
                    height: parent.height * win.scale

                    x: win.contentX
                    y: win.contentY

                    active: root.screenshotReady
                    sourceComponent: ScreenTextOverlay {
                        screenshotPath: root.screenshotPath
                        scaleFactor: win.scale
                    }
                }
            }

            Item {
                id: floatingBar
                anchors {
                    horizontalCenter: parent.horizontalCenter
                    bottom: parent.bottom
                    bottomMargin: -height
                }
                Behavior on anchors.bottomMargin {
                    NumberAnimation { duration: S.DS.dur(200); easing.type: Easing.BezierSpline; easing.bezierCurve: S.DS.easeArrive }
                }
                Component.onCompleted: {
                    anchors.bottomMargin = 14;
                }

                implicitWidth: barRow.implicitWidth + 16
                implicitHeight: barRow.implicitHeight + 12

                focus: true
                Keys.onPressed: event => { // Esc to close
                    if (event.key === Qt.Key_Escape) {
                        root.dismiss();
                        event.accepted = true;
                    }
                }

                S.MaterialSurface {
                    anchors.fill: parent
                    radius: S.DS.rPill
                    role: 2
                    fillColor: Qt.alpha(S.DS.bgElevated, 0.94)
                    edgeColor: S.DS.hairlineSoft
                }

                RowLayout {
                    id: barRow
                    anchors.centerIn: parent
                    spacing: 8

                    S.TButton {
                        id: keyToggleBtn
                        variant: win.keyEditorOpen ? "subtle" : "word"
                        pill: true
                        icon: "key"
                        tooltip: Translation.tr("Google Cloud key")
                        tooltipBelow: false
                        onClicked: {
                            win.keyEditorOpen = !win.keyEditorOpen;
                            if (win.keyEditorOpen) keyInput.forceActiveFocus();
                        }
                    }

                    Revealer {
                        reveal: win.keyEditorOpen
                        Layout.alignment: Qt.AlignVCenter

                        RowLayout {
                            spacing: 8

                            Item {
                                id: keyWell
                                property real shiftX: 0
                                implicitWidth: 380
                                implicitHeight: 32
                                transform: Translate { x: keyWell.shiftX }

                                S.MaterialSurface {
                                    anchors.fill: parent
                                    radius: S.DS.rControl
                                    role: 0
                                    fillColor: S.DS.washWell
                                    edgeColor: keyInput.activeFocus ? Qt.rgba(1, 1, 1, 0.16) : S.DS.hairlineSoft
                                    hovered: keyInput.activeFocus
                                }

                                S.TText {
                                    visible: keyInput.text.length === 0
                                    anchors.left: parent.left
                                    anchors.leftMargin: 10
                                    anchors.right: parent.right
                                    anchors.rightMargin: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.verticalCenterOffset: opticalDy
                                    opticalCenter: true
                                    elide: Text.ElideRight
                                    text: Translation.tr("Paste your Google Cloud key here")
                                    role: "meta"
                                    size: 13
                                    ink: "faint"
                                }

                                TextInput {
                                    id: keyInput
                                    renderType: Text.NativeRendering
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    verticalAlignment: TextInput.AlignVCenter
                                    font.family: S.DS.fontMain
                                    font.pixelSize: 13
                                    font.hintingPreference: Font.PreferNoHinting
                                    color: S.DS.inkMain
                                    selectionColor: Qt.alpha(S.DS.accent, 0.28)
                                    selectedTextColor: S.DS.inkMain
                                    clip: true
                                    inputMethodHints: Qt.ImhSensitiveData
                                    onAccepted: submit()
                                    Keys.onEscapePressed: {
                                        win.keyEditorOpen = false;
                                        floatingBar.forceActiveFocus();
                                    }

                                    function submit() {
                                        const success = GoogleCloud.setKeyJson(text);
                                        if (!success) {
                                            invalidJsonAnimation.restart();
                                        } else {
                                            text = "";
                                            win.keyEditorOpen = false;
                                        }
                                    }
                                }

                                SequentialAnimation {
                                    id: invalidJsonAnimation
                                    NumberAnimation { target: keyWell; property: "shiftX"; to: -10; duration: 50 }
                                    NumberAnimation { target: keyWell; property: "shiftX"; to: 10; duration: 50 }
                                    NumberAnimation { target: keyWell; property: "shiftX"; to: -5; duration: 40 }
                                    NumberAnimation { target: keyWell; property: "shiftX"; to: 5; duration: 40 }
                                    NumberAnimation { target: keyWell; property: "shiftX"; to: 0; duration: 30 }
                                }
                            }

                            S.TButton {
                                id: submitButton
                                variant: "primary"
                                pill: true
                                icon: "check"
                                enabled: keyInput.text.length > 0
                                tooltip: Translation.tr("Confirm")
                                tooltipBelow: false
                                onClicked: keyInput.submit()
                            }
                        }
                    }

                    S.TButton {
                        variant: "subtle"
                        pill: true
                        icon: "close"
                        tooltip: Translation.tr("Close")
                        tooltipBelow: false
                        onClicked: root.dismiss()
                    }
                }
            }
        }
    }
}

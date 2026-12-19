pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.stratum as S

/**
 * Screen recording in the notch sheet (IslandController's screen recording).
 * "choose": Whole screen, An area, A window, and a quiet sound toggle; Enter repeats the picked choice.
 * "saved": the recording just made as a rounded Stratum thumbnail, title, duration/folder, and Show;
 * clicking opens it and dragging hands the file to any window.
 */
Item {
    id: root

    property string mode: "choose"
    property string screenName: ""
    property Item dragProxy: null
    property bool draggingOut: false
    signal close()
    signal acted()   // the card was used (Show, opened, dragged out): no "Recording saved" line after it

    implicitWidth: root.mode === "saved" ? 520 : 620
    implicitHeight: root.mode === "saved" ? 88 : 74

    readonly property var choices: [
        { "what": "screen", "glyph": "desktop_windows", "label": "Whole screen" },
        { "what": "area", "glyph": "crop_free", "label": "An area" },
        { "what": "window", "glyph": "select_window", "label": "A window" }
    ]
    readonly property var sounds: [
        { "what": "none", "glyph": "volume_off", "label": "No sound" },
        { "what": "system", "glyph": "volume_up", "label": "Computer sound" },
        { "what": "mic", "glyph": "mic", "label": "Microphone" }
    ]
    property string pick: Persistent.states.record.last
    readonly property var sound: root.sounds.find(s => s.what === Persistent.states.record.sound) ?? root.sounds[0]

    function choose(what) {
        IslandController.chooseRecord(what, root.screenName);
        root.close();
    }
    function nextSound() {
        const i = root.sounds.indexOf(root.sound);
        Persistent.states.record.sound = root.sounds[(i + 1) % root.sounds.length].what;
    }
    function focusInput() {
    }
    // The key S sits on, on a layout that types no Latin letter there (Russian, Greek, Arabic): Qt names a key by what the
    // layout types, so it was never Key_S and the hint's S did nothing. 39 is that key's code (evdev KEY_S + 8).
    function sKey(event) {
        return event.nativeScanCode === 39 && !/^[a-z]$/i.test(event.text);
    }
    // IslandContent hands its keys here while this sheet is up
    function keyPressed(event) {
        if (root.mode === "saved" && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
            root.acted();
            Files.reveal(root.file);
            root.close();
            event.accepted = true;
            return;
        }
        if (root.mode !== "choose")
            return;
        const at = root.choices.findIndex(c => c.what === root.pick);
        if (event.key === Qt.Key_Right || event.key === Qt.Key_Tab) {
            root.pick = root.choices[(at + 1) % 3].what;
        } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Backtab) {
            root.pick = root.choices[(at + 2) % 3].what;
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.choose(root.pick);
        } else if (event.key === Qt.Key_S || root.sKey(event)) {
            root.nextSound();
        } else {
            return;
        }
        event.accepted = true;
    }

    // Monolithic Stratum segmented mode strip: one recessed tray holding the 3 capture targets
    // with Ceramic Alabaster active highlight, plus a quiet hairline-separated sound button.
    component RecordSegment: Item {
        id: choice
        property string glyph: ""
        property string label: ""
        property bool picked: false
        signal activated()

        implicitWidth: choiceRow.implicitWidth + 24
        implicitHeight: 34

        Accessible.role: Accessible.Button
        Accessible.name: choice.label

        scale: choiceArea.pressed ? 0.97 : 1.0
        Behavior on scale {
            NumberAnimation {
                duration: choiceArea.pressed ? 0 : S.DS.dur(S.DS.msPress)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: S.DS.easeArrive
            }
        }

        S.MaterialSurface {
            anchors.fill: parent
            radius: S.DS.rPill
            role: choice.picked ? 2 : 1
            fillColor: choice.picked ? S.DS.accent
                : choiceArea.containsMouse ? S.DS.washHover
                : "transparent"
            edgeColor: "transparent"
            hovered: choiceArea.containsMouse
            pressed: choiceArea.pressed
        }

        Row {
            id: choiceRow
            anchors.centerIn: parent
            spacing: 7

            S.TGlyph {
                anchors.verticalCenter: parent.verticalCenter
                text: choice.glyph
                size: 16
                ink: choice.picked ? "onAccent" : (choiceArea.containsMouse ? "main" : "sec")
            }

            S.TText {
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: opticalDy
                opticalCenter: true
                text: choice.label
                size: 14
                scalable: false
                wght: choice.picked ? 580 : 460
                ink: choice.picked ? "onAccent" : (choiceArea.containsMouse ? "main" : "sec")
            }
        }

        MouseArea {
            id: choiceArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPressed: S.DS.markPointer()
            onClicked: choice.activated()
        }
    }

    // ---------------------------------------------------------------- choose
    Row {
        visible: root.mode === "choose"
        anchors.horizontalCenter: parent.horizontalCenter
        y: 6
        spacing: 12

        // Unified Stratum segmented target bar (zero floating pill soup)
        Item {
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: segRow.implicitWidth + 6
            implicitHeight: 40

            S.MaterialSurface {
                anchors.fill: parent
                role: 0
                radius: S.DS.rPill
                fillColor: S.DS.washWell
                edgeColor: S.DS.hairlineSoft
            }

            Row {
                id: segRow
                anchors.centerIn: parent
                spacing: 2
                Repeater {
                    model: root.choices
                    RecordSegment {
                        required property var modelData
                        glyph: modelData.glyph
                        label: modelData.label
                        picked: root.pick === modelData.what
                        onActivated: root.choose(modelData.what)
                    }
                }
            }
        }

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 1
            height: 20
            color: S.DS.hairlineSoft
        }

        // Quiet inline audio cycle toggle
        Item {
            id: soundBtn
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: soundRow.implicitWidth + 22
            implicitHeight: 36
            readonly property bool soundOn: root.sound.what !== "none"

            S.MaterialSurface {
                anchors.fill: parent
                role: 1
                radius: S.DS.rPill
                fillColor: soundArea.containsMouse ? S.DS.washHover : (soundBtn.soundOn ? S.DS.washSubtle : "transparent")
                edgeColor: soundBtn.soundOn || soundArea.containsMouse ? S.DS.hairlineSoft : "transparent"
                hovered: soundArea.containsMouse
                pressed: soundArea.pressed
            }

            Row {
                id: soundRow
                anchors.centerIn: parent
                spacing: 7
                S.TGlyph {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.sound.glyph
                    size: 16
                    ink: soundBtn.soundOn ? "accent" : (soundArea.containsMouse ? "main" : "meta")
                }
                S.TText {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: opticalDy
                    opticalCenter: true
                    text: root.sound.label
                    size: 14
                    scalable: false
                    wght: soundBtn.soundOn ? 520 : 450
                    ink: soundBtn.soundOn || soundArea.containsMouse ? "main" : "sec"
                }
            }

            MouseArea {
                id: soundArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPressed: S.DS.markPointer()
                onClicked: root.nextSound()
            }
        }
    }

    S.TText {
        visible: root.mode === "choose"
        anchors.horizontalCenter: parent.horizontalCenter
        y: 52
        text: `Enter records ${root.pick === "screen" ? "the whole screen" : root.pick === "window" ? "a window" : "an area"} · S changes sound · Esc closes`
        role: "meta"
        size: 13
        scalable: false
        wght: 440
        ink: "meta"
    }

    // ---------------------------------------------------------------- saved
    readonly property string file: Persistent.states.record.file
    readonly property string folder: root.file.replace(/\/[^\/]*$/, "")

    Item {
        visible: root.mode === "saved"
        x: 16
        y: 9
        width: parent.width - 32
        height: 76

        Item {
            id: still
            y: 5
            width: 118
            height: 66

            S.MediaSquircle {
                id: stillThumb
                anchors.fill: parent
                radius: S.DS.rCard
                rimAlpha: 0.14
                fallbackColor: S.DS.washTray
                sourceUrl: Persistent.states.record.thumb !== "" ? FileUtils.fileUrl(Persistent.states.record.thumb) : ""
            }

            S.TGlyph {
                anchors.centerIn: parent
                visible: !stillThumb.ready
                text: "movie"
                size: 22
                ink: "meta"
            }

            Item {
                visible: stillThumb.ready
                x: 6
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 6
                width: 22
                height: 22

                S.MaterialSurface {
                    anchors.fill: parent
                    radius: S.DS.rPill
                    role: 1
                    fillColor: Qt.rgba(0.06, 0.06, 0.07, 0.72)
                    edgeColor: S.DS.hairlineSoft
                }

                S.TGlyph {
                    anchors.centerIn: parent
                    text: "movie"
                    size: 13
                    ink: "main"
                }
            }

            // Click opens the clip; drag hands the file to any window (IslandShelf's dragProxy pattern).
            MouseArea {
                id: stillArea
                anchors.fill: parent
                drag.target: root.dragProxy ? parent : null
                cursorShape: Qt.OpenHandCursor
                onPressed: if (root.dragProxy) parent.grabToImage(result => root.dragProxy.Drag.imageSource = result.url)
                onReleased: {
                    if (root.dragProxy && root.dragProxy.Drag.active)
                        root.dragProxy.Drag.drop();
                    parent.x = 0;
                    parent.y = 5;
                }
                onClicked: {
                    root.acted();
                    Things.open(root.file);
                    root.close();
                }
                drag.onActiveChanged: {
                    root.draggingOut = stillArea.drag.active;
                    if (!root.dragProxy)
                        return;
                    if (stillArea.drag.active) {
                        root.acted();
                        root.dragProxy.Drag.mimeData = { "text/uri-list": FileUtils.fileUrl(root.file) };
                        root.dragProxy.Drag.active = true;
                    } else {
                        root.dragProxy.Drag.active = false;
                    }
                }
            }
        }

        Column {
            anchors.left: still.right
            anchors.leftMargin: 14
            anchors.right: showBtn.left
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3

            S.TText {
                width: parent.width
                text: root.file.replace(/^.*\//, "").replace(/\.mp4$/, "")
                size: 15
                scalable: false
                wght: 560
                ink: "main"
                elide: Text.ElideMiddle
            }

            S.TText {
                width: parent.width
                text: `${IslandController.recordLength} · in ${root.folder.replace(/^.*\//, "")} · drag it anywhere`
                role: "meta"
                size: 13
                scalable: false
                tabular: true
                wght: 440
                ink: "meta"
                elide: Text.ElideRight
            }
        }

        S.TButton {
            id: showBtn
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            variant: "subtle"
            pill: true
            scalable: false
            icon: "open_in_new"
            text: "Show"
            onClicked: {
                root.acted();
                Files.reveal(root.file);
                root.close();
            }
        }
    }
}

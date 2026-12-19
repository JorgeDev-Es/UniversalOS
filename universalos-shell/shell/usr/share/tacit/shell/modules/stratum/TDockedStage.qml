import QtQuick
import QtQuick.Layouts

// Matte Stratum docked Stage: supports compact Inspector (392px), spacious Workspace split (60% + drag-resize),
// full-sheet Expanded app mode, and half-tile overlay with strict Leave Loader teardown.
Item {
    id: stage

    property bool open: false
    property bool overlayMode: false
    property string sizeClass: "inspector"   // "inspector" | "workspace"
    property bool expanded: false
    property bool expandable: sizeClass === "workspace"
    property bool resizable: !overlayMode && !expanded
    property bool chromeLessHeader: false
    property bool yourTurnEdge: false
    property string title: ""
    property string subtitle: ""
    property bool canGoBack: false
    property Component payloadComponent: null
    property url payloadSource: ""
    property var payloadProps: ({})
    property int stageWidth: 392

    readonly property bool loaderActive: payloadLoader.active
    readonly property Item payloadItem: payloadLoader.item as Item
    readonly property bool draggingResize: resizeGrip.pressed

    property bool _closing: false
    property real _slideT: open ? 1.0 : 0.0
    property real _contentAlpha: open ? 1.0 : 0.0

    signal backRequested()
    signal closeRequested()
    signal toggleExpandedRequested()
    signal widthDragged(real newWidth)

    visible: stage.open || stage._closing
    clip: !stage.open || stage._closing || stage._slideT < 0.999

    function _applyPayloadProps() {
        const it = payloadLoader.item;
        const p = stage.payloadProps;
        if (!it || !p || typeof p !== "object")
            return;
        const applyKey = k => {
            if (Object.prototype.hasOwnProperty.call(p, k) && (k in it))
                it[k] = p[k];
        };
        // Apply context and savedState BEFORE view/a2uiSpec/manifest so studio hydration sees savedState immediately.
        const priorityFirst = ["store", "model", "hostBridge", "praxisClient", "savedState"];
        const deferredLast = ["view", "a2uiSpec", "manifest"];
        for (let i = 0; i < priorityFirst.length; i++)
            applyKey(priorityFirst[i]);
        for (const k in p) {
            if (priorityFirst.indexOf(k) >= 0 || deferredLast.indexOf(k) >= 0)
                continue;
            applyKey(k);
        }
        for (let i = 0; i < deferredLast.length; i++)
            applyKey(deferredLast[i]);
    }

    function _syncPayloadSource() {
        if (!payloadLoader.active)
            return;
        if (stage.payloadComponent !== null) {
            payloadLoader.sourceComponent = stage.payloadComponent;
            stage._applyPayloadProps();
        } else if (stage.payloadSource.toString().length > 0) {
            payloadLoader.source = stage.payloadSource;
            stage._applyPayloadProps();
        } else {
            payloadLoader.sourceComponent = null;
        }
    }

    onOpenChanged: {
        if (stage.open) {
            leaveTimer.stop();
            stage._closing = false;
            stage._slideT = 1.0;
            stage._contentAlpha = 1.0;
            stage._syncPayloadSource();
        } else {
            stage._contentAlpha = 0.0;
            stage._slideT = 0.0;
            if (DS.reduceMotion) {
                stage._closing = false;
            } else {
                stage._closing = true;
                leaveTimer.restart();
            }
        }
    }

    onPayloadComponentChanged: stage._syncPayloadSource()
    onPayloadSourceChanged: stage._syncPayloadSource()
    onPayloadPropsChanged: stage._applyPayloadProps()
    Component.onCompleted: {
        if (stage.open)
            stage._syncPayloadSource();
    }

    Timer {
        id: leaveTimer
        interval: DS.dur(200)
        repeat: false
        onTriggered: {
            if (!stage.open)
                stage._closing = false;
        }
    }

    Behavior on _slideT {
        NumberAnimation {
            duration: stage.open ? DS.dur(240) : DS.dur(200)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: stage.open ? DS.easeArrive : DS.easeLeave
        }
    }

    Behavior on _contentAlpha {
        NumberAnimation {
            duration: DS.dur(180)
            easing.type: Easing.OutCubic
        }
    }

    // Dimming scrim behind half-tile overlay sheet (0.30 opacity, click dismisses)
    Rectangle {
        id: scrim
        visible: stage.overlayMode && (stage.open || stage._closing)
        anchors.fill: parent
        radius: DS.rPanel
        color: Qt.rgba(0, 0, 0, 0.30 * stage._slideT)

        MouseArea {
            anchors.fill: parent
            enabled: stage.overlayMode && stage.open
            onPressed: DS.markPointer()
            onClicked: stage.closeRequested()
        }
    }

    Item {
        id: panel
        readonly property int inset: stage.overlayMode ? DS.sheetInset : 0
        readonly property int resolvedW: stage.expanded
            ? stage.width
            : stage.overlayMode
                ? (stage.sizeClass === "workspace"
                    ? Math.max(320, stage.width - inset * 2)
                    : Math.min(stage.stageWidth, Math.max(260, stage.width - 56)))
                : Math.min(stage.stageWidth, stage.width)

        width: resolvedW
        y: inset
        height: Math.max(0, stage.height - inset * 2)
        x: stage.width - width - inset + (1.0 - stage._slideT) * (width + 18)

        // Plane +1 overlay sheet (half-tile); docked & expanded desktop stages sit directly
        // on MaterialWindow's Plane 0 glass canvas with zero opaque slab or 1px border.
        MaterialSurface {
            visible: stage.overlayMode
            anchors.fill: parent
            role: 4
            fillColor: DS.floatingRailGround
            edgeColor: "transparent"
            radius: DS.rPanel
            shadowStrength: 0.45
        }

        // Optional 2px warm amber left edge strictly for non-chromeless stages
        Rectangle {
            visible: stage.yourTurnEdge
            x: 0
            y: DS.rPanel
            width: 2
            height: Math.max(0, parent.height - DS.rPanel * 2)
            radius: 1
            color: DS.attention
            z: 5
        }

        // Absorb clicks inside the stage panel so they never dismiss the scrim behind
        MouseArea {
            anchors.fill: parent
            onPressed: DS.markPointer()
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 0
            spacing: 0
            opacity: stage._contentAlpha

            // Unified 52px Stage header aligned with Plane 0's 52px conversation/assistant header
            Item {
                visible: !stage.chromeLessHeader
                Layout.fillWidth: true
                Layout.preferredHeight: 52

                RowLayout {
                    anchors {
                        left: parent.left
                        right: parent.right
                        leftMargin: 16
                        rightMargin: 12
                        verticalCenter: parent.verticalCenter
                    }
                    spacing: 8

                    TButton {
                        visible: stage.canGoBack
                        variant: "word"
                        compact: true
                        icon: "arrow_back"
                        tooltip: "Back"
                        onClicked: stage.backRequested()
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        TText {
                            Layout.fillWidth: stage.subtitle.length === 0
                            text: stage.title
                            role: "section"
                            size: 15
                            wght: 540
                            ink: "main"
                            elide: Text.ElideRight
                        }

                        TText {
                            visible: stage.subtitle.length > 0
                            Layout.fillWidth: true
                            text: stage.subtitle
                            role: "meta"
                            size: 13
                            wght: 440
                            ink: "meta"
                            elide: Text.ElideRight
                        }
                    }

                    TButton {
                        visible: stage.expandable && !stage.overlayMode
                        variant: "word"
                        compact: true
                        icon: stage.expanded ? "close_fullscreen" : "open_in_full"
                        tooltip: stage.expanded ? "Show task stream beside panel" : "Expand panel"
                        onClicked: stage.toggleExpandedRequested()
                    }

                    TButton {
                        variant: "word"
                        compact: true
                        icon: "close"
                        tooltip: "Close panel"
                        onClicked: stage.closeRequested()
                    }
                }
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                Loader {
                    id: payloadLoader
                    anchors.fill: parent
                    anchors.margins: stage.chromeLessHeader ? 0 : (stage.sizeClass === "workspace" ? 14 : 12)
                    active: stage.open || stage._closing
                    asynchronous: false
                    onActiveChanged: {
                        if (active)
                            stage._syncPayloadSource();
                    }
                    onLoaded: stage._applyPayloadProps()
                }
            }
        }
    }

    // Unclipped 12px split-seam resize grip mapped against stationary stage.parent (zero Wayland drift)
    MouseArea {
        id: resizeGrip
        visible: stage.resizable && stage.open && !stage._closing
        x: panel.x - 6
        y: panel.y
        width: 12
        height: panel.height
        z: 15
        hoverEnabled: true
        cursorShape: Qt.SplitHCursor
        property real startParentX: 0
        property real startWidth: 0
        onPressed: m => {
            DS.markPointer();
            const refItem = stage.parent || stage;
            startParentX = resizeGrip.mapToItem(refItem, m.x, 0).x;
            startWidth = panel.width;
        }
        onPositionChanged: m => {
            if (!pressed)
                return;
            const refItem = stage.parent || stage;
            const curX = resizeGrip.mapToItem(refItem, m.x, 0).x;
            stage.widthDragged(startWidth - (curX - startParentX));
        }

        Rectangle {
            anchors.centerIn: parent
            width: 3
            height: 36
            radius: 2
            color: resizeGrip.pressed ? DS.accent : DS.inkFaint
            opacity: resizeGrip.pressed ? 0.9 : (resizeGrip.containsMouse ? 0.55 : 0.0)
            Behavior on opacity { NumberAnimation { duration: DS.dur(DS.msHover) } }
        }
    }
}

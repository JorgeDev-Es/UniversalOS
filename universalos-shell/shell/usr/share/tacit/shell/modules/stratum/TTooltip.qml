import QtQuick
import QtQuick.Window

// Delayed quiet Stratum tooltip for icon-only controls.
// Floats in Window.contentItem (z: 99999) so ancestor clip:true containers
// (like Pinax's headerBox, Flickables, and ListViews) never clip it, and
// auto-flips vertically when near the top or bottom edge of the window.
Item {
    id: tip

    property string text: ""
    property bool hovered: false
    property bool below: true
    property bool shown: false

    // Keep 0x0 effective-visible anchor so Qt propagates ancestor visibility changes here.
    width: 0
    height: 0

    property Item _bubble: null
    property bool _instantOpen: false

    function _destroyBubble() {
        if (tip._bubble) {
            tip._bubble.destroy();
            tip._bubble = null;
        }
    }

    function _positionBubble() {
        const b = tip._bubble;
        const anchor = tip.parent;
        if (!b || !anchor)
            return;
        const host = b.parent;
        if (!host)
            return;
        const tl = anchor.mapToItem(host, 0, 0);
        const bw = b.width;
        const bh = b.height;
        const hostW = host.width > 0 ? host.width : (tip.Window.window?.width ?? 0);
        const hostH = host.height > 0 ? host.height : (tip.Window.window?.height ?? 0);

        let bx = tl.x + (anchor.width - bw) * 0.5;
        if (hostW > 0)
            bx = Math.max(12, Math.min(Math.max(12, hostW - bw - 12), bx));

        const belowY = tl.y + anchor.height + 6;
        const aboveY = tl.y - bh - 6;
        let actualBelow = tip.below;
        let by = tip.below ? belowY : aboveY;
        if (hostH > 0) {
            if (tip.below && belowY + bh > hostH - 10 && aboveY >= 10) {
                by = aboveY;
                actualBelow = false;
            } else if (!tip.below && aboveY < 10 && belowY + bh <= hostH - 10) {
                by = belowY;
                actualBelow = true;
            }
            by = Math.max(8, Math.min(Math.max(8, hostH - bh - 8), by));
        }
        b.placedBelow = actualBelow;
        b.x = Math.round(bx);
        b.y = Math.round(by);
    }

    function _syncBubble() {
        const want = tip.shown && tip.visible && tip.text.length > 0 && tip.parent !== null
            && (tip.Window.window?.visible ?? true);
        if (!want) {
            tip._destroyBubble();
            return;
        }
        const host = tip.Window.window?.contentItem ?? tip.parent;
        if (!host)
            return;
        if (!tip._bubble || tip._bubble.parent !== host) {
            tip._destroyBubble();
            tip._bubble = bubbleComp.createObject(host, {
                "tipText": tip.text,
                "instant": tip._instantOpen,
                "placedBelow": tip.below
            });
        } else {
            tip._bubble.tipText = tip.text;
        }
        tip._positionBubble();
    }

    Timer {
        id: delay
        interval: 420
        repeat: false
        onTriggered: {
            if (tip.hovered && tip.visible && tip.text.length > 0) {
                tip._instantOpen = false;
                DS.lastTooltipMs = Date.now();
                tip.shown = true;
            }
        }
    }

    onHoveredChanged: {
        if (hovered && tip.visible && tip.text.length > 0) {
            // Instant 0ms handoff when moving between adjacent toolbar icons within 400ms grace window
            if (DS.lastTooltipMs > 0 && (Date.now() - DS.lastTooltipMs) < 400) {
                delay.stop();
                tip._instantOpen = true;
                DS.lastTooltipMs = Date.now();
                tip.shown = true;
            } else {
                tip._instantOpen = false;
                delay.restart();
            }
        } else {
            delay.stop();
            if (tip.shown)
                DS.lastTooltipMs = Date.now();
            tip._instantOpen = false;
            tip.shown = false;
        }
    }
    onVisibleChanged: {
        if (!visible) {
            delay.stop();
            shown = false;
        }
    }
    onShownChanged: tip._syncBubble()
    onTextChanged: if (tip.shown) tip._syncBubble()
    Component.onDestruction: tip._destroyBubble()

    Connections {
        target: tip.Window.window
        enabled: tip._bubble !== null
        function onVisibleChanged() {
            if (!tip.Window.window?.visible)
                tip.shown = false;
        }
        function onWidthChanged() { tip._positionBubble(); }
        function onHeightChanged() { tip._positionBubble(); }
    }

    Component {
        id: bubbleComp

        Item {
            id: bubble
            property string tipText: ""
            property bool instant: false
            property bool placedBelow: true

            z: 99999
            width: Math.ceil(tipTxt.implicitWidth) + 18
            height: 26
            transformOrigin: bubble.placedBelow ? Item.Top : Item.Bottom
            opacity: bubble.instant ? 1.0 : 0.0
            scale: bubble.instant ? 1.0 : 0.97
            Component.onCompleted: {
                opacity = 1.0;
                scale = 1.0;
            }
            onWidthChanged: tip._positionBubble()

            Behavior on opacity {
                NumberAnimation {
                    duration: bubble.instant ? 0 : DS.dur(125)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: DS.easeArrive
                }
            }

            Behavior on scale {
                NumberAnimation {
                    duration: bubble.instant ? 0 : DS.dur(125)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: DS.easeArrive
                }
            }

            MaterialSurface {
                anchors.fill: parent
                radius: DS.rChip
                role: 3
                fillColor: DS.bgElevated
                edgeColor: DS.hairlineSoft
            }

            TText {
                id: tipTxt
                anchors.centerIn: parent
                anchors.verticalCenterOffset: opticalDy
                opticalCenter: true
                text: bubble.tipText
                role: "meta"
                size: 13
                scalable: false
                wght: 450
                ink: "main"
            }
        }
    }
}

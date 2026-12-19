import QtQuick
import qs.modules.common

// The shell's fast scroll (StyledListView's wheel handler, used when "fasterTouchpadScroll" is
// on), always on here: a conversation is long, and the stock wheel with the app's high
// deceleration moves a few pixels a notch. Same factors from Config (mouse per notch, touchpad
// per 120 units), same accumulation while the 200 ms scroll animation runs. Put it inside a
// StyledListView, whose `Behavior on contentY` does the easing, or set `ease` on a view without
// one (Files, Graphis) so its other moves - the cursor followed, a row revealed - stay immediate.
// A mostly sideways wheel is left to the view, which scrolls long lines itself, and so are a touchpad swipe's start and
// end, which move nothing: taken here, the view never began the swipe and dragged its sideways part nowhere.
MouseArea {
    id: wheel
    required property Flickable view
    property bool ease: false
    property real target: 0
    property double last: 0

    anchors.fill: parent
    acceptedButtons: Qt.NoButton
    onWheel: e => {
        if (e.phase === Qt.ScrollBegin || e.phase === Qt.ScrollEnd) {
            e.accepted = false;
            return;
        }
        const canX = wheel.view.contentWidth > wheel.view.width + 1;
        const dxPix = e.pixelDelta.x;
        const dxAng = e.angleDelta.x;
        const dyAng = e.angleDelta.y;
        // Handle 2-finger horizontal touchpad scroll directly when the Flickable overflows horizontally
        // (e.g. long code lines in Graphis); fall through only when not horizontally scrollable.
        if (Math.abs(dxAng) > Math.abs(dyAng) || (dxPix !== 0 && Math.abs(dxPix) > Math.abs(e.pixelDelta.y))) {
            if (!canX) {
                e.accepted = false;
                return;
            }
            const minX = wheel.view.originX - wheel.view.leftMargin;
            const maxX = Math.max(minX, wheel.view.contentWidth + wheel.view.rightMargin - wheel.view.width + wheel.view.originX);
            const stepX = dxPix !== 0 ? dxPix : (dxAng / 120) * 80;
            wheel.view.contentX = Math.max(minX, Math.min(wheel.view.contentX - stepX, maxX));
            e.accepted = true;
            return;
        }
        let handledX = false;
        if (canX && (dxPix !== 0 || dxAng !== 0)) {
            const minX = wheel.view.originX - wheel.view.leftMargin;
            const maxX = Math.max(minX, wheel.view.contentWidth + wheel.view.rightMargin - wheel.view.width + wheel.view.originX);
            const stepX = dxPix !== 0 ? dxPix : (dxAng / 120) * 80;
            wheel.view.contentX = Math.max(minX, Math.min(wheel.view.contentX - stepX, maxX));
            handledX = true;
        }
        if (dyAng === 0) {
            e.accepted = handledX;
            return;
        }
        const threshold = Config?.options.interactions.scrolling.mouseScrollDeltaThreshold ?? 120;
        const mouse = Math.abs(dyAng) >= threshold;
        const factor = mouse ? (Config?.options.interactions.scrolling.mouseScrollFactor ?? 120)
                             : (Config?.options.interactions.scrolling.touchpadScrollFactor ?? 450);
        const minY = wheel.view.originY - wheel.view.topMargin;
        const maxY = Math.max(minY, wheel.view.contentHeight + wheel.view.bottomMargin - wheel.view.height + wheel.view.originY);
        const base = Date.now() - wheel.last < 220 ? wheel.target : wheel.view.contentY;
        wheel.target = Math.max(minY, Math.min(base - dyAng / threshold * factor, maxY));
        wheel.last = Date.now();
        if (wheel.ease) {
            glide.stop();
            glide.to = wheel.target;
            glide.start();
        } else {
            wheel.view.contentY = wheel.target;
        }
        if ("atEnd" in wheel.view) wheel.view.atEnd = wheel.target >= maxY - 2;   // scrolled up: stop following the end
        e.accepted = true;
    }

    NumberAnimation {
        id: glide
        target: wheel.view
        property: "contentY"
        duration: Appearance.animation.scroll.duration
        easing.type: Appearance.animation.scroll.type
        easing.bezierCurve: Appearance.animation.scroll.bezierCurve
    }
}

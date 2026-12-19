import QtQuick
import QtQuick.Controls
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.tacit
import qs.modules.stratum as S

/**
 * One level of the side panel's trail (AgentsPane): a page that slides in from the side it is
 * reached from, keeps its scroll and folds in its trail entry, and slides out and is destroyed when
 * the trail leaves it. A page puts its content in `body` and sets `bodyHeight`.
 */
Item {
    id: page
    property var pane: null
    property var entry: ({ f: {} })
    default property alias body: content.data
    property alias over: overSlot.data    // over the scrolling body (a pill held at the foot)
    property real bodyHeight: 0
    readonly property alias flick: flick
    // you are moving the page (wheel, pad, drag, flick, the scrollbar), not the page growing
    readonly property bool userMoving: flick.moving || flick.dragging || glide.active || bar.pressed
    width: parent ? parent.width : 0
    height: parent ? parent.height : 0
    Behavior on x { NumberAnimation { duration: S.DS.dur(180); easing.type: Easing.OutCubic } }
    Behavior on opacity { NumberAnimation { duration: S.DS.dur(160); easing.type: Easing.OutCubic } }

    // the trail keeps where you were: the scroll here, the folds in entry.f
    function begin() {}               // the entry is in place
    function save() { page.entry.y = flick.contentY; }
    // the rows lay out after the page is made: the kept place is applied as the content grows, until
    // it fits, you scroll, or a second has passed
    property real wantY: -1
    function restore() { page.wantY = page.entry.y ?? 0; page.settle(); settleEnd.restart(); }
    function settle() {
        if (page.wantY < 0) return;
        flick.contentY = Math.max(0, Math.min(page.wantY, flick.contentHeight - flick.height));
        if (flick.contentHeight - flick.height >= page.wantY) page.wantY = -1;
    }
    // scrolls the page just enough to show an item of the body (the row the keys moved to)
    function reveal(item) {
        const y = item.mapToItem(flick.contentItem, 0, 0).y;
        const top = Math.max(0, y - 40), bottom = y + item.height + 12;
        page.wantY = -1;
        if (top < flick.contentY) flick.contentY = top;
        else if (bottom > flick.contentY + flick.height) flick.contentY = Math.min(bottom - flick.height, Math.max(0, flick.contentHeight - flick.height));
    }
    Timer { id: settleEnd; interval: 1000; onTriggered: page.wantY = -1 }
    property real frozenWidth: 0
    function leave(dir) {
        page.frozenWidth = content.width;
        page.enabled = false;
        page.x = dir > 0 ? -16 : 16;
        page.opacity = 0;
        gone.start();
    }
    Timer { id: gone; interval: 240; onTriggered: page.destroy() }

    Flickable {
        id: flick
        anchors.fill: parent
        contentHeight: page.bodyHeight + 28
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        onContentHeightChanged: page.settle()
        onMovementStarted: page.wantY = -1
        readonly property real topFadeFrac: (contentY > 2 && height > 0)
            ? Math.min(38, Math.max(28, contentY * 2)) / height : 0.0
        readonly property real botFadeFrac: (contentHeight > height + 4 && contentY < contentHeight - height - 2 && height > 0)
            ? Math.min(20, contentHeight - height - contentY) / height : 0.0
        // Skip offscreen FBO allocation during panel widen/slide transitions (avoids per-frame GPU texture realloc).
        layer.enabled: !S.DS.softwareBackend
            && !(page.pane?.files?.widening ?? false)
            && page.opacity >= 0.99
            && Math.abs(page.x) < 0.5
            && (topFadeFrac > 0.001 || botFadeFrac > 0.001)
        layer.smooth: true
        layer.effect: ShaderEffect {
            property real u_topFade: flick.topFadeFrac
            property real u_bottomFade: flick.botFadeFrac
            fragmentShader: Qt.resolvedUrl("../stratum/shaders/scroll_fade.frag.qsb")
        }
        ScrollBar.vertical: StyledScrollBar { id: bar }
        GlideWheel { id: glide; view: flick; gain: 1.6; gainPerSpeed: 3; gainMax: 6 }
        Item {
            id: content
            x: 20
            y: 4
            // a reading column: laid out once at the destination width while SidePanel widens/narrows
            // instead of re-wrapping every text line on every animation frame
            width: page.frozenWidth > 0 ? page.frozenWidth
                : (page.pane?.files?.widening ?? false)
                    ? Math.min(Math.max(240, (page.pane?.files?.targetWidth ?? flick.width) - 40), 640)
                    : Math.min(flick.width - 40, 640)
            height: page.bodyHeight
        }
    }
    Item { id: overSlot; anchors.fill: parent; z: 2 }
    // once the page is scrolled, a hairline where it passes under the crumbs
    Rectangle {
        z: 3
        width: parent.width
        height: 1
        color: ColorUtils.transparentize(Appearance.m3colors.m3onSurface, 0.9)
        opacity: flick.contentY > 2 && (page.pane?.trail?.length ?? 1) < 2 ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 160 } }
    }
}

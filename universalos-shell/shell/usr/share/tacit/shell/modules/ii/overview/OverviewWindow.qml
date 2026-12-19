pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.stratum as S
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets

Item { // Window tile on the Super+Tab / Alt+Tab spatial stage
    id: root
    // set by OverviewWidget: true once the sheet has finished opening, false while it moves
    property bool sheetSettled: true
    property var toplevel
    property var windowData
    property var monitorData
    property var scale
    property bool restrictToWorkspace: true
    property real widthRatio: {
        if (!widgetMonitor || !monitorData)
            return 1;
        const widgetWidth = (widgetMonitor.transform ?? 0) & 1 ? widgetMonitor.height : widgetMonitor.width;
        const monitorWidth = (monitorData.transform ?? 0) & 1 ? monitorData.height : monitorData.width;
        const denom = (monitorWidth || 1) * (widgetMonitor.scale || 1);
        return (widgetWidth * (monitorData.scale || 1)) / denom;
    }
    property real heightRatio: {
        if (!widgetMonitor || !monitorData)
            return 1;
        const widgetHeight = (widgetMonitor.transform ?? 0) & 1 ? widgetMonitor.width : widgetMonitor.height;
        const monitorHeight = (monitorData.transform ?? 0) & 1 ? monitorData.width : monitorData.height;
        const denom = (monitorHeight || 1) * (widgetMonitor.scale || 1);
        return (widgetHeight * (monitorData.scale || 1)) / denom;
    }
    property real workspaceWidth: 0
    property real workspaceHeight: 0
    property var slotRect: null
    property real initX: {
        if (typeof slotRect !== "undefined" && slotRect && typeof slotRect.x === "number")
            return slotRect.x + xOffset;
        const mon = monitorData ?? widgetMonitor;
        if (!windowData?.at || !mon)
            return xOffset;
        const reservedLeft = mon.reserved?.[0] ?? 0;
        const raw = Math.max((windowData.at[0] - (mon.x ?? 0) - reservedLeft) * widthRatio * root.scale, 0);
        const maxLocal = workspaceWidth > 0 ? Math.max(0, workspaceWidth - clampedWidth) : raw;
        return Math.min(raw, maxLocal) + xOffset;
    }

    property real initY: {
        if (typeof slotRect !== "undefined" && slotRect && typeof slotRect.y === "number")
            return slotRect.y + yOffset;
        const mon = monitorData ?? widgetMonitor;
        if (!windowData?.at || !mon)
            return yOffset;
        const reservedTop = mon.reserved?.[1] ?? 0;
        const raw = Math.max((windowData.at[1] - (mon.y ?? 0) - reservedTop) * heightRatio * root.scale, 0);
        const maxLocal = workspaceHeight > 0 ? Math.max(0, workspaceHeight - clampedHeight) : raw;
        return Math.min(raw, maxLocal) + yOffset;
    }
    property real xOffset: 0
    property real yOffset: 0
    property var widgetMonitor
    property int widgetMonitorId: widgetMonitor?.id ?? -1

    property var targetWindowWidth: (windowData?.size?.[0] ?? 0) * scale * widthRatio
    property var targetWindowHeight: (windowData?.size?.[1] ?? 0) * scale * heightRatio
    readonly property real clampedWidth: (typeof slotRect !== "undefined" && slotRect && typeof slotRect.w === "number") ? slotRect.w : (workspaceWidth > 0 ? Math.min(workspaceWidth, targetWindowWidth) : targetWindowWidth)
    readonly property real clampedHeight: (typeof slotRect !== "undefined" && slotRect && typeof slotRect.h === "number") ? slotRect.h : (workspaceHeight > 0 ? Math.min(workspaceHeight, targetWindowHeight) : targetWindowHeight)
    property bool hovered: false
    property bool pressed: false
    property bool chosen: false
    property bool dimmed: false
    property bool closeHovered: false
    signal closeRequested()

    readonly property string nativeGlyph: {
        const cls = (windowData?.class ?? "").toLowerCase();
        if (cls === "org.quickshell" || cls === "quiet-files" || cls === "tacit-files") return "folder";
        if (cls === "settings" || cls === "tacit-settings") return "tune";
        if (cls === "activity" || cls === "tacit-activity") return "monitoring";
        if (cls === "praxis" || cls === "tacit-praxis") return "diamond";
        if (cls === "graphis" || cls === "tacit-graphis") return "code";
        if (cls === "browser-cef" || cls === "thyris") return "public";
        if (cls === "foot" || cls === "footclient" || cls === "kitty") return "terminal";
        if (cls === "store" || cls === "tacit-store") return "grid_view";
        if (cls === "viewer" || cls === "tacit-viewer") return "image";
        return "";
    }
    property string iconPath: Quickshell.iconPath(AppSearch.guessIcon(windowData?.class), true)
    property string displayTitle: {
        const t = (windowData?.title ?? "").trim();
        if (t.length > 0) return t;
        const cls = (windowData?.class ?? "").trim();
        return cls.length > 0 ? cls : "Window";
    }
    property bool compactMode: targetWindowWidth < 96 || targetWindowHeight < 64
    property bool indicateXWayland: windowData?.xwayland ?? false

    x: initX
    y: initY
    width: clampedWidth
    height: clampedHeight
    // hidden into the dock (OverviewWidget): fade only the preview surface so "Hidden" badge keeps full APCA contrast
    property bool held: false
    opacity: (windowData && windowData.monitor !== widgetMonitorId) ? 0.42
        : root.dimmed ? 0.56
        : 1.0

    property real topLeftRadius: S.DS.rThumb
    property real topRightRadius: S.DS.rThumb
    property real bottomLeftRadius: S.DS.rThumb
    property real bottomRightRadius: S.DS.rThumb
    readonly property real resolvedRadius: Math.max(4, Math.min(root.topLeftRadius, Math.min(width, height) / 4))

    Behavior on opacity { NumberAnimation { duration: S.DS.dur(140) } }
    Behavior on x {
        animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
    }
    Behavior on y {
        animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
    }
    Behavior on width {
        animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
    }
    Behavior on height {
        animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
    }

    // Subtle lift when dragging across spaces
    transform: Scale {
        origin.x: root.width / 2
        origin.y: root.height / 2
        xScale: root.Drag.active ? 1.04 : 1.0
        yScale: root.Drag.active ? 1.04 : 1.0
        Behavior on xScale { NumberAnimation { duration: S.DS.dur(120); easing.type: Easing.OutCubic } }
        Behavior on yScale { NumberAnimation { duration: S.DS.dur(120); easing.type: Easing.OutCubic } }
    }

    ClippingRectangle {
        id: frame
        anchors.fill: parent
        radius: root.resolvedRadius
        color: root.held ? Qt.rgba(S.DS.baseWarm.r, S.DS.baseWarm.g, S.DS.baseWarm.b, 0.52) : S.DS.baseWarm
        antialiasing: true

        ScreencopyView {
            id: windowPreview
            anchors.fill: parent
            opacity: root.held ? 0.48 : 1.0
            captureSource: GlobalStates.overviewOpen || GlobalStates.gridOver ? root.toplevel : null
            // still while the sheet grows or shrinks: a live copy of every window each frame made the
            // motion stutter; the frame it holds is the window as it was when the sheet opened
            live: root.sheetSettled
        }

        // Subtle interactive wash only on press/hover; rest state stays crystal clear
        Rectangle {
            anchors.fill: parent
            radius: root.resolvedRadius
            color: root.pressed ? S.DS.washActive
                : (root.hovered || root.chosen) ? S.DS.washTray
                : "transparent"
            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
        }

        // Unobtrusive bottom-left app badge at rest (warm monochrome glyph for native Tacit apps, zero neon fallback)
        Rectangle {
            id: restBadge
            visible: !titleBar.visible && root.width >= 44 && root.height >= 36
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.margins: 6
            width: root.compactMode ? 20 : 24
            height: width
            radius: S.DS.rChip
            color: Qt.rgba(S.DS.baseCool.r, S.DS.baseCool.g, S.DS.baseCool.b, 0.86)
            border.width: 0

            S.TGlyph {
                visible: root.nativeGlyph.length > 0
                anchors.centerIn: parent
                text: root.nativeGlyph
                size: root.compactMode ? 12 : 14
                ink: "main"
            }

            Image {
                visible: root.nativeGlyph.length === 0
                anchors.centerIn: parent
                width: parent.width - 6
                height: parent.height - 6
                source: root.nativeGlyph.length === 0 ? root.iconPath : ""
                sourceSize: Qt.size(width * 2, height * 2)
                smooth: true
                mipmap: true
                asynchronous: true
            }
        }

        // Quiet "Hidden" tag beside badge for minimized/held windows so they read unmistakably as hidden-in-space
        Rectangle {
            visible: root.held && !titleBar.visible && root.width >= 96 && root.height >= 44
            anchors.left: restBadge.right
            anchors.leftMargin: 5
            anchors.verticalCenter: restBadge.verticalCenter
            width: heldLbl.implicitWidth + 10
            height: 18
            radius: S.DS.rChip
            color: Qt.rgba(S.DS.baseCool.r, S.DS.baseCool.g, S.DS.baseCool.b, 0.90)
            S.TText {
                id: heldLbl
                anchors.centerIn: parent
                text: "Hidden"
                role: "meta"
                size: 11
                wght: 540
                ink: "main"
            }
        }

        // Hover / Alt+Tab bottom title scrim revealing app icon + window title cleanly
        Rectangle {
            id: titleBar
            readonly property bool showBar: (root.hovered || root.closeHovered || root.chosen || root.Drag.active) && !root.compactMode
            visible: opacity > 0.01
            opacity: showBar ? 1.0 : 0.0
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 30
            Behavior on opacity { NumberAnimation { duration: S.DS.dur(120) } }

            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(S.DS.baseCool.r, S.DS.baseCool.g, S.DS.baseCool.b, 0.0) }
                GradientStop { position: 0.35; color: Qt.rgba(S.DS.baseCool.r, S.DS.baseCool.g, S.DS.baseCool.b, 0.76) }
                GradientStop { position: 1.0; color: Qt.rgba(S.DS.baseCool.r, S.DS.baseCool.g, S.DS.baseCool.b, 0.92) }
            }

            Row {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                anchors.bottomMargin: 5
                spacing: 6

                Image {
                    width: 16
                    height: 16
                    anchors.verticalCenter: parent.verticalCenter
                    source: root.iconPath
                    sourceSize: Qt.size(32, 32)
                    smooth: true
                    mipmap: true
                    asynchronous: true
                }

                S.TText {
                    width: Math.max(0, parent.width - 22)
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.displayTitle
                    role: "meta"
                    size: 13
                    wght: 500
                    ink: "main"
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
            }
        }

        // Crisp 1px inner optical rim so dark windows never melt into dark wallpaper
        Rectangle {
            anchors.fill: parent
            radius: root.resolvedRadius
            color: "transparent"
            border.width: root.Drag.active ? 2 : 1
            border.color: root.Drag.active ? S.DS.accent
                : root.chosen ? S.DS.accent
                : root.hovered ? Qt.rgba(S.DS.inkMain.r, S.DS.inkMain.g, S.DS.inkMain.b, 0.24)
                : S.DS.hairlineSoft
            Behavior on border.color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
        }
    }

    // Hover close pill in top-right (allows one-click close including minimized/held windows)
    Rectangle {
        id: closeBtn
        z: 5
        visible: (root.hovered || root.closeHovered) && !root.Drag.active && root.width >= 76 && root.height >= 48
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: 6
        width: 22
        height: 22
        radius: 11
        color: closeArea.containsMouse
            ? Qt.rgba(S.DS.risk.r, S.DS.risk.g, S.DS.risk.b, 0.28)
            : Qt.rgba(S.DS.baseCool.r, S.DS.baseCool.g, S.DS.baseCool.b, 0.88)
        border.width: 0
        Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }

        S.TGlyph {
            anchors.centerIn: parent
            text: "close"
            size: 13
            color: closeArea.containsMouse ? S.DS.risk : S.DS.inkSec
        }

        MouseArea {
            id: closeArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: root.closeHovered = true
            onExited: root.closeHovered = false
            onClicked: event => {
                event.accepted = true;
                root.closeRequested();
            }
        }
    }
}

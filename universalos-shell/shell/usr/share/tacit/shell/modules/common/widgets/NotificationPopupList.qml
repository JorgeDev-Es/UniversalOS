import qs.modules.common
import qs.modules.common.widgets
import qs.modules.stratum as S
import qs.services
import QtQuick
import Quickshell

/**
 * The popup stack. A Column, not a ListView: a ListView measures a row once, when it places
 * it, and keeps that height (a row arriving expanded with its reply field grew from 59 to
 * 143 and the row below stayed at y=59: overlap; forceLayout did not help). A Column follows
 * its children's heights by construction. Arrival is the Column's add transition; a row on
 * its way out (Notifications marks it `leaving`, then drops it after the motion) slides out
 * and collapses its height itself, so rows below and the panel move in step.
 */
Column {
    id: root
    property bool reverse: false   // bottom-docked panels: newest at the bottom
    property bool slideLeft: false // left-docked panels: leaving rows slide left
    // what NotificationGroup expects from its list (drag-to-dismiss lets neighbours follow)
    property int dragIndex: -1
    property real dragDistance: 0
    function resetDrag() {
        root.dragIndex = -1;
        root.dragDistance = 0;
    }
    // The panel is sized from this: rows on their way out are left out at once, and the
    // stack ends on a whole row under maxHeight (a burst shows the newest rows entire, the
    // rest wait in the centre) rather than cutting a row in half.
    property real maxHeight: 1e9
    spacing: 6
    readonly property real rowsHeight: {
        let h = 0;
        const kids = root.children;
        const n = kids.length;
        // When bottom-docked (reverse: true), newest & Critical groups sit at the bottom (highest indices):
        // accumulate from the bottom upward so bursts keep newest/Critical visible rather than oldest.
        for (let step = 0; step < n; step++) {
            const c = kids[root.reverse ? (n - 1 - step) : step];
            if (!c || c.leaving !== false)
                continue;
            const add = (h > 0 ? root.spacing : 0) + c.height;
            if (h > 0 && h + add > root.maxHeight)
                break;
            h += add;
        }
        return h;
    }

    // Critically damped Stratum arrival and reflow transitions (zero overshoot).
    // Opacity arrival is delegate-owned inside NotificationGroup so burst arrivals triggering
    // move: Transition can never interrupt add: Transition and strand a card at partial opacity.
    add: Transition {
        NumberAnimation {
            property: "y"
            from: ViewTransition.destination.y + (root.reverse ? 12 : -12)
            to: ViewTransition.destination.y
            duration: S.DS.dur(S.DS.msArrive)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: S.DS.easeArrive
        }
    }
    move: Transition {
        NumberAnimation {
            property: "y"
            duration: S.DS.dur(S.DS.msArrive)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: S.DS.easeArrive
        }
    }

    Repeater {
        model: ScriptModel {
            values: root.reverse ? Notifications.popupAppNameList.slice().reverse() : Notifications.popupAppNameList
        }
        delegate: NotificationGroup {
            required property int index
            required property var modelData
            popup: true
            slideLeft: root.slideLeft
            width: root.width
            qmlParent: root
            notificationGroup: Notifications.popupGroupsByAppName[modelData]
        }
    }
}

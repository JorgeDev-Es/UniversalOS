import QtQuick
import qs.modules.common
import qs.modules.stratum as S

// Something working, as Tacit marks it everywhere (the rail, the side panel, the conversation): a
// quiet dot that breathes while the work moves (Appearance.agentsMoving) and holds still otherwise;
// accent (quiet: false) when it marks a session waiting for the person.
// Stopped mid-breath it finishes the breath, so it always rests at full colour.
Rectangle {
    id: dot
    property bool breathing: true
    // work that runs on its own is quiet (smaller, muted ink); accent only where it marks what needs the person
    property bool quiet: true
    width: dot.quiet ? 6 : 8
    height: width
    radius: width / 2
    color: dot.quiet ? S.DS.inkSec : S.DS.accent
    SequentialAnimation on opacity {
        running: dot.visible && (dot.Window.window?.visible ?? true) && dot.breathing && Appearance.agentsMoving && !S.DS.reduceMotion
        loops: Animation.Infinite
        alwaysRunToEnd: true
        NumberAnimation { to: 0.35; duration: 1300; easing.type: Easing.InOutSine }
        NumberAnimation { to: 1; duration: 1300; easing.type: Easing.InOutSine }
    }
}

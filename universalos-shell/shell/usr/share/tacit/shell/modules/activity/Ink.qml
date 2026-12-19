pragma Singleton
import QtQuick
import Quickshell
import qs.modules.stratum as S

// Activity's inks bridged directly to production Stratum APCA tokens.
Singleton {
    readonly property color main: S.DS.inkMain
    readonly property color sec: S.DS.inkSec
    readonly property color meta: S.DS.inkMeta
    readonly property color faint: S.DS.inkFaint
    readonly property color sand: S.DS.accent
    readonly property color onSand: S.DS.accentInk
    property string previewHover: ""
    property string pointerRow: ""
}

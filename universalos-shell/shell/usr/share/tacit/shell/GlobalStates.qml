import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
pragma Singleton
pragma ComponentBehavior: Bound

Singleton {
    id: root
    property bool barOpen: true
    property bool equalizerOpen: false
    property bool sidebarRightOpen: false
    // A section the control panel opens on (one of SidebarRightContent's section flags), then
    // clears: `sidebarRight openSound` (CTRL+SUPER+V).
    property string sidebarRightSection: ""
    property bool notificationCenterOpen: false
    property bool mediaControlsOpen: false
    property bool osdBrightnessOpen: false
    property bool settingsOpen: false
    property bool osdVolumeOpen: false
    property bool oskOpen: false
    property bool overlayOpen: false
    property bool overviewOpen: false
    // The workspace sheet is out (opening, open or going back): it is drawn over the notch and
    // takes its place, so the notch hides its body and centre and fades its wings (Overview.qml).
    property bool gridOver: false
    property bool regionSelectorOpen: false
    property bool searchOpen: false
    property bool windowSwitcherOpen: false
    property bool screenLocked: false
    property bool screenLockContainsCharacters: false
    property bool screenUnlockFailed: false
    property bool screenTranslatorOpen: false
    property bool sessionOpen: false
    // The Session screen opens armed on this action (an index of its list: 0 Shut down, 1 Restart), so Enter there
    // runs it; -1 opens it unarmed. Set before sessionOpen, by the palette.
    property int sessionArm: -1
    property bool superDown: false
    property bool superReleaseMightTrigger: true
    property bool wallpaperSelectorOpen: false
    property string settingsPage: ""
    property Item currentPageInstance: null
    property list<real> visualizerPoints: []
    property bool desktopWidgetKeyboardFocus: false
    property bool desktopMenuOpen: false
    property var desktopMenuScreen: null
    property real desktopMenuX: 0
    property real desktopMenuY: 0
    property string wallpaperSelectorTarget: "wallpaper"
    property bool dropShelfOpen: false
    property real dropShelfX: 0
    property real dropShelfY: 0
    // the monitor dropShelfX/Y are local to; null: the first notch that hears it
    property var dropShelfScreen: null
    // the notch's recording choice for the area picker: "area" or "window", a pulse RegionSelector clears
    property string recordPick: ""

    // Shell-only service hooks wired by shell.qml so standalone apps do not import qs.services via root qs.
    property var hotCornerOptions: []
    property var _islandController: null
    property var _notifications: null

    // Click to show tooltips: the bar popup a click has opened and that stays until a click elsewhere,
    // Esc or another popup's click. At most one, so opening a second lets the first go.
    property var latchedPopup: null

    // Auto-hide bar: how many menus or popups hang off each screen's bar (screen name -> count). The
    // bar stays shown while it is above zero; the object is replaced, not edited, so bindings hear it.
    property var barHolds: ({})
    function holdBar(screenName) {
        const next = Object.assign({}, root.barHolds);
        next[screenName] = (next[screenName] ?? 0) + 1;
        root.barHolds = next;
    }
    function releaseBar(screenName) {
        const next = Object.assign({}, root.barHolds);
        next[screenName] = Math.max(0, (next[screenName] ?? 0) - 1);
        root.barHolds = next;
    }

    function toggleState(name) {
        if (!name || name === "none") return;
        // A name that is not in hotCornerOptions comes from a config written by an older version -
        // a corner pointed at a surface that no longer exists. Assigning it would create a stray
        // property and the corner would do nothing for the rest of the session with no clue why.
        if (!root.hotCornerOptions.some(option => option.value === name)) {
            console.log(`GlobalStates: corner action "${name}" is not a state this shell has; ignoring.`);
            return;
        }
        // The media corner goes where SUPER+M goes: the notch, when it shows what is playing.
        const ic = typeof IslandController !== "undefined" ? IslandController : root._islandController;
        if (name === "mediaControlsOpen" && ic && ic.ownsMedia) {
            ic.openMedia();
            return;
        }
        root[name] = !root[name];
    }
    
    // The notification centre is where notifications are read (D2 of the sweep plan: any opening,
    // the corner rest included). The control panel used to mark everything read and hold popups
    // back although it shows no notifications.
    onNotificationCenterOpenChanged: {
        const notif = typeof Notifications !== "undefined" ? Notifications : root._notifications;
        if (GlobalStates.notificationCenterOpen && notif)
            notif.markAllRead();
    }

    // This property is the whole lock: LockScreen's WlSessionLock is bound straight to it, and a
    // reload or a crash rebuilds it as false. LockScreen reads logind's LockedHint on every start
    // to re-lock, but only a client can set that hint and nothing here was setting it, so it was
    // always "no". Told here rather than in LockScreen because this is where the state lives.
    onScreenLockedChanged: {
        // Nothing opened before the lock is left open behind it: the panels keep their text (a clipboard
        // list, a half-typed password) and their keys and clicks, and would be there again at unlock.
        if (root.screenLocked) {
            root.sidebarRightOpen = false;
            root.overviewOpen = false;
            root.windowSwitcherOpen = false;
            root.searchOpen = false;
            root.overlayOpen = false;
            root.desktopMenuOpen = false;
            root.dropShelfOpen = false;
            root.wallpaperSelectorOpen = false;
            root.equalizerOpen = false;
            root.mediaControlsOpen = false;
            root.notificationCenterOpen = false;
        }
        Quickshell.execDetached(["busctl", "call", "org.freedesktop.login1",
            "/org/freedesktop/login1/session/auto", "org.freedesktop.login1.Session",
            "SetLockedHint", "b", root.screenLocked ? "true" : "false"]);
    }

    Timer {
        id: barRefreshTimer
        interval: 200
        repeat: false
        onTriggered: {
            root.barOpen = true
        }
    }

    function refreshBar() {
        if (!root.barOpen) return;
        root.barOpen = false
        barRefreshTimer.restart()
    }

    // This singleton's shortcuts and IPC live in shell.qml: GlobalStates is also read in the
    // Settings app's process, where they registered a second time.
}

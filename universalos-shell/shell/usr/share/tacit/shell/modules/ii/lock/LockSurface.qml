import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell.Services.Mpris
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.common.panels.lock
import qs.modules.stratum as S
import Quickshell

/**
 * The lock screen on the desktop's language. The wallpaper blurred and dimmed; the notch pill
 * at the top centre with the time and the desktop's status glyph; a big clock and the date;
 * now playing and the unread count only when there is something; the password as a docked
 * pill at the bottom centre; Sleep / Restart / Shut down as the session panel's discs in the
 * bottom-right corner. Replaced hyprlock (no hover, no shared components) on 2026-09-09.
 */
MouseArea {
    id: root
    required property LockContext context
    readonly property bool requirePasswordToPower: Config.options.lock.security.requirePasswordToPower
    readonly property MprisPlayer player: MprisController.activePlayer
    readonly property bool hasMedia: root.player !== null && IslandController.mediaPresent
    // What came since the screen was locked. Notifications.unread is every arrival since the centre was last opened, so
    // popups seen and answered all day were "23 notifications while you were away".
    readonly property int awayCount: Math.max(0, Notifications.unread - root.context.unreadAtLock)
    readonly property string wallpaper: Config.options.background.lockWall !== ""
        ? Config.options.background.lockWall : Config.options.background.wallpaperPath
    // What the notch may say while the screen is locked. IslandController.ambientGlyph also
    // reports the mic, a recording, an agent waiting on a question and a review request --
    // none of it a passer-by's business. Only faults that cost something get through, which
    // is the restraint BootLockSurface already shows.
    readonly property string lockGlyph: {
        const glyph = IslandController.ambientGlyph;
        if (glyph === "battery_alert" || glyph === "bolt" || glyph === "hard_drive")
            return glyph;
        return "";
    }

    function forceFieldFocus() {
        passwordBox.forceActiveFocus();
    }
    Connections {
        target: root.context
        function onShouldReFocus() {
            root.forceFieldFocus();
        }
    }
    // Hyprland hands the lock surface back keyboard-unfocused after a resume or a monitor
    // change, and then typing does nothing with no clue why. The lockFocus shortcut and the
    // lock.focus IPC method both need someone to call them; this notices on its own.
    Timer {
        interval: 1500
        repeat: true
        running: true
        onTriggered: {
            if (!passwordBox.activeFocus) {
                root.forceFieldFocus();
            }
        }
    }
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton
    onPressed: mouse => root.forceFieldFocus()

    // Entrance: the pills rise a little and fade in, once.
    property real entrance: 0
    Behavior on entrance {
        Anim {}
    }
    Component.onCompleted: {
        forceFieldFocus();
        entrance = 1;
    }

    property bool ctrlHeld: false
    Keys.onPressed: event => {
        root.context.resetClearTimer();
        if (event.key === Qt.Key_Control)
            root.ctrlHeld = true;
        // Esc backs out of everything typed or armed: a Shut down or Restart armed by its disc goes back to Unlock
        if (event.key === Qt.Key_Escape) {
            root.context.currentText = "";
            root.context.resetTargetAction();
            root.armedPower = LockContext.ActionEnum.Unlock;
            root.armedAt = 0;
        }
        forceFieldFocus();
    }
    Keys.onReleased: event => {
        if (event.key === Qt.Key_Control)
            root.ctrlHeld = false;
        forceFieldFocus();
    }

    // ------------------------------------------------------------ the ground
    // The pre-rendered lock ground (mkassets.sh --ground): the exact pixels the boot splash
    // held and swaybg shows, so the lock appearing changes nothing but the clock. Live blur
    // below as the fallback when the file is missing -- and when a lock wallpaper is set, since
    // tacit-boot-ground bakes the ground from background.wallpaperPath alone and the blur is the only
    // path that honours lockWall.
    readonly property string groundPath: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/tacit-boot/lock-ground.png"
    readonly property bool groundReady: ground.status === Image.Ready
    Image {
        id: ground
        anchors.fill: parent
        source: Config.options.background.lockWall === "" ? "file://" + root.groundPath : ""
        fillMode: Image.PreserveAspectCrop
        cache: true
        visible: root.groundReady
    }
    // misc:session_lock_xray means the compositor paints nothing under this surface, so
    // whatever it does not cover opaquely IS the live desktop. The blur below can come out
    // empty (no lockWall, an unreadable wallpaper): this is the floor under it.
    Rectangle {
        anchors.fill: parent
        color: Appearance.m3colors.m3background
        visible: !root.groundReady
    }
    Image {
        id: wallSource
        anchors.fill: parent
        // Only the blur reads this: skip the decode while the ground file is shown, and decode small (radius 48 hides the detail).
        // A url, not the bare path: a name with # or ? ("Holiday #3.jpg") read as a fragment or a query and drew nothing.
        source: root.groundReady ? "" : FileUtils.fileUrl(root.wallpaper)
        sourceSize: Qt.size(Math.ceil(width / 4), Math.ceil(height / 4))
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        visible: false
    }
    FastBlur {
        anchors.fill: parent
        source: wallSource
        radius: 48
        visible: !root.groundReady
    }
    Rectangle {
        anchors.fill: parent
        color: ColorUtils.transparentize(Appearance.m3colors.m3background, 0.6)
        visible: !root.groundReady
    }

    // ------------------------------------------------------------ the notch (fault glyph only — clock is already 96px center)
    Item {
        id: notch
        visible: root.lockGlyph !== ""
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        width: 48
        height: 32
        DockedRect {
            anchors.fill: parent
            edge: "top"
            cornerRadius: 14
            fillet: 8
            color: S.DS.panelGround
        }
        MaterialSymbol {
            anchors.centerIn: parent
            text: root.lockGlyph
            iconSize: 18
            color: root.lockGlyph === "battery_alert" ? S.DS.risk : S.DS.accent
        }
    }

    // Subtle feathered atmospheric band behind the hero clock & date so bright horizon wallpapers
    // never wash out lock-screen legibility (holds APCA |Lc| >= 70 across bright dawn skies).
    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        y: Math.round(parent.height * 0.12)
        height: Math.round(parent.height * 0.34)
        opacity: root.entrance
        gradient: Gradient {
            GradientStop { position: 0.00; color: "transparent" }
            GradientStop { position: 0.35; color: Qt.rgba(0, 0, 0, S.DS.darkMode ? 0.34 : 0.08) }
            GradientStop { position: 0.72; color: Qt.rgba(0, 0, 0, S.DS.darkMode ? 0.34 : 0.08) }
            GradientStop { position: 1.00; color: "transparent" }
        }
    }

    // ------------------------------------------------------------ clock, date, now, away
    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * 0.22
        spacing: 6
        opacity: root.entrance

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            text: DateTime.time
            font.family: Appearance.font.family.numbers
            font.pixelSize: 96
            color: S.DS.inkMain
        }
        StyledText {
            Layout.alignment: Qt.AlignHCenter
            text: Qt.formatDate(DateTime.clock.date, "dddd d MMMM")
            font.pixelSize: 19
            color: S.DS.inkSec
        }

        Item {
            Layout.preferredHeight: 28
        }

        // Now playing: art and one line, only while the notch would show a player.
        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            visible: root.hasMedia && Config.options.lock.showMedia
            spacing: 12
            Rectangle {
                implicitWidth: 44
                implicitHeight: 44
                radius: 12
                color: Appearance.colors.colLayer2
                clip: true
                StyledImage {
                    anchors.fill: parent
                    source: root.player?.trackArtUrl ?? ""
                    fillMode: Image.PreserveAspectCrop
                    layer.enabled: true
                    layer.effect: OpacityMask {
                        maskSource: Rectangle {
                            width: 44
                            height: 44
                            radius: 12
                        }
                    }
                }
            }
            ColumnLayout {
                spacing: 2
                StyledText {
                    text: root.player?.trackTitle ?? ""
                    font.pixelSize: 16
                    color: Appearance.colors.colOnSurface
                    elide: Text.ElideRight
                    Layout.maximumWidth: 420
                }
                StyledText {
                    text: {
                        const artist = (root.player?.trackArtist ?? "").trim();
                        const state = MprisController.isPlaying ? Translation.tr("playing") : Translation.tr("paused");
                        return artist.length > 0 ? `${artist} · ${state}` : state;
                    }
                    font.pixelSize: 15
                    color: Appearance.colors.colSubtext
                    elide: Text.ElideRight
                    Layout.maximumWidth: 420
                }
            }
        }

        Row {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 6
            visible: root.hasMedia && Config.options.lock.showMedia
            spacing: 10
            Disc {
                implicitWidth: 36
                implicitHeight: 36
                glyph: "skip_previous"
                enabled: MprisController.canGoPrevious
                onActivated: MprisController.previous()
            }
            Disc {
                implicitWidth: 40
                implicitHeight: 40
                glyph: MprisController.isPlaying ? "pause" : "play_arrow"
                filled: true
                enabled: MprisController.canTogglePlaying
                onActivated: MprisController.togglePlaying()
            }
            Disc {
                implicitWidth: 36
                implicitHeight: 36
                glyph: "skip_next"
                enabled: MprisController.canGoNext
                onActivated: MprisController.next()
            }
        }

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 10
            visible: root.awayCount > 0
            // which apps and how many, never what they say: whoever is in front of the locked laptop reads this
            // (owner, 2026-10-09: "app and count only")
            text: {
                const n = root.awayCount;
                const head = n === 1 ? Translation.tr("1 notification while you were away")
                    : Translation.tr("%1 notifications while you were away").arg(n);
                const apps = [...new Set(Notifications.list.slice(-n).reverse().map(x => x.appName).filter(a => a))];
                if (!apps.length)
                    return head;
                return `${head} · ${apps.slice(0, 3).join(", ")}${apps.length > 3 ? Translation.tr(" and %1 more").arg(apps.length - 3) : ""}`;
            }
            font.pixelSize: 16
            color: Appearance.colors.colSubtext
        }
    }

    // ------------------------------------------------------------ who: your picture (~/.face, chosen in Setup or in
    // Settings) over your name, above the docked password notch; the name alone when there is no picture
    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: passwordPill.top
        anchors.bottomMargin: 20
        spacing: 10
        opacity: root.entrance
        Item {
            Layout.alignment: Qt.AlignHCenter
            visible: face.status === Image.Ready
            implicitWidth: 72
            implicitHeight: 72
            Image {
                id: face
                anchors.fill: parent
                source: `file://${Quickshell.env("HOME")}/.face`
                sourceSize: Qt.size(144, 144)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
                layer.enabled: true
                layer.effect: OpacityMask {
                    maskSource: Rectangle { width: 72; height: 72; radius: 36 }
                }
            }
        }
        StyledText {
            Layout.alignment: Qt.AlignHCenter
            text: {
                const n = Config.options.profile.displayName || Config.options.island.greeting.name || SystemInfo.username;
                return n && n.length > 0 ? (n.charAt(0).toUpperCase() + n.slice(1)) : "";
            }
            font.pixelSize: 16
            color: S.DS.inkSec
        }
        StyledText {
            Layout.alignment: Qt.AlignHCenter
            visible: root.armedCaption.length > 0
            text: root.armedCaption
            font.pixelSize: 14
            font.weight: Font.Medium
            color: Appearance.colors.colError
        }
    }

    // ------------------------------------------------------------ the bottom-docked password notch (R=31 concentric with 40px disc at 11px inset)
    Item {
        id: passwordPill
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: 420
        height: 62
        anchors.bottomMargin: -6 * (1 - root.entrance)
        opacity: root.entrance

        DockedRect {
            anchors.fill: parent
            edge: "bottom"
            cornerRadius: 31
            fillet: 12
            color: S.DS.panelGround
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 11
            spacing: 8

            Loader {
                Layout.leftMargin: 6
                active: root.context.fingerprintsConfigured
                visible: active
                sourceComponent: MaterialSymbol {
                    fill: 1
                    text: "fingerprint"
                    iconSize: 24
                    color: Appearance.colors.colSubtext
                }
            }

            ToolbarTextField {
                id: passwordBox
                Layout.fillWidth: true
                colBackground: "transparent"
                placeholderTextColor: S.DS.inkMeta
                Component { id: emptyCursorComp; Item { width: 0; height: 0 } }
                cursorDelegate: materialShapeChars ? emptyCursorComp : null
                placeholderText: {
                    if (root.context.authUnavailable)
                        return Translation.tr("Authentication unavailable");
                    if (root.armedPower === LockContext.ActionEnum.Poweroff)
                        return Translation.tr("Press again to shut down");
                    if (root.armedPower === LockContext.ActionEnum.Reboot)
                        return Translation.tr("Press again to restart");
                    if (GlobalStates.screenUnlockFailed)
                        return Faillock.failure;
                    if (root.context.refusedAction.length)
                        return Translation.tr("%1 failed").arg(root.context.refusedAction);
                    // what the password will do once armed: it no longer only unlocks
                    if (root.context.targetAction === LockContext.ActionEnum.Poweroff)
                        return Translation.tr("Password to shut down");
                    if (root.context.targetAction === LockContext.ActionEnum.Reboot)
                        return Translation.tr("Password to restart");
                    return Translation.tr("Password");
                }
                clip: true
                font.pixelSize: Appearance.font.pixelSize.large
                selectedTextColor: materialShapeChars ? "transparent" : Appearance.colors.colOnSecondaryContainer
                selectionColor: materialShapeChars ? "transparent" : Appearance.colors.colSecondaryContainer

                enabled: !root.context.unlockInProgress
                echoMode: TextInput.Password
                inputMethodHints: Qt.ImhSensitiveData

                onTextChanged: root.context.currentText = this.text
                onAccepted: root.context.tryUnlock(root.ctrlHeld)
                Connections {
                    target: root.context
                    function onCurrentTextChanged() {
                        passwordBox.text = root.context.currentText;
                    }
                }
                Keys.onPressed: event => {
                    root.context.resetClearTimer();
                    if (event.key === Qt.Key_CapsLock)
                        capsNote.refresh();
                }

                ErrorShakeAnimation {
                    id: wrongPasswordShakeAnim
                    target: passwordBox
                }
                Connections {
                    target: GlobalStates
                    function onScreenUnlockFailedChanged() {
                        if (GlobalStates.screenUnlockFailed)
                            wrongPasswordShakeAnim.restart();
                    }
                }

                property bool materialShapeChars: Config.options.lock.materialShapeChars
                cursorVisible: !materialShapeChars && activeFocus
                color: ColorUtils.transparentize(Appearance.colors.colOnLayer1, materialShapeChars ? 1 : 0)
                Loader {
                    active: passwordBox.materialShapeChars
                    anchors {
                        fill: parent
                        leftMargin: passwordBox.padding
                        rightMargin: passwordBox.padding
                    }
                    sourceComponent: PasswordChars {
                        length: root.context.currentText.length
                        selectionStart: passwordBox.selectionStart
                        selectionEnd: passwordBox.selectionEnd
                        cursorPosition: passwordBox.cursorPosition
                        showCursor: root.context.currentText.length > 0 && passwordBox.activeFocus
                        charSize: 22
                        color: S.DS.inkMain
                    }
                }
            }

            CapsLockNote {
                id: capsNote
            }

            // Confirm: concentric 40px disc inside 52px capsule (6px uniform inset: 26 - 6 = 20). Coffee while Ctrl is held.
            Disc {
                implicitWidth: 40
                implicitHeight: 40
                glyph: {
                    if (root.context.targetAction === LockContext.ActionEnum.Poweroff)
                        return "power_settings_new";
                    if (root.context.targetAction === LockContext.ActionEnum.Reboot)
                        return "restart_alt";
                    return root.ctrlHeld ? "coffee" : "arrow_right_alt";
                }
                filled: true
                enabled: !root.context.unlockInProgress
                opacity: root.context.unlockInProgress ? 0.6 : 1
                checking: root.context.unlockInProgress
                onActivated: root.context.tryUnlock(root.ctrlHeld)
            }
        }
    }

    // Battery quietly beside the bottom-docked password notch.
    StyledText {
        anchors.left: passwordPill.right
        anchors.leftMargin: 20
        anchors.verticalCenter: passwordPill.verticalCenter
        visible: Battery.available
        text: `${Math.round(Battery.percentage * 100)}%${Battery.isCharging ? " · " + Translation.tr("charging") : ""}`
        font.pixelSize: 14
        color: Battery.isLowAndNotCharging ? S.DS.risk : S.DS.inkSec
        opacity: root.entrance
    }

    // ------------------------------------------------------------ power, bottom right (unified glass + 12px cove)
    Item {
        id: powerPanel
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        width: 3 * 36 + 2 * 10 + 2 * 12
        height: 36 + 2 * 13
        anchors.bottomMargin: -12 * (1 - root.entrance)
        opacity: root.entrance

        DockedRect {
            anchors.fill: parent
            edge: "bottom-right"
            cornerRadius: 24
            fillet: 12
            color: S.DS.panelGround
        }

        Row {
            anchors.centerIn: parent
            spacing: 10

            Disc {
                implicitWidth: 36
                implicitHeight: 36
                glyph: "dark_mode"
                onActivated: Session.suspend()
            }
            Disc {
                implicitWidth: 36
                implicitHeight: 36
                glyph: "restart_alt"
                armed: root.armedPower === LockContext.ActionEnum.Reboot || root.context.targetAction === LockContext.ActionEnum.Reboot
                onActivated: root.power(LockContext.ActionEnum.Reboot, () => Session.reboot())
            }
            Disc {
                implicitWidth: 36
                implicitHeight: 36
                glyph: "power_settings_new"
                armed: root.armedPower === LockContext.ActionEnum.Poweroff || root.context.targetAction === LockContext.ActionEnum.Poweroff
                onActivated: root.power(LockContext.ActionEnum.Poweroff, () => Session.poweroff())
            }
        }
    }

    // Shut down and restart honour lock.security.requirePasswordToPower: the disc arms the
    // confirm button's action and the password does the rest.
    // The armed disc pressed again, or Esc, disarms it: once armed, the password used to shut down or restart with
    // no way back to unlocking until the next lock.
    // Without the password they still ask a second time, as the session panel does: one touch on the corner of the
    // locked screen shut the computer down. An armed disc left alone goes back after 5 s.
    readonly property string armedCaption: {
        if (root.armedPower === LockContext.ActionEnum.Poweroff)
            return Translation.tr("Press again to shut down · Esc to cancel");
        if (root.armedPower === LockContext.ActionEnum.Reboot)
            return Translation.tr("Press again to restart · Esc to cancel");
        if (root.context.targetAction === LockContext.ActionEnum.Poweroff)
            return Translation.tr("Password to shut down · Esc to cancel");
        if (root.context.targetAction === LockContext.ActionEnum.Reboot)
            return Translation.tr("Password to restart · Esc to cancel");
        return "";
    }

    function power(action, run) {
        if (root.requirePasswordToPower) {
            if (root.context.targetAction === action) {
                root.context.resetTargetAction();
                root.forceFieldFocus();
                return;
            }
            root.context.targetAction = action;
            root.forceFieldFocus();
            return;
        }
        if (root.armedPower !== action) {
            root.armedPower = action;
            root.armedAt = Date.now();
            disarmPower.restart();
            root.forceFieldFocus();
            return;
        }
        const guardMs = typeof Qt !== "undefined" ? Qt.styleHints.mouseDoubleClickInterval : 0;
        if (root.armedAt > 0 && guardMs > 0 && Date.now() - root.armedAt < guardMs)
            return;
        root.armedPower = LockContext.ActionEnum.Unlock;
        root.armedAt = 0;
        run();
    }
    property int armedPower: LockContext.ActionEnum.Unlock    // Unlock: none
    property double armedAt: 0
    Timer {
        id: disarmPower
        interval: 5000
        onTriggered: {
            root.armedPower = LockContext.ActionEnum.Unlock;
            root.armedAt = 0;
        }
    }

    // The session panel's BigAction, verbatim in size and colours (SessionScreen.qml).
    component Disc: RippleButton {
        id: disc
        property string glyph: ""
        property bool filled: false
        property bool armed: false
        property bool checking: false
        signal activated
        implicitWidth: 44
        implicitHeight: 44
        padding: 0
        focusPolicy: Qt.NoFocus
        buttonRadius: Appearance.rounding.full
        colBackground: armed ? Appearance.colors.colLayer2 : filled ? Appearance.colors.colPrimary : Appearance.colors.colLayer2
        colBackgroundHover: armed ? Appearance.colors.colLayer1Hover : Appearance.colors.colPrimary
        colRipple: Appearance.colors.colPrimaryActive
        releaseAction: () => disc.activated()
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: "transparent"
            border.width: disc.armed ? 2 : 0
            border.color: Appearance.colors.colError
        }
        contentItem: MaterialSymbol {
            text: disc.checking ? "progress_activity" : disc.glyph
            iconSize: 22
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            color: disc.armed ? Appearance.colors.colError : (disc.filled || disc.hovered) ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSurface
            RotationAnimation on rotation {
                running: disc.checking && (disc.Window.window?.visible ?? true)
                loops: Animation.Infinite
                from: 0
                to: 360
                duration: 900
            }
        }
    }
}

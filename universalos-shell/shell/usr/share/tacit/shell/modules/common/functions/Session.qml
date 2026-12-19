pragma Singleton
import Quickshell
import Quickshell.Io
import qs.modules.common

Singleton {
    id: root

    // Shell-only hooks wired by shell.qml so standalone apps importing qs.modules.common.functions
    // do not transitively pull all 92 qs.services singletons.
    property var trFn: s => s
    property var updatesService: null
    function tr(s) { return typeof Translation !== "undefined" ? Translation.tr(s) : root.trFn(s); }
    readonly property bool isNiri: {
        const d = ((Quickshell.env("XDG_CURRENT_DESKTOP") ?? "") + " " + (Quickshell.env("XDG_SESSION_DESKTOP") ?? "")).toLowerCase();
        return d.includes("niri");
    }

    // A power action that was refused, for a surface that is still on screen to say so. The
    // notification below covers the case where nothing is.
    signal actionFailed(string label, int code)

    // Every one of these ends in a `||` fallback that swallows the failure, and execDetached
    // threw the exit status away on top of that: a shut down that logind refuses used to look
    // exactly like one that worked. Hibernate on a machine with no resume device is the case
    // that happens here.
    Process {
        id: actionProc
        property string label: ""
        onExited: (exitCode, exitStatus) => {
            // exitStatus 1 is QProcess::CrashExit, which is also what a process this singleton
            // replaced with the next action reports: that is not a command refusing.
            if (exitCode === 0 || exitStatus !== 0)
                return;
            root.actionFailed(actionProc.label, exitCode);
            Quickshell.execDetached(["notify-send",
                root.tr("%1 failed").arg(actionProc.label),
                root.tr("The command exited %1. Nothing happened.").arg(exitCode),
                "-a", "Shell"]);
        }
    }

    function runAction(label, script) {
        actionProc.running = false;
        actionProc.label = label;
        actionProc.command = ["bash", "-c", script];
        actionProc.running = true;
    }

    function changePassword() {
        Quickshell.execDetached(["bash", "-c", `${Config.options.apps.changePassword}`]);
    }

    function lock() {
        if (root.isNiri) {
            Quickshell.execDetached(["qs", "-p", Directories.shellFile, "ipc", "call", "lock", "activate"]);
        } else {
            // Same chain as hypridle's lock_cmd, so a lock does not depend on hypridle running.
            Quickshell.execDetached(["bash", "-c", "qs -p \"$1\" ipc call lock activate || pidof hyprlock || hyprlock", "lock", Directories.shellFile]);
        }
    }

    function suspend() {
        root.runAction(root.tr("Sleep"), "systemctl suspend || loginctl suspend");
    }

    // No closeAllWindows() here or below: killing every window raced the poweroff that
    // followed it by milliseconds and bought nothing but the unsaved work. The compositor and
    // logind take the session down on their own.
    // The login screen is brought back without its service restarting, so its picture and colours are copied again
    // first (tacit-login-ground.service, started without a password prompt and given a few seconds at most): a
    // refusal or a missing unit must not stop the log out.
    function logout() {
        const refresh = "timeout 5 systemctl start --no-ask-password tacit-login-ground.service; ";
        if (root.isNiri) {
            root.runAction(root.tr("Log out"), refresh + "niri msg action quit");
        } else {
            root.runAction(root.tr("Log out"), refresh + "pkill -i Hyprland");
        }
    }

    function launchTaskManager() {
        Quickshell.execDetached(["bash", "-c", `${Config.options.apps.taskManager}`]);
    }

    // whether this computer can hibernate (a swap file to wake from: tacit-install makes one where the disk has room);
    // the session screen leaves Hibernate out where logind says it cannot
    property bool canHibernate: false
    Process {
        id: hibernateCheck
        running: true
        command: ["busctl", "call", "org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager", "CanHibernate"]
        stdout: StdioCollector {
            onStreamFinished: root.canHibernate = /"(yes|challenge)"/.test(text)
        }
    }
    // and whether it can restart into its firmware's setup: logind says "na" where the firmware offers no way to (a VM
    // or a computer without it), and the session screen leaves Firmware out instead of failing after "Restarting…"
    property bool canRebootToFirmware: false
    Process {
        id: firmwareCheck
        running: true
        command: ["busctl", "call", "org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager", "CanRebootToFirmwareSetup"]
        stdout: StdioCollector {
            onStreamFinished: root.canRebootToFirmware = /"(yes|challenge)"/.test(text)
        }
    }
    // asked again when the session screen opens: a swap file made since the shell started counts
    function refreshCapabilities() {
        hibernateCheck.running = false;
        hibernateCheck.running = true;
        firmwareCheck.running = false;
        firmwareCheck.running = true;
    }

    function hibernate() {
        root.runAction(root.tr("Hibernate"), "systemctl hibernate || loginctl hibernate");
    }

    function poweroff() {
        root.runAction(root.tr("Shut down"), "systemctl poweroff || loginctl poweroff");
    }

    function reboot() {
        // updates that are downloaded install on the way, as Settings says ("they install while the computer restarts"): a
        // Restart from the session screen, the palette or the lock ran a plain reboot and they never installed (Discord
        // 2026-11-02, "updates are broken in the graphical interface"). The restart happens even when they can't be readied,
        // or tacit-update refuses them on a battery under 20 %. A restart logind refuses takes the readied install back
        // (as Updates.restartNow does), or the next start, whenever it came, installed them unasked.
        const upd = typeof Updates !== "undefined" ? Updates : root.updatesService;
        const ready = Boolean(upd?.ready);
        const cmd = typeof upd?.rebootScript === "function"
            ? upd.rebootScript(ready)
            : (ready ? "systemctl start tacit-update@now.service; " : "")
              + "reboot || loginctl reboot"
              + (ready ? " || { c=$?; systemctl start tacit-update@cancel.service; exit $c; }" : "");
        const label = typeof Translation !== "undefined" ? Translation.tr("Restart") : root.trFn("Restart");
        root.runAction(label, cmd);
    }

    function rebootToFirmware() {
        root.runAction(root.tr("Firmware"), "systemctl reboot --firmware-setup || loginctl reboot --firmware-setup");
    }
}

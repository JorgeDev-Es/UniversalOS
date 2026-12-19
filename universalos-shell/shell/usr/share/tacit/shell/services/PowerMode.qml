pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

/**
 * The power mode, chosen for the charger and for the battery, as Windows has it: Settings > Battery sets both, the
 * control panel the one in use now, and plugging in or out switches between them. tacit-cpu-policy applies it as root
 * (the governor, Intel's and AMD's energy preference, the firmware's profile) whenever /var/lib/tacit/power-mode
 * changes; this only reads and writes that file. Without a choice: fastest on the charger, balanced on battery.
 * The power profile button did nothing before: it asked power-profiles-daemon, which Tacit does not install.
 */
Singleton {
    id: root

    // TACIT_POWER_MODE: another file, as tacit-cpu-policy takes it (a test)
    readonly property string path: Quickshell.env("TACIT_POWER_MODE") || "/var/lib/tacit/power-mode"
    readonly property string ppdPrefsPath: `${Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")}/quickshell/user/power-mode`
    // the policy package that reads the file is installed (it makes the file, writable by the wheel group),
    // or powerprofilesctl fallback is active on unmanaged systems
    property bool available: false
    property bool usingPpd: false
    property var ppdSupported: []
    property string onCharger: "fastest"
    property string onBattery: "balanced"
    // the last choice could not be written (outside the wheel group, a read-only disk): Settings' rows say so instead
    // of only snapping back
    property bool refused: false

    readonly property bool charging: !UPower.onBattery
    readonly property string current: root.charging ? root.onCharger : root.onBattery

    readonly property var _allModes: [
        { value: "saver", label: "Saves battery", glyph: "energy_savings_leaf" },
        { value: "balanced", label: "Balanced", glyph: "airwave" },
        { value: "fastest", label: "Fastest", glyph: "speed" }
    ]
    readonly property var modes: root.usingPpd && root.ppdSupported.length > 0
        ? root._allModes.filter(m => root.ppdSupported.includes(m.value))
        : root._allModes
    function labelOf(mode: string): string {
        return (root.modes.find(m => m.value === mode) ?? root._allModes[1]).label;
    }
    function glyphOf(mode: string): string {
        return (root.modes.find(m => m.value === mode) ?? root._allModes[1]).glyph;
    }
    // what a mode does, in a line
    function say(mode: string): string {
        switch (mode) {
        case "fastest": return "Full speed. Uses more power, and the fan may run";
        case "saver": return "Slower and cooler, so the battery lasts longer";
        default: return "Speeds up for work and slows down when there is none";
        }
    }

    function _toPpd(mode) {
        if (mode === "saver") return "power-saver";
        if (mode === "fastest") return root.ppdSupported.includes("fastest") ? "performance" : "balanced";
        return "balanced";
    }
    function _fromPpd(prof) {
        if (prof === "power-saver") return "saver";
        if (prof === "performance") return "fastest";
        return "balanced";
    }
    function _applyPpd(mode) {
        if (!root.usingPpd) return;
        ppdSetProc.exec(["powerprofilesctl", "set", root._toPpd(mode)]);
    }
    onChargingChanged: {
        if (root.usingPpd) root._applyPpd(root.current);
    }

    function set(source: string, mode: string): void {
        if (!root.modes.some(m => m.value === mode))
            return;
        if (source === "charger")
            root.onCharger = mode;
        else
            root.onBattery = mode;
        if (root.usingPpd) {
            ppdPrefsFile.setText(`charger=${root.onCharger}\nbattery=${root.onBattery}\n`);
            if ((source === "charger") === root.charging)
                root._applyPpd(mode);
            return;
        }
        modeFile.setText(`charger=${root.onCharger}\nbattery=${root.onBattery}\n`);
    }
    // the control panel: the mode for whichever is in use now
    function setCurrent(mode: string): void {
        root.set(root.charging ? "charger" : "battery", mode);
    }
    function cycleCurrent(): void {
        const order = root.modes.map(m => m.value);
        if (order.length === 0) return;
        root.setCurrent(order[(order.indexOf(root.current) + 1) % order.length]);
    }

    FileView {
        id: modeFile
        path: root.path
        watchChanges: true
        printErrors: false
        // in place: the folder is root's, only the file is the wheel group's
        atomicWrites: false
        onFileChanged: reload()
        // not allowed to write (outside the wheel group, a read-only disk): show the modes the file really holds
        onSaveFailed: {
            root.refused = true;
            reload();
        }
        onSaved: root.refused = false
        onLoaded: {
            root.usingPpd = false;
            root.available = true;
            for (const line of text().split("\n")) {
                const [key, value] = line.split("=");
                if (!root._allModes.some(m => m.value === value))
                    continue;
                if (key === "charger")
                    root.onCharger = value;
                else if (key === "battery")
                    root.onBattery = value;
            }
        }
        onLoadFailed: {
            root.available = false;
            if (!Quickshell.env("TACIT_POWER_MODE"))
                ppdProbe.running = true;
        }
    }

    Process {
        id: ppdProbe
        command: ["sh", "-c", "command -v powerprofilesctl >/dev/null 2>&1 && { powerprofilesctl list; echo '@@'; powerprofilesctl get; }"]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.split("@@");
                if (parts.length < 2) return;
                const listText = parts[0];
                const cur = root._fromPpd(parts[1].trim());
                const sup = [];
                if (/\bpower-saver:/.test(listText)) sup.push("saver");
                if (/\bbalanced:/.test(listText)) sup.push("balanced");
                if (/\bperformance:/.test(listText)) sup.push("fastest");
                if (sup.length === 0) return;
                root.ppdSupported = sup;
                root.usingPpd = true;
                root.onCharger = sup.includes(cur) ? cur : sup[sup.length - 1];
                root.onBattery = sup.includes(cur) ? cur : sup[0];
                root.available = true;
                ppdPrefsFile.reload();
            }
        }
    }

    Process {
        id: ppdSetProc
        onExited: code => { root.refused = code !== 0; }
    }

    FileView {
        id: ppdPrefsFile
        path: root.ppdPrefsPath
        printErrors: false
        onLoaded: {
            if (!root.usingPpd) return;
            for (const line of text().split("\n")) {
                const [key, value] = line.split("=");
                if (!root.ppdSupported.includes(value)) continue;
                if (key === "charger") root.onCharger = value;
                else if (key === "battery") root.onBattery = value;
            }
        }
    }
}

pragma Singleton
pragma ComponentBehavior: Bound

import qs
import qs.services
import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Simple polled resource usage service with RAM, Swap, CPU and Disk usage.
 */
Singleton {
    id: root
    property real memoryTotal: 1
    property real memoryFree: 0
    property real memoryUsed: memoryTotal - memoryFree
    property real memoryUsedPercentage: memoryUsed / memoryTotal
    property real swapTotal: 1
    property real swapFree: 0
    property real swapUsed: swapTotal - swapFree
    property real swapUsedPercentage: swapTotal > 0 ? (swapUsed / swapTotal) : 0
    property real cpuUsage: 0
    property var previousCpuStats

    property string maxAvailableMemoryString: kbToGbString(ResourceUsage.memoryTotal)
    property string maxAvailableSwapString: kbToGbString(ResourceUsage.swapTotal)
    property string maxAvailableCpuString: "--"

    readonly property int historyLength: Math.max(1, Math.min(300, Config?.options.resources.historyLength ?? 60))
    readonly property bool paused: GlobalStates.screenLocked || Network.systemSleeping
    property list<real> cpuUsageHistory: []
    property list<real> memoryUsageHistory: []
    property list<real> swapUsageHistory: []

    property real cpuTemp: 0
    // The x86-only labels `sensors` was grepped for (Package id 0/Tctl/Tdie) print nothing on
    // this hardware, so parseFloat("") landed in cpuTemp as NaN. The thermal zones carry the
    // same reading and cost no process per tick. AMD chips show it only through hwmon (k10temp), so that
    // is the fallback.
    property string cpuTempPath: ""

    property real diskTotal: 1
    property real diskUsed: 0
    property real diskFree: 0
    property real diskUsedPercentage: diskTotal > 0 ? diskUsed / diskTotal : 0
    property list<real> diskUsageHistory: []
    property string maxAvailableDiskString: kbToGbString(diskTotal)

    Process {
        id: findCpuThermalZone
        running: true
        command: ["bash", "-c", 'best=""; for z in /sys/class/thermal/thermal_zone*; do t=$(cat "$z/type" 2>/dev/null) || continue; case "$t" in x86_pkg_temp|*cpu*top*) echo "$z/temp"; exit 0 ;; *cpu*) [ -n "$best" ] || best="$z/temp" ;; esac; done; [ -n "$best" ] || for h in /sys/class/hwmon/hwmon*; do case "$(cat "$h/name" 2>/dev/null)" in k10temp|coretemp|zenpower) best="$h/temp1_input"; break ;; esac; done; echo "$best"']
        stdout: StdioCollector {
            id: thermalZoneCollector
            onStreamFinished: {
                root.cpuTempPath = thermalZoneCollector.text.trim()
            }
        }
    }

    FileView { id: fileCpuTemp; path: root.cpuTempPath }

    function refreshCpuTemp() {
        if (root.cpuTempPath.length === 0) return
        fileCpuTemp.reload()
        const milliC = parseFloat(fileCpuTemp.text())
        if (!isNaN(milliC)) root.cpuTemp = milliC / 1000
    }

    Process {
        id: diskProc
        command: ["df", "-k", "--output=size,used,avail", "/"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n")
                if (lines.length < 2) return
                const parts = lines[1].trim().split(/\s+/).map(Number)
                if (parts.length >= 3 && !isNaN(parts[0])) {
                    root.diskTotal = parts[0]
                    root.diskUsed  = parts[1]
                    root.diskFree  = parts[2]
                }
            }
        }
    }

    Timer {
        id: diskTimer
        // Disk usage does not move on a three-second scale, and pauses while locked or asleep.
        interval: 60000
        running: !root.paused
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!diskProc.running)
                diskProc.running = true
        }
    }

    function kbToGbString(kb) {
        return (kb / (1024 * 1024)).toFixed(1) + " GB"
    }

    function appendBounded(history, value) {
        const cap = Math.max(1, Math.min(300, root.historyLength))
        const next = [...history, value]
        if (next.length > cap)
            next.splice(0, next.length - cap)
        return next
    }

    function updateMemoryUsageHistory() {
        memoryUsageHistory = appendBounded(memoryUsageHistory, memoryUsedPercentage)
    }
    function updateSwapUsageHistory() {
        swapUsageHistory = appendBounded(swapUsageHistory, swapUsedPercentage)
    }
    function updateCpuUsageHistory() {
        cpuUsageHistory = appendBounded(cpuUsageHistory, cpuUsage)
    }
    function updateDiskUsageHistory() {
        diskUsageHistory = appendBounded(diskUsageHistory, diskUsedPercentage)
    }
    function updateHistories() {
        updateMemoryUsageHistory()
        updateSwapUsageHistory()
        updateCpuUsageHistory()
        updateDiskUsageHistory()
    }

    onPausedChanged: {
        if (root.paused) {
            previousCpuStats = null
        } else if (!diskProc.running) {
            diskProc.running = true
        }
    }

    Timer {
        id: resourceTimer
        // ms. At 1 this reloaded and regex-parsed /proc/meminfo and /proc/stat a thousand
        // times a second: 12% CPU at idle and the shell's memory climbing ~40 MB a minute.
        // Paused while locked or asleep so idle memory and wakeups stay flat.
        interval: Math.max(1000, Config.options?.resources?.updateInterval ?? 3000)
        running: !root.paused
        repeat: true
        onTriggered: {
            fileMeminfo.reload()
            fileStat.reload()

            const textMeminfo = fileMeminfo.text()
            memoryTotal = Number(textMeminfo.match(/MemTotal: *(\d+)/)?.[1] ?? 1)
            memoryFree  = Number(textMeminfo.match(/MemAvailable: *(\d+)/)?.[1] ?? 0)
            swapTotal   = Number(textMeminfo.match(/SwapTotal: *(\d+)/)?.[1] ?? 1)
            swapFree    = Number(textMeminfo.match(/SwapFree: *(\d+)/)?.[1] ?? 0)

            const textStat = fileStat.text()
            const cpuLine  = textStat.match(/^cpu\s+([\d\s]+)/)
            if (cpuLine) {
                const stats = cpuLine[1].trim().split(/\s+/).map(Number)
                if (stats.length >= 5) {
                    const total = stats.reduce((a, b) => a + b, 0)
                    const idle  = stats[3] + stats[4]
                    if (previousCpuStats) {
                        const totalDiff = total - previousCpuStats.total
                        const idleDiff  = idle  - previousCpuStats.idle
                        cpuUsage = totalDiff > 0 ? Math.max(0, Math.min(1, 1 - idleDiff / totalDiff)) : 0
                    }
                    previousCpuStats = { total, idle }
                }
            }

            root.refreshCpuTemp()
            root.updateHistories()
            interval = Math.max(1000, Config.options?.resources?.updateInterval ?? 3000)
        }
    }

    FileView { id: fileMeminfo; path: "/proc/meminfo" }
    FileView { id: fileStat;    path: "/proc/stat" }
    FileView {
        id: fileCpuMaxFreq
        path: "/sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq"
        printErrors: false
        onLoaded: {
            const khz = parseFloat(fileCpuMaxFreq.text().trim());
            if (isFinite(khz) && khz > 0)
                root.maxAvailableCpuString = (khz / 1000000).toFixed(0) + " GHz";
            else
                findCpuMaxFreqProc.running = true;
        }
        onLoadFailed: findCpuMaxFreqProc.running = true
    }

    Process {
        id: findCpuMaxFreqProc
        environment: ({ LANG: "C", LC_ALL: "C" })
        command: ["bash", "-c", "lscpu | awk -F': *' '/CPU max MHz/{print $2; exit}'"]
        running: false
        stdout: StdioCollector {
            id: outputCollector
            onStreamFinished: {
                const mhz = parseFloat(outputCollector.text);
                if (isFinite(mhz) && mhz > 0)
                    root.maxAvailableCpuString = (mhz / 1000).toFixed(0) + " GHz"
            }
        }
    }
}

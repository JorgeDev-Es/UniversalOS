pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property string distroName: "Unknown"
    property string distroId: "unknown"
    property string distroIcon: ""
    property string username: Quickshell.env("USER") || "user"
    property string hostname: ""
    property string homeUrl: ""
    property string documentationUrl: ""
    property string supportUrl: ""
    property string bugReportUrl: ""
    property string privacyPolicyUrl: ""
    property string logo: ""
    property string desktopEnvironment: (Quickshell.env("XDG_CURRENT_DESKTOP") || "").trim()
    property string windowingSystem: (Quickshell.env("WAYLAND_DISPLAY") || "").trim().length > 0 ? "Wayland" : "X11"
    property string cpu: ""
    property string gpu: ""
    property string memory: ""
    property string disk: ""
    property string shell: {
        const s = (Quickshell.env("SHELL") || "").trim();
        return s.length > 0 ? s.split("/").pop() : "";
    }
    property string packages: ""
    property string installAge: ""
    property string kernelVersion: ""

    function refresh() {
        fileKernel.reload();
        systemProbe.running = false;
        systemProbe.running = true;
    }

    function refreshHostname() {
        fileHostname.reload()
    }

    property string _osReleaseText: ""
    property string _tacitReleaseText: ""

    function _parseReleaseFiles() {
        const textOsRelease = root._osReleaseText;
        if (!textOsRelease && !root._tacitReleaseText)
            return;

        const prettyNameMatch = textOsRelease.match(/^PRETTY_NAME="(.+?)"/m);
        const nameMatch = textOsRelease.match(/^NAME="(.+?)"/m);
        // Tacit's own name where the tacit package says it (Settings' About said "Arch Linux"); the distro id
        // below stays os-release's, which the package tools go by
        const tacitMatch = root._tacitReleaseText.match(/^PRETTY_NAME="(.+?)"/m);
        distroName = tacitMatch ? tacitMatch[1] : prettyNameMatch ? prettyNameMatch[1] : (nameMatch ? nameMatch[1].replace(/Linux/i, "").trim() : "Unknown");

        const idMatch = textOsRelease.match(/^ID="?(.+?)"?$/m);
        distroId = idMatch ? idMatch[1] : "unknown";

        const homeUrlMatch = textOsRelease.match(/^HOME_URL="(.+?)"/m);
        homeUrl = homeUrlMatch ? homeUrlMatch[1] : "";
        const documentationUrlMatch = textOsRelease.match(/^DOCUMENTATION_URL="(.+?)"/m);
        documentationUrl = documentationUrlMatch ? documentationUrlMatch[1] : "";
        const supportUrlMatch = textOsRelease.match(/^SUPPORT_URL="(.+?)"/m);
        supportUrl = supportUrlMatch ? supportUrlMatch[1] : "";
        const bugReportUrlMatch = textOsRelease.match(/^BUG_REPORT_URL="(.+?)"/m);
        bugReportUrl = bugReportUrlMatch ? bugReportUrlMatch[1] : "";
        const privacyPolicyUrlMatch = textOsRelease.match(/^PRIVACY_POLICY_URL="(.+?)"/m);
        privacyPolicyUrl = privacyPolicyUrlMatch ? privacyPolicyUrlMatch[1] : "";
        const logoFieldMatch = textOsRelease.match(/^LOGO="?(.+?)"?$/m);
        logo = logoFieldMatch ? logoFieldMatch[1] : "";

        switch (distroId) {
            case "artix":
            case "arch":        distroIcon = "arch-symbolic"; break;
            case "endeavouros": distroIcon = "endeavouros-symbolic"; break;
            case "cachyos":     distroIcon = "cachyos-symbolic"; break;
            case "nixos":       distroIcon = "nixos-symbolic"; break;
            case "fedora":      distroIcon = "fedora-symbolic"; break;
            case "linuxmint":
            case "ubuntu":
            case "zorin":
            case "popos":       distroIcon = "ubuntu-symbolic"; break;
            case "debian":
            case "raspbian":
            case "kali":        distroIcon = "debian-symbolic"; break;
            case "funtoo":
            case "gentoo":      distroIcon = "gentoo-symbolic"; break;
            default:            distroIcon = "arch-symbolic"; break;
        }
        if (textOsRelease.toLowerCase().includes("nyarch"))
            distroIcon = "nyarch-symbolic";

        if (logo.trim().length === 0)
            logo = distroIcon;
    }

    Timer {
        interval: 1
        running: true
        repeat: false
        onTriggered: {
            if (!Quickshell.env("USER"))
                getUsername.running = true;
            fileHostname.reload();
            fileOsRelease.reload();
            fileTacitRelease.reload();
        }
    }

    Process {
        id: getUsername
        command: ["whoami"]
        stdout: SplitParser { onRead: data => root.username = data.trim() }
    }

    FileView {
        id: fileHostname
        path: "/etc/hostname"
        printErrors: false
        onLoaded: root.hostname = text().trim()
    }

    FileView {
        id: fileOsRelease
        path: "/etc/os-release"
        printErrors: false
        onLoaded: {
            root._osReleaseText = text();
            root._parseReleaseFiles();
        }
    }
    FileView {
        id: fileTacitRelease
        path: "/usr/share/tacit/release"   // the tacit package's; none on a machine without it
        printErrors: false
        onLoaded: {
            root._tacitReleaseText = text();
            root._parseReleaseFiles();
        }
    }

    FileView {
        id: fileKernel
        path: "/proc/sys/kernel/osrelease"
        printErrors: false
        onLoaded: root.kernelVersion = text().trim()
    }

    // Coalesced hardware/system probe: one shell invocation instead of 8 parallel forks on refresh().
    Process {
        id: systemProbe
        running: false
        environment: ({ LANG: "C", LC_ALL: "C" })
        command: ["bash", "-c", `
            # ARM kernels put no "model name" in /proc/cpuinfo; lscpu names the vendor and core there.
            cpu=$(grep -m1 'model name' /proc/cpuinfo 2>/dev/null | cut -d':' -f2- | sed 's/^ //; s/Intel(R)/Intel®/; s/Core(TM)/Core™/; s/CPU //; s/  */ /g; s/ @ */ @/')
            [ -z "$cpu" ] && cpu=$(lscpu 2>/dev/null | awk -F': *' '/^Vendor ID/ {v=$2} /^Model name/ && !m {m=$2} END {print v, m}' | sed 's/^ *//')
            printf 'CPU=%s\\n' "$cpu"

            gpu=$(glxinfo 2>/dev/null | sed -n 's/.*OpenGL renderer string: *//p' | head -1)
            [ -z "$gpu" ] && gpu=$(glxinfo -B 2>/dev/null | sed -n 's/^ *Device: *//p' | head -1 | sed 's/ (0x[0-9a-f]*)$//')
            [ -z "$gpu" ] && gpu=$(lspci 2>/dev/null | grep -iE 'vga|3d|display' | head -1 | sed -E 's/.*: //; s/\\(rev [0-9a-f]+\\)//; s/Advanced Micro Devices, Inc\\. \\[AMD\\/ATI\\]//; s/NVIDIA Corporation//; s/Intel Corporation//; s/.*\\[([^]]+)\\]$/\\1/; s/^ *//; s/ *$//')
            [ -z "$gpu" ] && gpu=$(sed -n 's/^DRIVER=//p' /sys/class/drm/card*/device/uevent 2>/dev/null | head -1)
            gpu=$(printf '%s' "$gpu" | sed 's/^Mesa //; s/Intel(R)/Intel®/')
            printf 'GPU=%s\\n' "$gpu"

            printf 'MEM=%s\\n' "$(free -h 2>/dev/null | awk '/^Mem:/ {print $3 " / " $2}')"
            printf 'DISK=%s\\n' "$(df -h / 2>/dev/null | awk 'NR==2 {print $3 " / " $2}')"

            pacman_count=$(pacman -Q 2>/dev/null | wc -l)
            flatpak_count=0
            command -v flatpak >/dev/null 2>&1 && flatpak_count=$(flatpak list 2>/dev/null | wc -l || echo 0)
            if [ "$flatpak_count" -gt 0 ]; then
                printf 'PKGS=%s pacman, %s fp\\n' "$pacman_count" "$flatpak_count"
            else
                printf 'PKGS=%s pacman\\n' "$pacman_count"
            fi

            install_sec=$(stat -c %W / 2>/dev/null || echo 0)
            [ "$install_sec" -le 0 ] 2>/dev/null && install_sec=$(stat -c %Y / 2>/dev/null || echo 0)
            now_sec=$(date +%s)
            days=$(( (now_sec - install_sec) / 86400 ))
            printf 'AGE=%s days\\n' "$days"
        `]
        stdout: StdioCollector {
            onStreamFinished: {
                for (const line of text.split("\n")) {
                    const eq = line.indexOf("=");
                    if (eq < 0) continue;
                    const k = line.slice(0, eq);
                    const v = line.slice(eq + 1).trim();
                    if (k === "CPU") root.cpu = v;
                    else if (k === "GPU") root.gpu = v;
                    else if (k === "MEM") root.memory = v;
                    else if (k === "DISK") root.disk = v;
                    else if (k === "PKGS") root.packages = v;
                    else if (k === "AGE") root.installAge = v;
                }
            }
        }
    }
}
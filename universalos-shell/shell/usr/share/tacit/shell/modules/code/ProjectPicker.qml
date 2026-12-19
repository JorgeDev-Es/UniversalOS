import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.primitives
import qs.modules.common.functions
import qs.modules.common.primitives as Praxis
import qs.modules.stratum as S

/**
 * Stratum Project Picker: recent projects first, then every git repository under $HOME.
 * Type to filter, or start with / or ~ to navigate any folder path (Tab completes).
 */
Item {
    id: picker

    property var recents: []
    property var found: []
    property var gone: ({})
    readonly property bool pathMode: filter.text.startsWith("/") || filter.text.startsWith("~")
    property var pathHits: []
    function expand(t) { return t === "~" || t.startsWith("~/") ? Quickshell.env("HOME") + t.substring(1) : t; }
    readonly property var all: {
        if (picker.pathMode) return picker.pathHits;
        const seen = {}, out = [];
        for (const p of picker.recents.concat(picker.found)) if (p.length && !seen[p] && !picker.gone[p]) { seen[p] = true; out.push(p); }
        const q = filter.text.toLowerCase();
        return q.length ? out.filter(p => p.toLowerCase().includes(q)) : out;
    }
    signal chosen(string dir)
    property bool canGoBack: false
    signal back()

    function refresh() { if (!scan.running) scan.running = true; if (!here.running) here.running = true; }
    function clearFilter() { filter.text = ""; picker.pathHits = []; list.currentIndex = 0; }
    function pick(dir) { const target = dir; picker.clearFilter(); picker.chosen(target); }
    function focusFilter() { filter.forceActiveFocus(); }
    function typeFilter(t) { filter.text = t; }
    onVisibleChanged: {
        if (picker.visible) { picker.focusFilter(); picker.refresh(); }
        else picker.clearFilter();
    }
    function home(p) { const h = Quickshell.env("HOME"); return p === h || p.startsWith(h + "/") ? "~" + p.substring(h.length) : p; }

    Timer { id: pathLater; interval: 60; onTriggered: picker.listPath() }
    function listPath() {
        const t = picker.expand(filter.text);
        const cut = t.lastIndexOf("/");
        const parent = cut <= 0 ? "/" : t.substring(0, cut);
        pathLs.prefix = t.substring(cut + 1);
        pathLs.parentDir = parent;
        pathLs.typed = t.endsWith("/") && t.length > 1 ? t.substring(0, t.length - 1) : t;
        pathLs.running = false;
        pathLs.command = ["sh", "-c", 'test -d "$2" && echo "$2"; find "$1" -mindepth 1 -maxdepth 1 -type d -printf "%f\\n" 2>/dev/null | sort',
                          "sh", parent, pathLs.typed];
        pathLs.running = true;
    }
    Process {
        id: pathLs
        property string prefix: ""
        property string parentDir: ""
        property string typed: ""
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = this.text.split("\n").filter(l => l.length);
                const self = lines.length && lines[0] === pathLs.typed ? [pathLs.typed] : [];
                const pre = pathLs.prefix.toLowerCase();
                const base = pathLs.parentDir === "/" ? "" : pathLs.parentDir;
                const kids = lines.slice(self.length)
                    .filter(n => n.toLowerCase().startsWith(pre) && (pre.startsWith(".") || !n.startsWith(".")))
                    .map(n => base + "/" + n)
                    .filter(f => f !== pathLs.typed);
                picker.pathHits = self.concat(kids).slice(0, 200);
            }
        }
    }

    Process {
        id: here
        command: ["sh", "-c", 'for d in "$@"; do [ -d "$d" ] || echo "$d"; done', "sh"].concat(picker.recents)
        stdout: StdioCollector {
            onStreamFinished: {
                const g = {};
                for (const l of this.text.split("\n")) if (l.length) g[l] = true;
                picker.gone = g;
            }
        }
    }

    Process {
        id: scan
        command: ["fd", "--hidden", "--no-ignore", "--max-depth", "6", "^\\.git$", Quickshell.env("HOME"),
            "--exclude", ".cache", "--exclude", ".local", "--exclude", "node_modules", "--exclude", ".gradle",
            "--exclude", ".npm", "--exclude", ".cargo", "--exclude", ".var", "--exclude", "build", "--exclude", "target",
            "--exclude", "cache", "--exclude", "__pycache__", "--exclude", ".pub-cache",
            "--exclude", "vendor_imports", "--exclude", ".codex", "--exclude", ".grok", "--exclude", ".claude", "--exclude", ".gemini"]
        stdout: StdioCollector {
            onStreamFinished: picker.found = this.text.split("\n").filter(l => l.length)
                .map(l => l.replace(/\/\.git\/?$/, "")).sort()
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(Qt.color(S.DS.baseCool).r, Qt.color(S.DS.baseCool).g, Qt.color(S.DS.baseCool).b, picker.canGoBack ? 0.72 : 0.0)
        MouseArea { anchors.fill: parent; enabled: picker.canGoBack; onClicked: { filter.text = ""; picker.back(); } }
    }

    Item {
        anchors.centerIn: parent
        width: Math.min(580, parent.width - 48)
        height: pickerCol.implicitHeight + 40

        S.MaterialSurface {
            anchors.fill: parent
            visible: picker.canGoBack
            radius: S.DS.rGroup + 2
            role: 3
            fillColor: S.DS.bgElevated
            edgeColor: "transparent"
            shadowStrength: 0.45
        }

        Column {
            id: pickerCol
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 20; rightMargin: 20 }
            spacing: 16

            Column {
                width: parent.width
                spacing: 6

                Row {
                    visible: !picker.canGoBack
                    spacing: 8
                    S.TGlyph {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "code"
                        size: 18
                        ink: "accent"
                    }
                    S.TText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Graphis"
                        role: "meta"
                        size: 14
                        wght: 540
                        ink: "sec"
                    }
                }

                S.TText {
                    width: parent.width
                    text: picker.canGoBack ? "Switch project" : "Open a project"
                    role: "display"
                    size: picker.canGoBack ? 22 : 28
                    wght: picker.canGoBack ? 560 : 400
                    ink: "main"
                }

                S.TText {
                    visible: !picker.canGoBack
                    width: parent.width
                    text: "Pick a repository below, or type any folder path starting with ~ or /."
                    role: "meta"
                    size: 13
                    wght: 420
                    ink: "meta"
                }
            }

            Item {
                width: parent.width
                height: 42
                Rectangle {
                    anchors.fill: parent
                    radius: S.DS.rControl + 2
                    color: filter.activeFocus ? S.DS.washSubtle : S.DS.washWell
                    Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                }
                S.TFocusRing {
                    shown: filter.activeFocus
                    corner: S.DS.rControl + 2
                }
                S.TGlyph {
                    id: searchGlyph
                    anchors.left: parent.left; anchors.leftMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    text: "search"; size: 18; ink: filter.activeFocus ? "sec" : "meta"
                }
                TextInput {
                    id: filter
                    renderType: Text.NativeRendering
                    font.hintingPreference: Font.PreferNoHinting
                    anchors.left: searchGlyph.right; anchors.leftMargin: 8
                    anchors.right: parent.right; anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    font.family: S.DS.fontMain
                    font.pixelSize: 15
                    color: S.DS.inkMain
                    selectionColor: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.28)
                    focus: true
                    Keys.onDownPressed: list.incrementCurrentIndex()
                    Keys.onUpPressed: list.decrementCurrentIndex()
                    Keys.onReturnPressed: if (picker.all[list.currentIndex]) picker.pick(picker.all[list.currentIndex])
                    Keys.onEnterPressed: if (picker.all[list.currentIndex]) picker.pick(picker.all[list.currentIndex])
                    Keys.onEscapePressed: if (picker.canGoBack) { filter.text = ""; picker.back(); }
                    Keys.onTabPressed: event => {
                        const hit = picker.all[list.currentIndex];
                        if (picker.pathMode && hit) filter.text = picker.home(hit) + "/";
                        event.accepted = true;
                    }
                    onTextChanged: { list.currentIndex = 0; if (/^[\/~]/.test(text)) pathLater.restart(); else picker.pathHits = []; }
                    S.TText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: filter.text.length === 0
                        text: "Search projects or enter ~/path"
                        role: "meta"; size: 14; ink: "faint"
                    }
                }
            }

            Row {
                visible: !picker.canGoBack
                width: parent.width
                spacing: 8

                S.TButton {
                    text: "Browse home"
                    icon: "folder_open"
                    variant: "subtle"
                    compact: true
                    onClicked: {
                        filter.text = "~/";
                        filter.forceActiveFocus();
                        filter.cursorPosition = filter.text.length;
                    }
                }
                S.TButton {
                    text: "Browse root"
                    icon: "hard_drive"
                    variant: "subtle"
                    compact: true
                    onClicked: {
                        filter.text = "/";
                        filter.forceActiveFocus();
                        filter.cursorPosition = filter.text.length;
                    }
                }
                Item {
                    width: Math.max(0, parent.width - 260)
                    height: 1
                }
            }

            S.TText {
                visible: picker.all.length > 0
                text: picker.pathMode ? "Folders" : "Recent projects"
                role: "meta"
                size: 13
                wght: 500
                ink: "meta"
            }

            ListView {
                id: list
                width: parent.width
                height: Math.min(contentHeight, 348)
                clip: true
                spacing: 2
                model: picker.all
                highlightMoveDuration: 0
                Praxis.FastWheel { view: list; ease: true }
                delegate: Item {
                    id: row
                    required property string modelData
                    required property int index
                    readonly property bool sel: list.currentIndex === row.index
                    width: ListView.view.width
                    height: 48
                    Rectangle {
                        anchors.fill: parent
                        radius: S.DS.rControl
                        color: row.sel ? S.DS.washActive : (ma.containsMouse ? S.DS.washSubtle : "transparent")
                        Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                    }
                    S.TGlyph {
                        id: g
                        anchors.left: parent.left; anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: "folder"; filled: true; size: 20
                        ink: row.sel ? "accent" : "sec"
                    }
                    Column {
                        anchors.left: g.right; anchors.leftMargin: 12
                        anchors.right: parent.right; anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 1
                        S.TText {
                            width: parent.width; elide: Text.ElideRight
                            text: row.modelData.split("/").pop()
                            role: "row"; size: 14; wght: row.sel ? 560 : 480; ink: "main"
                        }
                        S.TText {
                            width: parent.width; elide: Text.ElideMiddle
                            text: picker.home(row.modelData)
                            role: "meta"; size: 13; ink: row.sel ? "sec" : "meta"
                        }
                    }
                    MouseArea {
                        id: ma
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: picker.pick(row.modelData)
                    }
                }
            }

            S.TText {
                visible: picker.all.length === 0
                text: picker.pathMode ? "No folder by that name." : scan.running ? "Looking for repositories…" : "No repositories found yet — browse home or enter a path above."
                role: "meta"; size: 13; ink: "meta"
            }

            S.TText {
                visible: !picker.canGoBack
                width: parent.width
                text: "↑↓ move  ·  ↵ open  ·  Tab complete path"
                role: "meta"
                size: 13
                ink: "faint"
            }
        }
    }
}

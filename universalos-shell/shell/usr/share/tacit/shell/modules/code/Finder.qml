import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.primitives
import qs.modules.common.functions
import qs.modules.common.primitives as Praxis
import qs.modules.stratum as S

/**
 * Dual-mode Stratum Command Palette:
 * Ctrl+P opens Files mode, Ctrl+Shift+F opens Search text mode,
 * with a crisp top segmented toggle to switch seamlessly without losing the typed query.
 */
Item {
    id: finder

    property var project
    property string mode: "files"        // "files" | "search"
    property real leftOffset: 0          // rail width so palette centers inside active editor pane
    property var glyphFor: name => "draft"
    property bool typing: false
    property var typed: ({})
    property var results: []             // files: [{ rel, score }]  search: [{ rel, line, text }]
    readonly property bool shown: visible
    signal chosen(string rel, int line)
    signal closed()

    visible: false

    function stop() { debounce.stop(); rg.running = false; gg.running = false; }
    function open(m) {
        finder.stop();
        finder.mode = m;
        query.text = "";
        finder.results = m === "files" ? finder.matchFiles("") : [];
        list.currentIndex = 0;
        finder.visible = true;
        query.forceActiveFocus();
    }
    function setMode(m) {
        if (finder.mode === m) return;
        finder.stop();
        finder.mode = m;
        list.currentIndex = 0;
        if (m === "files") finder.results = finder.matchFiles(query.text);
        else { finder.results = []; finder.runSearch(); }
        query.forceActiveFocus();
    }
    function searchFor(q) { finder.open("search"); query.text = q; }
    function close() { finder.visible = false; finder.stop(); finder.closed(); }
    function choose(i) {
        const r = finder.results[i];
        if (!r) return;
        finder.stop();
        finder.visible = false;
        finder.chosen(r.rel, r.line || 0);
    }

    function score(path, q) {
        const p = path.toLowerCase(), name = p.substring(p.lastIndexOf("/") + 1);
        let i = 0, s = 0, run = 0, last = -2;
        for (const ch of q) {
            const at = p.indexOf(ch, i);
            if (at < 0) return -1;
            run = at === last + 1 ? run + 1 : 0;
            s += 1 + run * 2;
            if (at === 0 || "/._-".includes(p.charAt(at - 1))) s += 3;
            last = at; i = at + 1;
        }
        if (name.includes(q)) s += 10 + (name.startsWith(q) ? 10 : 0);
        return s - path.length * 0.01;
    }
    function matchFiles(q) {
        const files = finder.project ? finder.project.files.concat(finder.project.extraFiles) : [];
        q = q.toLowerCase().replace(/\s+/g, "");
        if (!q.length) return files.slice(0, 200).map(f => ({ rel: f, score: 0 }));
        const out = [];
        for (const f of files) { const sc = finder.score(f, q); if (sc >= 0) out.push({ rel: f, score: sc }); }
        out.sort((a, b) => b.score - a.score);
        return out.slice(0, 200);
    }

    property var _plain: []
    property var _hidden: ({})
    property var rgInfo: ({})
    readonly property bool searching: rg.running || gg.running
    property var _before: []
    function runSearch() {
        rg.running = false; gg.running = false;
        const q = query.text;
        if (q.length < 2) { finder.results = []; return; }
        const ch = finder.project.changes, changed = Object.keys(ch).filter(f => finder.typing && ch[f] !== "D" && !finder.typed[f]);
        finder._plain = []; finder._before = [];
        finder._hidden = {};
        for (const f of changed) finder._hidden[f] = true;
        rg.command = ["rg", "--line-number", "--no-heading", "--color", "never", "--smart-case", "--fixed-strings",
            "--max-count", "20", "--max-columns", "200", "--", q, finder.project.root];
        rg.running = true;
        const modified = changed.filter(f => ch[f] === "M");
        if (modified.length) {
            gg.command = ["git", "-C", finder.project.root, "grep", "--line-number", "-I", "--fixed-strings",
                /[A-Z]/.test(q) ? "--no-ignore-case" : "-i", "-e", q, finder.project.base, "--"].concat(modified);
            gg.running = true;
        }
    }
    function merge() {
        if (finder.mode !== "search") return;
        finder.results = finder._plain.concat(finder._before).slice(0, 300);
        if (list.currentIndex >= finder.results.length) list.currentIndex = 0;
    }
    function parse(text, prefix) {
        const out = [];
        for (const l of text.split("\n")) {
            if (!l.length) continue;
            let s = l;
            if (prefix.length && s.startsWith(prefix)) s = s.substring(prefix.length);
            const m = /^(.+?):(\d+):(.*)$/.exec(s);
            if (m) out.push({ rel: m[1].replace(/^\.\//, ""), line: parseInt(m[2]), text: m[3].trim() });
        }
        return out;
    }
    Process {
        id: rg
        workingDirectory: finder.project ? finder.project.root : ""
        stdout: StdioCollector {
            onStreamFinished: { finder._plain = finder.parse(this.text, finder.project.root + "/").filter(r => !finder._hidden[r.rel]); finder.merge(); }
        }
        stderr: StdioCollector { id: rgErr }
        onExited: (code, status) => finder.rgInfo = { code: code, err: rgErr.text.substring(0, 300) }
    }
    Process {
        id: gg
        stdout: StdioCollector {
            onStreamFinished: { finder._before = finder.parse(this.text, (finder.project ? finder.project.base : "HEAD") + ":"); finder.merge(); }
        }
    }
    Timer { id: debounce; interval: 180; onTriggered: finder.runSearch() }
    Connections {
        target: finder.project
        function onFilesChanged() {
            if (finder.visible && finder.mode === "files") {
                finder.results = finder.matchFiles(query.text);
                if (list.currentIndex >= finder.results.length) list.currentIndex = 0;
            }
        }
    }

    // Scrim click outside closes
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.42)
        MouseArea { anchors.fill: parent; onClicked: finder.close() }
    }

    Item {
        id: card
        readonly property real paneW: Math.max(320, parent.width - finder.leftOffset)
        x: Math.round(finder.leftOffset + (paneW - width) / 2)
        y: 54
        width: Math.min(620, paneW - 48)
        height: Math.min(topBar.height + field.height + 30 + list.contentHeight + (list.count ? 10 : 0) + (note.visible ? note.height + 10 : 0), parent.height - 108)

        S.MaterialSurface {
            anchors.fill: parent
            radius: S.DS.rGroup
            role: 3
            fillColor: S.DS.bgElevated
            edgeColor: "transparent"
            shadowStrength: 0.45
        }
        MouseArea { anchors.fill: parent }

        RowLayout {
            id: topBar
            anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 12; rightMargin: 12; topMargin: 10 }
            height: 30
            spacing: 8

            S.TSegmented {
                model: ["Files", "Search text"]
                currentIndex: finder.mode === "search" ? 1 : 0
                onActivated: idx => finder.setMode(idx === 1 ? "search" : "files")
            }

            Item { Layout.fillWidth: true }

            S.TText {
                visible: finder.results.length > 0
                text: `${finder.results.length} ${finder.results.length === 1 ? "result" : "results"}`
                role: "meta"; size: 12; tabular: true; ink: "meta"
            }

            S.TButton {
                icon: "close"
                variant: "word"
                compact: true
                tooltip: "Close (Esc)"
                onClicked: finder.close()
            }
        }

        Item {
            id: field
            anchors { left: parent.left; right: parent.right; top: topBar.bottom; leftMargin: 12; rightMargin: 12; topMargin: 8 }
            height: 38
            Rectangle {
                anchors.fill: parent
                radius: S.DS.rControl
                color: query.activeFocus ? S.DS.washSubtle : S.DS.washWell
                Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
            }
            S.TFocusRing {
                shown: query.activeFocus
                corner: S.DS.rControl
            }
            S.TGlyph {
                id: fieldGlyph
                anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                text: finder.mode === "files" ? "search" : "manage_search"
                size: 17
                ink: "meta"
            }
            TextInput {
                id: query
                renderType: Text.NativeRendering
                font.hintingPreference: Font.PreferNoHinting
                anchors { left: fieldGlyph.right; leftMargin: 8; right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                font.family: finder.mode === "search" ? S.DS.fontCode : S.DS.fontMain
                font.pixelSize: 14
                color: S.DS.inkMain
                selectionColor: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.28)
                clip: true
                onTextChanged: {
                    list.currentIndex = 0;
                    if (finder.mode === "files") finder.results = finder.matchFiles(text);
                    else debounce.restart();
                }
                Keys.onDownPressed: list.incrementCurrentIndex()
                Keys.onUpPressed: list.decrementCurrentIndex()
                Keys.onReturnPressed: finder.choose(list.currentIndex)
                Keys.onEnterPressed: finder.choose(list.currentIndex)
                Keys.onEscapePressed: finder.close()
            }
            S.TText {
                anchors { left: fieldGlyph.right; leftMargin: 8; verticalCenter: parent.verticalCenter }
                visible: query.text.length === 0
                text: finder.mode === "files" ? "Go to file by name…" : "Search text across project…"
                role: "meta"; size: 14; ink: "faint"
            }
        }

        S.TText {
            id: note
            anchors { left: parent.left; right: parent.right; top: field.bottom; leftMargin: 16; rightMargin: 16; topMargin: 8 }
            visible: finder.results.length === 0 && query.text.length >= (finder.mode === "files" ? 1 : 2)
            text: finder.searching ? "Searching…"
                : finder.mode === "search" && finder.rgInfo.code > 1 ? (finder.rgInfo.err.split("\n")[0] || "Search failed.")
                : "No matches"
            elide: Text.ElideRight
            role: "meta"; size: 13
            ink: finder.mode === "search" && finder.rgInfo.code > 1 ? "risk" : "meta"
        }

        ListView {
            id: list
            anchors { left: parent.left; right: parent.right; top: note.visible ? note.bottom : field.bottom; bottom: parent.bottom; leftMargin: 8; rightMargin: 8; topMargin: 8; bottomMargin: 8 }
            clip: true
            spacing: 2
            model: finder.results
            highlightMoveDuration: 0
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: StyledScrollBar { policy: ScrollBar.AsNeeded }
            Praxis.FastWheel { view: list; ease: true }
            delegate: Item {
                id: row
                required property var modelData
                required property int index
                readonly property string name: row.modelData.rel.split("/").pop()
                readonly property string dir: row.modelData.rel.includes("/") ? row.modelData.rel.substring(0, row.modelData.rel.lastIndexOf("/")) : ""
                readonly property string status: finder.project ? (finder.project.changes[row.modelData.rel] || "") : ""
                readonly property bool sel: list.currentIndex === row.index
                readonly property color gitColor: row.status === "D" ? S.DS.risk
                    : row.status === "U" ? S.DS.agent
                    : row.status === "M" ? S.DS.accent : S.DS.inkMain
                width: ListView.view.width
                height: finder.mode === "files" ? 36 : 46

                Rectangle {
                    anchors.fill: parent
                    radius: S.DS.rControl
                    color: row.sel ? S.DS.washActive : (ma.containsMouse ? S.DS.washSubtle : "transparent")
                    Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                }

                S.TGlyph {
                    id: g
                    anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                    text: finder.glyphFor(row.name)
                    size: 16
                    ink: row.sel ? "accent" : "meta"
                }

                Column {
                    anchors { left: g.right; leftMargin: 10; right: letter.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    spacing: 1
                    Row {
                        spacing: 8
                        width: parent.width
                        S.TText {
                            id: nameText
                            text: finder.mode === "files" ? row.name : `${row.name}:${row.modelData.line}`
                            role: "row"; size: 13; wght: row.sel ? 560 : 480
                            color: row.status.length > 0 ? row.gitColor : S.DS.inkMain
                        }
                        S.TText {
                            anchors.baseline: nameText.baseline
                            text: row.dir
                            width: Math.max(0, parent.width - nameText.width - 8)
                            elide: Text.ElideMiddle
                            role: "meta"; size: 12; ink: "meta"
                        }
                    }
                    S.TText {
                        visible: finder.mode === "search"
                        width: parent.width
                        text: row.modelData.text || ""
                        elide: Text.ElideRight
                        font.family: S.DS.fontCode
                        role: "meta"; size: 12; ink: "sec"
                    }
                }

                S.TText {
                    id: letter
                    anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    text: row.status
                    role: "meta"; size: 11; wght: 600; tabular: true
                    color: row.gitColor
                }

                MouseArea {
                    id: ma
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: finder.choose(row.index)
                }
            }
        }
    }
}

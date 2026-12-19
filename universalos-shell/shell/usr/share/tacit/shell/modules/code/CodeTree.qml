import QtQuick
import QtQuick.Controls
import qs.modules.common
import qs.modules.common.primitives
import qs.modules.common.functions
import qs.modules.common.primitives as Praxis
import qs.modules.stratum as S

/**
 * Graphis Stratum Code Explorer tree:
 * Plane -1 density (30px rows), calm indentation hierarchy, disclosure chevrons,
 * unified Stratum Git colors (M = sand accent, U = sage agent, D = coral risk),
 * and crisp inline draft/rename input.
 */
ListView {
    id: tree

    property var project
    signal openFile(string rel)
    signal watchFile(string rel)
    signal openElsewhere(string rel)
    signal menuFor(var row, real x, real y)
    signal named(string name)
    signal renamed(string path, string name)
    signal trash(var row)
    property string renaming: ""
    property string editText: ""
    readonly property bool editing: tree.renaming.length > 0 || !!(tree.project && tree.project.draft)
    Binding {
        target: tree.project
        property: "editing"
        value: tree.editing
        when: !!tree.project
    }

    model: project ? project.rows : []
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    keyNavigationEnabled: true
    highlightMoveDuration: 0
    Praxis.FastWheel { view: tree; ease: true }
    ScrollBar.vertical: StyledScrollBar { policy: ScrollBar.AsNeeded }

    readonly property int activeRow: tree.project ? tree.project.activeRow : -1
    onActiveRowChanged: if (tree.activeRow >= 0) Qt.callLater(tree.follow)
    function follow() {
        if (tree.editing || tree.activeRow < 0 || tree.activeRow >= tree.count) return;
        tree.currentIndex = tree.activeRow;
        tree.positionViewAtIndex(tree.activeRow, ListView.Contain);
    }

    function activate(i) {
        const r = tree.model[i];
        if (!r || r.draft || r.status === "D") return;
        if (r.dir) tree.project.toggle(r.path);
        else if (tree.isText(r.name)) tree.openFile(r.path);
        else tree.openElsewhere(r.path);
    }

    function isText(name) {
        const g = tree.glyphFor(name);
        return g !== "image" && g !== "movie" && g !== "music_note" && g !== "picture_as_pdf"
            && g !== "folder_zip" && g !== "description";
    }

    Keys.onReturnPressed: tree.activate(tree.currentIndex)
    Keys.onEnterPressed: tree.activate(tree.currentIndex)
    Keys.onPressed: event => {
        const r = tree.model[tree.currentIndex];
        if (event.key === Qt.Key_F2 && r && !r.draft && r.status !== "D") { tree.renaming = r.path; event.accepted = true; return; }
        if (event.key === Qt.Key_Delete && r && !r.draft && r.status !== "D") { tree.trash(r); event.accepted = true; return; }
        if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))) {
            const item = tree.itemAtIndex(tree.currentIndex);
            if (r && item) { const at = item.mapToItem(tree, 40, item.height); tree.menuFor(r, at.x, at.y); }
            event.accepted = true; return;
        }
        if (event.key === Qt.Key_F && !(event.modifiers & Qt.ControlModifier)) {
            const r = tree.model[tree.currentIndex];
            if (r && !r.dir && r.status !== "D" && tree.isText(r.name)) tree.watchFile(r.path);
            event.accepted = true;
        }
    }

    function glyphFor(name) {
        const ext = name.includes(".") ? name.split(".").pop().toLowerCase() : "";
        if (["png", "jpg", "jpeg", "gif", "webp", "svg", "ico", "avif"].includes(ext)) return "image";
        if (["mp4", "mkv", "webm", "mov"].includes(ext)) return "movie";
        if (["mp3", "flac", "ogg", "wav", "m4a"].includes(ext)) return "music_note";
        if (ext === "pdf") return "picture_as_pdf";
        if (["zip", "tar", "gz", "xz", "zst", "7z"].includes(ext)) return "folder_zip";
        if (["md", "txt", "rst"].includes(ext)) return "article";
        if (["doc", "docx", "odt", "pptx", "xlsx"].includes(ext)) return "description";
        if (["frag", "vert", "glsl", "wgsl", "hlsl", "spv"].includes(ext)) return "deployed_code";
        if (["json", "yaml", "yml", "toml", "ini", "env", "conf", "lock"].includes(ext)) return "tune";
        if (["sh", "bash", "fish", "zsh"].includes(ext)) return "terminal";
        if (["kt", "kts", "swift", "ts", "tsx", "js", "jsx", "mjs", "cjs", "qml", "py", "rs", "go", "c", "h", "cpp", "hpp",
             "java", "lua", "xml", "html", "css", "scss", "sql", "gradle", "zig", "nix", "svelte", "vue"].includes(ext)) return "code";
        return "draft";
    }

    MouseArea {
        z: -1
        width: tree.width
        height: Math.max(tree.height, tree.contentHeight)
        acceptedButtons: Qt.RightButton
        onClicked: mouse => tree.menuFor(null, mouse.x, mouse.y - tree.contentY)
    }

    delegate: Item {
        id: row
        required property var modelData
        required property int index
        readonly property bool isActive: !modelData.dir && !modelData.draft && !!row.view && !!row.view.project && row.view.project.active === modelData.path
        readonly property var view: ListView.view
        readonly property bool editing: !!modelData.draft || (!!row.view && row.view.renaming === modelData.path)
        readonly property color gitColor: modelData.status === "D" ? S.DS.risk
            : modelData.status === "U" ? S.DS.agent
            : modelData.status === "M" ? S.DS.accent : S.DS.inkMeta
        width: ListView.view.width
        property real grow: 1
        height: 30 * row.grow
        opacity: row.grow
        clip: row.grow < 1
        Anim { id: growIn; target: row; property: "grow"; from: 0; to: 1; type: Anim.DefaultSpatial }
        Component.onCompleted: if (tree.project && tree.project.fresh[tree.project.keyOf(row.modelData)]) { row.grow = 0; growIn.start(); }

        // Active / hover borderless Stratum pill
        Rectangle {
            anchors { fill: parent; leftMargin: 8; rightMargin: 8; topMargin: 1; bottomMargin: 1 }
            radius: S.DS.rControl
            color: row.isActive ? S.DS.washActive : (area.containsMouse ? S.DS.washSubtle : "transparent")
            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
        }

        // Sand active tick inset cleanly inside the active pill
        Rectangle {
            visible: row.isActive
            x: 11
            width: 2.5
            height: 14
            radius: 1.25
            anchors.verticalCenter: parent.verticalCenter
            color: S.DS.accent
        }

        // Keyboard focus ring
        S.TFocusRing {
            anchors { fill: parent; leftMargin: 8; rightMargin: 8; topMargin: 1; bottomMargin: 1 }
            shown: !!row.view && row.view.activeFocus && row.view.currentIndex === row.index && !row.isActive
            corner: S.DS.rControl
        }

        // Folder disclosure chevron
        S.TGlyph {
            id: chev
            visible: row.modelData.dir
            x: 14 + row.modelData.depth * 14
            anchors.verticalCenter: parent.verticalCenter
            text: row.modelData.open ? "keyboard_arrow_down" : "keyboard_arrow_right"
            size: 14
            ink: row.modelData.ignored ? "faint" : "meta"
        }

        // File / folder glyph
        S.TGlyph {
            id: glyph
            x: (row.modelData.dir ? 30 : 20) + row.modelData.depth * 14
            anchors.verticalCenter: parent.verticalCenter
            text: row.modelData.dir ? (row.modelData.open ? "folder_open" : "folder") : (row.view ? row.view.glyphFor(row.modelData.name) : "draft")
            filled: row.modelData.dir
            size: 15
            ink: row.modelData.ignored ? "faint"
                : row.modelData.dir ? "accent"
                : row.isActive ? "main" : "meta"
        }

        S.TText {
            anchors.left: glyph.right
            anchors.leftMargin: 7
            anchors.right: letter.visible ? letter.left : parent.right
            anchors.rightMargin: letter.visible ? 8 : 16
            anchors.verticalCenter: parent.verticalCenter
            visible: !row.editing
            text: row.modelData.name
            elide: Text.ElideRight
            role: "row"
            size: 13
            wght: row.isActive ? 540 : 440
            color: row.modelData.status === "D" || row.modelData.status === "U" || row.modelData.status === "M" ? row.gitColor
                : row.modelData.ignored ? S.DS.inkFaint
                : (row.isActive || area.containsMouse) ? S.DS.inkMain : S.DS.inkSec
            font.strikeout: row.modelData.status === "D"
        }

        // Inline draft / rename field
        Loader {
            anchors { left: glyph.right; leftMargin: 6; right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
            height: 24
            active: row.editing
            sourceComponent: Rectangle {
                radius: S.DS.rControl
                color: S.DS.washActive
                S.TFocusRing {
                    shown: nameField.activeFocus
                    corner: S.DS.rControl
                }
                TextInput {
                    id: nameField
                    anchors { fill: parent; leftMargin: 6; rightMargin: 6 }
                    verticalAlignment: TextInput.AlignVCenter
                    renderType: Text.NativeRendering
                    font.hintingPreference: Font.PreferNoHinting
                    font.pixelSize: 13
                    font.family: S.DS.fontMain
                    color: S.DS.inkMain
                    selectionColor: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.28)
                    clip: true
                    property bool done: false
                    property bool had: false
                    Component.onCompleted: {
                        if (tree.editText.length) text = tree.editText;
                        else if (!row.modelData.draft) {
                            text = row.modelData.name.split("/").pop();
                            const dot = text.lastIndexOf(".");
                            select(0, row.modelData.dir || dot <= 0 ? text.length : dot);
                        }
                        Qt.callLater(() => { if (!nameField.done) nameField.forceActiveFocus(); });
                    }
                    onTextChanged: if (row.view) row.view.editText = text
                    function finish(keep) {
                        if (done) return;
                        done = true;
                        tree.editText = "";
                        if (row.modelData.draft) { if (keep && text.trim().length) tree.named(text.trim()); else tree.project.endDraft(); }
                        else { const path = row.modelData.path; tree.renaming = "";
                            if (keep && text.trim().length && text.trim() !== path.split("/").pop()) tree.renamed(path, text.trim()); }
                        tree.forceActiveFocus();
                    }
                    Keys.onReturnPressed: finish(true)
                    Keys.onEnterPressed: finish(true)
                    Keys.onEscapePressed: finish(false)
                    onActiveFocusChanged: { if (activeFocus) had = true; else if (had) finish(false); }
                    S.TText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: nameField.text.length === 0
                        text: row.modelData.dir ? "Folder name" : "File name"
                        role: "meta"; size: 13; ink: "faint"
                    }
                }
            }
        }

        // Git status badge (M = sand, U = sage, D = coral)
        S.TText {
            id: letter
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            visible: !row.editing && !row.modelData.dir && row.modelData.status.length > 0
            text: row.modelData.status
            role: "meta"
            size: 11
            wght: 600
            tabular: true
            color: row.gitColor
        }

        // Subtle dot on modified folders
        Rectangle {
            visible: !row.editing && row.modelData.dir && row.modelData.status === "M"
            anchors.right: parent.right
            anchors.rightMargin: 18
            anchors.verticalCenter: parent.verticalCenter
            width: 5; height: 5; radius: 2.5
            color: S.DS.accent
        }

        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            enabled: !row.editing
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mouse => {
                tree.currentIndex = row.index;
                if (mouse.button === Qt.RightButton) { const at = mapToItem(tree, mouse.x, mouse.y); tree.menuFor(row.modelData, at.x, at.y); }
                else tree.activate(row.index);
            }
        }
    }
}

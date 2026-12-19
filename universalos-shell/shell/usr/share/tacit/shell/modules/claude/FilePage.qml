import QtQuick
import Quickshell
import qs.modules.stratum as S

/**
 * A file on the trail, with the panel widened for it: its name and folder, how much changed, then each
 * edit to it as its whole diff, marked with the agent and step that made it (a mark goes to that step).
 * The edits are those of the agents whose steps the panel has read, the one you came from first.
 * Open the file shows it in Files.
 */
PanelPage {
    id: fp
    bodyHeight: col.implicitHeight
    readonly property var p: fp.pane
    readonly property string path: fp.entry.id ?? ""
    readonly property string home: Quickshell.env("HOME") ?? ""
    readonly property string dirName: fp.path.split("/").slice(0, -1).join("/")
    readonly property string from: fp.entry.f.from ?? ""

    // every read edit to this file: { agent, name, i, item, add, del }.
    // Memoized by signature so unrelated agent step arrivals never tear down and rebuild open diffs.
    property var edits: []
    property string _editsSig: ""
    function refreshEdits() {
        const out = [];
        const steps = fp.p ? fp.p.stepsBy : ({});
        const ids = Object.keys(steps).sort((x, y) => (y === fp.from) - (x === fp.from));
        const sigParts = [];
        for (const id of ids) {
            const a = fp.p.findAgent(fp.p.info, id);
            let i = -1;
            for (const it of steps[id]?.items ?? []) {
                if (it.kind !== "tool") continue;
                i++;
                const f = (it.files ?? []).find(x => x.path === fp.path);
                if (!f) continue;
                out.push({ agent: id, name: a?.description || a?.label || "Agent", i: i, item: it, add: f.add ?? 0, del: f.del ?? 0 });
                sigParts.push(`${id}:${i}:${f.add ?? 0}:${f.del ?? 0}`);
            }
        }
        const sig = `${fp.path}|${fp.from}|${sigParts.join(",")}`;
        if (sig === fp._editsSig) return;
        fp._editsSig = sig;
        fp.edits = out;
    }
    onPathChanged: fp.refreshEdits()
    onFromChanged: fp.refreshEdits()
    Connections {
        target: fp.p
        ignoreUnknownSignals: true
        function onStepsByChanged() { fp.refreshEdits(); }
        function onInfoChanged() { fp.refreshEdits(); }
    }
    function begin() { fp.refreshEdits(); }
    readonly property int adds: fp.edits.reduce((n, e) => n + e.add, 0)
    readonly property int dels: fp.edits.reduce((n, e) => n + e.del, 0)
    readonly property int agentCount: new Set(fp.edits.map(e => e.agent)).size
    // Mount DiffViews once the SidePanel widen glide lands so the 180ms expansion runs at full 60/120fps.
    readonly property bool readyForDiffs: !(fp.p?.files?.widening ?? false) && Math.abs(fp.x) < 1

    Component {
        id: editDiffC
        DiffView {
            property var editItem: ({})
            property bool editFull: false
            y: 4
            width: parent ? parent.width : 0
            maxHeight: editFull ? 1e6 : 440
            item: editItem
        }
    }

    component Quiet: Item {
        id: q
        property string text: ""
        property string glyph: ""
        signal clicked()
        width: qRow.implicitWidth + 16
        height: 30
        Rectangle {
            anchors.fill: parent
            radius: S.DS.rControl
            color: qArea.pressed ? S.DS.washActive : qArea.containsMouse ? S.DS.washHover : "transparent"
            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
        }
        Row {
            id: qRow
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            S.TGlyph { visible: q.glyph.length > 0; anchors.verticalCenter: parent.verticalCenter; text: q.glyph; size: 16; ink: qArea.containsMouse ? "main" : "sec" }
            S.TText { anchors.verticalCenter: parent.verticalCenter; text: q.text; role: "row"; size: 13; wght: 500; ink: qArea.containsMouse ? "main" : "sec" }
        }
        MouseArea { id: qArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: q.clicked() }
    }

    Column {
        id: col
        width: parent.width
        spacing: 4
        S.TText {
            width: parent.width
            topPadding: 6
            wrapMode: Text.Wrap
            text: fp.path.split("/").pop()
            role: "display"
            size: 22
            wght: 600
            ink: "main"
        }
        S.TText {
            width: parent.width
            elide: Text.ElideMiddle
            text: fp.dirName === fp.home || fp.dirName.startsWith(fp.home + "/") ? "~" + fp.dirName.substring(fp.home.length) : fp.dirName
            role: "meta"
            size: 13
            ink: "meta"
        }
        Row {
            spacing: 6
            S.TText { visible: fp.adds > 0; text: `+${fp.adds}`; role: "meta"; size: 13; tabular: true; ink: "success" }
            S.TText { visible: fp.dels > 0; text: `−${fp.dels}`; role: "meta"; size: 13; tabular: true; ink: "risk" }
            S.TText {
                text: `${fp.adds > 0 || fp.dels > 0 ? "· " : ""}${fp.edits.length} ${fp.edits.length === 1 ? "edit" : "edits"}${fp.agentCount > 1 ? ` by ${fp.agentCount} agents` : ""}`
                role: "meta"
                size: 13
                tabular: true
                ink: "meta"
            }
        }
        Row {
            x: -8
            topPadding: 6
            Quiet { glyph: "description"; text: "Open the file"; onClicked: { if (fp.p.files) fp.p.files.openFile(fp.path, 0, ""); } }
        }
        S.TText {
            visible: fp.edits.length === 0 && (fp.p?.stepsInFlight ?? 0) > 0
            topPadding: 14
            text: "Loading edits…"
            role: "meta"
            size: 13
            ink: "meta"
        }
        Repeater {
            model: fp.edits
            Column {
                id: ed
                required property var modelData
                required property int index
                property bool full: false
                width: col.width
                topPadding: 14
                spacing: 6
                // who made it: goes to that step
                Item {
                    width: parent.width
                    height: 28
                    Rectangle {
                        anchors { fill: parent; leftMargin: -8; rightMargin: -8 }
                        radius: S.DS.rControl
                        color: markArea.pressed ? S.DS.washActive : markArea.containsMouse ? S.DS.washSubtle : "transparent"
                        Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                    }
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8
                        S.TText { textFormat: Text.PlainText; text: ed.modelData.name; role: "row"; size: 14; wght: 500; ink: markArea.containsMouse ? "main" : "sec" }
                        S.TText { text: `step ${ed.modelData.i + 1}`; role: "meta"; size: 13; tabular: true; ink: "faint" }
                    }
                    Row {
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        spacing: 6
                        S.TText { visible: ed.modelData.add > 0; text: `+${ed.modelData.add}`; role: "meta"; size: 13; tabular: true; ink: "success" }
                        S.TText { visible: ed.modelData.del > 0; text: `−${ed.modelData.del}`; role: "meta"; size: 13; tabular: true; ink: "risk" }
                    }
                    MouseArea { id: markArea; anchors { fill: parent; leftMargin: -8; rightMargin: -8 } hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: fp.p.openStep(ed.modelData.agent, ed.modelData.i) }
                }
                Rectangle {
                    id: diffBox
                    readonly property real estHeight: Math.min(440, Math.max(48, Math.max(1, ed.modelData.add + ed.modelData.del) * 24))
                    readonly property bool inViewport: {
                        const top = ed.y;
                        const bot = ed.y + ed.height;
                        const vy = fp.flick.contentY;
                        const vh = fp.flick.height > 0 ? fp.flick.height : 800;
                        return bot >= vy - 120 && top <= vy + vh + 120;
                    }
                    width: parent.width
                    height: (dvLoader.item ? dvLoader.item.implicitHeight : estHeight) + 8
                    radius: S.DS.rCard
                    color: S.DS.washTray
                    clip: true
                    // Viewport-gated async Loader + post-widen mount: offscreen edits stay unloaded until
                    // scrolled near the viewport, and DiffViews incubate off the UI thread after widen lands.
                    Loader {
                        id: dvLoader
                        width: parent.width
                        height: item ? item.implicitHeight + 4 : 0
                        active: fp.readyForDiffs && diffBox.inViewport
                        asynchronous: true
                        sourceComponent: editDiffC
                        onLoaded: {
                            item.editItem = Qt.binding(() => ed.modelData.item);
                            item.editFull = Qt.binding(() => ed.full);
                        }
                    }
                }
                Quiet {
                    visible: dvLoader.item !== null && dvLoader.item.totalRows > 18
                    x: -8
                    glyph: ed.full ? "expand_less" : "expand_more"
                    text: ed.full ? "Collapse diff" : `Show all ${dvLoader.item ? dvLoader.item.totalRows : 0} lines`
                    onClicked: ed.full = !ed.full
                }
            }
        }
    }
}

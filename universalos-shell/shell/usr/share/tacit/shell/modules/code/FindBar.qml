import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.primitives
import qs.modules.stratum as S

/**
 * Floating top-right Stratum Find / Replace / Go-to-line card inside the editor canvas.
 * Never shifts the status bar or jumps the document vertically.
 */
Item {
    id: bar

    property var doc: null
    onDocChanged: {
        if (!bar.doc && bar.visible) bar.close();
        else if (bar.doc && bar.visible) bar.refreshMatches();
    }
    property string mode: "find"          // "find" | "line"
    property bool replacing: false
    property bool caseSensitive: false
    property int matches: 0
    property bool matchesCapped: false
    function refreshMatches() {
        if (!bar.visible || !bar.doc || bar.mode !== "find" || needle.text.length === 0) {
            bar.matches = 0;
            bar.matchesCapped = false;
            return;
        }
        const n = bar.doc.matchCount(needle.text, bar.caseSensitive, 1000);
        bar.matchesCapped = n >= 1000;
        bar.matches = n;
    }
    Timer {
        id: matchDebounce
        interval: 100
        onTriggered: bar.refreshMatches()
    }
    onVisibleChanged: if (bar.visible) bar.refreshMatches(); else { matchDebounce.stop(); bar.matches = 0; bar.matchesCapped = false; }
    onModeChanged: bar.refreshMatches()
    onCaseSensitiveChanged: bar.refreshMatches()
    Connections {
        target: bar.doc
        function onEdited() { if (bar.visible && bar.mode === "find") matchDebounce.restart(); }
    }
    signal closed()

    visible: false
    width: Math.min(420, parent ? parent.width - 32 : 420)
    implicitHeight: cardCol.implicitHeight + 16
    height: implicitHeight

    function open(m, seed) {
        const rep = m === "replace";
        bar.mode = rep ? "find" : m;
        if (rep) bar.replacing = true;
        else if (m === "line") bar.replacing = false;
        const seeded = !!(seed && seed.length && !seed.includes("\n"));
        if (seeded) needle.text = seed;
        bar.visible = true;
        if (rep && seeded) {
            replacement.forceActiveFocus();
            replacement.selectAll();
        } else {
            needle.forceActiveFocus();
            needle.selectAll();
        }
    }
    function close() { bar.visible = false; bar.replacing = false; bar.closed(); }
    function step(back) {
        if (!bar.doc) return;
        if (bar.mode === "line") {
            const n = parseInt(needle.text);
            if (isNaN(n) || n < 1) return;
            bar.doc.goToLine(Math.min(n, bar.doc.lineTotal()));
            bar.close();
            return;
        }
        bar.doc.findNext(needle.text, back, bar.caseSensitive);
    }

    S.MaterialSurface {
        anchors.fill: parent
        radius: S.DS.rGroup
        role: 3
        fillColor: S.DS.bgElevated
        edgeColor: "transparent"
        shadowStrength: 0.35
    }

    ColumnLayout {
        id: cardCol
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 8 }
        spacing: 6

        RowLayout {
            Layout.fillWidth: true
            spacing: 4

            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 30
                Rectangle {
                    anchors.fill: parent
                    radius: S.DS.rControl
                    color: needle.activeFocus ? S.DS.washSubtle : S.DS.washWell
                    Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                }
                S.TFocusRing {
                    shown: needle.activeFocus
                    corner: S.DS.rControl
                }
                S.TGlyph {
                    id: glyph
                    anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                    text: bar.mode === "line" ? "tag" : "search"
                    size: 15
                    ink: "meta"
                }
                TextInput {
                    id: needle
                    renderType: Text.NativeRendering
                    font.hintingPreference: Font.PreferNoHinting
                    anchors { left: glyph.right; leftMargin: 6; right: countLabel.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                    font.family: S.DS.fontCode
                    font.pixelSize: 13
                    color: S.DS.inkMain
                    selectionColor: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.28)
                    clip: true
                    onTextChanged: {
                        if (needle.text.length === 0) { matchDebounce.stop(); bar.matches = 0; bar.matchesCapped = false; }
                        else matchDebounce.restart();
                    }
                    onAccepted: bar.step(false)
                    Keys.onEscapePressed: bar.close()
                    Keys.onPressed: event => {
                        if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && (event.modifiers & Qt.ShiftModifier)) { bar.step(true); event.accepted = true; }
                        else if (event.key === Qt.Key_Tab && bar.replacing) { replacement.forceActiveFocus(); event.accepted = true; }
                    }
                }
                S.TText {
                    anchors { left: glyph.right; leftMargin: 6; verticalCenter: parent.verticalCenter }
                    visible: needle.text.length === 0
                    text: bar.mode === "line" ? "Go to line…" : "Find…"
                    role: "meta"; size: 13; ink: "faint"
                }
                S.TText {
                    id: countLabel
                    anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    visible: bar.mode === "line" ? !!bar.doc : (needle.text.length > 0 && !matchDebounce.running)
                    text: bar.mode === "line" ? `1–${bar.doc ? bar.doc.lineTotal() : 1}`
                        : bar.matchesCapped ? "999+" : (bar.matches === 0 ? "0" : String(bar.matches))
                    role: "meta"; size: 12; tabular: true
                    ink: bar.mode === "find" && !matchDebounce.running && bar.matches === 0 ? "risk" : "meta"
                }
            }

            S.TButton {
                visible: bar.mode === "find"
                icon: "match_case"
                variant: bar.caseSensitive ? "subtle" : "word"
                compact: true
                tooltip: "Match case"
                onClicked: bar.caseSensitive = !bar.caseSensitive
            }
            S.TButton {
                visible: bar.mode === "find"
                icon: "keyboard_arrow_up"
                variant: "word"
                compact: true
                tooltip: "Previous (Shift+Enter)"
                onClicked: bar.step(true)
            }
            S.TButton {
                visible: bar.mode === "find"
                icon: "keyboard_arrow_down"
                variant: "word"
                compact: true
                tooltip: "Next (Enter)"
                onClicked: bar.step(false)
            }
            S.TButton {
                visible: bar.mode === "find"
                icon: "find_replace"
                variant: bar.replacing ? "subtle" : "word"
                compact: true
                tooltip: "Replace"
                onClicked: { bar.replacing = !bar.replacing; if (bar.replacing) replacement.forceActiveFocus(); }
            }
            S.TButton {
                icon: "close"
                variant: "word"
                compact: true
                tooltip: "Close (Esc)"
                onClicked: bar.close()
            }
        }

        RowLayout {
            Layout.fillWidth: true
            visible: bar.replacing && bar.mode === "find"
            spacing: 4

            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 30
                Rectangle {
                    anchors.fill: parent
                    radius: S.DS.rControl
                    color: replacement.activeFocus ? S.DS.washSubtle : S.DS.washWell
                    Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                }
                S.TFocusRing {
                    shown: replacement.activeFocus
                    corner: S.DS.rControl
                }
                S.TGlyph {
                    id: swapGlyph
                    anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                    text: "edit"; size: 15; ink: "meta"
                }
                TextInput {
                    id: replacement
                    renderType: Text.NativeRendering
                    font.hintingPreference: Font.PreferNoHinting
                    anchors { left: swapGlyph.right; leftMargin: 6; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    font.family: S.DS.fontCode
                    font.pixelSize: 13
                    color: S.DS.inkMain
                    selectionColor: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.28)
                    clip: true
                    onAccepted: if (bar.doc) bar.doc.replaceCurrent(needle.text, replacement.text, bar.caseSensitive)
                    Keys.onEscapePressed: bar.close()
                    Keys.onPressed: event => {
                        if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && (event.modifiers & Qt.ControlModifier)) {
                            if (bar.doc && bar.matches > 0) bar.doc.replaceAll(needle.text, replacement.text, bar.caseSensitive);
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Backtab) { needle.forceActiveFocus(); event.accepted = true; }
                    }
                }
                S.TText {
                    anchors { left: swapGlyph.right; leftMargin: 6; verticalCenter: parent.verticalCenter }
                    visible: replacement.text.length === 0
                    text: "Replace with…"
                    role: "meta"; size: 13; ink: "faint"
                }
            }

            S.TButton {
                text: "Replace"
                variant: "subtle"
                compact: true
                enabled: !!bar.doc && !bar.doc.held && bar.matches > 0
                onClicked: bar.doc.replaceCurrent(needle.text, replacement.text, bar.caseSensitive)
            }
            S.TButton {
                text: "All"
                variant: "subtle"
                compact: true
                enabled: !!bar.doc && !bar.doc.held && bar.matches > 0
                onClicked: bar.doc.replaceAll(needle.text, replacement.text, bar.caseSensitive)
            }
        }
    }
}

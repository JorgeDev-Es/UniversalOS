import QtQuick
import QtQuick.Controls
import Quickshell
import org.kde.syntaxhighlighting
import qs.modules.common
import qs.modules.stratum as S

// Borderless Stratum fenced code block: calm washTray container with a quiet tonal header strip,
// subtle Copy action, and APCA-calibrated syntax highlighting using a native Rectangle (no shader).
Item {
    id: block
    property string code: ""
    property string lang: ""
    implicitHeight: headerStrip.height + text.implicitHeight + 24

    HoverHandler { id: hover }

    Rectangle {
        anchors.fill: parent
        radius: S.DS.rCard
        color: S.DS.washTray
    }

    // Quiet borderless tonal header strip (no 1px divider hairline)
    Rectangle {
        id: headerStrip
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 4 }
        height: Math.max(30, copyBtn.implicitHeight + 2)
        radius: S.DS.rControl
        color: S.DS.washWell

        S.TText {
            visible: block.lang.length > 0
            anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
            text: block.lang
            role: "mono"
            size: 13
            wght: 480
            ink: "meta"
            elide: Text.ElideRight
            width: Math.max(0, copyBtn.x - 18)
        }

        S.TButton {
            id: copyBtn
            property bool done: false
            anchors { right: parent.right; rightMargin: 2; verticalCenter: parent.verticalCenter }
            icon: done ? "check" : "content_copy"
            text: done ? "Copied" : "Copy"
            variant: "word"
            compact: true
            muted: !(hover.hovered || done || copyBtn.activeFocus)
            tooltip: block.lang.length > 0 ? `Copy ${block.lang}` : "Copy code"
            onClicked: { Quickshell.clipboardText = text.text; copyBtn.done = true; copyTimer.restart(); }
            Timer { id: copyTimer; interval: 1500; onTriggered: copyBtn.done = false }
        }
    }

    TextEdit {
        id: text
        renderType: Text.NativeRendering
        font.hintingPreference: Font.PreferNoHinting
        anchors { left: parent.left; right: parent.right; top: headerStrip.bottom; leftMargin: 14; rightMargin: 14; topMargin: 10 }
        readOnly: true
        selectByMouse: true
        text: block.code.replace(/\n+$/, "")
        wrapMode: TextEdit.Wrap
        font.family: S.DS.fontCode
        font.pixelSize: Math.max(13, Math.round(13 * S.DS.fontScale))
        color: S.DS.inkMain
        selectionColor: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.28)
        selectedTextColor: S.DS.inkMain

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.NoButton
            cursorShape: Qt.IBeamCursor
        }
    }

    SyntaxHighlighter {
        textEdit: text
        repository: Repository
        definition: Repository.definitionForName(block.lang || "plaintext")
        theme: {
            if (Appearance.m3colors.darkmode) {
                const st = Repository.theme("Tacit Stratum Dark");
                if (st && st.name === "Tacit Stratum Dark") return st;
            }
            const m = Repository.theme("Martida");
            if (m && m.name === "Martida") return m;
            const myName = Appearance.m3colors.darkmode ? "Material You Dark" : "Material You Light";
            const my = Repository.theme(myName);
            if (my && my.name === myName) return my;
            return Repository.defaultTheme(Appearance.m3colors.darkmode ? Repository.DarkTheme : Repository.LightTheme);
        }
    }
}

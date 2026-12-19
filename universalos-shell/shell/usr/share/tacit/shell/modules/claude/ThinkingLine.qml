import QtQuick
import QtQuick.Controls
import qs.modules.stratum as S

// The agent's thinking as one quiet line: "Thinking" and the first words;
// a click opens the full text in a quiet borderless recessed well. `live` while still coming in.
Item {
    id: think
    property string text: ""
    property bool live: false
    // as for a tool line, the conversation keeps whether this is open; thinking carries no id of
    // its own, so its text stands for it
    property var openIds: null
    property bool selfOpen: false
    // the text alone, already open: in a line that is only thinking, a second "Thought" to open was one click too many
    property bool bare: false
    readonly property string key: think.openIds && think.text.length ? `think:${think.text.length}:${think.text.substring(0, 48)}` : ""
    readonly property bool open: think.bare || (think.key.length ? think.openIds[think.key] === true : think.selfOpen)
    signal toggled(string key)
    // opens and closes on one value, as a tool line does: height, clip and fade together
    property real progress: think.open ? 1 : 0
    Behavior on progress { NumberAnimation { duration: S.DS.dur(240); easing.type: Easing.OutCubic } }
    readonly property bool shown: think.progress > 0
    implicitHeight: row.height + (body.height + 4) * think.progress

    function toggle() {
        if (think.key.length) think.toggled(think.key);
        else think.selfOpen = !think.selfOpen;
    }

    Item {
        id: row
        visible: !think.bare
        width: parent.width
        height: think.bare ? 0 : 34
        HoverHandler { id: hover }
        activeFocusOnTab: !think.bare
        Keys.onReturnPressed: think.toggle()
        Keys.onEnterPressed: think.toggle()
        Keys.onSpacePressed: think.toggle()

        Rectangle {
            anchors { fill: parent; leftMargin: -6; rightMargin: -6 }
            radius: S.DS.rControl
            color: hover.hovered || row.activeFocus ? S.DS.washHover : "transparent"
            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
        }

        S.TGlyph {
            id: icon
            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
            visible: !think.live || hover.hovered || row.activeFocus
            text: hover.hovered || row.activeFocus || think.open ? (think.open ? "expand_more" : "chevron_right") : "neurology"
            size: 17
            ink: "sec"
        }

        LiveDot {
            visible: think.live && !hover.hovered && !row.activeFocus
            anchors { horizontalCenter: icon.horizontalCenter; verticalCenter: parent.verticalCenter }
        }

        ShineText {
            id: name
            anchors { left: icon.right; leftMargin: 6; verticalCenter: parent.verticalCenter }
            width: implicitWidth
            // a finished thought is past: "Thinking" only while it comes in
            text: think.live ? "Thinking" : "Thought"
            pixelSize: 14
            wght: 520
            active: think.live
            rests: true
            color: think.live ? S.DS.inkMain : S.DS.inkSec
        }

        S.TText {
            anchors { left: name.right; leftMargin: 8; right: parent.right; verticalCenter: parent.verticalCenter }
            visible: !think.open
            // live: the sentence being written, from its start (the newest words cut on the left began mid-word)
            text: {
                const t = think.text.replace(/\s+/g, " ").trim();
                if (!think.live) return t;
                const ends = [];
                const re = /[.!?] (?=\S)/g;
                let m;
                while ((m = re.exec(t)) !== null) ends.push(m.index + 2);
                // still being written: it ends in "…", not in half a word
                for (let k = ends.length - 1; k >= 0; k--) if (t.length - ends[k] >= 30) return t.substring(ends[k]).replace(/\s*\S*$/, "") + "…";
                return t.replace(/\s*\S*$/, "") + "…";
            }
            // a thought that starts with a tag is still words: as rich text the tag went and the rest was drawn as markup
            textFormat: Text.PlainText
            maximumLineCount: 1
            elide: Text.ElideRight
            role: "row"
            size: 14
            ink: "meta"
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: think.toggle()
        }
    }

    Item {
        id: reveal
        visible: think.shown
        clip: think.progress < 1
        anchors { top: row.bottom; topMargin: think.bare ? 4 : 4; left: parent.left; right: parent.right }
        height: body.height * think.progress

        Item {
            id: body
            opacity: think.progress
            anchors { top: parent.top; left: parent.left; leftMargin: think.bare ? 0 : 12; right: parent.right }
            // whole: in a 320 px box with its own scroll a long thought read as cut off
            height: bodyText.implicitHeight + (think.bare ? 8 : 20)

            Rectangle {
                visible: !think.bare
                anchors.fill: parent
                radius: S.DS.rControl
                color: S.DS.washWell
            }

            Flickable {
                anchors {
                    fill: parent
                    leftMargin: think.bare ? 0 : 12
                    rightMargin: think.bare ? 0 : 12
                    topMargin: think.bare ? 0 : 10
                    bottomMargin: think.bare ? 8 : 10
                }
                clip: true
                contentHeight: bodyText.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                S.TText {
                    id: bodyText
                    width: parent.width
                    text: think.shown ? think.text : ""
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    role: "row"
                    size: 14
                    lineHeight: 1.5
                    ink: "sec"
                }
            }
        }
    }
}

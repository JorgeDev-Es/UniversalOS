import QtQuick
import QtQuick.Controls
import Quickshell.Io
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S
import "Proof.js" as Proof

/**
 * Before and after, for a session on a copy: your file and your agent's version of it, before you keep it. A picture
 * shows both at the same place with a seam you drag (yours on the left, your agent's on the right); text shows the
 * review's own diff; a moved file is the same file, shown once; other kinds of file are not opened here. Nothing here
 * changes either file.
 */
Item {
    id: page
    property string name: ""
    property string before: ""         // your file (absolute), "" when the agent made it
    property string after: ""          // your agent's version (absolute), "" when it removed it
    property string kind: ""           // the copy's word for it: new | edit | deleted | moved | replaced
    property string from: ""           // where a moved file was
    property string home: ""           // the session's folder, by name (a file moved out of its top level)
    property string place: ""          // the folders between the session's folder and the file ("Evening"): the title's path
    property int added: 0              // lines your agent added and removed (the copy's counts), said under the title
    property int removed: 0
    signal closed()

    function isPicture(p) { return /\.(jpe?g|png|webp|gif|bmp|tiff?|avif|heic|heif|svg)$/i.test(p); }
    function isText(p) { return Proof.isCode(p) || /\.(txt|md|markdown|rst|org|json|jsonc|ya?ml|toml|ini|cfg|conf|env|csv|tsv|xml|htm|less|log|srt|vtt|tex|bib|diff|patch)$|(^|\/)(\.[a-z]+rc|\.gitignore|\.editorconfig|README|LICENSE|CHANGELOG)$/i.test(p); }
    function url(p) { return "file://" + encodeURI(p).replace(/#/g, "%23").replace(/\?/g, "%3F"); }
    readonly property string shown: page.after || page.before
    readonly property bool moved: page.kind === "moved"
    readonly property bool picture: page.isPicture(page.shown)
    readonly property bool textual: !page.picture && !page.moved && page.isText(page.shown)
    readonly property string how: page.moved ? `Moved here from ${page.from.includes("/") ? page.from.substring(0, page.from.lastIndexOf("/")) : page.home || "the folder itself"} by your agent`
        : !page.before.length ? "Made by your agent" : !page.after.length ? "Removed by your agent"
        : page.added || page.removed ? [page.added ? `${page.added} ${page.added === 1 ? "line" : "lines"} added` : "", page.removed ? `${page.removed} removed` : ""].filter(x => x.length).join(", ") + " by your agent"
        : "Changed by your agent"

    // text is read off the UI thread; the diff is drawn once both sides are in, and not past what a review can show
    property bool oldReady: false
    property bool newReady: false
    FileView {
        id: oldText
        path: page.textual && page.before.length ? page.before : ""
        printErrors: false
        onPathChanged: page.oldReady = false
        onLoaded: page.oldReady = true
        onLoadFailed: page.oldReady = true
    }
    FileView {
        id: newText
        path: page.textual && page.after.length ? page.after : ""
        printErrors: false
        onPathChanged: page.newReady = false
        onLoaded: page.newReady = true
        onLoadFailed: page.newReady = true
    }
    readonly property bool textIn: (!page.before.length || page.oldReady) && (!page.after.length || page.newReady)
    readonly property string oldBody: page.textIn && page.before.length ? oldText.text().replace(/\n$/, "") : ""
    readonly property string newBody: page.textIn && page.after.length ? newText.text().replace(/\n$/, "") : ""
    readonly property bool tooLong: page.oldBody.length + page.newBody.length > 1500000

    // the file is the page's title, with its path from the session's folder (as the live view draws it); how it
    // changed under it (the Keep bar says "not kept yet" once, for all of it). The same head as the live view's.
    Item {
        id: titleRow
        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 20; rightMargin: 20 }
        height: 40
        Item {
            id: titleBox
            anchors { left: parent.left; right: back.left; rightMargin: 24; top: parent.top; bottom: parent.bottom }
            clip: true
            Row {
            id: titleLine
            // too long for the room: the path keeps its end (the file) and the folders before it go out of view
            x: implicitWidth > titleBox.width ? titleBox.width - implicitWidth : 0
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            Repeater {
                // the folders before the file; past two, the first ones become "…" (the file's name is never cut)
                model: { const all = [page.home].concat(page.place.split("/").filter(x => x.length)).filter(x => x.length);
                         return all.length > 2 ? ["…"].concat(all.slice(-2)) : all; }
                delegate: Row {
                    required property string modelData
                    spacing: 6
                    S.TText { topPadding: 4; text: modelData; textFormat: Text.PlainText; role: "section"; size: 15; ink: "meta" }
                    S.TText { topPadding: 4; text: "›"; role: "section"; size: 15; ink: "faint" }
                }
            }
            S.TText { text: page.name; textFormat: Text.PlainText; role: "section"; size: 19; wght: 560; ink: "main" }
        }
        }
        S.TText {
            id: back
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            text: "Back"
            role: "row"
            size: 14
            wght: 500
            ink: backArea.containsMouse ? "main" : "sec"
            MouseArea { id: backArea; anchors { fill: parent; margins: -8 } hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: page.closed() }
        }
    }
    S.TText {
        id: head
        anchors { left: parent.left; right: parent.right; top: titleRow.bottom; topMargin: -6; leftMargin: 20; rightMargin: 20 }
        text: page.how + (seamView.visible && seamView.both ? " · yours on the left, your agent's on the right" : "")
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        role: "meta"
        size: 13
        ink: "meta"
    }

    // a picture: both at one place, the seam under your pointer; a moved one is the same picture, shown once
    Item {
        id: seamView
        visible: page.picture && [theirs.status, mine.status].some(st => st === Image.Ready || st === Image.Loading)
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom; margins: 20; topMargin: 16 }
        property real seam: 0.5
        readonly property bool both: !page.moved && mine.status === Image.Ready && theirs.status === Image.Ready
        // soft borderless tonal mat behind the picture so it sits calmly on the sheet
        Rectangle {
            readonly property Image shown: theirs.status === Image.Ready ? theirs : mine
            visible: shown.status === Image.Ready
            x: (seamView.width - shown.paintedWidth) / 2 - 4
            y: -4
            width: shown.paintedWidth + 8
            height: shown.paintedHeight + 8
            radius: S.DS.rThumb
            color: S.DS.washWell
        }
        Image {
            id: theirs
            anchors.fill: parent
            source: page.after.length ? page.url(page.after) : ""
            fillMode: Image.PreserveAspectFit
            verticalAlignment: Image.AlignTop
            asynchronous: true
            sourceSize.width: 1600
        }
        Item {
            anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
            width: seamView.both ? parent.width * seamView.seam : theirs.status === Image.Ready ? 0 : parent.width
            clip: true
            Image {
                id: mine
                width: seamView.width; height: seamView.height
                source: page.before.length && !page.moved ? page.url(page.before) : ""
                fillMode: Image.PreserveAspectFit
                verticalAlignment: Image.AlignTop
                asynchronous: true
                sourceSize.width: 1600
            }
        }
        Rectangle {
            visible: seamView.both
            x: seamView.width * seamView.seam - 1
            width: 2; height: parent.height
            radius: 1
            color: S.DS.accent
        }
        MouseArea {
            anchors.fill: parent
            enabled: seamView.both
            cursorShape: Qt.SplitHCursor
            onPressed: m => seamView.seam = Math.max(0, Math.min(1, m.x / width))
            onPositionChanged: m => { if (pressed) seamView.seam = Math.max(0, Math.min(1, m.x / width)); }
        }
    }

    // text: the review's diff, yours to your agent's
    Flickable {
        id: textView
        visible: page.textual && page.textIn && !page.tooLong
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom; leftMargin: 20; rightMargin: 20; topMargin: 16 }
        clip: true
        contentHeight: diff.implicitHeight + 24
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: StyledScrollBar {}
        DiffView {
            id: diff
            width: textView.width
            maxHeight: 1e6
            startLine: 1   // the whole file: its line numbers down the left
            item: textView.visible ? ({ old: page.oldBody, new: page.newBody }) : ({})
        }
    }

    // what is not opened here: a moved file (the same bytes), another kind of file, a picture this computer can't show
    S.TText {
        visible: !seamView.visible && !textView.visible && !(page.textual && !page.textIn)
        anchors { left: parent.left; right: parent.right; top: head.bottom; margins: 20; topMargin: 16 }
        text: page.moved && !page.picture ? "The same file as before, in its new place."
            : page.tooLong ? "Too long to compare here."
            : page.picture ? "This picture can't be shown here."
            : "There is no side-by-side view for this kind of file."
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        role: "row"
        size: 14
        ink: "sec"
    }
}

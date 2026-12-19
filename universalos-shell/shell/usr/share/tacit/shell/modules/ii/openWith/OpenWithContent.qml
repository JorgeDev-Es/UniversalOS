pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.services
import qs.modules.stratum as S

/**
 * The "Open with" menu (DialogBridge kind "open.choose"): a Stratum elevated surface centred over
 * the window that asked. The recommended Tacit app is first; the app opened last time is preselected
 * with a borderless washActive selection plate, else the first Tacit app, else the system default.
 * A click opens, Up/Down move, Enter opens, Space toggles Always, Escape cancels.
 * Emits done(result) or cancelled(); the window around it talks to the bridge.
 *
 * request: { file, kind, contentType, apps: [{id,name,icon,tacit}], selected, asker: {x,y,w,h,monitor} | null }
 *          (asker in global layout coordinates)
 * result:  { id, always }
 */
Item {
    id: root

    property var request: ({})
    // monitor origin in layout coordinates, to turn the asker's global position into this window's
    property real monitorX: 0
    property real monitorY: 0

    signal done(var result)
    signal cancelled()

    readonly property var apps: request.apps ?? []
    property int index: request.selected ?? 0
    property bool always: false
    // null (centred on the screen) when the asker is unknown or not on this screen: a window of no size, or one on
    // another screen, sent the menu to the screen's top-left corner
    readonly property var askRect: {
        const a = request.asker;
        if (!a || !(a.w > 0 && a.h > 0)) return null;
        const r = Qt.rect(a.x - monitorX, a.y - monitorY, a.w, a.h);
        return r.right > 0 && r.bottom > 0 && r.left < root.width && r.top < root.height ? r : null;
    }

    readonly property var glyphs: ({
        "tacit-viewer": "description", "browser": "language", "code": "code", "claude-app": "terminal",
        "quiet-files": "folder", "foot": "terminal"
    })

    // A symbol for Tacit's own apps and for terminals (by id, name or icon); other apps keep their own icon.
    function glyphFor(a): string {
        const g = root.glyphs[a.id.replace(/\.desktop$/, "")];
        if (g) return g;
        return /terminal|console|konsole|kitty|alacritty|wezterm|ghostty/i.test(`${a.name} ${a.icon} ${a.id}`) ? "terminal" : "";
    }
    function open(i: int): void {
        const a = root.apps[i];
        if (a) root.done({ id: a.id, always: root.always });
    }

    focus: true
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) { root.cancelled(); event.accepted = true; }
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { root.open(root.index); event.accepted = true; }
        else if (event.key === Qt.Key_Down) { root.index = Math.min(root.apps.length - 1, root.index + 1); event.accepted = true; }
        else if (event.key === Qt.Key_Up) { root.index = Math.max(0, root.index - 1); event.accepted = true; }
        else if (event.key === Qt.Key_Space) { root.always = !root.always; event.accepted = true; }
    }

    // a click outside the menu cancels
    MouseArea { anchors.fill: parent; onClicked: root.cancelled() }

    Item {
        id: menu
        readonly property real areaX: root.askRect?.x ?? 0
        readonly property real areaY: root.askRect?.y ?? 0
        readonly property real areaW: root.askRect?.width ?? root.width
        readonly property real areaH: root.askRect?.height ?? root.height
        width: Math.min(root.width - 24, Math.min(440, Math.max(360, col.implicitWidth + 24)))
        height: Math.min(col.implicitHeight + 24, root.height - 24)   // longer lists scroll, the title and the check stay
        x: Math.max(12, Math.min(root.width - width - 12, areaX + (areaW - width) / 2))
        y: Math.max(12, Math.min(root.height - height - 12, areaY + (areaH - height) / 2))

        S.MaterialSurface {
            anchors.fill: parent
            radius: S.DS.rWindow
            role: 2
            fillColor: Qt.alpha(S.DS.bgElevated, 0.94)
            edgeColor: S.DS.hairlineSoft
        }

        // a press on the menu's own title or padding is not a click away
        MouseArea { anchors.fill: parent }

        ColumnLayout {
            id: col
            x: 12; y: 12; width: parent.width - 24; height: parent.height - 24; spacing: 4

            S.TText {
                Layout.fillWidth: true; Layout.leftMargin: 10; Layout.rightMargin: 10; Layout.topMargin: 4; Layout.bottomMargin: 6
                elide: Text.ElideMiddle
                text: root.request.file ? Translation.tr("Open %1 with").arg(root.request.file) : Translation.tr("Open with")
                role: "section"
                size: 14
                wght: 520
                ink: "sec"
            }

            // Nothing can open it: say so, since Enter and a click have nothing to choose.
            S.TText {
                visible: root.apps.length === 0
                Layout.fillWidth: true; Layout.leftMargin: 10; Layout.rightMargin: 10; Layout.bottomMargin: 6
                wrapMode: Text.Wrap
                text: Translation.tr("No app on this computer can open this file. Press Esc to close.")
                role: "row"
                size: 14
                ink: "main"
            }

            Flickable {
                id: list
                Layout.fillWidth: true; Layout.fillHeight: true
                Layout.preferredHeight: rows.implicitHeight
                contentWidth: width; contentHeight: rows.implicitHeight
                clip: true; boundsBehavior: Flickable.StopAtBounds
                // keep the chosen row in view when the arrows move it
                Connections {
                    target: root
                    function onIndexChanged() {
                        const top = root.index * 46, bottom = top + 44;
                        if (top < list.contentY) list.contentY = top;
                        else if (bottom > list.contentY + list.height) list.contentY = bottom - list.height;
                    }
                }
                ColumnLayout {
                    id: rows
                    width: list.width; spacing: 2
                    Repeater {
                        model: root.apps
                        delegate: Item {
                            id: row
                            required property var modelData
                            required property int index
                            readonly property bool on: root.index === index
                            readonly property string glyph: root.glyphFor(row.modelData)
                            // the app's own icon when the theme has it, else a plain app symbol
                            readonly property string iconPath: row.glyph.length > 0 || !row.modelData.icon ? "" : Quickshell.iconPath(row.modelData.icon, true)
                            Layout.fillWidth: true
                            implicitWidth: rowInner.implicitWidth + 24
                            implicitHeight: 44

                            S.MaterialSurface {
                                anchors.fill: parent
                                radius: S.DS.rControl
                                role: 1
                                fillColor: row.on ? S.DS.washActive : hover.containsMouse ? S.DS.washHover : "transparent"
                                hovered: hover.containsMouse
                                pressed: hover.pressed
                            }

                            RowLayout {
                                id: rowInner
                                anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 12; spacing: 12
                                // Tacit's own apps and the terminal use the symbol set; any other app keeps its own icon
                                S.TGlyph {
                                    visible: row.glyph.length > 0 || row.iconPath.length === 0
                                    text: row.glyph.length > 0 ? row.glyph : "apps"
                                    size: 20
                                    ink: row.on ? "accent" : "sec"
                                }
                                IconImage {
                                    visible: row.glyph.length === 0 && row.iconPath.length > 0
                                    implicitSize: 20
                                    source: row.iconPath
                                }
                                S.TText {
                                    Layout.fillWidth: true; elide: Text.ElideRight; text: row.modelData.name
                                    role: "row"
                                    size: 14
                                    wght: row.on ? 540 : 450
                                    ink: "main"
                                }
                                S.TText {
                                    visible: row.index === 0 && row.modelData.tacit
                                    text: Translation.tr("Recommended")
                                    role: "meta"
                                    size: 13
                                    wght: 480
                                    ink: row.on ? "accent" : "meta"
                                }
                            }
                            MouseArea {
                                id: hover
                                anchors.fill: parent; hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onPressed: S.DS.markPointer()
                                onClicked: { root.index = row.index; root.open(row.index); }
                            }
                        }
                    }
                }
            }

            Rectangle { visible: root.apps.length > 0; Layout.fillWidth: true; Layout.topMargin: 4; Layout.bottomMargin: 4; implicitHeight: 1; color: S.DS.hairlineSoft }

            Item {
                visible: root.apps.length > 0
                Layout.fillWidth: true
                Layout.leftMargin: 10; Layout.rightMargin: 10; Layout.bottomMargin: 4
                implicitWidth: always.implicitWidth; implicitHeight: 28
                MouseArea {
                    id: alwaysMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onPressed: S.DS.markPointer()
                    onClicked: root.always = !root.always
                }
                Row {
                    id: always
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 10
                    Item {
                        width: 18; height: 18; anchors.verticalCenter: parent.verticalCenter
                        S.MaterialSurface {
                            anchors.fill: parent
                            radius: 5
                            role: root.always ? 2 : 0
                            fillColor: root.always ? S.DS.accent : S.DS.washWell
                            edgeColor: root.always ? "transparent" : (alwaysMa.containsMouse ? Qt.rgba(1, 1, 1, 0.22) : S.DS.hairlineSoft)
                            hovered: alwaysMa.containsMouse
                            pressed: alwaysMa.pressed
                        }
                        S.TGlyph {
                            anchors.centerIn: parent
                            visible: root.always
                            text: "check"
                            size: 14
                            ink: "onAccent"
                        }
                    }
                    S.TText {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: opticalDy
                        opticalCenter: true
                        text: Translation.tr("Always use for %1").arg(root.request.kind ?? "")
                        role: "row"
                        size: 14
                        ink: alwaysMa.containsMouse ? "main" : "sec"
                    }
                }
            }
        }
    }
}

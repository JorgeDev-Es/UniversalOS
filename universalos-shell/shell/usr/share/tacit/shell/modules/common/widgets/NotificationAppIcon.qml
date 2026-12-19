import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.Notifications
import qs.modules.common
import qs.modules.common.functions
import qs.modules.stratum as S

Item { // Crisp Stratum squircle app icon tile
    id: root
    property var appIcon: ""
    property var summary: ""
    property var urgency: NotificationUrgency.Normal
    readonly property bool isUrgent: urgency === NotificationUrgency.Critical
        || String(urgency ?? "").toLowerCase() === "critical"
        || String(urgency ?? "") === "2"
    property var image: ""
    property bool message: false   // a person's message: initials stand in for a missing picture
    property string appName: ""
    // The app's real icon as Android themes it: its one-colour glyph (the phone sends it) in Tacit's ink on the tile.
    // iconKind "glyph": `image` is that glyph; `glyph` is the app's glyph from another of its notifications, for a stack
    // of several, a row whose picture is lost, and the badge on a person's photo.
    property string iconKind: ""
    property string glyph: ""
    readonly property string glyphSource: root.iconKind === "glyph" && root.image != "" ? root.image : (root.image == "" ? root.glyph : "")
    property bool glyphBroken: false
    onGlyphSourceChanged: glyphBroken = false
    readonly property bool showGlyph: root.glyphSource !== "" && !root.glyphBroken
    // KDE Connect relays every phone app under its own icon name, so Gmail, Instagram and Reddit all showed the same
    // phone: a phone app is drawn as itself - its icon when the theme has one, else its initials in the tile
    readonly property bool fromPhone: root.appIcon === "kdeconnect" && root.appName !== ""
    readonly property string phoneIcon: {
        if (!root.fromPhone)
            return "";
        const a = root.appName.toLowerCase();
        for (const t of [a, a.replace(/\s+/g, "-"), a.split(" ")[0]]) {
            const p = Quickshell.iconPath(t, true);
            if (p !== "")
                return p;
        }
        return "";
    }
    // Only derive sender initials from plausible short names (1–3 words without digits), not sentence titles like "Welcome to Tacit 1.3".
    readonly property bool summaryLooksLikeSender: {
        const s = String(root.summary ?? "").replace(/<[^>]+>/g, "").trim();
        if (s.length === 0 || /\d/.test(s))
            return false;
        const words = s.split(/\s+/).filter(w => w.length > 0);
        return words.length >= 1 && words.length <= 3 && s.length <= 28;
    }
    readonly property string initialsText: root.message && root.summaryLooksLikeSender && NotificationUtils.initials(root.summary) !== "" ? NotificationUtils.initials(root.summary)
        : root.fromPhone ? NotificationUtils.initials(root.appName) : ""
    property real materialIconScale: 0.56
    property real appIconScale: 0.8
    property real smallAppIconScale: 0.49
    property real materialIconSize: implicitSize * materialIconScale
    property real appIconSize: implicitSize * appIconScale
    property real smallAppIconSize: implicitSize * smallAppIconScale

    property real implicitSize: 36 * scale
    implicitWidth: implicitSize
    implicitHeight: implicitSize
    // An app's own icon stands alone at full size: the theme's icons are shaped already, and a
    // tile behind them reads as a clipped ring. The tile is for our glyphs and for images.
    property bool imageBroken: false
    readonly property bool appIconIsFile: /^(\/|file:)/.test(root.appIcon)
    readonly property string picture: root.image != "" && root.iconKind !== "glyph" ? root.image : (appIconIsFile ? root.appIcon : "")
    readonly property bool hasPicture: picture != "" && !imageBroken
    // an icon name the theme cannot resolve (kdeconnect here) counts as no icon
    readonly property string appIconPath: root.fromPhone ? root.phoneIcon : (root.appIcon != "" && !appIconIsFile) ? Quickshell.iconPath(root.appIcon, true) : ""
    readonly property bool hasAppIcon: appIconPath != ""
    readonly property bool ownIcon: !hasPicture && !showGlyph && hasAppIcon
    onPictureChanged: imageBroken = false

    Rectangle {
        anchors.fill: parent
        radius: S.DS.rCard
        color: root.ownIcon ? "transparent" : (root.isUrgent ? Qt.alpha(S.DS.risk, 0.14) : S.DS.washSubtle)
    }

    Loader {
        id: materialSymbolLoader
        active: !root.hasPicture && !root.hasAppIcon && !root.showGlyph
        anchors.fill: parent
        sourceComponent: root.initialsText !== "" ? initialsComponent : symbolComponent
    }
    Component {
        id: symbolComponent
        S.TGlyph {
            text: {
                const defaultIcon = NotificationUtils.findSuitableMaterialSymbol("")
                const guessedIcon = NotificationUtils.findSuitableMaterialSymbol(`${root.summary ?? ""} ${root.appName ?? ""}`)
                return (root.isUrgent && guessedIcon === defaultIcon) ?
                    "priority_high" : guessedIcon
            }
            anchors.fill: parent
            ink: root.isUrgent ? "risk" : "main"
            size: Math.round(root.materialIconSize)
        }
    }
    Component {
        id: initialsComponent
        S.TText {
            anchors.fill: parent
            text: root.initialsText
            role: "row"
            size: Math.max(13, Math.round(root.implicitSize * 0.4))
            wght: 540
            ink: "main"
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }
    Loader {
        id: appIconLoader
        active: root.ownIcon
        anchors.centerIn: parent
        sourceComponent: IconImage {
            id: appIconImage
            implicitSize: root.implicitSize
            asynchronous: true
            source: root.appIconPath
        }
    }
    Loader {
        active: root.showGlyph && !root.hasPicture
        anchors.centerIn: parent
        // written out, not an inline component: the running shell's reload refused one ("not a type")
        sourceComponent: Item {
            readonly property real size: root.implicitSize * 0.56
            width: size
            height: size
            Image {
                id: glyphImg
                anchors.fill: parent
                visible: false
                sourceSize: Qt.size(parent.size * 2, parent.size * 2)
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                source: root.glyphSource
                onStatusChanged: if (status === Image.Error) root.glyphBroken = true
            }
            MultiEffect {
                anchors.fill: parent
                source: glyphImg
                colorization: 1.0
                colorizationColor: S.DS.inkMain
            }
        }
    }
    Loader {
        id: notifImageLoader
        active: root.hasPicture
        anchors.fill: parent
        sourceComponent: Item {
            anchors.fill: parent
            Image {
                id: notifImage
                anchors.fill: parent
                visible: false
                readonly property int size: parent.width

                source: root.picture
                onStatusChanged: if (status === Image.Error) root.imageBroken = true
                fillMode: Image.PreserveAspectCrop
                cache: false
                antialiasing: true
                asynchronous: true
                sourceSize.width: size
                sourceSize.height: size
            }
            Rectangle {
                id: notifMask
                anchors.fill: parent
                radius: S.DS.rCard
                visible: false
                layer.enabled: true
            }
            MultiEffect {
                anchors.fill: parent
                source: notifImage
                maskEnabled: true
                maskSource: notifMask
            }
            // a person's photo carries the app's glyph, as a phone does
            Rectangle {
                visible: root.glyph !== ""
                anchors { bottom: parent.bottom; right: parent.right; margins: -2 }
                width: root.smallAppIconSize + 2
                height: width
                radius: width / 2
                color: S.DS.bgElevated
                border.width: 1
                border.color: S.DS.hairlineSoft
                Item {
                    anchors.centerIn: parent
                    width: parent.width * 0.62
                    height: width
                    Image {
                        id: badgeImg
                        anchors.fill: parent
                        visible: false
                        sourceSize: Qt.size(parent.width * 2, parent.width * 2)
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        source: root.glyph
                    }
                    MultiEffect {
                        anchors.fill: parent
                        source: badgeImg
                        colorization: 1.0
                        colorizationColor: S.DS.inkMain
                    }
                }
            }
            Loader {
                id: notifImageAppIconLoader
                active: root.hasAppIcon && root.glyph === ""
                anchors.bottom: parent.bottom
                anchors.right: parent.right
                sourceComponent: IconImage {
                    implicitSize: root.smallAppIconSize
                    asynchronous: true
                    source: root.appIconPath
                }
            }
        }
    }
}

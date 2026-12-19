import QtQuick
import QtQuick.Controls
import qs.modules.common
import qs.modules.common.functions
import "Markdown.js" as Md

// Message text: markdown turned into Qt rich text by Markdown.js with the palette's colours,
// selectable. Body text sits a step below full on-surface; bold and headings take the full
// tone, inline code the tertiary colour on a container chip, links the primary.
TextArea {
    // as StyledText: letters as designed, nothing snapped (fontconfig's full hinting widened Tacit Sans)
    font.hintingPreference: Font.PreferNoHinting
    id: root
    property string markdown: ""
    property string highlight: ""      // find in the conversation: its matches get a tone behind them
    property bool plainText: false
    property bool compact: false       // the side panel's sizes: the conversation's text, headings 18/17/16
    property bool quiet: false         // the agent's working notes between steps: the secondary ink
    property color codeColor: Appearance.m3colors.darkmode ? "#E8DFD3" : "#2D2824"
    // the session's places (Files' map): their names in the text become links that open that place
    property var places: []
    signal placeOpened(string rel)

    readonly property var tokens: ({
        // the solved inks (APCA Lc on this ground): the old fixed mix read grey, Lc ~71 measured on the frost,
        // under the 75 body text needs (owner 2026-10-09: "text gray and background is gray")
        text: (root.quiet ? Appearance.colors.colInkSecondary : Appearance.colors.colInkMain).toString(),
        strong: (root.quiet ? Appearance.colors.colInkMain : Appearance.inkFor(97)).toString(),
        dim: Appearance.colors.colInkSecondary.toString(),
        link: Appearance.m3colors.m3primary.toString(),
        code: root.codeColor.toString(),
        codeBg: Appearance.m3colors.darkmode ? "#262320" : "#EAE5DE",
        rule: Appearance.colors.colInkDivider.toString(),
        mono: Appearance.font.family.monospace,
        codeSize: 13,
        lh: 108,             // Qt multiplies against the font's ~1.32em leading → ~1.42x calm editorial rhythm
        gap: root.compact ? 8 : 10,
        h1: root.compact ? 19 : 23,
        h2: root.compact ? 17 : 20,
        h3: root.compact ? 16 : 18
    })

    readOnly: true
    selectByMouse: true
    renderType: Text.NativeRendering
    font.family: Appearance.font.family.main
    font.pixelSize: 16
    // Do not pin font.variableAxes (wght: 450) here: in Qt 6 RichText a fixed wght variable axis
    // overrides CSS font-weight: 600, making bold text and headings identical to body prose.
    font.weight: Font.Normal
    selectedTextColor: Appearance.m3colors.m3onSecondaryContainer
    selectionColor: Appearance.colors.colSecondaryContainer
    wrapMode: TextEdit.Wrap
    color: root.tokens.text
    textFormat: TextEdit.RichText
    text: root.mark(root.plainText ? Md.plain(root.markdown) : root.place(Md.toHtml(root.markdown, root.tokens)))
    // a place's name, whole, outside links and code, as a link in the links' colour
    function place(html) {
        if (!root.places.length) return html;
        const byName = {};
        // names that are everyday words (a folder called Done, Photos or src) would turn ordinary prose into links
        const common = /^(done|notes?|photos?|pictures?|images?|files?|documents?|docs?|music|videos?|new|old|temp|tmp|tests?|src|data|out|output|build|dist|lib|bin|app|apps|run|assets|misc|other|archive|backups?|downloads?|desktop|work|home|code|keep|later|todo|drafts?)$/i;
        for (const p of root.places) if (p.name.length >= 4 && !common.test(p.name)) byName[Md.esc(p.name)] = p.rel;
        if (!Object.keys(byName).length) return html;
        const names = Object.keys(byName).sort((a, b) => b.length - a.length).map(n => n.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"));
        const re = new RegExp(`(^|[^A-Za-z0-9_\u00C0-\u024F])(${names.join("|")})(?=$|[^A-Za-z0-9_\u00C0-\u024F])`, "g");
        const skips = [];
        let skip = 0;
        return html.replace(/(<[^>]+>)|([^<]+)/g, (m, tag, text) => {
            if (tag) {
                if (/^<(a|code|pre)\b/i.test(tag)) { skips.push(1); skip++; }
                else if (/^<span\b/i.test(tag)) {
                    const isCode = /\bfont-family\s*:/i.test(tag);
                    skips.push(isCode ? 1 : 0);
                    if (isCode) skip++;
                }
                else if (/^<\/(a|code|pre|span)>/i.test(tag)) { if (skips.pop()) skip = Math.max(0, skip - 1); }
                return tag;
            }
            if (skip) return text;
            return text.replace(re, (x, pre, name) => `${pre}<a href="place:${encodeURIComponent(byName[name])}" style="color:${root.tokens.link}; text-decoration:none">${name}</a>`);
        });
    }
    // matches in the text between tags only, so markup and link targets are left alone, and never inside an entity (&lt;)
    function mark(html) {
        if (root.highlight.length < 2) return html;
        const re = new RegExp(Md.esc(root.highlight).replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), "gi");
        const tone = `rgba(${Math.round(Appearance.colors.colPrimary.r * 255)},${Math.round(Appearance.colors.colPrimary.g * 255)},${Math.round(Appearance.colors.colPrimary.b * 255)},0.42)`;
        return ("<i></i>" + html).replace(/>([^<]+)</g, (m, t) => ">" + t.split(/(&#?\w+;)/).map((part, i) => i % 2 ? part : part.replace(re, x => `<span style="background-color:${tone}">${x}</span>`)).join("") + "<").substring(7);
    }
    padding: 0
    // compact (the side panel): on the page's text edge; the document keeps a 4 px margin of its own
    leftPadding: root.compact ? -2 : 0
    rightPadding: root.compact ? -2 : 0
    background: null

    // only web and mail links open externally (plus place: links for Files' map): a reply can be steered by what the agent read, and file: or another scheme
    // would be handed to whatever program the desktop has for it
    onLinkActivated: link => {
        if (link.startsWith("place:")) root.placeOpened(decodeURIComponent(link.substring(6)));
        else if (/^(https?|mailto):/i.test(link)) Qt.openUrlExternally(link);
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        hoverEnabled: true
        cursorShape: parent.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.IBeamCursor
    }
}

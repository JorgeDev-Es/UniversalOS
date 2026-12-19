pragma Singleton

import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    // Lazily loaded compact TSV index ("<name>\t<tag1>,<tag2>,...") so shell startup
    // parses 0 bytes until the user actually searches symbols in the palette.
    // Internal JS holder avoids double reactive rebuilds and synchronous binding mutations.
    readonly property var _store: ({ requested: false, list: [] })
    property bool loading: false
    property int revision: 0

    function ensureLoaded() {
        if (root._store.requested)
            return;
        root._store.requested = true;
        Qt.callLater(() => {
            root.loading = true;
            symbolsFile.path = `${Directories.assetsPath}/material_symbols_rounded.tsv`;
        });
    }

    FileView {
        id: symbolsFile
        path: ""
        watchChanges: false
        printErrors: false
        onLoaded: {
            const raw = symbolsFile.text();
            const parsed = [];
            const lines = raw.split("\n");
            for (let i = 0; i < lines.length; i++) {
                const line = lines[i];
                if (!line)
                    continue;
                const tab = line.indexOf("\t");
                if (tab < 0)
                    parsed.push({ name: line, nameLower: line.toLowerCase(), tagsStr: "", tags: [] });
                else {
                    const name = line.slice(0, tab);
                    const tagsStr = line.slice(tab + 1);
                    parsed.push({
                        name: name,
                        nameLower: name.toLowerCase(),
                        tagsStr: tagsStr,
                        tags: tagsStr.length > 0 ? tagsStr.split(",") : []
                    });
                }
            }
            root._store.list = parsed;
            root.loading = false;
            root.revision += 1;
        }
        onLoadFailed: {
            root.loading = false;
        }
    }

    // ── Fuzzy search ──────────────────────────────────────────────────────
    // Returns a list of plain strings formatted as:
    //   "<name>\t<tag1>, <tag2>, ..."
    function fuzzyQuery(query) {
        root.ensureLoaded();
        // Single reactive dependency so PaletteSearch rebuilds once when lazy load finishes.
        const _rev = root.revision;
        void _rev;
        const symbols = root._store.list;

        if (!query || query.length === 0)
            return symbols.slice(0, 30).map(sym => _format(sym));

        const q = query.toLowerCase();
        const scored = [];

        for (let i = 0; i < symbols.length; i++) {
            const sym = symbols[i];
            const nameLower = sym.nameLower;

            // Exact name match → highest priority
            if (nameLower === q) {
                scored.push({ score: 100, sym });
                continue;
            }
            // Name starts-with
            if (nameLower.startsWith(q)) {
                scored.push({ score: 80, sym });
                continue;
            }
            // Name contains
            if (nameLower.includes(q)) {
                scored.push({ score: 60, sym });
                continue;
            }
            // Fast pre-check on joined tag string before scanning individual tags
            let tagScore = 0;
            if (sym.tagsStr.includes(q)) {
                for (let j = 0; j < sym.tags.length; j++) {
                    const tl = sym.tags[j];
                    if (tl === q) { tagScore = 50; break; }
                    if (tl.startsWith(q)) tagScore = Math.max(tagScore, 35);
                    else if (tl.includes(q)) tagScore = Math.max(tagScore, 20);
                }
            }
            // Fuzzy character match on name as fallback
            if (tagScore === 0) {
                let qi = 0;
                for (let k = 0; k < nameLower.length && qi < q.length; k++) {
                    if (nameLower[k] === q[qi]) qi++;
                }
                if (qi === q.length) tagScore = 10;
            }

            if (tagScore > 0)
                scored.push({ score: tagScore, sym });
        }

        scored.sort((a, b) => b.score - a.score);
        const limit = q.length <= 2 ? 50 : 200;
        return scored.slice(0, limit).map(s => _format(s.sym));
    }

    function _format(sym) {
        return sym.name + "\t" + sym.tags.join(", ");
    }
}

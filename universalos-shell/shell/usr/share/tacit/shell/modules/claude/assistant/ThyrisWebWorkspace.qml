import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S

/**
 * Workspace 2: Web Workspace (Research Browser & Source Comparator).
 * - Pure Stratum Arena structured QML (zero embedded webview engine) fed by browser clips & `agent-host`.
 * - Browser-style source tab strip (globe + domain + crisp active underline) + Open in browser.
 * - Editorial underline mode bar: Reader | Key facts | Tables | Watch.
 * - Side-by-side source comparison for conflicting numbers ("Different numbers found") + "Use this in brief" actions,
 *   plus Key highlights extracted from saved pages.
 */
Item {
    id: webRoot

    property var model: null
    property var view: null
    property real bottomInset: 0

    property int activeSourceIndex: 0
    property bool sourcePickerOpen: false
    property int modeIndex: 0            // 0=Reader, 1=Key facts, 2=Tables, 3=Watch
    property string searchQuery: ""
    property string webSearchQuery: ""
    property bool liveTabsExpanded: true
    property int selectedPassageIdx: -1
    property var highlights: ({})        // `${srcKey}:${idx}` -> true
    property string watchCondition: ""
    property int watchCadenceIdx: 1      // 0=Hourly, 1=Every 6h, 2=Daily
    property string statusLine: ""
    property var watchSnapshots: ({})    // key -> { tabId, url, text, takenAt }
    property bool watchChecking: false
    property var watchDiffResult: null   // { changed, beforeLines, afterLines, summary, checkedAt }

    readonly property color warnTint: ColorUtils.mix(S.DS.accent, S.DS.risk, 0.72)
    readonly property color warnWash: Qt.rgba(warnTint.r, warnTint.g, warnTint.b, 0.09)
    readonly property color accentSelection: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.28)

    signal locusRequested(var locusObj, point anchorPt, real anchorH, bool byKeyboard)
    signal statusNotice(string message)

    // Combine model.webSources with current view source cleanly (deduplicated by url/id)
    readonly property var sources: {
        const list = [];
        const seen = {};
        const pushSrc = raw => {
            if (!raw || typeof raw !== "object") return;
            const url = String(raw.url ?? "").trim();
            const readerMd = String(raw.readerMarkdown ?? raw.readerText ?? raw.markdown ?? "");
            const claims = Array.isArray(raw.claims) ? raw.claims : [];
            const tables = Array.isArray(raw.tables) ? raw.tables : [];
            const files = Array.isArray(raw.files) ? raw.files : [];
            const isPriv = raw.privateTab === true || raw.offTheRecord === true;
            const isSignIn = raw.needsSignIn === true || raw.needs_sign_in === true;
            const signInReason = String(raw.signInReason ?? raw.sign_in_reason ?? "").trim();
            // Skip blank placeholder web views (e.g. Live Browser tab picker before a page is opened)
            if (!url.length && !readerMd.trim().length && claims.length === 0 && tables.length === 0 && files.length === 0 && !isPriv && !isSignIn) {
                return;
            }
            const id = String(raw.id ?? (url || raw.title || `src-${list.length}`));
            const key = url || id;
            if (seen[key] !== undefined) {
                const prev = list[seen[key]];
                if (prev && (isSignIn || isPriv)) {
                    prev.needsSignIn = prev.needsSignIn || isSignIn;
                    prev.privateTab = prev.privateTab || isPriv;
                    if (signInReason.length > 0 && !prev.signInReason) prev.signInReason = signInReason;
                }
                return;
            }
            seen[key] = list.length;
            let domain = String(raw.domain ?? "").trim();
            if (!domain.length && url.length > 0) {
                const m = url.match(/^https?:\/\/([^\/?#]+)/i);
                domain = m ? m[1].replace(/^www\./i, "") : url;
            }
            list.push({
                id: id,
                url: url,
                domain: domain || "Web page",
                title: String(raw.title ?? "").trim() || domain || "Web page",
                readerMarkdown: readerMd,
                claims: claims,
                tables: tables,
                files: files,
                privateTab: isPriv,
                needsSignIn: isSignIn,
                signInReason: signInReason,
                addedAt: Number(raw.addedAt ?? 0)
            });
        };
        const mList = webRoot.model?.webSources;
        if (Array.isArray(mList)) {
            for (let i = 0; i < mList.length; i++) pushSrc(mList[i]);
        }
        if (webRoot.view && webRoot.view.kind === "web") {
            pushSrc(webRoot.view);
        }
        return list;
    }

    readonly property var activeSource: {
        const list = webRoot.sources;
        if (!list || list.length === 0) return null;
        const idx = Math.max(0, Math.min(webRoot.activeSourceIndex, list.length - 1));
        return list[idx];
    }

    function extractShortValue(text) {
        const s = String(text ?? "").trim();
        const m = s.match(/(\d[\d,\s.]*\s*(?:guests?|seats?|kr|SEK|EUR|USD|%|minutes?|hours?|m²|tables?))/i);
        if (m) return m[1].trim();
        const n = s.match(/\b\d[\d,\s.]*\b/);
        if (n) return n[0].trim();
        return s.length > 34 ? s.slice(0, 32) + "…" : s;
    }

    // Parse readerMarkdown into clean, strictly-inert text blocks (zero HTML execution, zero prompt injection)
    function parseReaderPassages(md, titleToDedup) {
        const raw = String(md ?? "").replace(/\r\n/g, "\n");
        if (!raw.trim().length) return [];
        const chunks = raw.split(/\n{2,}/);
        const normTitle = String(titleToDedup ?? "").trim().toLowerCase();
        const out = [];
        for (let i = 0; i < chunks.length; i++) {
            let line = chunks[i].trim();
            if (!line.length) continue;
            line = line.replace(/<[^>]+>/g, " ").replace(/\s+/g, " ").trim();
            if (!line.length) continue;
            let kind = "p";
            if (/^#{1,3}\s+/.test(line)) {
                kind = "h";
                line = line.replace(/^#{1,6}\s+/, "");
            } else if (/^>\s*/.test(line)) {
                kind = "q";
                line = line.replace(/^>\s*/, "");
            }
            if (out.length === 0 && normTitle.length > 0 && line.trim().toLowerCase() === normTitle) {
                continue;
            }
            out.push({ idx: out.length, kind: kind, text: line });
        }
        return out;
    }

    readonly property var readerPassages: {
        const src = webRoot.activeSource;
        if (!src || src.privateTab) return [];
        const all = webRoot.parseReaderPassages(src.readerMarkdown, src.title);
        const q = webRoot.searchQuery.trim().toLowerCase();
        if (!q.length) return all;
        return all.filter(p => p.text.toLowerCase().includes(q));
    }

    // Aggregate verified claims & detect conflicting values across pages
    readonly property var aggregatedClaims: {
        const out = [];
        const srcs = webRoot.sources;
        for (let si = 0; si < srcs.length; si++) {
            const s = srcs[si];
            if (s.privateTab) continue;
            for (let ci = 0; ci < s.claims.length; ci++) {
                const c = s.claims[ci];
                if (!c) continue;
                const factStr = String(c.fact ?? c.claim ?? c.text ?? "");
                const quoteStr = String(c.quote ?? "");
                out.push({
                    sourceIndex: si,
                    domain: String(c.domain ?? s.domain ?? ""),
                    url: s.url,
                    fact: factStr,
                    quote: quoteStr,
                    shortVal: webRoot.extractShortValue(factStr || quoteStr),
                    topic: String(c.topic ?? ""),
                    contradiction: c.contradiction === true || c.conflict === true,
                    counterSource: String(c.counterSource ?? ""),
                    counterSourceIndex: -1,
                    counterQuote: String(c.counterQuote ?? ""),
                    counterShortVal: webRoot.extractShortValue(c.counterQuote ?? ""),
                    resolvedValue: String(c.resolvedValue ?? "")
                });
            }
        }
        return out;
    }

    readonly property var contradictions: {
        const raw = webRoot.aggregatedClaims.filter(c => c.contradiction);
        if (raw.length === 2 && !raw[0].counterSource && !raw[1].counterSource && raw[0].domain !== raw[1].domain) {
            return [Object.assign({}, raw[0], {
                topic: raw[0].topic || "Different numbers found",
                counterSource: raw[1].domain,
                counterSourceIndex: raw[1].sourceIndex,
                counterQuote: raw[1].quote || raw[1].fact,
                counterShortVal: raw[1].shortVal || webRoot.extractShortValue(raw[1].quote || raw[1].fact),
                resolvedValue: raw[1].fact || raw[0].fact
            })];
        }
        return raw.map(c => Object.assign({}, c, {
            topic: c.topic || "Different numbers found"
        }));
    }

    readonly property var verifiedClaims: webRoot.aggregatedClaims.filter(c => !c.contradiction)

    // Key highlights extracted across all clipped sources so Key facts always gives rich context
    readonly property var keyHighlights: {
        const out = [];
        const seen = {};
        const srcs = webRoot.sources;
        for (let si = 0; si < srcs.length; si++) {
            const s = srcs[si];
            if (s.privateTab) continue;
            const passages = webRoot.parseReaderPassages(s.readerMarkdown, s.title);
            for (let pi = 0; pi < passages.length; pi++) {
                const sentences = passages[pi].text.split(/(?<=[.!?])\s+/).map(x => x.trim()).filter(x => x.length >= 16);
                for (let k = 0; k < sentences.length; k++) {
                    const sent = sentences[k];
                    const key = sent.toLowerCase();
                    if (seen[key]) continue;
                    seen[key] = true;
                    out.push({ sourceIndex: si, domain: s.domain, title: s.title, text: sent });
                    if (out.length >= 8) return out;
                }
            }
            for (let ti = 0; ti < s.tables.length; ti++) {
                const t = s.tables[ti];
                if (t && Array.isArray(t.rows) && t.rows.length > 0) {
                    const summary = `${t.title || "Pricing"}: ${t.rows[0].join(" · ")}`;
                    if (!seen[summary.toLowerCase()]) {
                        seen[summary.toLowerCase()] = true;
                        out.push({ sourceIndex: si, domain: s.domain, title: s.title, text: summary });
                    }
                }
            }
        }
        return out;
    }

    // Extract tables (explicit `tables` plus pipe-formatted Markdown tables)
    readonly property var detectedTables: {
        const src = webRoot.activeSource;
        if (!src || src.privateTab) return [];
        const out = [];
        for (let i = 0; i < src.tables.length; i++) {
            const t = src.tables[i];
            if (t && Array.isArray(t.columns) && t.columns.length > 0) {
                out.push({
                    title: String(t.title ?? `Table #${out.length + 1}`),
                    columns: t.columns,
                    rows: Array.isArray(t.rows) ? t.rows : []
                });
            }
        }
        if (out.length === 0 && src.readerMarkdown.includes("|")) {
            const lines = src.readerMarkdown.split("\n");
            let i = 0;
            while (i + 2 < lines.length) {
                if (lines[i].includes("|") && /^\s*\|?[\s:-]+\|[\s|:-]*$/.test(lines[i + 1])) {
                    const splitRow = l => l.trim().replace(/^\|/, "").replace(/\|$/, "").split("|").map(s => s.trim());
                    const cols = splitRow(lines[i]).filter(Boolean);
                    const rows = [];
                    let j = i + 2;
                    while (j < lines.length && lines[j].includes("|")) {
                        rows.push(splitRow(lines[j]));
                        j++;
                    }
                    if (cols.length > 0 && rows.length > 0) {
                        out.push({ title: `${src.domain} · Table #${out.length + 1}`, columns: cols, rows: rows });
                    }
                    i = j;
                } else {
                    i++;
                }
            }
        }
        return out;
    }

    readonly property var linkedFiles: {
        const src = webRoot.activeSource;
        if (!src || src.privateTab) return [];
        return Array.isArray(src.files) ? src.files : [];
    }

    // Live non-private ^https?:// tabs synced from the person's live browser
    readonly property var safeLiveTabs: {
        const raw = webRoot.model?.liveBrowserTabs;
        if (!Array.isArray(raw)) return [];
        const out = [];
        for (let i = 0; i < raw.length; i++) {
            const t = raw[i];
            if (!t || typeof t !== "object") continue;
            if (t.private === true || t.offTheRecord === true || t.off_the_record === true || t.privateTab === true || t.incognito === true) continue;
            const u = String(t.url ?? "").trim();
            if (!webRoot.isSafeHttpUrl(u)) continue;
            const dom = String(t.domain ?? "").trim() || (u.match(/^https?:\/\/([^\/?#]+)/i)?.[1]?.replace(/^www\./i, "") ?? "");
            out.push({
                id: String(t.id ?? t.tab_id ?? u),
                url: u,
                domain: dom,
                title: String(t.title ?? "").replace(/[\r\n\x00-\x1f]+/g, " ").trim().slice(0, 140) || dom || "Web page"
            });
        }
        return out;
    }

    function runLiveWebSearch(rawQ) {
        const q = String(rawQ !== undefined ? rawQ : webRoot.webSearchQuery).trim();
        if (!q.length) return;
        if (webRoot.model && typeof webRoot.model.searchInBrowser === "function") {
            webRoot.model.searchInBrowser(q, r => {
                if (r?.ok) {
                    webRoot.webSearchQuery = "";
                    webRoot.liveTabsExpanded = true;
                } else if (r?.message) {
                    webRoot.statusNotice(r.message);
                }
            });
        } else {
            webRoot.statusNotice("Open the browser first");
        }
    }

    function syncLiveTabs() {
        if (webRoot.model && typeof webRoot.model.syncBrowserTabs === "function") {
            webRoot.model.syncBrowserTabs(r => {
                webRoot.liveTabsExpanded = true;
                if (r?.ok) {
                    const n = Array.isArray(r.tabs) ? r.tabs.length : 0;
                    webRoot.statusNotice(n > 0 ? `Synced ${n} open tab${n === 1 ? "" : "s"}` : "No open web pages found in browser.");
                } else if (r?.message) {
                    webRoot.statusNotice(r.message);
                }
            });
        } else {
            webRoot.statusNotice("Open the browser first");
        }
    }

    function openLiveTab(tab) {
        if (!tab || !tab.id) return;
        if (webRoot.model && typeof webRoot.model.readBrowserTab === "function") {
            webRoot.model.readBrowserTab(tab.id, r => {
                if (r?.ok) {
                    webRoot.activeSourceIndex = 0;
                    webRoot.modeIndex = 0;
                } else if (r?.message) {
                    webRoot.statusNotice(r.message);
                }
            });
        } else {
            webRoot.statusNotice("Open the browser first");
        }
    }

    function draftReplyFromPage() {
        const src = webRoot.activeSource;
        if (!src || !webRoot.model) return;
        const cleanTitle = String(src.title || src.domain || "Web page").replace(/[\r\n\x00-\x1f]+/g, " ").trim().slice(0, 80);
        const slug = cleanTitle.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "") || "reply";
        const baseHome = String(webRoot.model.home ?? "");
        const docsDir = typeof webRoot.model.scopeDir === "function"
            ? webRoot.model.scopeDir("documents", null)
            : (baseHome.length > 0 ? `${baseHome}/Documents` : "");
        if (!docsDir.length) {
            webRoot.statusNotice("Could not find your Documents folder.");
            return;
        }
        const target = `${docsDir}/Reply-${slug}.md`;
        const firstPassage = webRoot.readerPassages.length > 0 ? String(webRoot.readerPassages[0].text ?? "").slice(0, 240) : "";
        const body = `# Reply — ${cleanTitle}\n\nTo: ${src.domain || cleanTitle}\n\nHi,\n\nI was looking at ${cleanTitle}${src.domain ? " (" + src.domain + ")" : ""} and wanted to follow up.\n${firstPassage.length > 0 ? "\n> " + firstPassage + "\n" : ""}\nBest regards,\n`;
        if (webRoot.model.host && webRoot.model.connected) {
            const modelRef = webRoot.model;
            modelRef.host.request({
                op: "file_write",
                path: target,
                content: body,
                create_dirs: true,
                actor: "you",
                label: `Draft reply for ${cleanTitle}`
            }, r => {
                if (r?.ev === "file_written" || r?.ok) {
                    if (modelRef) modelRef.openPanelDocument(r.path || target, `Reply — ${cleanTitle}`, 0, true);
                    if (webRoot) webRoot.statusNotice(`Drafted reply for ${cleanTitle}`);
                } else if (webRoot) {
                    webRoot.statusNotice(r?.message || "Could not create reply draft.");
                }
            });
        } else {
            webRoot.model.openPanelDocument(target, `Reply — ${cleanTitle}`, 0, true);
            webRoot.statusNotice("Opened reply draft (offline — not saved yet)");
        }
    }

    function isSafeHttpUrl(u) {
        const s = String(u ?? "").trim();
        return /^https?:\/\/[^\s\x00-\x1f]+$/i.test(s);
    }

    function safeBasename(name) {
        const base = String(name ?? "").replace(/^.*[\/\\]/, "").replace(/[^\w.\- ]+/g, "_").trim();
        return base.length > 0 && base !== "." && base !== ".." ? base : "download";
    }

    function humanPageSubtitle(src) {
        if (!src) return "";
        const dom = String(src.domain ?? "").trim();
        const url = String(src.url ?? "").trim();
        let slug = "";
        const m = url.match(/^https?:\/\/[^\/?#]+\/([^?#]+)/i);
        if (m && m[1]) {
            const seg = m[1].replace(/\/+$/, "").split("/").pop() || "";
            const cleaned = seg.replace(/\.(html?|php|aspx?)$/i, "").replace(/[-_]+/g, " ").trim();
            if (cleaned.length > 0 && cleaned.length <= 40) {
                slug = cleaned.charAt(0).toUpperCase() + cleaned.slice(1);
            }
        }
        if (dom.length > 0 && slug.length > 0) return `${dom} · ${slug}`;
        return dom || String(src.title ?? "");
    }

    function handleEscape() {
        if (webRoot.sourcePickerOpen) {
            webRoot.sourcePickerOpen = false;
            return true;
        }
        if (webRoot.selectedPassageIdx >= 0) {
            webRoot.selectedPassageIdx = -1;
            return true;
        }
        if (webRoot.searchQuery.length > 0) {
            webRoot.searchQuery = "";
            return true;
        }
        return false;
    }

    function openInThyris(url) {
        const target = String(url ?? webRoot.activeSource?.url ?? "").trim();
        if (!webRoot.isSafeHttpUrl(target)) {
            webRoot.statusNotice("Cannot open this link — only http:// and https:// pages are supported.");
            return;
        }
        Quickshell.execDetached(["opsis-new-engine", "--from", "praxis", "--", target]);
        webRoot.statusNotice(`Opened in browser: ${webRoot.activeSource?.domain || target}`);
    }

    function toggleHighlight(srcKey, idx) {
        const k = `${srcKey}:${idx}`;
        const next = Object.assign({}, webRoot.highlights);
        if (next[k]) delete next[k];
        else next[k] = true;
        webRoot.highlights = next;
    }

    function quoteIntoDoc(text, sourceLabel) {
        const clean = String(text ?? "").trim();
        if (!clean.length) return false;
        const lbl = sourceLabel || webRoot.activeSource?.domain || "Web";
        if (!webRoot.model || typeof webRoot.model.quoteIntoActiveDoc !== "function") {
            webRoot.statusNotice("Could not add to document right now.");
            return false;
        }
        const started = webRoot.model.quoteIntoActiveDoc(clean, lbl, (ok, msg) => {
            if (ok) {
                webRoot.statusNotice(msg || `Added to document (${lbl})`);
            } else {
                webRoot.statusNotice(msg || "Could not add to document.");
            }
        });
        if (started === false) {
            webRoot.statusNotice("Offline — reconnect to add to document.");
            return false;
        }
        return true;
    }

    function askAboutPassage(text, idx, anchorItem) {
        const src = webRoot.activeSource;
        const locus = {
            kind: "web",
            id: `${src?.id || "web"}:${idx}`,
            label: `${src?.domain || "Web"} · ¶${idx + 1}`,
            path: src?.url || "",
            meta: { url: src?.url || "", title: src?.title || "", excerpt: String(text ?? "").slice(0, 280) }
        };
        if (webRoot.model && typeof webRoot.model.setLocus === "function") {
            webRoot.model.setLocus(locus);
        }
        const pt = anchorItem ? anchorItem.mapToItem(webRoot, 16, 0) : Qt.point(24, 120);
        const h = anchorItem ? anchorItem.height : 32;
        webRoot.locusRequested(locus, pt, h, false);
    }

    function toPlainArray(v) {
        if (Array.isArray(v)) return v;
        if (v && typeof v.length === "number" && typeof v !== "string") {
            const out = [];
            for (let i = 0; i < v.length; i++) out.push(v[i]);
            return out;
        }
        return [];
    }

    function importTableToSheet(tbl) {
        if (!tbl || !webRoot.model) return false;
        const title = String(tbl.title ?? "Table").trim() || "Table";
        const cols = webRoot.toPlainArray(tbl.columns).map(c => String(c ?? ""));
        const rows = webRoot.toPlainArray(tbl.rows).map(r => {
            const arr = webRoot.toPlainArray(r);
            return arr.length > 0 ? arr.map(c => String(c ?? "")) : cols.map(c => String((r && r[c]) ?? ""));
        });
        if (cols.length === 0) {
            webRoot.statusNotice("Could not open this table — no columns found.");
            return false;
        }
        let ok = false;
        if (typeof webRoot.model.importTableToSheet === "function") {
            ok = webRoot.model.importTableToSheet(title, cols, rows) !== false;
        } else if (typeof webRoot.model.openPanelTable === "function") {
            ok = webRoot.model.openPanelTable(title, cols, rows, `From ${webRoot.activeSource?.domain || "browser"}`, true) !== false;
        }
        if (ok) {
            webRoot.statusNotice(`Opened "${title}" as a table`);
        } else {
            webRoot.statusNotice("Could not open this table.");
        }
        return ok;
    }

    function saveLinkedFile(fileObj) {
        const name = webRoot.safeBasename(fileObj?.name ?? "download");
        const url = String(fileObj?.url ?? webRoot.activeSource?.url ?? "").trim();
        if (!webRoot.isSafeHttpUrl(url)) {
            webRoot.statusNotice("Cannot download this file — invalid link.");
            return;
        }
        Quickshell.execDetached(["opsis-new-engine", "--from", "praxis", "--", url]);
        webRoot.statusNotice(`Opened ${name} in browser to download`);
    }

    function normalizeWatchText(md) {
        return String(md ?? "")
            .replace(/\r\n/g, "\n")
            .split("\n")
            .map(l => l.replace(/<[^>]+>/g, " ").replace(/\s+/g, " ").trim())
            .filter(l => l.length > 0)
            .join("\n");
    }

    function watchKeyOf(src) {
        if (!src) return "";
        return String(src.url || src.id || "").trim();
    }

    function computeWatchDiff(beforeText, afterText) {
        const bLines = String(beforeText ?? "").split("\n").map(s => s.trim()).filter(Boolean);
        const aLines = String(afterText ?? "").split("\n").map(s => s.trim()).filter(Boolean);
        const aSet = {};
        for (let i = 0; i < aLines.length; i++) aSet[aLines[i]] = true;
        const bSet = {};
        for (let i = 0; i < bLines.length; i++) bSet[bLines[i]] = true;
        const beforeDiff = bLines.filter(l => !aSet[l]).slice(0, 6);
        const afterDiff = aLines.filter(l => !bSet[l]).slice(0, 6);
        const changed = beforeDiff.length > 0 || afterDiff.length > 0;
        return {
            changed: changed,
            beforeLines: beforeDiff,
            afterLines: afterDiff,
            summary: changed ? "Changes found since last check" : "No changes yet",
            checkedAt: Date.now()
        };
    }

    function saveWatchBaseline(src) {
        if (!src || src.privateTab) return "";
        const key = webRoot.watchKeyOf(src);
        if (!key.length) return "";
        const next = Object.assign({}, webRoot.watchSnapshots);
        next[key] = {
            tabId: String(src.id ?? ""),
            url: String(src.url ?? ""),
            text: webRoot.normalizeWatchText(src.readerMarkdown),
            takenAt: Date.now()
        };
        webRoot.watchSnapshots = next;
        return key;
    }

    function createPageWatchRoutine() {
        const src = webRoot.activeSource;
        if (!src || src.privateTab) {
            webRoot.statusLine = "Private browser tabs are never watched.";
            webRoot.statusNotice("Private browser tabs are never watched.");
            return false;
        }
        const cadenceLabels = ["Hourly", "Every 6h", "Daily"];
        const cadenceSchedules = ["Hourly", "Every 6 hours", "Daily"];
        const cadenceLabel = cadenceLabels[webRoot.watchCadenceIdx] || "Every 6h";
        const scheduleStr = cadenceSchedules[webRoot.watchCadenceIdx] || "Every 6 hours";
        const cond = webRoot.watchCondition.trim() || `Check ${src?.domain || "webpage"} for changes`;
        const title = `Watch ${src?.domain || "page"}`;
        const url = webRoot.isSafeHttpUrl(src?.url) ? src.url : "";
        const prompt = `Monitor ${url || src?.title || "webpage"} (${cadenceLabel}): ${cond}. Alert only if changed.`;
        webRoot.watchDiffResult = null;
        if (webRoot.model?.host && webRoot.model?.connected) {
            const modelRef = webRoot.model;
            modelRef.host.request({
                op: "task_create",
                kind: "routine",
                state: "done",
                auto_start: false,
                routine: true,
                title: title,
                prompt: prompt,
                service: "Web",
                schedule: scheduleStr,
                schedule_or_trigger: scheduleStr,
                enabled: true,
                never_delete: true,
                watch_url: url
            }, r => {
                const ok = !!(r && r.ev !== "error" && r.ok !== false && (r.ev === "task" || r.ok === true || r.id || r.task));
                if (ok) {
                    if (modelRef && typeof modelRef.refresh === "function") modelRef.refresh();
                    if (!webRoot) return;
                    webRoot.saveWatchBaseline(src);
                    webRoot.statusLine = `Watching ${src?.domain || "page"} (${cadenceLabel}) — baseline saved`;
                    webRoot.statusNotice(`Watching ${src?.domain || "page"} (${cadenceLabel})`);
                } else if (webRoot) {
                    webRoot.statusLine = r?.message || "Could not create watch right now.";
                    webRoot.statusNotice(webRoot.statusLine);
                }
            });
            return true;
        } else {
            webRoot.statusLine = "Offline — reconnect to save and start watching this page.";
            webRoot.statusNotice("Offline — reconnect to save page watch");
            return false;
        }
    }

    function checkWatchForChanges() {
        const src = webRoot.activeSource;
        if (!src || src.privateTab) {
            webRoot.watchDiffResult = null;
            webRoot.statusLine = "Private browser tabs are never watched.";
            webRoot.statusNotice("Private browser tabs are never watched.");
            return false;
        }
        const key = webRoot.watchKeyOf(src);
        let snap = key.length > 0 ? webRoot.watchSnapshots[key] : null;
        if (!snap) {
            webRoot.saveWatchBaseline(src);
            webRoot.watchDiffResult = { changed: false, beforeLines: [], afterLines: [], summary: "No changes yet", checkedAt: Date.now() };
            webRoot.statusLine = "Baseline saved — no changes yet";
            webRoot.statusNotice("Baseline saved — check again after the page updates");
            return true;
        }
        const finalizeDiff = freshMd => {
            const diff = webRoot.computeWatchDiff(snap.text, webRoot.normalizeWatchText(freshMd));
            webRoot.watchDiffResult = diff;
            webRoot.statusLine = diff.summary;
            webRoot.statusNotice(diff.summary);
        };
        if (webRoot.model && typeof webRoot.model.readBrowserTab === "function" && webRoot.model.host && webRoot.model.connected) {
            const matchedTab = webRoot.safeLiveTabs.find(t => (src.url && t.url === src.url) || (src.id && t.id === src.id));
            const targetId = matchedTab?.id || snap.tabId || src.id || "";
            webRoot.watchChecking = true;
            webRoot.model.readBrowserTab(targetId, r => {
                webRoot.watchChecking = false;
                if (r?.ok && r.source) {
                    finalizeDiff(r.source.readerMarkdown ?? "");
                } else {
                    const localCur = webRoot.normalizeWatchText(webRoot.activeSource?.readerMarkdown ?? "");
                    const localDiff = webRoot.computeWatchDiff(snap.text, localCur);
                    if (localDiff.changed) {
                        webRoot.watchDiffResult = localDiff;
                        webRoot.statusLine = localDiff.summary;
                        webRoot.statusNotice(localDiff.summary);
                    } else {
                        webRoot.watchDiffResult = localDiff;
                        webRoot.statusLine = r?.message || "No changes yet";
                        webRoot.statusNotice(webRoot.statusLine);
                    }
                }
            });
            return true;
        }
        finalizeDiff(src.readerMarkdown ?? "");
        return true;
    }

    onActiveSourceChanged: {
        webRoot.selectedPassageIdx = -1;
        if (webRoot.activeSource && webRoot.watchCondition.length === 0) {
            webRoot.watchCondition = `Alert if ${webRoot.activeSource.domain} updates key terms or pricing`;
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: 16
        anchors.rightMargin: 16
        anchors.topMargin: 6
        anchors.bottomMargin: 14 + webRoot.bottomInset
        spacing: 10

        // ── Calm Live Browser Bar (Search the web… + Sync open tabs, directly on sheet) ──
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            S.SearchInput {
                objectName: "liveBrowserSearchInput"
                Layout.fillWidth: true
                placeholder: "Search the web…"
                text: webRoot.webSearchQuery
                onEdited: v => webRoot.webSearchQuery = v
                onCleared: webRoot.webSearchQuery = ""
                onSubmitted: v => webRoot.runLiveWebSearch(v)
            }

            S.TButton {
                visible: webRoot.webSearchQuery.trim().length > 0
                compact: true
                variant: "subtle"
                text: "Search"
                onClicked: webRoot.runLiveWebSearch(webRoot.webSearchQuery)
            }

            S.TButton {
                objectName: "syncBrowserTabsBtn"
                compact: true
                variant: "word"
                icon: "sync"
                text: webRoot.model?.browserTabsLoading ? "Syncing…" : "Sync open tabs"
                enabled: !(webRoot.model?.browserTabsLoading)
                onClicked: webRoot.syncLiveTabs()
            }
        }

        // Honest status note if live browser is not running
        S.TText {
            visible: String(webRoot.model?.browserStatusNote ?? "").length > 0
            Layout.fillWidth: true
            text: String(webRoot.model?.browserStatusNote ?? "")
            textFormat: Text.PlainText
            role: "meta"
            size: 13
            ink: "meta"
            elide: Text.ElideRight
        }

        // Plain borderless rows for live non-private browser tabs (click pulls page into Reader/Key facts/Tables)
        ColumnLayout {
            visible: webRoot.safeLiveTabs.length > 0
            Layout.fillWidth: true
            spacing: 2

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                S.TText {
                    text: `Open in browser (${webRoot.safeLiveTabs.length})`
                    role: "meta"
                    size: 13
                    wght: 560
                    ink: "sec"
                }
                Item { Layout.fillWidth: true }
                S.TButton {
                    compact: true
                    variant: "word"
                    text: webRoot.liveTabsExpanded ? "Hide" : "Show"
                    onClicked: webRoot.liveTabsExpanded = !webRoot.liveTabsExpanded
                }
            }

            Repeater {
                model: webRoot.liveTabsExpanded ? webRoot.safeLiveTabs.slice(0, 6) : []
                delegate: Rectangle {
                    id: liveTabRow
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: 34
                    radius: S.DS.rControl
                    color: liveTabMa.containsMouse ? S.DS.washSubtle : "transparent"
                    Behavior on color { ColorAnimation { duration: S.DS.dur(80) } }
                    activeFocusOnTab: true
                    Keys.onReturnPressed: webRoot.openLiveTab(liveTabRow.modelData)
                    Keys.onSpacePressed: webRoot.openLiveTab(liveTabRow.modelData)

                    MouseArea {
                        id: liveTabMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: webRoot.openLiveTab(liveTabRow.modelData)
                    }

                    RowLayout {
                        anchors { fill: parent; leftMargin: 6; rightMargin: 6 }
                        spacing: 8

                        S.TGlyph {
                            text: "public"
                            size: 15
                            ink: "meta"
                        }

                        S.TText {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: liveTabRow.modelData.title
                            textFormat: Text.PlainText
                            role: "row"
                            size: 13
                            ink: "main"
                            elide: Text.ElideRight
                        }

                        S.TText {
                            text: liveTabRow.modelData.domain
                            textFormat: Text.PlainText
                            role: "meta"
                            size: 13
                            ink: "meta"
                            elide: Text.ElideRight
                            Layout.maximumWidth: 160
                        }
                    }
                }
            }

            Rectangle {
                visible: !!webRoot.activeSource
                Layout.fillWidth: true
                Layout.topMargin: 4
                implicitHeight: 2
                radius: 1
                color: S.DS.washSubtle
            }
        }

        // ── Compact Inline Source Selector + Draft reply + Open in browser ──
        RowLayout {
            visible: !!webRoot.activeSource
            Layout.fillWidth: true
            spacing: 6

            S.TButton {
                visible: !!webRoot.activeSource
                compact: true
                variant: webRoot.sourcePickerOpen ? "subtle" : "word"
                icon: webRoot.activeSource?.privateTab ? "visibility_off" : "public"
                text: webRoot.sources.length > 1
                    ? `${webRoot.activeSource?.domain || "Web page"} · ${webRoot.sources.length} pages ▾`
                    : (webRoot.activeSource?.domain || "Web page")
                onClicked: {
                    if (webRoot.sources.length > 1) {
                        webRoot.sourcePickerOpen = !webRoot.sourcePickerOpen;
                    }
                }
            }

            Item { Layout.fillWidth: true }

            S.TButton {
                objectName: "webDraftReplyBtn"
                visible: !!(webRoot.activeSource && !webRoot.activeSource.privateTab && !webRoot.activeSource.needsSignIn)
                compact: true
                variant: "word"
                icon: "edit_note"
                text: "Draft reply"
                onClicked: webRoot.draftReplyFromPage()
            }

            S.TButton {
                compact: true
                variant: "word"
                icon: "open_in_new"
                text: "Open in browser"
                enabled: !!(webRoot.activeSource && webRoot.isSafeHttpUrl(webRoot.activeSource.url))
                onClicked: webRoot.openInThyris(webRoot.activeSource?.url)
            }
        }

        // Quiet inline source list (shown only when user opens the source selector)
        Flow {
            visible: webRoot.sourcePickerOpen && webRoot.sources.length > 1
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: webRoot.sourcePickerOpen ? webRoot.sources : []
                delegate: S.TFilterChip {
                    required property var modelData
                    required property int index
                    label: modelData.domain || modelData.title
                    icon: modelData.privateTab ? "visibility_off" : "public"
                    active: index === webRoot.activeSourceIndex
                    onClicked: {
                        webRoot.activeSourceIndex = index;
                        webRoot.sourcePickerOpen = false;
                    }
                }
            }
        }

        // ── Editorial Underline Mode Bar (Reader | Key facts | Tables | Watch) ──
        RowLayout {
            visible: !!webRoot.activeSource
            Layout.fillWidth: true
            spacing: 16

            Repeater {
                model: [
                    { label: "Reader" },
                    { label: (webRoot.keyHighlights.length > 0 ? webRoot.keyHighlights.length : webRoot.aggregatedClaims.length) > 0
                        ? `Key facts (${webRoot.keyHighlights.length > 0 ? webRoot.keyHighlights.length : webRoot.aggregatedClaims.length})`
                        : "Key facts" },
                    { label: webRoot.detectedTables.length > 0 ? `Tables (${webRoot.detectedTables.length})` : "Tables" },
                    { label: "Watch" }
                ]
                delegate: Item {
                    id: modeTab
                    required property var modelData
                    required property int index
                    readonly property bool active: index === webRoot.modeIndex

                    implicitWidth: modeLbl.implicitWidth + 4
                    implicitHeight: 28
                    activeFocusOnTab: true
                    Keys.onReturnPressed: webRoot.modeIndex = modeTab.index
                    Keys.onSpacePressed: webRoot.modeIndex = modeTab.index

                    S.TText {
                        id: modeLbl
                        anchors { left: parent.left; top: parent.top; topMargin: 2 }
                        text: modelData.label
                        role: "row"
                        size: 13
                        wght: modeTab.active ? 580 : 460
                        ink: modeTab.active ? "main" : "sec"
                    }

                    Rectangle {
                        visible: modeTab.active
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                        height: 2
                        radius: 1
                        color: S.DS.inkMain
                    }

                    MouseArea {
                        id: modeMa
                        anchors { fill: parent; margins: -4 }
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: webRoot.modeIndex = modeTab.index
                    }
                }
            }

            Item { Layout.fillWidth: true }
        }

        // ── Private Tab / Sign-In Guard ──
        Rectangle {
            visible: !!(webRoot.activeSource && (webRoot.activeSource.privateTab || webRoot.activeSource.needsSignIn))
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: S.DS.rCard
            color: S.DS.washTray

            ColumnLayout {
                anchors.centerIn: parent
                width: Math.min(parent.width - 48, 360)
                spacing: 10

                S.TGlyph {
                    Layout.alignment: Qt.AlignHCenter
                    text: webRoot.activeSource?.privateTab ? "visibility_off" : "lock"
                    size: 28
                    ink: "accent"
                }
                S.TText {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: webRoot.activeSource?.privateTab
                        ? "Private browser tab is kept private"
                        : "This page asks you to sign in"
                    role: "section"
                    size: 16
                    wght: 560
                    ink: "main"
                    wrapMode: Text.Wrap
                }
                S.TText {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: webRoot.activeSource?.privateTab
                        ? "Assistant never reads private browser tabs. Open it directly in your browser if you want to inspect it."
                        : "Assistant never touches passwords or logins. Sign in directly inside your browser, then return here."
                    role: "meta"
                    size: 13
                    ink: "sec"
                    wrapMode: Text.Wrap
                }
                S.TButton {
                    Layout.alignment: Qt.AlignHCenter
                    variant: "primary"
                    icon: "open_in_new"
                    text: "Continue in browser"
                    onClicked: webRoot.openInThyris(webRoot.activeSource?.url)
                }
            }
        }

        // ── Empty State (calm hint when browsing live tabs or before opening a page) ──
        Item {
            visible: !webRoot.activeSource
            Layout.fillWidth: true
            Layout.fillHeight: true

            ColumnLayout {
                anchors.centerIn: parent
                width: Math.min(parent.width - 48, 340)
                spacing: 8
                S.TGlyph {
                    visible: webRoot.safeLiveTabs.length === 0
                    Layout.alignment: Qt.AlignHCenter
                    text: "public"
                    size: 26
                    ink: "meta"
                }
                S.TText {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: webRoot.safeLiveTabs.length > 0
                        ? "Click an open tab above or search the web"
                        : "No web pages open yet"
                    role: webRoot.safeLiveTabs.length > 0 ? "meta" : "section"
                    size: webRoot.safeLiveTabs.length > 0 ? 13 : 15
                    wght: webRoot.safeLiveTabs.length > 0 ? 450 : 540
                    ink: webRoot.safeLiveTabs.length > 0 ? "sec" : "main"
                    wrapMode: Text.Wrap
                }
                S.TText {
                    visible: webRoot.safeLiveTabs.length === 0
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: "Search above or sync your open browser tabs. Pages open here with Reader, Key facts, Tables, and Watch."
                    role: "meta"
                    size: 13
                    ink: "meta"
                    wrapMode: Text.Wrap
                }
            }
        }

        // ═══════════════════════════════════════════════════════════════════
        // MODE 0: CLEAN EDITORIAL READER (borderless reading plane)
        // ═══════════════════════════════════════════════════════════════════
        ColumnLayout {
            visible: !!webRoot.activeSource && !webRoot.activeSource.privateTab && !webRoot.activeSource.needsSignIn && webRoot.modeIndex === 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10

            S.SearchInput {
                Layout.fillWidth: true
                placeholder: "Search pages…"
                text: webRoot.searchQuery
                onEdited: v => webRoot.searchQuery = v
                onCleared: webRoot.searchQuery = ""
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 8

                S.TText {
                    Layout.fillWidth: true
                    text: webRoot.humanPageSubtitle(webRoot.activeSource)
                    textFormat: Text.PlainText
                    role: "meta"
                    size: 13
                    ink: "meta"
                    elide: Text.ElideRight
                }

                S.TText {
                    readonly property string t: String(webRoot.activeSource?.title ?? "").trim()
                    readonly property string panelTitle: String(webRoot.view?.title ?? "").trim()
                    visible: t.length > 0 && t.toLowerCase() !== panelTitle.toLowerCase()
                    Layout.fillWidth: true
                    text: t
                    textFormat: Text.PlainText
                    role: "section"
                    size: 17
                    wght: 580
                    ink: "main"
                    wrapMode: Text.Wrap
                }

                ListView {
                    id: readerList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 6
                    model: visible ? webRoot.readerPassages : []
                    ScrollBar.vertical: StyledScrollBar {}

                    delegate: Rectangle {
                        id: passItem
                        required property var modelData
                        required property int index
                        readonly property string hKey: `${webRoot.activeSource?.id || "w"}:${modelData.idx}`
                        readonly property bool isHighlighted: !!webRoot.highlights[hKey]
                        readonly property bool isSel: webRoot.selectedPassageIdx === modelData.idx

                        width: readerList.width
                        implicitHeight: passCol.implicitHeight + 14
                        radius: S.DS.rControl
                        color: passItem.isSel ? S.DS.washActive
                            : passItem.isHighlighted ? S.DS.washBubble
                            : (passMa.containsMouse ? S.DS.washTray : "transparent")
                        Behavior on color { ColorAnimation { duration: S.DS.dur(90) } }

                        MouseArea {
                            id: passMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: webRoot.selectedPassageIdx = (passItem.isSel ? -1 : modelData.idx)
                        }

                        ColumnLayout {
                            id: passCol
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 8; rightMargin: 8 }
                            spacing: 6

                            S.TText {
                                Layout.fillWidth: true
                                text: modelData.text
                                textFormat: Text.PlainText
                                role: modelData.kind === "h" ? "section" : "row"
                                size: modelData.kind === "h" ? 15 : 14
                                wght: modelData.kind === "h" ? 560 : 440
                                ink: modelData.kind === "q" ? "accent" : (modelData.kind === "h" ? "main" : "sec")
                                wrapMode: Text.Wrap
                            }

                            Flow {
                                visible: passItem.isSel
                                Layout.fillWidth: true
                                spacing: 6

                                S.TButton {
                                    compact: true
                                    variant: "primary"
                                    text: "Quote into document"
                                    onClicked: webRoot.quoteIntoDoc(modelData.text, webRoot.activeSource?.domain)
                                }
                                S.TButton {
                                    compact: true
                                    variant: "subtle"
                                    text: passItem.isHighlighted ? "Unhighlight" : "Highlight"
                                    onClicked: webRoot.toggleHighlight(webRoot.activeSource?.id || "w", modelData.idx)
                                }
                                S.TButton {
                                    compact: true
                                    variant: "word"
                                    text: "Ask"
                                    onClicked: webRoot.askAboutPassage(modelData.text, modelData.idx, passItem)
                                }
                                S.TButton {
                                    compact: true
                                    variant: "word"
                                    text: "Watch value"
                                    onClicked: {
                                        webRoot.watchCondition = `Watch change on: ${modelData.text.slice(0, 96)}`;
                                        webRoot.modeIndex = 3;
                                    }
                                }
                            }
                        }
                    }
                }

                S.TText {
                    visible: webRoot.readerPassages.length === 0
                    text: webRoot.searchQuery.length > 0 ? "No passages match that search." : "No readable article text found for this page."
                    role: "meta"
                    size: 13
                    ink: "meta"
                }
            }
        }

        // ═══════════════════════════════════════════════════════════════════
        // MODE 1: KEY FACTS (Side-by-Side Source Comparison + Key Highlights)
        // ═══════════════════════════════════════════════════════════════════
        Flickable {
            visible: !!webRoot.activeSource && !webRoot.activeSource.privateTab && !webRoot.activeSource.needsSignIn && webRoot.modeIndex === 1
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: claimsCol.implicitHeight + 16
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: StyledScrollBar {}

            ColumnLayout {
                id: claimsCol
                width: parent.width
                spacing: 14

                // Side-by-side comparison directly on the raised sheet (zero box-in-box!)
                Repeater {
                    model: webRoot.modeIndex === 1 ? webRoot.contradictions : []
                    delegate: ColumnLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 12

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            S.TGlyph { text: "compare_arrows"; size: 16; ink: "accent" }
                            S.TText {
                                Layout.fillWidth: true
                                text: modelData.topic || "Different numbers found"
                                textFormat: Text.PlainText
                                role: "row"
                                size: 14
                                wght: 580
                                ink: "accent"
                                elide: Text.ElideRight
                            }
                        }

                        // Open two-column split separated by whitespace + subtle vertical rhythm
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 18

                            // Left source column (directly on sheet)
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                Layout.alignment: Qt.AlignTop
                                spacing: 6

                                S.TText {
                                    Layout.fillWidth: true
                                    text: modelData.domain
                                    textFormat: Text.PlainText
                                    role: "meta"
                                    size: 13
                                    wght: 520
                                    ink: "meta"
                                    elide: Text.ElideRight
                                }
                                S.TText {
                                    Layout.fillWidth: true
                                    text: modelData.shortVal || modelData.fact
                                    textFormat: Text.PlainText
                                    role: "section"
                                    size: 18
                                    wght: 620
                                    tabular: true
                                    ink: "main"
                                    wrapMode: Text.Wrap
                                }
                                S.TText {
                                    Layout.fillWidth: true
                                    text: `“${modelData.quote || modelData.fact}”`
                                    textFormat: Text.PlainText
                                    role: "meta"
                                    size: 13
                                    ink: "sec"
                                    wrapMode: Text.Wrap
                                }
                                S.TButton {
                                    Layout.topMargin: 2
                                    compact: true
                                    variant: "subtle"
                                    text: "Use this in brief"
                                    onClicked: webRoot.quoteIntoDoc(modelData.quote || modelData.fact, modelData.domain)
                                }
                            }

                            Rectangle {
                                visible: modelData.counterSource.length > 0 || modelData.counterQuote.length > 0
                                Layout.fillHeight: true
                                Layout.preferredWidth: 2
                                radius: 1
                                color: S.DS.washSubtle
                            }

                            // Right source column (directly on sheet)
                            ColumnLayout {
                                visible: modelData.counterSource.length > 0 || modelData.counterQuote.length > 0
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                Layout.alignment: Qt.AlignTop
                                spacing: 6

                                S.TText {
                                    Layout.fillWidth: true
                                    text: modelData.counterSource || "Second page"
                                    textFormat: Text.PlainText
                                    role: "meta"
                                    size: 13
                                    wght: 520
                                    ink: "meta"
                                    elide: Text.ElideRight
                                }
                                S.TText {
                                    Layout.fillWidth: true
                                    text: modelData.counterShortVal || modelData.counterQuote
                                    textFormat: Text.PlainText
                                    role: "section"
                                    size: 18
                                    wght: 620
                                    tabular: true
                                    ink: "main"
                                    wrapMode: Text.Wrap
                                }
                                S.TText {
                                    Layout.fillWidth: true
                                    text: `“${modelData.counterQuote}”`
                                    textFormat: Text.PlainText
                                    role: "meta"
                                    size: 13
                                    ink: "sec"
                                    wrapMode: Text.Wrap
                                }
                                S.TButton {
                                    Layout.topMargin: 2
                                    compact: true
                                    variant: "subtle"
                                    text: "Use this in brief"
                                    onClicked: webRoot.quoteIntoDoc(modelData.counterQuote, modelData.counterSource || "Second page")
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.topMargin: 6
                            implicitHeight: 2
                            radius: 1
                            color: S.DS.washSubtle
                        }
                    }
                }

                // Verified structured facts
                Repeater {
                    model: webRoot.modeIndex === 1 ? webRoot.verifiedClaims : []
                    delegate: Item {
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: claimRow.implicitHeight + 12

                        RowLayout {
                            id: claimRow
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 4; rightMargin: 4 }
                            spacing: 10

                            S.TGlyph { text: "check_circle"; size: 15; ink: "success"; Layout.alignment: Qt.AlignTop; Layout.topMargin: 2 }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                S.TText {
                                    Layout.fillWidth: true
                                    text: modelData.fact
                                    textFormat: Text.PlainText
                                    role: "row"
                                    size: 14
                                    wght: 520
                                    ink: "main"
                                    wrapMode: Text.Wrap
                                }
                                S.TText {
                                    Layout.fillWidth: true
                                    text: modelData.quote.length > 0 ? `${modelData.domain} · “${modelData.quote}”` : modelData.domain
                                    textFormat: Text.PlainText
                                    role: "meta"
                                    size: 13
                                    ink: "meta"
                                    wrapMode: Text.Wrap
                                }
                            }

                            S.TButton {
                                compact: true
                                variant: "word"
                                text: "Add to brief"
                                onClicked: webRoot.quoteIntoDoc(modelData.quote || modelData.fact, modelData.domain)
                            }
                        }
                    }
                }

                // Key highlights from saved pages — open borderless rows directly on the sheet
                ColumnLayout {
                    visible: webRoot.keyHighlights.length > 0
                    Layout.fillWidth: true
                    spacing: 4

                    S.TText {
                        Layout.bottomMargin: 4
                        text: "Key highlights from saved pages"
                        role: "meta"
                        size: 13
                        wght: 560
                        ink: "meta"
                    }

                    Repeater {
                        model: webRoot.modeIndex === 1 ? webRoot.keyHighlights : []
                        delegate: Rectangle {
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: hlRow.implicitHeight + 16
                            radius: S.DS.rControl
                            color: hlHover.hovered ? S.DS.washSubtle : "transparent"
                            Behavior on color { ColorAnimation { duration: S.DS.dur(80) } }

                            HoverHandler { id: hlHover }

                            RowLayout {
                                id: hlRow
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 6; rightMargin: 4 }
                                spacing: 10

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    S.TText {
                                        Layout.fillWidth: true
                                        text: modelData.text
                                        textFormat: Text.PlainText
                                        role: "row"
                                        size: 13
                                        ink: "main"
                                        wrapMode: Text.Wrap
                                    }
                                    S.TText {
                                        text: modelData.domain
                                        textFormat: Text.PlainText
                                        role: "meta"
                                        size: 13
                                        ink: "meta"
                                    }
                                }

                                S.TButton {
                                    compact: true
                                    variant: "word"
                                    text: "Add to brief"
                                    onClicked: webRoot.quoteIntoDoc(modelData.text, modelData.domain)
                                }
                            }
                        }
                    }
                }

                Item {
                    visible: webRoot.aggregatedClaims.length === 0 && webRoot.keyHighlights.length === 0
                    Layout.fillWidth: true
                    implicitHeight: 96
                    S.TText {
                        anchors.centerIn: parent
                        width: parent.width - 32
                        horizontalAlignment: Text.AlignHCenter
                        text: "No key facts gathered yet. Highlight any passage in Reader or ask Assistant to check facts."
                        role: "meta"
                        size: 13
                        ink: "meta"
                        wrapMode: Text.Wrap
                    }
                }
            }
        }

        // ═══════════════════════════════════════════════════════════════════
        // MODE 2: TABLES & LINKED FILES
        // ═══════════════════════════════════════════════════════════════════
        Flickable {
            visible: !!webRoot.activeSource && !webRoot.activeSource.privateTab && !webRoot.activeSource.needsSignIn && webRoot.modeIndex === 2
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: domCol.implicitHeight + 16
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: StyledScrollBar {}

            ColumnLayout {
                id: domCol
                width: parent.width
                spacing: 10

                Repeater {
                    model: webRoot.modeIndex === 2 ? webRoot.detectedTables : []
                    delegate: Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: tblCardCol.implicitHeight + 22
                        radius: S.DS.rCard
                        color: S.DS.washWell

                        ColumnLayout {
                            id: tblCardCol
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                            spacing: 8

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    S.TText {
                                        Layout.fillWidth: true
                                        text: modelData.title
                                        textFormat: Text.PlainText
                                        role: "row"
                                        size: 14
                                        wght: 560
                                        ink: "main"
                                        elide: Text.ElideRight
                                    }
                                    S.TText {
                                        text: `${modelData.rows.length} rows × ${modelData.columns.length} columns`
                                        role: "meta"
                                        size: 13
                                        tabular: true
                                        ink: "meta"
                                    }
                                }
                                S.TButton {
                                    compact: true
                                    variant: "primary"
                                    text: "Open as table →"
                                    onClicked: webRoot.importTableToSheet(modelData)
                                }
                            }

                            Repeater {
                                model: modelData.rows.slice(0, 3)
                                delegate: RowLayout {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Repeater {
                                        model: Array.isArray(modelData) ? modelData.slice(0, 4) : []
                                        delegate: S.TText {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            text: String(modelData ?? "")
                                            textFormat: Text.PlainText
                                            role: "mono"
                                            size: 13
                                            ink: "sec"
                                            elide: Text.ElideRight
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Repeater {
                    model: webRoot.modeIndex === 2 ? webRoot.linkedFiles : []
                    delegate: Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: fileRow.implicitHeight + 18
                        radius: S.DS.rCard
                        color: S.DS.washTray

                        RowLayout {
                            id: fileRow
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                            spacing: 10

                            S.TGlyph { text: "description"; size: 18; ink: "accent" }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                S.TText {
                                    Layout.fillWidth: true
                                    text: String(modelData.name ?? "Linked file")
                                    textFormat: Text.PlainText
                                    role: "row"
                                    size: 14
                                    wght: 540
                                    ink: "main"
                                    elide: Text.ElideMiddle
                                }
                                S.TText {
                                    Layout.fillWidth: true
                                    text: `${modelData.size ? modelData.size + " · " : ""}From browser · ${webRoot.activeSource?.domain || ""}`
                                    textFormat: Text.PlainText
                                    role: "meta"
                                    size: 13
                                    ink: "meta"
                                    elide: Text.ElideRight
                                }
                            }

                            S.TButton {
                                compact: true
                                variant: "subtle"
                                text: "Download in browser"
                                onClicked: webRoot.saveLinkedFile(modelData)
                            }
                        }
                    }
                }

                Item {
                    visible: webRoot.detectedTables.length === 0 && webRoot.linkedFiles.length === 0
                    Layout.fillWidth: true
                    implicitHeight: 96
                    S.TText {
                        anchors.centerIn: parent
                        width: parent.width - 32
                        horizontalAlignment: Text.AlignHCenter
                        text: "No tables or linked files found on this page."
                        role: "meta"
                        size: 13
                        ink: "meta"
                        wrapMode: Text.Wrap
                    }
                }
            }
        }

        // ═══════════════════════════════════════════════════════════════════
        // MODE 3: WATCH FOR CHANGES
        // ═══════════════════════════════════════════════════════════════════
        ColumnLayout {
            visible: !!webRoot.activeSource && !webRoot.activeSource.privateTab && !webRoot.activeSource.needsSignIn && webRoot.modeIndex === 3
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 12

            S.TText {
                text: "Watch this page for changes"
                role: "section"
                size: 15
                wght: 560
                ink: "main"
            }

            S.TText {
                Layout.fillWidth: true
                text: "Checks this page automatically and lets you know only when something changes."
                role: "meta"
                size: 13
                ink: "sec"
                wrapMode: Text.Wrap
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 62
                radius: S.DS.rControl
                color: S.DS.washWell

                ColumnLayout {
                    anchors { fill: parent; margins: 10 }
                    spacing: 4
                    S.TText { text: "What to watch for"; role: "meta"; size: 13; ink: "meta" }
                    TextInput {
                        Layout.fillWidth: true
                        renderType: Text.NativeRendering
                        color: S.DS.inkMain
                        selectionColor: webRoot.accentSelection
                        selectedTextColor: S.DS.inkMain
                        font.family: S.DS.fontMain
                        font.pixelSize: 13
                        text: webRoot.watchCondition
                        onTextEdited: webRoot.watchCondition = text
                        clip: true
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                S.TText { text: "Check every"; role: "row"; size: 13; ink: "sec" }
                Item { Layout.fillWidth: true }
                S.TSegmented {
                    model: ["Hourly", "Every 6h", "Daily"]
                    currentIndex: webRoot.watchCadenceIdx
                    onActivated: idx => webRoot.watchCadenceIdx = idx
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                S.TButton {
                    objectName: "webWatchStartBtn"
                    variant: "primary"
                    icon: "notifications_active"
                    text: "Start watching page"
                    onClicked: webRoot.createPageWatchRoutine()
                }

                S.TButton {
                    objectName: "webWatchCheckBtn"
                    variant: "subtle"
                    icon: "refresh"
                    text: webRoot.watchChecking ? "Checking…" : "Check for changes"
                    enabled: !webRoot.watchChecking
                    onClicked: webRoot.checkWatchForChanges()
                }

                Item { Layout.fillWidth: true }
            }

            S.TText {
                visible: webRoot.statusLine.length > 0
                Layout.fillWidth: true
                text: webRoot.statusLine
                textFormat: Text.PlainText
                role: "meta"
                size: 13
                ink: webRoot.watchDiffResult?.changed ? "accent" : "success"
                wrapMode: Text.Wrap
            }

            // Honest inline Before → After page-change diff (directly on the raised sheet, PlainText)
            ColumnLayout {
                objectName: "webWatchDiffSection"
                visible: !!webRoot.watchDiffResult
                Layout.fillWidth: true
                Layout.topMargin: 4
                spacing: 6

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 2
                    radius: 1
                    color: S.DS.washSubtle
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    S.TGlyph {
                        text: webRoot.watchDiffResult?.changed ? "compare_arrows" : "check_circle"
                        size: 15
                        ink: webRoot.watchDiffResult?.changed ? "accent" : "success"
                    }

                    S.TText {
                        Layout.fillWidth: true
                        text: webRoot.watchDiffResult?.changed ? "Before → After" : "No changes yet"
                        role: "row"
                        size: 13
                        wght: 560
                        ink: webRoot.watchDiffResult?.changed ? "accent" : "sec"
                    }

                    S.TButton {
                        visible: !!(webRoot.watchDiffResult?.changed)
                        compact: true
                        variant: "word"
                        text: "Update baseline"
                        onClicked: {
                            webRoot.saveWatchBaseline(webRoot.activeSource);
                            webRoot.watchDiffResult = { changed: false, beforeLines: [], afterLines: [], summary: "Baseline updated", checkedAt: Date.now() };
                            webRoot.statusLine = "Baseline updated";
                        }
                    }
                }

                Repeater {
                    model: (webRoot.modeIndex === 3 && webRoot.watchDiffResult?.changed) ? webRoot.watchDiffResult.beforeLines : []
                    delegate: S.TText {
                        required property string modelData
                        Layout.fillWidth: true
                        text: `− ${modelData}`
                        textFormat: Text.PlainText
                        role: "meta"
                        size: 13
                        ink: "meta"
                        font.strikeout: true
                        wrapMode: Text.Wrap
                    }
                }

                Repeater {
                    model: (webRoot.modeIndex === 3 && webRoot.watchDiffResult?.changed) ? webRoot.watchDiffResult.afterLines : []
                    delegate: S.TText {
                        required property string modelData
                        Layout.fillWidth: true
                        text: `+ ${modelData}`
                        textFormat: Text.PlainText
                        role: "row"
                        size: 13
                        wght: 520
                        ink: "main"
                        wrapMode: Text.Wrap
                    }
                }
            }

            Item { Layout.fillHeight: true }
        }
    }
}

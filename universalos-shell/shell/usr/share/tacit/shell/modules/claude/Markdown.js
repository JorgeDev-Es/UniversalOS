.pragma library

// Agent markdown to the HTML subset Qt's rich text draws, so spacing and colour are ours:
// Qt's own MarkdownText gives no line height, bare inline code, 40px list indents and link
// blue. Fenced code and GFM tables can be split out via splitMarkdownBlocks() for native
// CodeBlock / horizontally scrollable table rendering; toHtml() also keeps a clean HTML
// table fallback for rich-text callers.
// Lists and quotes are tables: that is the only way to set their indent and marker colour.
// Single newlines stay line breaks, as the agent's terminal renderer keeps them.
//
// t: { text, strong, dim, link, code, codeBg, rule, mono, size, codeSize, lh, gap, h1, h2, h3 }

function esc(s) {
    return String(s ?? "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}

function escAttr(s) {
    return esc(s).replace(/"/g, "&quot;").replace(/'/g, "&#39;");
}

function sanitizeHref(raw) {
    const cleaned = String(raw ?? "").replace(/[\u0000-\u001f\u007f]/g, "").trim();
    if (!cleaned.length)
        return "";
    // Reject dangerous URI schemes (javascript:, data:, vbscript:, etc.); allow http(s), mailto, file, or schemeless relative/anchor links
    const schemeM = cleaned.match(/^([a-zA-Z][a-zA-Z0-9+.-]*):/);
    if (schemeM) {
        const scheme = schemeM[1].toLowerCase();
        if (scheme !== "http" && scheme !== "https" && scheme !== "mailto" && scheme !== "file")
            return "";
    }
    return escAttr(cleaned);
}

// Parse [label](url) with balanced parentheses inside url (e.g. Wikipedia Foo_(bar))
function replaceMarkdownLinks(s, links) {
    let out = "";
    let i = 0;
    const len = s.length;
    while (i < len) {
        if (s[i] === "[") {
            let j = i + 1;
            let bracketDepth = 1;
            let validLabel = false;
            while (j < len && s[j] !== "\n") {
                if (s[j] === "\\") {
                    j += 2;
                    continue;
                }
                if (s[j] === "[") bracketDepth++;
                else if (s[j] === "]") {
                    bracketDepth--;
                    if (bracketDepth === 0) {
                        validLabel = true;
                        break;
                    }
                }
                j++;
            }
            if (validLabel && j > i + 1 && j + 1 < len && s[j + 1] === "(") {
                const label = s.slice(i + 1, j);
                let k = j + 2;
                let url = "";
                let matched = false;
                if (k < len && s[k] === "<") {
                    const closeAngle = s.indexOf(">", k + 1);
                    if (closeAngle > k + 1 && closeAngle + 1 < len && s[closeAngle + 1] === ")" && s.slice(k + 1, closeAngle).indexOf("\n") < 0) {
                        url = s.slice(k + 1, closeAngle);
                        k = closeAngle + 2;
                        matched = true;
                    }
                }
                if (!matched) {
                    let parenDepth = 1;
                    let uStart = k;
                    while (k < len && !/\s/.test(s[k])) {
                        if (s[k] === "\\" && k + 1 < len) {
                            k += 2;
                            continue;
                        }
                        if (s[k] === "(") {
                            parenDepth++;
                        } else if (s[k] === ")") {
                            parenDepth--;
                            if (parenDepth === 0) {
                                url = s.slice(uStart, k).replace(/\\([()])/g, "$1");
                                k++;
                                matched = true;
                                break;
                            }
                        }
                        k++;
                    }
                }
                if (matched && url.length > 0) {
                    links.push([label, url]);
                    out += "\u0002" + (links.length - 1) + "\u0002";
                    i = k;
                    continue;
                }
            }
        }
        out += s[i];
        i++;
    }
    return out;
}

function replaceBareUrls(s, t, urls) {
    return s.replace(/(^|[\s(])((?:https?:\/\/|file:\/\/)[^\s<\]]+)/g, (m, pre, rawUrl) => {
        let url = rawUrl;
        let trail = "";
        while (url.length > 0) {
            const last = url[url.length - 1];
            if (/[.,;:!?'"\]]/.test(last)) {
                trail = last + trail;
                url = url.slice(0, -1);
            } else if (last === ")") {
                const opens = (url.match(/\(/g) || []).length;
                const closes = (url.match(/\)/g) || []).length;
                if (closes > opens) {
                    trail = last + trail;
                    url = url.slice(0, -1);
                } else {
                    break;
                }
            } else {
                break;
            }
        }
        if (!/^(?:https?:\/\/|file:\/\/)\S+/.test(url))
            return m;
        const safeHref = sanitizeHref(url.replace(/&amp;/g, "&"));
        if (!safeHref.length)
            return m;
        urls.push(`<a href="${safeHref}" style="color:${t.link}; text-decoration:underline">${url}</a>`);
        return pre + "\u0003" + (urls.length - 1) + "\u0003" + trail;
    });
}

function isLinkifiableFileCode(rawCode) {
    const c = String(rawCode ?? "").trim();
    if (c.length < 3 || c.length > 260)
        return false;
    if (/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(c) && !/^file:\/\//i.test(c))
        return false;
    return /^(?:file:\/\/|\/|~\/|\.\.?\/)?[^\s<>"'|*?`]+\.(?:md|markdown|pdf|csv|tsv|xlsx?|json|txt|html?|png|jpe?g|webp|svg|docx?|pptx?)$/i.test(c);
}

// codes: the code spans taken out, shared with a link's label, which holds their placeholders when it comes back here
function inline(s, t, codes = [], inLink = false) {
    s = String(s ?? "");
    s = s.replace(/`([^`\n]+)`/g, (m, c) => { codes.push(c); return "\u0001" + (codes.length - 1) + "\u0001"; });
    const links = [];
    s = replaceMarkdownLinks(s, links);
    s = esc(s);
    // the anchors wait behind placeholders too: "__init__" or "_next_" inside a URL must not reach the emphasis passes
    const urls = [];
    s = replaceBareUrls(s, t, urls);
    s = s.replace(/\*\*([^*\n]+)\*\*/g, `<span style="font-weight:600; color:${t.strong}">$1</span>`);
    s = s.replace(/__([^_\n]+)__/g, `<span style="font-weight:600; color:${t.strong}">$1</span>`);
    s = s.replace(/(^|[^*\w])\*([^*\s][^*\n]*?)\*(?![*\w])/g, "$1<i>$2</i>");
    s = s.replace(/(^|[^_\w])_([^_\s][^_\n]*?)_(?![_\w])/g, "$1<i>$2</i>");
    s = s.replace(/~~([^~\n]+)~~/g, "<s>$1</s>");
    s = s.replace(/\u0003(\d+)\u0003/g, (m, i) => urls[i]);
    s = s.replace(/\u0002(\d+)\u0002/g, (m, i) => {
        const inner = inline(links[i][0], t, codes, true);
        const safeHref = sanitizeHref(links[i][1]);
        if (!safeHref.length)
            return inner;
        return `<a href="${safeHref}" style="color:${t.link}; text-decoration:underline">${inner}</a>`;
    });
    // Inline code in monospace + distinct tone; optional background only when a caller asks for one
    // (Qt RichText draws inline background-color as a sharp unrounded box with no padding).
    // When padded with thin spaces, omit trailing space before punctuation (Qt breaks lines after any space).
    const codeBg = t.codeBg ? `; background-color:${t.codeBg}` : "";
    s = s.replace(/\u0001(\d+)\u0001([.,;:!?)]?)/g, (m, i, p) => {
        const padL = t.codeBg ? "&#8201;" : "";
        const padR = t.codeBg && !p ? "&#8201;" : "";
        const rawCode = codes[i];
        const spanHtml = `<span style="font-family:'${t.mono}'; font-size:${t.codeSize}px; color:${t.code}${codeBg}">${padL}${esc(rawCode)}${padR}</span>`;
        if (!inLink && isLinkifiableFileCode(rawCode)) {
            const safeHref = sanitizeHref(String(rawCode).trim());
            if (safeHref.length > 0)
                return `<a href="${safeHref}" style="color:${t.link}; text-decoration:underline">${spanHtml}</a>${p}`;
        }
        return `${spanHtml}${p}`;
    });
    return s;
}

function toInlineHtml(s, t) {
    return inline(String(s ?? ""), t);
}

function para(inner, t, extra) {
    return `<p style="margin-top:0px; margin-bottom:${t.gap}px; line-height:${t.lh}%;${extra ?? ""}">${inner}</p>`;
}

const LIST = /^(\s*)([-*+]|\d+[.)])\s+(.*)$/;
const RULE = /^\s*([-*_])(\s*\1){2,}\s*$/;
// a closing run of # needs a space before it: "## Learning C#" keeps its #
const HEAD = /^(#{1,6})\s+(.*?)(?:\s+#+)?\s*$/;

function isTableDelimiter(line) {
    const s = String(line ?? "").trim();
    if (s.indexOf("-") < 0 || s.indexOf("|") < 0)
        return false;
    return /^\|?\s*:?-{2,}:?\s*(?:\|\s*:?-{2,}:?\s*)*\|?$/.test(s);
}

function hasUnescapedPipe(line) {
    const s = String(line ?? "");
    let inBackticks = 0;
    for (let i = 0; i < s.length; i++) {
        const ch = s[i];
        if (ch === "\\" && inBackticks === 0) {
            i++;
            continue;
        }
        if (ch === "`") {
            let run = 1;
            while (i + run < s.length && s[i + run] === "`") run++;
            if (inBackticks === 0) inBackticks = run;
            else if (inBackticks === run) inBackticks = 0;
            i += run - 1;
            continue;
        }
        if (ch === "|" && inBackticks === 0)
            return true;
    }
    return false;
}

// Split a GFM table row respecting escaped `\|` and inline backtick spans `` `a|b` ``.
function splitTableCells(line) {
    let s = String(line ?? "").trim();
    if (s.startsWith("|"))
        s = s.slice(1);
    // Strip trailing unescaped pipe
    let bsCount = 0;
    for (let k = s.length - 2; k >= 0 && s[k] === "\\"; k--) bsCount++;
    if (s.endsWith("|") && bsCount % 2 === 0)
        s = s.slice(0, -1);

    const out = [];
    let cur = "";
    let inBackticks = 0;
    for (let i = 0; i < s.length; i++) {
        const ch = s[i];
        if (ch === "\\" && inBackticks === 0 && i + 1 < s.length && s[i + 1] === "|") {
            cur += "|";
            i++;
            continue;
        }
        if (ch === "`") {
            let run = 1;
            while (i + run < s.length && s[i + run] === "`") run++;
            if (inBackticks === 0) inBackticks = run;
            else if (inBackticks === run) inBackticks = 0;
            cur += s.slice(i, i + run);
            i += run - 1;
            continue;
        }
        if (ch === "|" && inBackticks === 0) {
            out.push(cur.trim());
            cur = "";
            continue;
        }
        cur += ch;
    }
    out.push(cur.trim());
    return out;
}

function parseAlignments(sepLine, colCount) {
    const raw = splitTableCells(sepLine);
    const out = [];
    for (let c = 0; c < colCount; c++) {
        const cell = String(raw[c] ?? "").trim();
        const leftColon = cell.startsWith(":");
        const rightColon = cell.endsWith(":");
        if (leftColon && rightColon) out.push("center");
        else if (rightColon) out.push("right");
        else out.push("left");
    }
    return out;
}

// Pure GFM table parser shared by toHtml() fallback and native horizontally-scrollable QML tables.
function parseGfmTable(linesInput, startIndex) {
    const lines = Array.isArray(linesInput) ? linesInput : String(linesInput ?? "").replace(/\r/g, "").split("\n");
    const i0 = Number(startIndex ?? 0);
    if (i0 < 0 || i0 + 1 >= lines.length)
        return null;
    if (!hasUnescapedPipe(lines[i0]) || !isTableDelimiter(lines[i0 + 1]))
        return null;

    const rawHead = splitTableCells(lines[i0]);
    if (rawHead.length === 0)
        return null;

    let i = i0 + 2;
    const rawRows = [];
    while (i < lines.length) {
        const l = lines[i];
        if (!l.trim().length) break;
        if (RULE.test(l) || HEAD.test(l) || /^\s*>/.test(l) || /^\s*(`{3,}|~{3,})/.test(l)) break;
        if (!hasUnescapedPipe(l)) break;
        rawRows.push(splitTableCells(l));
        i++;
    }

    let colCount = rawHead.length;
    for (let r = 0; r < rawRows.length; r++) {
        if (rawRows[r].length > colCount)
            colCount = rawRows[r].length;
    }
    const headers = [];
    for (let c = 0; c < colCount; c++)
        headers.push(c < rawHead.length ? rawHead[c] : "");

    const rows = [];
    for (let r = 0; r < rawRows.length; r++) {
        const normRow = [];
        for (let c = 0; c < colCount; c++)
            normRow.push(c < rawRows[r].length ? rawRows[r][c] : "");
        rows.push(normRow);
    }

    const alignments = parseAlignments(lines[i0 + 1], colCount);
    return { headers: headers, alignments: alignments, rows: rows, next: i };
}

// Split markdown into typed segments: prose, fenced code, and GFM tables.
function splitMarkdownBlocks(raw) {
    const src = String(raw ?? "").replace(/\r\n/g, "\n").replace(/\r/g, "\n");
    if (src.length === 0)
        return [];
    const lines = src.split("\n");
    const segments = [];
    let proseLines = [];

    function flushProse() {
        if (proseLines.length === 0) return;
        const text = proseLines.join("\n");
        proseLines = [];
        if (text.trim().length > 0)
            segments.push({ kind: "prose", lang: "", content: text });
    }

    let i = 0;
    while (i < lines.length) {
        const line = lines[i];
        const fenceM = line.match(/^\s*(`{3,}|~{3,})\s*([^\s`~]*)[ \t]*$/);
        if (fenceM) {
            flushProse();
            const fenceChar = fenceM[1][0];
            const fenceLen = fenceM[1].length;
            const lang = String(fenceM[2] ?? "");
            const codeLines = [];
            i++;
            const closeRe = new RegExp(`^\\s*${fenceChar}{${fenceLen},}\\s*$`);
            while (i < lines.length && !closeRe.test(lines[i])) {
                codeLines.push(lines[i]);
                i++;
            }
            if (i < lines.length)
                i++;
            segments.push({ kind: "code", lang: lang, content: codeLines.join("\n") });
            continue;
        }
        const tbl = parseGfmTable(lines, i);
        if (tbl) {
            flushProse();
            segments.push({
                kind: "table",
                lang: "",
                headers: tbl.headers,
                alignments: tbl.alignments,
                rows: tbl.rows,
                raw: lines.slice(i, tbl.next).join("\n")
            });
            i = tbl.next;
            continue;
        }
        proseLines.push(line);
        i++;
    }
    flushProse();
    return segments.length > 0 ? segments : [{ kind: "prose", lang: "", content: src }];
}

function startsBlock(line, nextLine) {
    if (LIST.test(line) || HEAD.test(line) || RULE.test(line) || /^\s*>/.test(line))
        return true;
    if (nextLine !== undefined && hasUnescapedPipe(line) && isTableDelimiter(nextLine))
        return true;
    return /^\s*\|/.test(line);
}

function list(lines, i, t) {
    const base = LIST.exec(lines[i])[1].length;
    const ordered = /\d/.test(LIST.exec(lines[i])[2]);
    // counted on from the number it starts at: a list split by a code block goes on at 3, not at 1 again
    const first = ordered ? parseInt(LIST.exec(lines[i])[2], 10) : 1;
    let rows = "";
    let n = 0;
    while (i < lines.length) {
        const m = LIST.exec(lines[i]);
        if (!m || m[1].length < base) break;
        if (m[1].length > base) {   // a nested list belongs to the item above
            const sub = list(lines, i, t);
            rows = rows.replace(/<\/td><\/tr>$/, sub.html + "</td></tr>");
            i = sub.next;
            continue;
        }
        n++;
        let body = m[3];
        i++;
        while (i < lines.length && lines[i].trim().length && !LIST.test(lines[i]) && !startsBlock(lines[i].replace(/^\s+/, ""), lines[i + 1]) && /^\s/.test(lines[i])) {
            body += "\n" + lines[i].trim();
            i++;
        }
        let isTask = false;
        let taskChecked = false;
        if (!ordered) {
            const taskM = /^\[([ xX])\](?:\s+([\s\S]*))?$/.exec(body);
            if (taskM) {
                isTask = true;
                taskChecked = taskM[1].toLowerCase() === "x";
                body = taskM[2] ?? "";
            }
        }
        const marker = ordered ? `${first + n - 1}.` : (isTask ? (taskChecked ? "☑" : "☐") : "•");
        const colW = ordered ? 26 : (isTask ? 20 : 16);
        const markerStyle = ordered
            ? `font-variant-numeric:tabular-nums; color:${t.dim}`
            : (isTask && taskChecked ? `color:${t.link}` : `color:${t.dim}`);
        const ig = t.itemGap ?? 4;
        const bodyExtra = isTask && taskChecked ? ` margin-bottom:${ig}px; color:${t.dim};` : ` margin-bottom:${ig}px;`;
        rows += `<tr><td width="${colW}" valign="top" style="${markerStyle}">${para(marker, t, ` margin-bottom:${ig}px;`)}</td>`
            + `<td valign="top">${para(inline(body, t).replace(/\n/g, "<br/>"), t, bodyExtra)}</td></tr>`;
        while (i < lines.length && !lines[i].trim().length && i + 1 < lines.length && LIST.test(lines[i + 1]) && LIST.exec(lines[i + 1])[1].length >= base) i++;
    }
    return { html: `<table cellspacing="0" cellpadding="0" style="margin-top:6px; margin-bottom:${t.gap - 2}px">${rows}</table>`, next: i };
}

function table(lines, i, t) {
    const parsed = parseGfmTable(lines, i);
    if (!parsed)
        return { html: "", next: i + 1 };
    const head = parsed.headers;
    const aligns = parsed.alignments;
    const n = Math.max(1, head.length);
    // rules between rows only, drawn as one-pixel rows (Qt has no per-side cell borders);
    // per-side padding is explicit because Qt rich text ignores 4-value CSS padding shorthand.
    const ruleRow = `<tr><td colspan="${n}" height="1" style="background-color:${t.rule}; font-size:1px; line-height:1px; padding-top:0px; padding-right:0px; padding-bottom:0px; padding-left:0px"></td></tr>`;
    const pad = "padding-top:8px; padding-right:12px; padding-bottom:8px; padding-left:0px";
    let html = `<table cellspacing="0" cellpadding="0" style="margin-top:4px; margin-bottom:${t.gap + 4}px"><tr>`
        + head.map((c, ci) => {
            const al = aligns[ci] || "left";
            return `<td align="${al}" style="${pad}; text-align:${al}; font-weight:600; color:${t.strong}">${inline(c, t)}</td>`;
        }).join("") + "</tr>" + ruleRow;
    for (let r = 0; r < parsed.rows.length; r++) {
        const row = parsed.rows[r];
        html += "<tr>" + row.map((c, ci) => {
            const al = aligns[ci] || "left";
            return `<td align="${al}" style="${pad}; text-align:${al}">${inline(c, t)}</td>`;
        }).join("") + "</tr>" + ruleRow;
    }
    return { html: html + "</table>", next: parsed.next };
}

function stripLastBlockBottomMargin(blockHtml) {
    // Strip margin-bottom only on the opening tag of the final top-level block so prose ends flush
    return blockHtml.replace(/^(<(?:p|table)\b[^>]*\bstyle="[^"]*?)margin-bottom:[^;"']+/i, "$1margin-bottom:0px");
}

// A row is built again each time it scrolls back into view: the same message is converted once and kept
// (by its text and the colours it was drawn with), up to 3000 of them.
var htmlCache = ({});
var htmlCount = 0;
function toHtml(md, t) {
    const key = [t.text, t.strong, t.dim, t.link, t.code, t.codeBg, t.rule, t.mono, t.codeSize, t.lh, t.gap, t.itemGap ?? 4, t.h1 ?? 22, t.h2 ?? 18, t.h3 ?? 16].join("\u0002") + "\u0001" + md;
    const hit = htmlCache[key];
    if (hit !== undefined)
        return hit;
    if (++htmlCount > 3000) { htmlCache = ({}); htmlCount = 1; }
    return (htmlCache[key] = toHtmlUncached(md, t));
}

function toHtmlUncached(md, t) {
    const lines = String(md ?? "").replace(/\r/g, "").split("\n");
    const h1Size = t.h1 ?? 22;
    const h2Size = t.h2 ?? 18;
    const h3Size = t.h3 ?? 16;
    const blocks = [];
    let i = 0;
    while (i < lines.length) {
        const line = lines[i];
        if (!line.trim().length) { i++; continue; }
        let m;
        if ((m = HEAD.exec(line))) {
            const size = m[1].length === 1 ? h1Size : m[1].length === 2 ? h2Size : h3Size;
            const headBottom = m[1].length === 1 ? t.gap : Math.round(t.gap / 2);
            blocks.push(`<p style="margin-top:${blocks.length ? t.gap + 8 : 0}px; margin-bottom:${headBottom}px; font-size:${size}px; line-height:128%; font-weight:600; color:${t.strong}">${inline(m[2], t)}</p>`);
            i++;
        } else if (RULE.test(line)) {
            // font-size:1px + line-height:1px + explicit 0px padding keeps the empty cell a 1 px hairline in QTextTable
            blocks.push(`<table width="100%" cellspacing="0" cellpadding="0" style="margin-top:${Math.round(t.gap / 2)}px; margin-bottom:${t.gap}px"><tr><td height="1" style="background-color:${t.rule}; font-size:1px; line-height:1px; padding-top:0px; padding-right:0px; padding-bottom:0px; padding-left:0px"></td></tr></table>`);
            i++;
        } else if (/^\s*>/.test(line)) {
            const quote = [];
            while (i < lines.length && /^\s*>/.test(lines[i])) quote.push(lines[i++].replace(/^\s*>\s?/, ""));
            blocks.push(`<table cellspacing="0" cellpadding="0" style="margin-bottom:${t.gap}px"><tr><td width="3" style="background-color:${t.dim}"></td>`
                + `<td width="12"></td><td style="color:${t.dim}">${toHtml(quote.join("\n"), t)}</td></tr></table>`);
        } else if (i + 1 < lines.length && hasUnescapedPipe(line) && isTableDelimiter(lines[i + 1])) {
            const r = table(lines, i, t);
            blocks.push(r.html);
            i = r.next;
        } else if (LIST.test(line)) {
            const r = list(lines, i, t);
            blocks.push(r.html);
            i = r.next;
        } else {
            const body = [];
            while (i < lines.length && lines[i].trim().length && !(body.length && startsBlock(lines[i], lines[i + 1]))) body.push(lines[i++].trim());
            blocks.push(para(inline(body.join("\n"), t).replace(/\n/g, "<br/>"), t));
        }
    }
    if (blocks.length > 0)
        blocks[blocks.length - 1] = stripLastBlockBottomMargin(blocks[blocks.length - 1]);
    return blocks.join("");
}

// as typed: Qt's rich text folds runs of spaces and drops a line's leading ones unless told to keep them (Highlight.js)
function plain(text) {
    return "<span style=\"white-space:pre-wrap\">" + esc(text).replace(/\n/g, "<br/>") + "</span>";
}

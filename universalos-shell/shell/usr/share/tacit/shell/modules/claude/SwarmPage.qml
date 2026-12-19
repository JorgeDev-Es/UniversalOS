import QtQuick
import QtQuick.Controls
import Quickshell
import qs.modules.common
import qs.modules.common.functions
import qs.modules.stratum as S
import "ActivityWords.js" as Words
import "Markdown.js" as Md

/**
 * An Antigravity native swarm in the side panel's Agents trail: Team (outcome groups with
 * live-first worker rows, recent handoffs, progress reel, retired & coordinator disclosures),
 * Board (filterable, expandable markdown handoff stream with clickable #seq citations & return),
 * and Graph (spatial SwarmGraph topology + weighted handoff ledger).
 */
PanelPage {
    id: sp
    bodyHeight: col.implicitHeight
    readonly property var p: sp.pane
    readonly property var swarm: (sp.p.swarms ?? []).find(s => s.swarm === sp.entry.id) ?? (sp.p.swarms ?? [])[0] ?? null
    readonly property var allMembers: sp.swarm?.agents ?? []
    readonly property var workers: sp.allMembers.filter(m => m.role !== "coordinator" && !m.roleWorker && m.swarmStatus !== "killed")
    readonly property var retired: sp.allMembers.filter(m => !m.roleWorker && m.swarmStatus === "killed")
    readonly property var roleWorkers: sp.allMembers.filter(m => m.roleWorker === true)
    readonly property var coordinator: sp.allMembers.find(m => m.role === "coordinator") ?? null
    readonly property var attention: sp.swarm?.attention ?? []
    readonly property var relay: sp.swarm?.relay ?? []
    readonly property var latestRelay: sp.relay.length ? sp.relay[sp.relay.length - 1] : null
    readonly property var recentRelays: {
        const list = (sp.relay ?? []).filter(r => r && r.from !== "monitor");
        return list.slice(-2).reverse();
    }
    readonly property var threads: sp.swarm?.threads ?? []

    readonly property color accentInk: S.DS.accent
    readonly property color alertInk: S.DS.risk
    readonly property color alertWash: Qt.rgba(Qt.color(S.DS.risk).r, Qt.color(S.DS.risk).g, Qt.color(S.DS.risk).b, 0.10)
    readonly property color alertHover: Qt.rgba(Qt.color(S.DS.risk).r, Qt.color(S.DS.risk).g, Qt.color(S.DS.risk).b, 0.15)

    // Suppress separate top banner when a single stalled worker is already pinned at row #1 of Team
    readonly property bool showTopAttentionBanner: sp.attention.length > 1
        || (sp.attention.length === 1 && !(sp.attention[0].agent ?? "").length)

    // Deduplicate identical worker errors into one calm Incident Strip (`Each fact said once`)
    readonly property var groupedAttention: {
        const list = sp.attention ?? [];
        const groups = [];
        const byKey = {};
        for (const a of list) {
            if (!a) continue;
            const kind = String(a.kind ?? "error");
            const detail = sp.cleanPreviewNoise(a.detail ?? "").trim();
            const key = `${kind}|${detail}`;
            if (byKey[key]) {
                byKey[key].items.push(a);
                if (a.agent && !byKey[key].agents.includes(a.agent)) byKey[key].agents.push(a.agent);
            } else {
                const g = { kind: kind, detail: detail, title: String(a.title ?? ""), items: [a], agents: a.agent ? [a.agent] : [], seq: a.seq ?? 0 };
                byKey[key] = g;
                groups.push(g);
            }
        }
        return groups.map(g => {
            const n = g.items.length;
            const isStream = /stream was interrupted|server restart|cancellation/i.test(g.detail);
            const title = n > 1
                ? (g.kind === "quota" ? `${n} workers hit a model quota limit`
                   : isStream ? `${n} workers interrupted`
                   : `${n} workers stopped on the same error`)
                : g.title;
            return {
                kind: g.kind,
                title: title,
                detail: g.detail,
                count: n,
                canResume: g.kind !== "decision" && g.agents.length > 0,
                agent: n === 1 ? (g.agents[0] ?? "") : "",
                seq: g.seq
            };
        });
    }

    readonly property var sharedAttentionDetails: {
        const map = {};
        if (!sp.showTopAttentionBanner) return map;
        for (const g of sp.groupedAttention) {
            if (g.count > 1 && g.detail.length > 0) map[g.detail] = true;
        }
        return map;
    }

    readonly property var orderedThreads: {
        const list = sp.threads ?? [];
        if (list.length < 2) return list;
        const rank = t => {
            const ms = (t.members ?? []).map(n => sp.memberByName(n)).filter(x => !!x);
            if (ms.some(m => m.state === "failed") || t.state === "failed") return 0;
            if (ms.some(m => m.state === "running") || t.state === "running") return 1;
            if (ms.some(m => m.state === "waiting") || t.state === "waiting") return 2;
            return 3;
        };
        return list.map((t, i) => ({ t, i, r: rank(t) }))
            .sort((a, b) => a.r - b.r || a.i - b.i)
            .map(x => x.t);
    }

    // Separate multi-member outcome groups (>=2) from 1-member tasks so 1-member tasks never bloat vertical headers
    readonly property var multiThreads: (sp.orderedThreads ?? []).filter(t => {
        const ms = (t.members ?? []).map(n => sp.memberByName(n)).filter(x => !!x);
        return ms.length >= 2;
    })
    readonly property var soloThreadItems: {
        const out = [];
        for (const t of (sp.orderedThreads ?? [])) {
            const ms = (t.members ?? []).map(n => sp.memberByName(n)).filter(x => !!x);
            if (ms.length === 1) {
                const raw = String(t.title ?? "").trim();
                const title = raw.length ? raw.charAt(0).toUpperCase() + raw.slice(1) : "";
                out.push({ m: ms[0], threadTitle: title });
            }
        }
        return out;
    }

    readonly property string homeDir: Quickshell.env("HOME") ?? ""
    function homeShort(s) {
        const str = String(s ?? "");
        return sp.homeDir.length ? str.split(sp.homeDir + "/").join("~/") : str;
    }
    function cleanPreviewNoise(s) {
        return sp.homeShort(s)
            .replace(/~\/dev\/tacit-fix\//g, "")
            .replace(/\b([0-9a-f]{7})[0-9a-f]{33}\b/g, "$1")
            .replace(/\s*\([^()]{32,}\)/g, "")
            .replace(/\s*\(`?[0-9a-f]{7,10}`?(?:,\s*`?[0-9a-f]{7,10}`?)+\)/g, "")
            .replace(/\s+([,.;:])/g, "$1");
    }

    readonly property var mdTokens: ({
        text: S.DS.inkSec.toString(),
        strong: S.DS.inkMain.toString(),
        dim: S.DS.inkMeta.toString(),
        link: sp.accentInk.toString(),
        code: S.DS.inkMain.toString(),
        codeBg: "",
        rule: S.DS.hairlineSoft.toString(),
        mono: S.DS.fontCode,
        codeSize: 13,
        lh: 140,
        gap: 10,
        itemGap: 10,
        h1: 16,
        h2: 15,
        h3: 14
    })

    function stripLead(raw) {
        let s = String(raw ?? "").trim();
        while (s.startsWith("@")) {
            const m = s.match(/^@[A-Za-z0-9_.\-#]+[\s,:–—-]*/);
            if (!m) break;
            s = s.slice(m[0].length);
        }
        s = s.replace(/^[*`_]*\[done(?:-[^\]]*)?\][*`_]*[\s:–—-]*/i, "");
        return s.trim();
    }

    function postSplit(raw, maxChars, maxLines) {
        const cap = maxChars > 0 ? maxChars : 175;
        const lineCap = maxLines > 0 ? maxLines : 2;
        const stopAt = Math.max(60, cap - 16);
        const full = sp.homeShort(raw)
            .replace(/\b([0-9a-f]{7})[0-9a-f]{33}\b/g, "$1")
            .trim()
            .replace(/\n{3,}/g, "\n\n");
        const compact = (sp.cleanPreviewNoise ? sp.cleanPreviewNoise(raw) : sp.homeShort(raw)).trim().replace(/\n{3,}/g, "\n\n");
        const rawLines = compact.split("\n");
        const outLines = [];
        let chars = 0;
        let clipped = false;
        for (let i = 0; i < rawLines.length; i++) {
            const line = rawLines[i].replace(/\s+$/, "");
            if (!line.trim().length) continue;
            if (outLines.length >= lineCap || chars >= stopAt) {
                clipped = true;
                break;
            }
            const rem = cap - chars;
            if (outLines.length > 0 && rem < 28) {
                clipped = true;
                break;
            }
            if (line.length > rem) {
                let cut = line.lastIndexOf(" ", rem);
                if (cut < Math.min(44, rem)) cut = rem;
                const chunk = line.slice(0, cut).replace(/[\s,;:\-•*`]+$/, "");
                if (chunk.length > 0 && !/^\s*(?:\d+[.)]?|[-*•])\s*$/.test(chunk)) outLines.push(chunk);
                clipped = true;
                break;
            }
            if (i + 1 < rawLines.length && (outLines.length === lineCap - 1 || chars + line.length >= cap - 15) && /^\s*(?:\d+[.)]|[-*•])\s*$/.test(line)) {
                clipped = true;
                break;
            }
            outLines.push(line);
            chars += line.length;
        }
        while (clipped && outLines.length > 1 && /^\s*(?:\d+[.)]|[-*•])\s*$/.test(outLines[outLines.length - 1])) {
            outLines.pop();
        }
        let preview = outLines.join("\n").replace(/(?:\s*\d+[.)]|\s*[-,;:])+$/, "").replace(/\s+$/, "");
        if (clipped) {
            if ((preview.match(/`/g) ?? []).length % 2 === 1) {
                const idx = preview.lastIndexOf("`");
                if (idx >= 0) preview = preview.slice(0, idx).replace(/[\s,;:\-]+$/, "");
            }
            if ((preview.match(/\*\*/g) ?? []).length % 2 === 1) {
                const idx = preview.lastIndexOf("**");
                if (idx >= 0) preview = preview.slice(0, idx).replace(/[\s,;:\-]+$/, "");
            }
            preview = preview.replace(/\n\s*(?:\d+[.)]?|[-*•])\s*$/, "").replace(/(?:\s*\d+[.)]|\s*[-,;:])+$/, "").replace(/\s+$/, "");
            preview = preview.replace(/[.:;,\-]+(\*\*)$/, "$1").replace(/\.+$/, "") + "…";
        }
        return { preview: preview, full: full, clipped: clipped };
    }

    function postBodyText(m) {
        if (!m) return "";
        if (typeof m.body === "string" && m.body.length > 0) return m.body;
        const stripped = sp.stripLead(m.text ?? "");
        return stripped.length ? stripped : (m.text ?? "");
    }
    function postHtml(m, expanded) {
        const isRoutine = m && m.agent === "coordinator" && m.done !== true;
        const rawText = sp.postBodyText(m).replace(/`(@[A-Za-z0-9_.-]+)`/g, "$1");
        const p = sp.postSplit(rawText, isRoutine ? 124 : 175, isRoutine ? 1 : 2);
        let html = Md.toHtml(expanded ? p.full : p.preview, sp.mdTokens);
        const refs = m?.refs ?? [];
        if (refs.length > 0) {
            const refSet = new Set(refs.map(n => String(n)));
            html = html.replace(/(<[^>]+>)|#(\d+)\b/g, (all, tag, num) => {
                if (tag) return tag;
                if (!refSet.has(num)) return all;
                return `<a href="seq:${num}" style="color:${sp.mdTokens.link}; font-weight:600; text-decoration:underline">#${num}</a>`;
            });
        }
        return html;
    }
    function routineDigest(m) {
        return sp.cleanPreviewNoise(sp.postBodyText(m))
            .replace(/`|\*\*/g, "")
            .replace(/\s*\n+\s*/g, " ")
            .trim();
    }
    function extraRefs(m, expanded) {
        const refs = (m?.refs ?? []).slice(0, 6);
        if (!refs.length) return [];
        const isRoutine = m && m.agent === "coordinator" && m.done !== true;
        const p = sp.postSplit(sp.postBodyText(m), isRoutine ? 124 : 175, isRoutine ? 1 : 2);
        const shown = expanded ? p.full : p.preview;
        return refs.filter(n => !new RegExp(`#${n}\\b`).test(shown));
    }
    function postClipped(m) {
        const isRoutine = m && m.agent === "coordinator" && m.done !== true;
        return sp.postSplit(sp.postBodyText(m), isRoutine ? 58 : 175, isRoutine ? 1 : 2).clipped;
    }
    function postRecipients(m) {
        if (!m) return "";
        if (m.all) return "all";
        const to = (m.to ?? []).filter(n => n !== m.agent);
        const chs = (m.channelMentions ?? []).map(c => "#" + c);
        if (to.length > 0 || chs.length > 0) return to.concat(chs).slice(0, 3).join(", ");
        const ms = (m.mentions ?? []).filter(n => n !== m.agent);
        return ms.slice(0, 2).join(", ");
    }
    function isRoleNoise(m) {
        if (!m || m.kind === "control") return false;
        if (m.roleOnly === true) return true;
        const roleNames = sp.roleWorkers.map(r => r.name);
        if (roleNames.includes(m.agent)) return true;
        const to = m.to ?? [];
        if (!m.all && to.length > 0 && to.every(n => roleNames.includes(n))) return true;
        return false;
    }

    // Preserved helper contract for grouping adjacent messages from the same sender within 10 minutes
    function groupedWithPrev(i) {
        if (i <= 0) return false;
        const cur = sp.filteredMessages[i];
        const prev = sp.filteredMessages[i - 1];
        if (!cur || !prev || cur.kind === "control" || prev.kind === "control") return false;
        if (cur.agent !== prev.agent) return false;
        if ((cur.channel || "main") !== (prev.channel || "main")) return false;
        if (cur.ts > 0 && prev.ts > 0 && Math.abs(cur.ts - prev.ts) > 600000) return false;
        return true;
    }

    readonly property var reel: sp.swarm?.reel ?? []
    readonly property var channels: sp.swarm?.channels ?? []
    readonly property int postCount: sp.swarm?.postCount ?? 0
    readonly property int headSeq: sp.swarm?.head ?? 0
    readonly property string tab: sp.entry.f.tab ?? "team"
    readonly property string filterMember: sp.entry.f.member ?? ""
    readonly property string filterChannel: sp.entry.f.channel ?? ""
    readonly property bool filterPeerOnly: sp.entry.f.peerOnly === true
    readonly property bool showRolePosts: sp.entry.f.showRole === true
    property bool filterMenuOpen: false
    function bump() { sp.entryChanged(); }

    function memberByName(name) {
        return sp.allMembers.find(m => m.name === name) ?? null;
    }

    function setTab(t) {
        if (sp.tab === t) return;
        sp.filterMenuOpen = false;
        sp.entry.f.tab = t;
        sp.bump();
        sp.unseenPosts = 0;
        sp.highlightSeq = 0;
        sp.jumpReturnSeq = 0;
        sp.flick.contentY = 0;
        if (t === "board") sp.loadBoard(false);
        else if (t === "graph" && !sp.boardLoaded && !(sp.swarm?.edges?.length > 0)) sp.loadBoard(false);
    }

    // ── Board lazy loading ──────────────────────────────────────────────────
    property var boardMessages: []
    property string boardRev: ""
    property bool boardBusy: false
    property bool boardLoaded: false
    property string boardError: ""
    property int unseenPosts: 0
    property int seenHead: 0
    property int highlightSeq: 0
    property int jumpReturnSeq: 0
    property int pendingJumpSeq: 0
    property bool autoScroll: false

    function loadBoard(force) {
        if (!sp.p?.host?.connected || !sp.p.sessionId.length || !sp.swarm) return;
        if (sp.boardBusy && !force) return;
        const sid = sp.p.sessionId;
        const swId = sp.swarm.swarm;
        sp.boardBusy = true;
        sp.p.host.request({ op: "swarm_board", id: sid, swarm: swId, rev: force ? "" : sp.boardRev }, m => {
            sp.boardBusy = false;
            if (sp.p.sessionId !== sid || sp.swarm?.swarm !== swId) return;
            if (m.ev !== "swarm_board") { sp.boardError = m.message ?? ""; return; }
            sp.boardError = "";
            sp.boardLoaded = true;
            if (m.unchanged) {
                if (sp.pendingJumpSeq > 0) sp.applyJump();
                return;
            }
            const prevHead = sp.seenHead;
            sp.boardRev = m.rev ?? "";
            sp.boardMessages = m.messages ?? [];
            const newHead = m.head ?? 0;
            sp.seenHead = newHead;
            if (sp.pendingJumpSeq > 0) {
                Qt.callLater(sp.applyJump);
            } else if (sp.tab === "board" && prevHead > 0 && newHead > prevHead && sp.flick.contentY > 140) {
                sp.unseenPosts += (newHead - prevHead);
            }
        });
    }

    onHeadSeqChanged: {
        if (sp.tab === "board" && sp.swarm) sp.loadBoard(false);
    }

    function jumpToSeq(seq, fromSeq) {
        if (!seq || seq <= 0) return;
        sp.pendingJumpSeq = seq;
        if (fromSeq && fromSeq > 0 && fromSeq !== seq) sp.jumpReturnSeq = fromSeq;
        sp.unseenPosts = 0;
        sp.entry.f[`msg-${seq}`] = true;
        if (sp.tab !== "board") sp.entry.f.tab = "board";
        sp.bump();
        if (sp.boardLoaded && sp.boardMessages.some(m => m.seq === seq)) {
            Qt.callLater(sp.applyJump);
        } else {
            sp.loadBoard(true);
        }
    }

    function applyJump() {
        const seq = sp.pendingJumpSeq;
        if (!seq) return;
        let inShown = sp.filteredMessages.some(m => m.seq === seq);
        if (!inShown) {
            const target = sp.boardMessages.find(m => m.seq === seq);
            let changed = false;
            if (sp.filterMember.length || sp.filterChannel.length || sp.filterPeerOnly) {
                sp.entry.f.member = "";
                sp.entry.f.channel = "";
                sp.entry.f.peerOnly = false;
                changed = true;
            }
            if (target && sp.isRoleNoise(target) && !sp.showRolePosts) {
                sp.entry.f.showRole = true;
                changed = true;
            }
            if (changed) {
                sp.bump();
                Qt.callLater(sp.applyJump);
                return;
            }
        }
        const idx = sp.filteredMessages.findIndex(m => m.seq === seq);
        if (idx < 0) { sp.pendingJumpSeq = 0; return; }
        const it = boardRep.itemAt(idx);
        if (!it) { Qt.callLater(sp.applyJump); return; }
        sp.pendingJumpSeq = 0;
        sp.highlightSeq = seq;
        const y = it.mapToItem(sp.flick.contentItem, 0, 0).y;
        sp.wantY = -1;
        sp.autoScroll = true;
        sp.flick.contentY = Math.max(0, Math.min(Math.max(0, sp.flick.contentHeight - sp.flick.height), y - 56));
        sp.autoScroll = false;
    }

    function returnFromJump() {
        const back = sp.jumpReturnSeq;
        sp.jumpReturnSeq = 0;
        sp.highlightSeq = 0;
        if (back > 0) sp.jumpToSeq(back, 0);
        else sp.toTop();
    }

    function toTop() {
        sp.wantY = -1;
        sp.autoScroll = true;
        sp.flick.contentY = 0;
        sp.autoScroll = false;
        sp.unseenPosts = 0;
        sp.highlightSeq = 0;
        sp.jumpReturnSeq = 0;
    }

    Connections {
        target: sp.flick
        function onContentYChanged() {
            if (!sp.autoScroll && sp.tab === "board" && sp.flick.contentY < 60 && sp.unseenPosts > 0) {
                sp.unseenPosts = 0;
            }
        }
    }

    readonly property int hiddenRoleCount: sp.boardMessages.filter(m => sp.isRoleNoise(m)).length

    readonly property var filteredMessages: {
        let list = sp.boardMessages;
        if (!sp.showRolePosts) list = list.filter(m => !sp.isRoleNoise(m));
        if (sp.filterPeerOnly) list = list.filter(m => m.agent !== "coordinator" && m.kind !== "control");
        if (sp.filterChannel.length) list = list.filter(m => (m.channel || "main") === sp.filterChannel);
        if (sp.filterMember.length) {
            const who = sp.filterMember;
            list = list.filter(m => {
                if (m.agent === who || m.all === true) return true;
                const to = m.to ?? [];
                if (to.length > 0) return to.includes(who);
                return (m.mentions ?? []).includes(who);
            });
        }
        return list.slice().reverse();
    }

    readonly property int boardTabCount: sp.boardLoaded
        ? Math.max(0, sp.boardMessages.filter(m => m.kind !== "control" && !sp.isRoleNoise(m)).length)
        : sp.postCount

    readonly property var filterNames: {
        const active = [];
        const retiredPosted = [];
        for (const m of sp.allMembers) {
            if (m.roleWorker) continue;
            if (m.swarmStatus === "killed") {
                if ((m.posts ?? 0) > 0 && !retiredPosted.includes(m.name)) retiredPosted.push(m.name);
            } else if (!active.includes(m.name)) {
                active.push(m.name);
            }
        }
        return active.concat(retiredPosted);
    }

    function relTime(t, ts, exact) {
        if (ts > 0) {
            const nowMs = sp.p?.now ?? Date.now();
            const diff = Math.max(0, nowMs - ts);
            const mins = Math.floor(diff / 60000);
            const hrs = Math.floor(mins / 60);
            const rel = mins < 1 ? "just now" : mins < 60 ? `${mins}m ago` : hrs < 24 ? `${hrs}h ago` : "";
            if (!exact && rel.length) return rel;
            const d = new Date(ts);
            const now = new Date(nowMs);
            const sameDay = d.getFullYear() === now.getFullYear() && d.getMonth() === now.getMonth() && d.getDate() === now.getDate();
            if (sameDay && rel.length) return `${rel} (${Qt.formatDateTime(d, "hh:mm")})`;
            return Qt.formatDateTime(d, sameDay ? "hh:mm" : "d MMM, hh:mm");
        }
        const s = String(t ?? "");
        return s.length >= 16 ? s.substring(11, 16) : s;
    }

    function stallDuration(m) {
        const since = m?.failure?.since ?? 0;
        if (since <= 0) return "";
        const mins = Math.max(1, Math.round(Math.max(0, (sp.p?.now ?? Date.now()) - since) / 60000));
        return mins < 60 ? `${mins}m` : `${Math.floor(mins / 60)}h ${mins % 60}m`;
    }

    function isStarting(m) {
        return !!m && m.state === "running" && (m.steps ?? 0) === 0 && (m.posts ?? 0) === 0;
    }

    function memberStateWord(m) {
        if (!m) return "";
        if (sp.isStarting(m)) return "Starting";
        if (m.state === "running") return "Working";
        if (m.state === "failed") {
            if (m.failure?.kind === "quota") return "Quota";
            if (m.failure?.kind === "stuck") {
                const d = sp.stallDuration(m);
                return d.length ? `Stalled ${d}` : "Stalled";
            }
            return "Failed";
        }
        if (m.state === "done") return "Done";
        if (m.swarmStatus === "killed") return "Retired";
        return "Waiting";
    }

    // Plain summary line helper (contract tested by praxis-swarms.test.mjs)
    function memberLine(m) {
        if (!m) return "";
        if (m.state === "running") return sp.homeShort(m.activity || m.taskTitle || "Working");
        if (m.state === "failed") return sp.homeShort(m.failure?.text || m.error || "Stopped on an error");
        if (m.swarmStatus === "killed") return m.outcome ? `Retired · ${sp.homeShort(m.outcome)}` : "Retired";
        return sp.homeShort(m.outcome || m.taskTitle || "Waiting on the board");
    }

    // Live-first primary line for Team member rows: enriches polling with latest shipped #seq
    function memberRowLine(m) {
        if (!m) return "";
        const relays = sp.relay ?? [];
        const latestFrom = relays.slice().reverse().find(r => r && r.from === m.name) ?? null;
        if (m.swarmStatus === "killed") return m.outcome ? sp.cleanPreviewNoise(m.outcome) : (m.taskTitle ? sp.cleanPreviewNoise(m.taskTitle) : "Retired");
        if (m.state === "running") {
            const act = sp.cleanPreviewNoise(m.activity || "");
            if (act.length > 0) {
                const lowSig = /^(reading the board|checked the board|checking the board|waiting on the swarm)$/i.test(act.trim());
                if (lowSig && latestFrom) {
                    return latestFrom.done ? `${act} · shipped #${latestFrom.seq}` : `${act} · sent #${latestFrom.seq}`;
                }
                return act;
            }
            return sp.cleanPreviewNoise(m.taskTitle || m.outcome || "Starting");
        }
        if (m.state === "failed") {
            return sp.cleanPreviewNoise(m.taskTitle || m.outcome || "");
        }
        if (m.state !== "done" && latestFrom) {
            const tos = latestFrom.all ? "all" : (latestFrom.to ?? []).slice(0, 2).join(", ");
            const toPart = tos.length ? ` → ${tos}` : "";
            const base = sp.cleanPreviewNoise(m.taskTitle || "");
            return base.length ? `Sent #${latestFrom.seq}${toPart} · ${base}` : `Sent #${latestFrom.seq}${toPart}`;
        }
        return sp.cleanPreviewNoise(m.outcome || m.taskTitle || "Waiting on the board");
    }

    function memberStallNote(m) {
        if (!m || m.state !== "failed") return "";
        if (m.failure?.kind === "stuck") {
            const lastAct = sp.cleanPreviewNoise(m.last?.summary || m.last?.desc || "");
            return lastAct.length ? `Idle mid-turn · last: ${lastAct}` : "Idle mid-turn without handing off";
        }
        const raw = sp.cleanPreviewNoise(m.failure?.text || m.error || "Stopped on an error").trim();
        if (sp.sharedAttentionDetails && sp.sharedAttentionDetails[raw]) return "";
        return raw;
    }

    // Concise unread/post + duration metadata (contract tested by praxis-swarms.test.mjs)
    function memberMeta(m) {
        if (!m) return "";
        const parts = [];
        if ((m.unread ?? 0) > 0 && m.swarmStatus !== "killed" && m.state !== "done") parts.push(`${m.unread} unread`);
        else if ((m.posts ?? 0) > 0) parts.push(`${m.posts} ${m.posts === 1 ? "post" : "posts"}`);
        const t = sp.p.took(m);
        if (t.length) parts.push(t);
        return parts.join(" · ");
    }

    // Right-hand step + post/unread telemetry for Team member rows
    function memberRowMeta(m) {
        if (!m) return "";
        const steps = m.steps ?? 0;
        const posts = m.posts ?? 0;
        const unread = m.unread ?? 0;
        if (steps === 0 && posts === 0) return m.state === "running" ? "0 steps" : "";
        const parts = [`${steps} ${steps === 1 ? "step" : "steps"}`];
        if (unread > 0 && m.swarmStatus !== "killed" && m.state !== "done") parts.push(`${unread} unread`);
        else parts.push(`${posts} ${posts === 1 ? "post" : "posts"}`);
        return parts.join(" · ");
    }

    readonly property string standingHtml: {
        if (!sp.swarm) return "";
        const c = sp.swarm.counts ?? {};
        const ws = sp.workers;
        const nWork = ws.length > 0 ? ws.filter(m => m.state === "running" && !sp.isStarting(m)).length : (c.working ?? 0);
        const nStart = ws.length > 0 ? ws.filter(m => sp.isStarting(m)).length : 0;
        const nDone = ws.length > 0 ? ws.filter(m => m.state === "done").length : (c.done ?? 0);
        const nFail = ws.length > 0 ? ws.filter(m => m.state === "failed").length : (c.failed ?? 0);
        const nWait = ws.length > 0 ? ws.filter(m => m.state !== "running" && m.state !== "done" && m.state !== "failed" && m.state !== "stopped").length : (c.waiting ?? 0);
        const nRet = sp.retired.length > 0 ? sp.retired.length : (c.retired ?? 0);
        const nAttn = Math.max(sp.attention.length, nFail);
        const span = sp.p.took(sp.swarm);
        const parts = [];
        if (nAttn > 0) parts.push(`<font color="${sp.alertInk}">${nAttn} stalled</font>`);
        if (nWork > 0) parts.push(`${nWork} working`);
        if (nStart > 0) parts.push(`${nStart} starting`);
        if (nDone > 0) parts.push(`${nDone} done`);
        if (nWait > 0) parts.push(`${nWait} waiting`);
        if (nRet > 0 && (parts.length === 0 || parts.length <= 2)) parts.push(`${nRet} retired`);
        if (!parts.length) parts.push(sp.swarm.state === "done" ? "Finished" : "Waiting");
        if (span.length) parts.push(span);
        return parts.join(" · ");
    }

    readonly property var navIds: {
        if (sp.tab !== "team") return [];
        const ids = [];
        if (sp.orderedThreads.length > 0) {
            for (const t of sp.orderedThreads) for (const n of t.members ?? []) {
                const m = sp.memberByName(n);
                if (m && m.agent && !ids.includes(m.agent)) ids.push(m.agent);
            }
        } else {
            for (const m of sp.workers) if (m.agent && !ids.includes(m.agent)) ids.push(m.agent);
        }
        return ids;
    }
    function navKey(k) {
        const n = sp.navIds.length;
        if (!n) return false;
        const at = sp.navIds.indexOf(sp.entry.f.cursor ?? "");
        if (k === Qt.Key_Down || k === Qt.Key_Up) {
            sp.entry.f.cursor = sp.navIds[Math.max(0, Math.min(n - 1, at < 0 ? 0 : at + (k === Qt.Key_Down ? 1 : -1)))];
            sp.bump();
            return true;
        }
        if ((k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Right) && at >= 0) {
            sp.p.openAgent(sp.navIds[at]);
            return true;
        }
        return false;
    }

    property string came: ""
    Timer { running: sp.came.length > 0; interval: 1600; onTriggered: sp.came = "" }

    function begin() {
        sp.came = sp.entry.came ?? "";
        if (sp.entry.f.jumpSeq > 0) {
            const seq = sp.entry.f.jumpSeq;
            const fromSeq = sp.entry.f.jumpFrom ?? 0;
            delete sp.entry.f.jumpSeq;
            delete sp.entry.f.jumpFrom;
            sp.jumpToSeq(seq, fromSeq);
        } else if (sp.tab === "board") {
            sp.loadBoard(false);
        }
    }

    component WorkingDot: Item {
        id: wd
        property bool active: true
        width: 14; height: 14
        Rectangle {
            anchors.centerIn: parent
            width: 13; height: 13; radius: 6.5
            color: ColorUtils.transparentize(sp.accentInk, 0.72)
        }
        Rectangle {
            anchors.centerIn: parent
            width: 7; height: 7; radius: 3.5
            color: sp.accentInk
            SequentialAnimation on opacity {
                running: wd.active && wd.visible && (wd.Window.window?.visible ?? true) && Appearance.agentsMoving
                loops: Animation.Infinite
                alwaysRunToEnd: true
                NumberAnimation { to: 0.55; duration: 1300; easing.type: Easing.InOutSine }
                NumberAnimation { to: 1.0; duration: 1300; easing.type: Easing.InOutSine }
            }
        }
    }

    component MemberRow: Item {
        id: mr
        property var m: ({})
        property bool compact: false
        property bool ownSurface: false
        property bool hideState: false
        property string threadTag: ""
        readonly property string descLine: {
            const d = sp.memberRowLine(mr.m);
            if (mr.threadTag.length && (!d.length || !d.toLowerCase().includes(mr.threadTag.toLowerCase())))
                return d.length ? `${mr.threadTag} · ${d}` : mr.threadTag;
            return d;
        }
        readonly property string stallNote: sp.memberStallNote(mr.m)
        readonly property string stateWord: sp.memberStateWord(mr.m)
        readonly property bool isStalled: mr.m.state === "failed"
        readonly property bool isStarting: sp.isStarting(mr.m)
        readonly property bool isWorking: mr.m.state === "running" && !isStarting
        readonly property bool isDone: mr.m.state === "done"
        readonly property bool isRetired: mr.m.swarmStatus === "killed"
        readonly property bool hasWorktree: mr.m.workspaceMode === "share" || mr.m.workspaceMode === "branch"
        readonly property bool isCursor: (sp.entry.f.cursor ?? "") === (mr.m.agent ?? "")
        readonly property bool isCame: sp.came === `agent:${mr.m.agent ?? ""}`
        readonly property bool clickable: (mr.m.agent ?? "").length > 0
        width: parent ? parent.width : 0
        implicitHeight: mrCol.implicitHeight + (mr.compact ? 11 : 14)
        height: implicitHeight
        onIsCursorChanged: if (isCursor) sp.reveal(mr)

        Rectangle {
            anchors { fill: parent; leftMargin: -8; rightMargin: -8 }
            radius: S.DS.rCard
            color: (mr.isStalled && !mr.ownSurface) ? (mrArea.containsMouse ? sp.alertHover : sp.alertWash)
                 : mr.isCame ? S.DS.washActive
                 : (mr.isWorking && !mr.ownSurface && !mr.compact) ? (mrArea.containsMouse ? S.DS.washHover : S.DS.washSubtle)
                 : (mrArea.containsMouse || mr.isCursor) ? S.DS.washHover : "transparent"
            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
        }

        MouseArea {
            id: mrArea
            anchors { fill: parent; leftMargin: -6; rightMargin: -6 }
            hoverEnabled: mr.clickable
            cursorShape: mr.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: if (mr.clickable) sp.p.openAgent(mr.m.agent)
        }

        Item {
            id: markBox
            x: 2
            y: mr.compact ? 6 : 8
            width: 16
            height: 20
            WorkingDot {
                visible: mr.isWorking
                anchors.centerIn: parent
                active: mr.isWorking
            }
            Rectangle {
                visible: !mr.isWorking && !mr.isStarting && !mr.isDone && !mr.isStalled && mr.m.state !== "stopped"
                anchors.centerIn: parent
                width: 7; height: 7; radius: 3.5
                color: S.DS.inkFaint
            }
            S.TGlyph {
                visible: mr.isStalled || mr.isStarting || mr.isDone || mr.m.state === "stopped"
                anchors.centerIn: parent
                text: mr.isStalled ? "warning"
                    : mr.isStarting ? "donut_large"
                    : mr.isDone ? "check"
                    : mr.isRetired ? "history" : "stop_circle"
                size: 15
                ink: mr.isStalled ? "risk"
                   : mr.isDone ? "accent"
                   : mr.isStarting ? "sec"
                   : "meta"
            }
        }

        Column {
            id: mrCol
            anchors { left: markBox.right; leftMargin: 8; right: parent.right; rightMargin: 0; top: parent.top; topMargin: mr.compact ? 5 : 7 }
            spacing: 2

            Item {
                width: parent.width
                height: 21
                Row {
                    id: mrLeftRow
                    anchors { left: parent.left; right: mrRightRow.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    spacing: 5
                    clip: true
                    S.TText {
                        id: mrNameTxt
                        anchors.verticalCenter: parent.verticalCenter
                        text: (mr.m.name || "Member") + (mr.m.name && mr.m.name === sp.swarm?.selfMember ? " · you" : "")
                        textFormat: Text.PlainText
                        role: "row"
                        size: 14
                        wght: mr.isWorking || mr.isStalled ? 580 : mr.isRetired ? 430 : 500
                        ink: mr.isRetired ? "meta"
                           : (mr.isWorking || mr.isStalled || mr.isDone) ? "main" : "sec"
                    }
                    S.TText {
                        id: mrStateSep
                        visible: !mr.compact && !mr.hideState && mr.stateWord.length > 0
                        anchors.verticalCenter: parent.verticalCenter
                        text: "·"
                        role: "meta"
                        size: 13
                        ink: "meta"
                    }
                    S.TText {
                        id: mrStateTxt
                        visible: !mr.compact && !mr.hideState && mr.stateWord.length > 0
                        anchors.verticalCenter: parent.verticalCenter
                        text: mr.stateWord
                        textFormat: Text.PlainText
                        role: "meta"
                        size: 13
                        wght: mr.isWorking || mr.isStalled ? 580 : mr.isDone ? 500 : 440
                        ink: mr.isStalled ? "risk"
                           : mr.isWorking ? "accent"
                           : mr.isDone ? "main"
                           : mr.isStarting ? "sec"
                           : "meta"
                    }
                    S.TText {
                        id: mrWtTxt
                        visible: !mr.compact && mr.hasWorktree && !mr.isStalled
                            && (mrLeftRow.width >= mrNameTxt.implicitWidth + (mrStateSep.visible ? mrStateSep.implicitWidth + mrStateTxt.implicitWidth + 10 : 0) + implicitWidth + 8)
                        anchors.verticalCenter: parent.verticalCenter
                        text: "· isolated copy"
                        textFormat: Text.PlainText
                        role: "meta"
                        size: 13
                        ink: "faint"
                    }
                }
                Row {
                    id: mrRightRow
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    spacing: 9
                    Item {
                        visible: sp.p.canResumeSwarm && mr.isStalled && !mr.isRetired && (mr.m.name ?? "").length > 0
                        anchors.verticalCenter: parent.verticalCenter
                        width: resRow.implicitWidth + 12
                        height: 22
                        Rectangle {
                            anchors.fill: parent
                            radius: S.DS.rControl
                            color: resArea.containsMouse ? S.DS.washActive : S.DS.washSubtle
                            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                        }
                        Row {
                            id: resRow
                            anchors.centerIn: parent
                            spacing: 4
                            S.TGlyph { anchors.verticalCenter: parent.verticalCenter; text: "refresh"; size: 13; ink: "main" }
                            S.TText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: sp.p.isResuming(mr.m.name ?? "") ? "Resuming…" : "Resume"
                                textFormat: Text.PlainText
                                role: "meta"
                                size: 12
                                wght: 560
                                ink: "main"
                            }
                        }
                        MouseArea {
                            id: resArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: sp.p.resumeSwarm(mr.m.name ?? "")
                        }
                    }
                    S.TText {
                        visible: !mr.isStalled && sp.memberRowMeta(mr.m).length > 0
                        anchors.verticalCenter: parent.verticalCenter
                        text: sp.memberRowMeta(mr.m)
                        role: "meta"
                        size: 13
                        tabular: true
                        ink: "meta"
                    }
                    S.TGlyph {
                        visible: mr.clickable
                        anchors.verticalCenter: parent.verticalCenter
                        text: "chevron_right"
                        size: 17
                        ink: mrArea.containsMouse || mr.isCursor ? "main" : "faint"
                    }
                }
            }

            S.TText {
                visible: mr.descLine.length > 0
                width: Math.max(40, parent.width - 24)
                text: mr.descLine
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                elide: Text.ElideRight
                maximumLineCount: 2
                lineHeight: 1.24
                role: "meta"
                size: 13
                ink: mr.isWorking ? "sec" : "meta"
            }

            S.TText {
                visible: mr.stallNote.length > 0
                width: Math.max(40, parent.width - 24)
                textFormat: Text.StyledText
                text: {
                    const s = mr.stallNote;
                    const idx = s.indexOf(" · ");
                    const esc = t => String(t).replace(/&/g, "&amp;").replace(/</g, "&lt;");
                    return idx > 0
                        ? `<font color="${sp.alertInk}"><b>${esc(s.slice(0, idx))}</b></font> · <font color="${S.DS.inkMain}">${esc(s.slice(idx + 3))}</font>`
                        : `<font color="${sp.alertInk}">${esc(s)}</font>`;
                }
                elide: Text.ElideRight
                maximumLineCount: 1
                role: "meta"
                size: 13
                ink: "main"
            }
        }
    }

    component ModeTab: Item {
        id: mt
        property string text: ""
        property int count: -1
        property bool active: false
        signal clicked()
        width: mtRow.implicitWidth + 20
        height: 28
        Rectangle {
            anchors.fill: parent
            radius: S.DS.rControl
            color: mt.active ? S.DS.washActive : mtArea.containsMouse ? S.DS.washHover : "transparent"
            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
        }
        Row {
            id: mtRow
            anchors.centerIn: parent
            spacing: 5
            S.TText {
                anchors.verticalCenter: parent.verticalCenter
                text: mt.text
                role: "meta"
                size: 13
                wght: mt.active ? 580 : 480
                ink: mt.active ? "main" : mtArea.containsMouse ? "main" : "sec"
            }
            S.TText {
                visible: mt.count >= 0
                anchors.verticalCenter: parent.verticalCenter
                text: String(mt.count)
                role: "meta"
                size: 13
                tabular: true
                ink: mt.active ? "accent" : "faint"
            }
        }
        MouseArea { id: mtArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: mt.clicked() }
    }

    component FilterChip: Item {
        id: fc
        property string text: ""
        property bool active: false
        signal clicked()
        width: fcText.implicitWidth + 14
        height: 26
        Rectangle {
            anchors.fill: parent
            radius: S.DS.rChip
            color: fc.active ? S.DS.washActive : fcArea.containsMouse ? S.DS.washHover : "transparent"
            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
        }
        S.TText {
            id: fcText
            anchors.centerIn: parent
            text: fc.text
            textFormat: Text.PlainText
            role: "meta"
            size: 13
            wght: fc.active ? 580 : 440
            ink: fc.active ? "main" : fcArea.containsMouse ? "sec" : "meta"
        }
        MouseArea { id: fcArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: fc.clicked() }
    }

    Column {
        id: col
        width: parent.width
        spacing: 4

        S.TText {
            visible: !sp.swarm
            width: parent.width
            topPadding: 16
            text: "No swarm found for this session."
            role: "row"
            size: 14
            ink: "sec"
        }

        // ── Swarm Header ────────────────────────────────────────────────────
        S.TText {
            visible: !!sp.swarm
            width: parent.width
            topPadding: 2
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: sp.swarm?.title ?? "Swarm"
            role: "section"
            size: 20
            wght: 600
            ink: "main"
        }
        S.TText {
            visible: !!sp.swarm
            width: parent.width
            textFormat: Text.StyledText
            text: sp.standingHtml
            role: "meta"
            size: 13
            tabular: true
            ink: "sec"
        }

        // ── Mode tray: Team | Board | Graph + right-aligned Board filter pill ─
        Item {
            visible: !!sp.swarm
            width: parent.width
            height: 40
            Item {
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                width: modeRow.implicitWidth + 6
                height: 34
                Rectangle {
                    anchors.fill: parent
                    radius: S.DS.rControl + 2
                    color: S.DS.washWell
                }
                Row {
                    id: modeRow
                    anchors.centerIn: parent
                    spacing: 2
                    ModeTab { text: "Team"; count: sp.workers.length > 0 ? sp.workers.length : sp.retired.length; active: sp.tab === "team"; onClicked: sp.setTab("team") }
                    ModeTab { text: "Board"; count: sp.boardTabCount; active: sp.tab === "board"; onClicked: sp.setTab("board") }
                    ModeTab { text: "Graph"; active: sp.tab === "graph"; onClicked: sp.setTab("graph") }
                }
            }
            Item {
                visible: sp.tab === "board" && sp.filterNames.length > 1
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                readonly property bool hasFilter: sp.filterMember.length > 0 || sp.filterPeerOnly
                width: bFiltRow.implicitWidth + 16
                height: 30
                Rectangle {
                    anchors.fill: parent
                    radius: S.DS.rControl
                    color: parent.hasFilter || sp.filterMenuOpen ? S.DS.washActive
                         : bFiltArea.containsMouse ? S.DS.washHover : S.DS.washSubtle
                    Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                }
                Row {
                    id: bFiltRow
                    anchors.centerIn: parent
                    spacing: 4
                    S.TText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: sp.filterMember.length > 0 ? sp.filterMember : sp.filterPeerOnly ? "Peer handoffs" : "All members"
                        textFormat: Text.PlainText
                        role: "meta"
                        size: 13
                        wght: parent.parent.hasFilter || sp.filterMenuOpen ? 540 : 440
                        ink: parent.parent.hasFilter || sp.filterMenuOpen ? "accent"
                           : bFiltArea.containsMouse ? "main" : "sec"
                    }
                    S.TGlyph {
                        anchors.verticalCenter: parent.verticalCenter
                        text: parent.parent.hasFilter ? "close" : (sp.filterMenuOpen ? "expand_less" : "expand_more")
                        size: 15
                        ink: parent.parent.hasFilter || sp.filterMenuOpen ? "accent" : "meta"
                    }
                }
                MouseArea {
                    id: bFiltArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (sp.filterMember.length > 0 || sp.filterPeerOnly) {
                            sp.entry.f.member = "";
                            sp.entry.f.peerOnly = false;
                            sp.filterMenuOpen = false;
                            sp.bump();
                            sp.toTop();
                        } else {
                            sp.filterMenuOpen = !sp.filterMenuOpen;
                        }
                    }
                }
            }
        }

        // ═══════════════════════════════════════════════════════════════════
        // TAB 1: TEAM
        // ═══════════════════════════════════════════════════════════════════
        Column {
            visible: !!sp.swarm && sp.tab === "team"
            width: parent.width
            bottomPadding: 38
            spacing: 4

            Column {
                visible: sp.showTopAttentionBanner && sp.groupedAttention.length > 0
                width: parent.width
                topPadding: 2
                spacing: 6
                Repeater {
                    model: sp.groupedAttention
                    Item {
                        id: attCard
                        required property var modelData
                        width: parent.width
                        height: attRow.implicitHeight + 16
                        Rectangle {
                            anchors.fill: parent
                            radius: S.DS.rGroup
                            color: attArea.containsMouse ? sp.alertHover : sp.alertWash
                            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                        }
                        MouseArea {
                            id: attArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: (attCard.modelData.agent || attCard.modelData.seq > 0) ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: {
                                const cid = attCard.modelData.agent ?? "";
                                const seq = attCard.modelData.seq ?? 0;
                                if (cid.length && cid !== sp.p.sessionId) sp.p.openAgent(cid);
                                else if (seq > 0) sp.jumpToSeq(seq, 0);
                            }
                        }
                        Row {
                            id: attRow
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 10 }
                            spacing: 10
                            S.TGlyph {
                                anchors.top: parent.top
                                anchors.topMargin: 2
                                text: attCard.modelData.kind === "quota" ? "hourglass_disabled"
                                    : attCard.modelData.kind === "decision" ? "chat_bubble_outline"
                                    : "warning"
                                size: 17
                                ink: "risk"
                            }
                            Column {
                                width: Math.max(80, parent.width - 27 - (attResumeBtn.visible ? attResumeBtn.width + 10 : 18))
                                spacing: 2
                                S.TText {
                                    width: parent.width
                                    text: attCard.modelData.title ?? ""
                                    textFormat: Text.PlainText
                                    wrapMode: Text.Wrap
                                    role: "row"
                                    size: 14
                                    wght: 580
                                    ink: "main"
                                }
                                S.TText {
                                    visible: (attCard.modelData.detail ?? "").length > 0
                                    width: parent.width
                                    text: attCard.modelData.detail ?? ""
                                    textFormat: Text.PlainText
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                    role: "meta"
                                    size: 13
                                    ink: "sec"
                                }
                            }
                            Item {
                                id: attResumeBtn
                                visible: sp.p.canResumeSwarm && attCard.modelData.canResume === true
                                anchors.verticalCenter: parent.verticalCenter
                                width: attResRow.implicitWidth + 14
                                height: 26
                                Rectangle {
                                    anchors.fill: parent
                                    radius: S.DS.rControl
                                    color: attResArea.containsMouse ? S.DS.washActive : S.DS.washSubtle
                                    Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                                }
                                Row {
                                    id: attResRow
                                    anchors.centerIn: parent
                                    spacing: 4
                                    S.TGlyph { anchors.verticalCenter: parent.verticalCenter; text: "refresh"; size: 14; ink: "main" }
                                    S.TText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: sp.p.isResuming("all") ? "Resuming…"
                                            : attCard.modelData.count > 1 ? `Resume all ${attCard.modelData.count}` : "Resume"
                                        textFormat: Text.PlainText
                                        role: "meta"
                                        size: 12
                                        wght: 580
                                        ink: "main"
                                    }
                                }
                                MouseArea {
                                    id: attResArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: sp.p.resumeSwarm("")
                                }
                            }
                            S.TGlyph {
                                visible: !attResumeBtn.visible && ((attCard.modelData.agent ?? "").length > 0 || (attCard.modelData.seq ?? 0) > 0)
                                anchors.verticalCenter: parent.verticalCenter
                                text: "chevron_right"
                                size: 17
                                ink: "risk"
                            }
                        }
                    }
                }
                S.TText {
                    visible: sp.p.canResumeSwarm && (sp.p.resumeError ?? "").length > 0
                    width: parent.width
                    text: sp.p.resumeError ?? ""
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    role: "meta"
                    size: 13
                    ink: "risk"
                }
            }

            // Coordinator pinned at top (instead of buried in a collapsed bottom footer)
            Item {
                visible: !!sp.coordinator
                width: parent.width
                height: 36
                Rectangle {
                    anchors { fill: parent; leftMargin: -8; rightMargin: -8 }
                    radius: S.DS.rCard
                    color: coordTopArea.pressed ? S.DS.washActive : coordTopArea.containsMouse ? S.DS.washHover : S.DS.washTray
                    Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                }
                MouseArea {
                    id: coordTopArea
                    anchors { fill: parent; leftMargin: -8; rightMargin: -8 }
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const cid = sp.coordinator?.agent ?? "";
                        if (cid.length && cid !== sp.p.sessionId) sp.p.openAgent(cid);
                        else sp.setTab("board");
                    }
                }
                Row {
                    anchors { left: parent.left; right: coordTopChev.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    spacing: 7
                    S.TGlyph { anchors.verticalCenter: parent.verticalCenter; text: "hub"; size: 15; ink: "accent" }
                    S.TText {
                        anchors.verticalCenter: parent.verticalCenter
                        readonly property int cp: sp.coordinator?.posts ?? 0
                        text: sp.coordinator ? `Coordinator · ${sp.memberStateWord(sp.coordinator)}${cp > 0 ? ` · ${cp} posts` : ""}` : ""
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        role: "meta"
                        size: 13
                        wght: 540
                        ink: "main"
                    }
                }
                S.TGlyph {
                    id: coordTopChev
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    text: "chevron_right"
                    size: 17
                    ink: coordTopArea.containsMouse ? "main" : "faint"
                }
            }

            S.TText {
                readonly property string line: sp.swarm?.goal?.line || sp.swarm?.headline || ""
                visible: line.length > 0 && sp.orderedThreads.length === 0
                width: parent.width
                topPadding: 3
                bottomPadding: 8
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                lineHeight: 1.25
                textFormat: Text.PlainText
                text: line
                role: "meta"
                size: 13
                ink: "meta"
            }

            // Multi-member Outcome Threads (>= 2 members keep their group header; flat inner rows, zero nested cards)
            Repeater {
                model: sp.multiThreads
                Column {
                    id: thCol
                    required property var modelData
                    required property int index
                    readonly property var members: (thCol.modelData.members ?? []).map(n => sp.memberByName(n)).filter(x => !!x)
                    width: parent.width
                    topPadding: thCol.index === 0 ? 4 : 6
                    spacing: 4

                    Row {
                        width: parent.width
                        spacing: 7
                        S.TText {
                            text: {
                                const raw = String(thCol.modelData.title ?? "").trim();
                                return raw.length ? raw.charAt(0).toUpperCase() + raw.slice(1) : "";
                            }
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            role: "meta"
                            size: 13
                            wght: 520
                            ink: "meta"
                        }
                        S.TText {
                            text: `${thCol.members.length}`
                            role: "meta"
                            size: 13
                            tabular: true
                            ink: "faint"
                        }
                    }

                    Item {
                        width: parent.width
                        height: thMemCol.implicitHeight + 8
                        Rectangle {
                            anchors { fill: parent; leftMargin: -8; rightMargin: -8 }
                            radius: S.DS.rGroup
                            color: S.DS.washTray
                        }
                        Column {
                            id: thMemCol
                            y: 4
                            width: parent.width
                            spacing: 2
                            Repeater {
                                model: thCol.members
                                MemberRow { required property var modelData; m: modelData; ownSurface: true }
                            }
                        }
                    }
                }
            }

            // Single-member tasks consolidated into ONE clean Workers tray (zero 1-item group headers, zero nested cards)
            Column {
                visible: sp.soloThreadItems.length > 0
                width: parent.width
                topPadding: sp.multiThreads.length > 0 ? 6 : 4
                spacing: 4
                Row {
                    width: parent.width
                    spacing: 7
                    S.TText { text: "Workers"; role: "meta"; size: 13; wght: 520; ink: "meta" }
                    S.TText { text: `${sp.soloThreadItems.length}`; role: "meta"; size: 13; tabular: true; ink: "faint" }
                }
                Item {
                    width: parent.width
                    height: soloMemCol.implicitHeight + 8
                    Rectangle {
                        anchors { fill: parent; leftMargin: -8; rightMargin: -8 }
                        radius: S.DS.rGroup
                        color: S.DS.washTray
                    }
                    Column {
                        id: soloMemCol
                        y: 4
                        width: parent.width
                        spacing: 2
                        Repeater {
                            model: sp.soloThreadItems
                            MemberRow { required property var modelData; m: modelData.m; threadTag: modelData.threadTitle; ownSurface: true }
                        }
                    }
                }
            }

            // Ungrouped workers fallback
            Column {
                visible: sp.threads.length === 0 && sp.workers.length > 0
                width: parent.width
                topPadding: 6
                spacing: 6
                readonly property var active: sp.workers.filter(m => m.state === "running")
                readonly property var rest: sp.workers.filter(m => m.state !== "running")
                S.TText { visible: parent.active.length > 0; text: `Working  ${parent.active.length}`; role: "meta"; size: 13; wght: 520; ink: "meta" }
                Repeater { model: parent.active; MemberRow { required property var modelData; m: modelData } }
                S.TText { visible: parent.rest.length > 0; topPadding: parent.active.length > 0 ? 10 : 0; text: (parent.active.length > 0 ? "Team" : "Members") + `  ${parent.rest.length}`; role: "meta"; size: 13; wght: 520; ink: "meta" }
                Repeater { model: parent.rest; MemberRow { required property var modelData; m: modelData } }
            }

            // Recent handoffs strip
            Column {
                id: latestSec
                visible: sp.recentRelays.length > 0
                width: parent.width
                topPadding: 6
                spacing: 4
                Item {
                    width: parent.width
                    height: 20
                    S.TText {
                        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                        text: "Recent handoffs"
                        role: "meta"
                        size: 13
                        wght: 520
                        ink: "meta"
                    }
                    S.TText {
                        visible: sp.boardTabCount > sp.recentRelays.length
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        text: `All ${sp.boardTabCount} ›`
                        role: "meta"
                        size: 13
                        tabular: true
                        ink: allBoardArea.containsMouse ? "accent" : "meta"
                        MouseArea {
                            id: allBoardArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: sp.setTab("board")
                        }
                    }
                }
                Item {
                    width: parent.width
                    height: recentCol.implicitHeight + 6
                    Rectangle {
                        anchors { fill: parent; leftMargin: -8; rightMargin: -8 }
                        radius: S.DS.rGroup
                        color: S.DS.washTray
                    }
                    Column {
                        id: recentCol
                        y: 3
                        width: parent.width
                        spacing: 1
                        Repeater {
                            model: sp.recentRelays
                            Item {
                                id: relItem
                                required property var modelData
                                required property int index
                                readonly property bool isTop: relItem.index === 0
                                readonly property string toStr: {
                                    const r = relItem.modelData;
                                    if (!r) return "";
                                    if (r.all) return "all";
                                    const t = r.to ?? [];
                                    return t.length ? t.slice(0, 2).join(", ") : "";
                                }
                                readonly property string shortDigest: {
                                    const s = sp.cleanPreviewNoise(relItem.modelData.summary ?? "").replace(/`|\*\*/g, "").replace(/\s*\n+\s*/g, " ").trim();
                                    const ci = s.indexOf(": ");
                                    return (ci > 22 && s.length - ci > 28) ? s.slice(ci + 2) : s;
                                }
                                width: parent.width
                                height: relInner.implicitHeight + 11
                                Rectangle {
                                    anchors { fill: parent; leftMargin: -6; rightMargin: -6 }
                                    radius: S.DS.rCard
                                    color: relArea.pressed ? S.DS.washActive : relArea.containsMouse ? S.DS.washHover : "transparent"
                                    Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                                }
                                Column {
                                    id: relInner
                                    anchors { left: parent.left; right: parent.right; leftMargin: 4; verticalCenter: parent.verticalCenter }
                                    spacing: 2
                                    Item {
                                        width: parent.width
                                        height: 20
                                        Row {
                                            anchors { left: parent.left; right: relRight.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                            spacing: 6
                                            clip: true
                                            S.TText {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: `#${relItem.modelData.seq}`
                                                role: "meta"
                                                size: 13
                                                wght: 580
                                                tabular: true
                                                ink: "accent"
                                            }
                                            S.TText {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: relItem.toStr.length
                                                    ? `${relItem.modelData.from ?? ""} → ${relItem.toStr}`
                                                    : (relItem.modelData.from ?? "")
                                                textFormat: Text.PlainText
                                                elide: Text.ElideRight
                                                role: "meta"
                                                size: 13
                                                wght: relItem.isTop ? 580 : 480
                                                ink: relItem.isTop ? "main" : "sec"
                                            }
                                        }
                                        Row {
                                            id: relRight
                                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                            spacing: 8
                                            Item {
                                                visible: relItem.modelData.done === true
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: rDoneRow.implicitWidth + 10
                                                height: 19
                                                Rectangle { anchors.fill: parent; radius: S.DS.rChip; color: S.DS.washSubtle }
                                                Row {
                                                    id: rDoneRow
                                                    anchors.centerIn: parent
                                                    spacing: 3
                                                    S.TGlyph { anchors.verticalCenter: parent.verticalCenter; text: "check"; size: 12; ink: "accent" }
                                                    S.TText { anchors.verticalCenter: parent.verticalCenter; text: "Done"; role: "meta"; size: 13; wght: 500; ink: "main" }
                                                }
                                            }
                                            S.TText {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: sp.relTime(relItem.modelData.time, relItem.modelData.ts, false)
                                                role: "meta"
                                                size: 13
                                                tabular: true
                                                ink: "meta"
                                            }
                                            S.TGlyph {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "chevron_right"
                                                size: 16
                                                ink: relArea.containsMouse ? "accent" : "faint"
                                            }
                                        }
                                    }
                                    S.TText {
                                        visible: relItem.shortDigest.length > 0
                                        width: Math.max(40, parent.width - 24)
                                        text: relItem.shortDigest
                                        textFormat: Text.PlainText
                                        elide: Text.ElideRight
                                        maximumLineCount: 1
                                        role: "meta"
                                        size: 13
                                        ink: relItem.isTop ? "sec" : "meta"
                                    }
                                }
                                MouseArea {
                                    id: relArea
                                    anchors { fill: parent; leftMargin: -6; rightMargin: -6 }
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: sp.jumpToSeq(relItem.modelData.seq, 0)
                                }
                            }
                        }
                    }
                }
            }

            // UI Progress Reel
            PanelSection { visible: sp.reel.length > 0; topPadding: 14; text: "Progress"; count: sp.reel.length }
            Flickable {
                visible: sp.reel.length > 0
                width: parent.width
                height: 146
                contentWidth: reelRow.implicitWidth
                contentHeight: height
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                Row {
                    id: reelRow
                    spacing: 10
                    Repeater {
                        model: sp.reel
                        Column {
                            id: frameCol
                            required property var modelData
                            width: 172
                            spacing: 5
                            Rectangle {
                                width: 172
                                height: 110
                                radius: S.DS.rCard
                                clip: true
                                color: S.DS.washSubtle
                                Image {
                                    anchors.fill: parent
                                    source: "file://" + frameCol.modelData.path
                                    fillMode: Image.PreserveAspectCrop
                                    sourceSize.width: 344
                                    sourceSize.height: 220
                                    asynchronous: true
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: sp.p.pictureRequested(frameCol.modelData.path)
                                }
                            }
                            S.TText {
                                width: parent.width
                                text: frameCol.modelData.caption || (frameCol.modelData.seq ? `#${frameCol.modelData.seq}` : "")
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                role: "meta"
                                size: 13
                                ink: "meta"
                            }
                        }
                    }
                }
            }

            // Collapsible RETIRED section
            Column {
                id: retiredSec
                readonly property bool open: sp.entry.f.retired !== undefined ? !!sp.entry.f.retired : (sp.workers.length === 0)
                visible: sp.retired.length > 0
                width: parent.width
                topPadding: 10
                spacing: 6
                Item {
                    width: parent.width
                    height: 28
                    Row {
                        anchors { left: parent.left; right: retChev.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                        spacing: 8
                        S.TText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: `Retired · ${sp.retired.length}`
                            textFormat: Text.PlainText
                            role: "meta"
                            size: 13
                            wght: 540
                            tabular: true
                            ink: retHdrArea.containsMouse ? "main" : "meta"
                        }
                        S.TText {
                            visible: !retiredSec.open
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(0, parent.width - 110)
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            text: sp.retired.map(m => m.name).join(" · ")
                            role: "meta"
                            size: 13
                            ink: "meta"
                        }
                    }
                    S.TGlyph {
                        id: retChev
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        text: retiredSec.open ? "expand_less" : "expand_more"
                        size: 17
                        ink: retHdrArea.containsMouse ? "main" : "meta"
                    }
                    MouseArea {
                        id: retHdrArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { sp.entry.f.retired = !retiredSec.open; sp.bump(); }
                    }
                }
                Item {
                    visible: retiredSec.open
                    width: parent.width
                    height: retCol.implicitHeight + 8
                    Rectangle {
                        anchors { fill: parent; leftMargin: -8; rightMargin: -8 }
                        radius: S.DS.rGroup
                        color: S.DS.washTray
                    }
                    Column {
                        id: retCol
                        y: 4
                        width: parent.width
                        spacing: 2
                        Repeater {
                            model: sp.retired
                            MemberRow { required property var modelData; m: modelData; hideState: true }
                        }
                    }
                }
            }

            // Support role workers footer disclosure (Coordinator is promoted to the top anchor)
            Column {
                readonly property var extras: sp.roleWorkers
                visible: extras.length > 0
                width: parent.width
                topPadding: 5
                spacing: 4
                Item {
                    width: parent.width
                    height: 34
                    Rectangle {
                        anchors { fill: parent; leftMargin: -8; rightMargin: -8 }
                        radius: S.DS.rCard
                        color: supArea.pressed ? S.DS.washActive : supArea.containsMouse ? S.DS.washHover : S.DS.washTray
                        Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                    }
                    Row {
                        anchors { left: parent.left; right: supChev.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                        spacing: 7
                        S.TGlyph { anchors.verticalCenter: parent.verticalCenter; text: "hub"; size: 15; ink: "sec" }
                        S.TText {
                            anchors.verticalCenter: parent.verticalCenter
                            readonly property int sup: sp.roleWorkers.length
                            text: `${sup} support (${sp.roleWorkers.map(m => m.name).join(", ")})`
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            role: "meta"
                            size: 13
                            ink: supArea.containsMouse ? "main" : "sec"
                        }
                    }
                    S.TGlyph {
                        id: supChev
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        text: sp.entry.f.extras ? "expand_less" : "expand_more"
                        size: 17
                        ink: supArea.containsMouse ? "main" : "sec"
                    }
                    MouseArea {
                        id: supArea
                        anchors { fill: parent; leftMargin: -8; rightMargin: -8 }
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { sp.entry.f.extras = !sp.entry.f.extras; sp.bump(); }
                    }
                }
                Repeater {
                    model: sp.entry.f.extras ? parent.extras : []
                    MemberRow { required property var modelData; m: modelData; compact: true }
                }
            }
        }

        // ═══════════════════════════════════════════════════════════════════
        // TAB 3: GRAPH (Spatial topology + weighted handoff flows)
        // ═══════════════════════════════════════════════════════════════════
        Column {
            visible: !!sp.swarm && sp.tab === "graph"
            width: parent.width
            topPadding: 4
            bottomPadding: 34
            SwarmGraph {
                width: parent.width
                swarm: sp.swarm
                allMembers: sp.allMembers
                workers: sp.workers
                retired: sp.retired
                roleWorkers: sp.roleWorkers
                coordinator: sp.coordinator
                boardMessages: sp.boardMessages
                accentInk: sp.accentInk
                alertInk: sp.alertInk
                now: sp.p?.now ?? Date.now()
                onOpenAgent: cid => sp.p.openAgent(cid)
                onFilterBoard: name => { sp.entry.f.member = name; sp.setTab("board"); }
                onJumpToSeq: seq => sp.jumpToSeq(seq, 0)
            }
        }

        // ═══════════════════════════════════════════════════════════════════
        // TAB 2: BOARD
        // ═══════════════════════════════════════════════════════════════════
        Column {
            visible: !!sp.swarm && sp.tab === "board"
            width: parent.width
            bottomPadding: 30
            spacing: 7

            Flow {
                visible: sp.channels.length > 1
                width: parent.width
                spacing: 4
                FilterChip { text: "All channels"; active: sp.filterChannel === ""; onClicked: { sp.entry.f.channel = ""; sp.bump(); sp.toTop(); } }
                Repeater {
                    model: sp.channels
                    FilterChip {
                        required property var modelData
                        text: "#" + modelData.name + (modelData.archived ? " · archived" : "")
                        active: sp.filterChannel === modelData.name
                        onClicked: { sp.entry.f.channel = sp.filterChannel === modelData.name ? "" : modelData.name; sp.bump(); sp.toTop(); }
                    }
                }
            }

            // On-demand member & peer filter drawer
            Item {
                visible: sp.filterMenuOpen && sp.filterNames.length > 1
                width: parent.width
                height: filtDrawerFlow.implicitHeight + 16
                Rectangle {
                    anchors.fill: parent
                    radius: S.DS.rGroup
                    color: S.DS.washSubtle
                }
                Flow {
                    id: filtDrawerFlow
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 8 }
                    spacing: 6
                    FilterChip {
                        text: `All · ${sp.boardTabCount}`
                        active: sp.filterMember === "" && !sp.filterPeerOnly
                        onClicked: { sp.entry.f.member = ""; sp.entry.f.peerOnly = false; sp.filterMenuOpen = false; sp.bump(); sp.toTop(); }
                    }
                    FilterChip {
                        text: "Peer handoffs"
                        active: sp.filterPeerOnly
                        onClicked: { sp.entry.f.member = ""; sp.entry.f.peerOnly = !sp.filterPeerOnly; sp.filterMenuOpen = false; sp.bump(); sp.toTop(); }
                    }
                    Repeater {
                        model: sp.filterNames
                        FilterChip {
                            required property string modelData
                            readonly property int pCount: sp.memberByName(modelData)?.posts ?? 0
                            text: pCount > 0 ? `${modelData} · ${pCount}` : modelData
                            active: sp.filterMember === modelData
                            onClicked: { sp.entry.f.peerOnly = false; sp.entry.f.member = sp.filterMember === modelData ? "" : modelData; sp.filterMenuOpen = false; sp.bump(); sp.toTop(); }
                        }
                    }
                }
            }

            S.TText {
                visible: sp.boardError.length > 0
                width: parent.width
                topPadding: 8
                wrapMode: Text.Wrap
                text: sp.boardError
                role: "row"
                size: 14
                ink: "risk"
            }
            S.TText {
                visible: !sp.boardLoaded && sp.boardError.length === 0
                width: parent.width
                topPadding: 12
                text: "Reading the board…"
                role: "row"
                size: 14
                ink: "meta"
            }
            S.TText {
                visible: sp.boardLoaded && sp.filteredMessages.length === 0
                width: parent.width
                topPadding: 12
                text: sp.filterMember.length || sp.filterChannel.length ? "No posts match this filter." : "No posts on the board yet."
                role: "row"
                size: 14
                ink: "meta"
            }

            Repeater {
                id: boardRep
                model: sp.tab === "board" ? sp.filteredMessages : []
                Column {
                    id: msgWrap
                    required property var modelData
                    required property int index
                    readonly property int prevSeq: msgWrap.index > 0 ? (sp.filteredMessages[msgWrap.index - 1]?.seq ?? 0) : 0
                    readonly property int skippedHidden: {
                        if (sp.showRolePosts || sp.filterMember.length > 0 || sp.filterChannel.length > 0) return 0;
                        if (msgWrap.prevSeq <= 0 || !(msgWrap.modelData.seq > 0)) return 0;
                        const gap = msgWrap.prevSeq - msgWrap.modelData.seq - 1;
                        return gap > 0 ? gap : 0;
                    }
                    width: parent.width
                    spacing: 6

                    Item {
                        visible: msgWrap.skippedHidden > 0
                        width: parent.width
                        height: 20
                        readonly property int lo: msgWrap.modelData.seq + 1
                        readonly property int hi: msgWrap.prevSeq - 1
                        Row {
                            anchors { left: parent.left; leftMargin: 2; verticalCenter: parent.verticalCenter }
                            spacing: 8
                            S.TText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: msgWrap.skippedHidden === 1 ? `#${parent.parent.lo} · monitor check hidden` : `#${parent.parent.lo}–#${parent.parent.hi} · ${msgWrap.skippedHidden} monitor checks hidden`
                                role: "meta"
                                size: 13
                                tabular: true
                                ink: "faint"
                            }
                            S.TText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Show"
                                role: "meta"
                                size: 13
                                ink: gapArea.containsMouse ? "accent" : "meta"
                                MouseArea {
                                    id: gapArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: { sp.entry.f.showRole = true; sp.bump(); }
                                }
                            }
                        }
                    }

                    Item {
                        id: msgBox
                        readonly property var modelData: msgWrap.modelData
                        readonly property bool isControl: msgBox.modelData.kind === "control"
                        readonly property bool isCoordRoutine: msgBox.modelData.agent === "coordinator" && msgBox.modelData.done !== true
                        readonly property bool expanded: sp.entry.f[`msg-${msgBox.modelData.seq}`] === true
                        readonly property bool highlighted: sp.highlightSeq === msgBox.modelData.seq
                        readonly property bool clipped: !isControl && sp.postClipped(msgBox.modelData)
                        readonly property bool canExpand: clipped || expanded
                        readonly property string recipients: sp.postRecipients(msgBox.modelData)
                        readonly property var refs: sp.extraRefs(msgBox.modelData, msgBox.expanded)
                        width: parent.width
                        height: isControl ? ctrlText.implicitHeight + 12 : msgCol.implicitHeight + (msgBox.isCoordRoutine && !msgBox.expanded ? 16 : 20)

                        Rectangle {
                            visible: !msgBox.isControl
                            anchors { fill: parent; leftMargin: -8; rightMargin: -8 }
                            radius: S.DS.rGroup
                            color: msgBox.highlighted ? S.DS.washActive
                                 : msgBox.expanded ? S.DS.washSubtle
                                 : (cardArea.containsMouse && msgBox.canExpand) ? S.DS.washHover
                                 : msgBox.isCoordRoutine ? S.DS.washTray
                                 : S.DS.washSubtle
                            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                        }
                        MouseArea {
                            id: cardArea
                            visible: !msgBox.isControl
                            anchors { fill: parent; leftMargin: -8; rightMargin: -8 }
                            hoverEnabled: msgBox.canExpand
                            cursorShape: msgBox.canExpand ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: if (msgBox.canExpand) { sp.entry.f[`msg-${msgBox.modelData.seq}`] = !msgBox.expanded; sp.bump(); }
                        }

                        S.TText {
                            id: ctrlText
                            visible: msgBox.isControl
                            anchors.centerIn: parent
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.Wrap
                            textFormat: Text.PlainText
                            text: msgBox.modelData.text || ""
                            role: "meta"
                            size: 13
                            ink: "meta"
                        }

                        Column {
                            id: msgCol
                            visible: !msgBox.isControl
                            anchors { left: parent.left; right: parent.right; leftMargin: 2; rightMargin: 2; top: parent.top; topMargin: msgBox.isCoordRoutine && !msgBox.expanded ? 7 : 10 }
                            spacing: msgBox.expanded ? 10 : (msgBox.isCoordRoutine ? 3 : 5)

                            Item {
                                width: parent.width
                                height: 22
                                Row {
                                    id: headerLeftRow
                                    anchors { left: parent.left; right: rightMetaRow.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                    spacing: 5
                                    clip: true
                                    S.TText {
                                        id: seqLbl
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: `#${msgBox.modelData.seq}`
                                        role: "meta"
                                        size: 13
                                        wght: msgBox.isCoordRoutine ? 500 : 580
                                        tabular: true
                                        ink: msgBox.isCoordRoutine ? "meta" : "accent"
                                    }
                                    S.TText {
                                        id: senderLbl
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: msgBox.modelData.agent ?? ""
                                        textFormat: Text.PlainText
                                        role: "row"
                                        size: msgBox.isCoordRoutine ? 13 : 14
                                        wght: msgBox.isCoordRoutine ? 500 : 580
                                        ink: senderArea.containsMouse && (msgBox.modelData.agentId ?? "").length > 0 && msgBox.modelData.agentId !== sp.p.sessionId
                                           ? "accent"
                                           : msgBox.isCoordRoutine ? "sec" : "main"
                                        MouseArea {
                                            id: senderArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: (msgBox.modelData.agentId ?? "").length > 0 && msgBox.modelData.agentId !== sp.p.sessionId ? Qt.PointingHandCursor : Qt.ArrowCursor
                                            onClicked: {
                                                const cid = msgBox.modelData.agentId ?? "";
                                                if (cid.length && cid !== sp.p.sessionId) sp.p.openAgent(cid);
                                            }
                                        }
                                    }
                                    S.TText {
                                        id: arrowLbl
                                        visible: msgBox.recipients.length > 0
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "→"
                                        role: "meta"
                                        size: 13
                                        ink: "meta"
                                    }
                                    S.TText {
                                        visible: msgBox.recipients.length > 0
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Math.max(24, headerLeftRow.width - seqLbl.implicitWidth - senderLbl.implicitWidth - arrowLbl.implicitWidth - 15)
                                        text: msgBox.recipients
                                        textFormat: Text.PlainText
                                        elide: Text.ElideRight
                                        role: "meta"
                                        size: 13
                                        ink: msgBox.isCoordRoutine ? "meta" : "sec"
                                    }
                                    S.TText {
                                        visible: (msgBox.modelData.channel ?? "main") !== "main" && sp.filterChannel === ""
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: `#${msgBox.modelData.channel}`
                                        textFormat: Text.PlainText
                                        role: "meta"
                                        size: 13
                                        ink: "meta"
                                    }
                                }
                                Row {
                                    id: rightMetaRow
                                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                    spacing: 7
                                    Item {
                                        visible: msgBox.modelData.done === true
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: doneRow.implicitWidth + 10
                                        height: 20
                                        Rectangle { anchors.fill: parent; radius: S.DS.rChip; color: S.DS.washActive }
                                        Row {
                                            id: doneRow
                                            anchors.centerIn: parent
                                            spacing: 3
                                            S.TGlyph { anchors.verticalCenter: parent.verticalCenter; text: "check"; size: 13; ink: "accent" }
                                            S.TText { anchors.verticalCenter: parent.verticalCenter; text: "Done"; role: "meta"; size: 13; wght: 500; ink: "main" }
                                        }
                                    }
                                    S.TText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: sp.relTime(msgBox.modelData.time, msgBox.modelData.ts, msgBox.expanded && msgBox.modelData.done !== true)
                                        role: "meta"
                                        size: 13
                                        tabular: true
                                        ink: "meta"
                                    }
                                    Item {
                                        visible: msgBox.canExpand
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 22; height: 22
                                        Rectangle {
                                            anchors.fill: parent
                                            radius: S.DS.rChip
                                            color: expBtnArea.containsMouse ? S.DS.washHover : "transparent"
                                            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                                        }
                                        S.TGlyph {
                                            anchors.centerIn: parent
                                            text: msgBox.expanded ? "expand_less" : "expand_more"
                                            size: 16
                                            ink: msgBox.expanded || expBtnArea.containsMouse ? "accent" : "meta"
                                        }
                                        MouseArea {
                                            id: expBtnArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: { sp.entry.f[`msg-${msgBox.modelData.seq}`] = !msgBox.expanded; sp.bump(); }
                                        }
                                    }
                                }
                            }

                            S.TText {
                                visible: msgBox.isCoordRoutine && !msgBox.expanded
                                width: parent.width
                                text: sp.routineDigest(msgBox.modelData)
                                textFormat: Text.PlainText
                                wrapMode: Text.Wrap
                                elide: Text.ElideRight
                                maximumLineCount: 2
                                lineHeight: 1.25
                                role: "row"
                                size: 14
                                ink: "meta"
                            }

                            Text {
                                id: bodyText
                                visible: !(msgBox.isCoordRoutine && !msgBox.expanded)
                                width: parent.width
                                renderType: Text.NativeRendering
                                font.hintingPreference: Font.PreferNoHinting
                                font.family: S.DS.fontMain
                                font.pixelSize: Math.max(13, Math.round(14 * S.DS.fontScale))
                                font.weight: Font.Normal
                                color: S.DS.inkSec
                                linkColor: sp.accentInk
                                textFormat: Text.RichText
                                wrapMode: Text.Wrap
                                text: (msgBox.isCoordRoutine && !msgBox.expanded) ? "" : sp.postHtml(msgBox.modelData, msgBox.expanded)
                                onLinkActivated: link => {
                                    if (link.startsWith("seq:")) {
                                        const seq = parseInt(link.slice(4), 10);
                                        if (seq > 0) sp.jumpToSeq(seq, msgBox.modelData.seq);
                                    } else if (/^(https?|mailto):/i.test(link)) {
                                        Qt.openUrlExternally(link);
                                    }
                                }
                            }

                            Item {
                                visible: msgBox.refs.length > 0 || (msgBox.expanded && msgBox.canExpand)
                                width: parent.width
                                height: Math.max(24, refsFlow.implicitHeight)
                                Flow {
                                    id: refsFlow
                                    anchors { left: parent.left; right: botCollapse.visible ? botCollapse.left : parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                    spacing: 6
                                    Repeater {
                                        model: msgBox.refs
                                        Item {
                                            id: refChip
                                            required property int modelData
                                            width: refLbl.implicitWidth + 14
                                            height: 24
                                            Rectangle {
                                                anchors.fill: parent
                                                radius: S.DS.rChip
                                                color: refArea.containsMouse ? S.DS.washActive : S.DS.washSubtle
                                                Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                                            }
                                            S.TText {
                                                id: refLbl
                                                anchors.centerIn: parent
                                                text: `#${refChip.modelData}`
                                                role: "meta"
                                                size: 13
                                                wght: 520
                                                tabular: true
                                                ink: "accent"
                                            }
                                            MouseArea {
                                                id: refArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: sp.jumpToSeq(refChip.modelData, msgBox.modelData.seq)
                                            }
                                        }
                                    }
                                }
                                Item {
                                    id: botCollapse
                                    visible: msgBox.expanded && msgBox.canExpand
                                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                    width: botColRow.implicitWidth
                                    height: Math.max(24, botColRow.implicitHeight)
                                    Row {
                                        id: botColRow
                                        anchors.centerIn: parent
                                        spacing: 3
                                        S.TText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "Collapse"
                                            role: "meta"
                                            size: 13
                                            ink: botColArea.containsMouse ? "main" : "meta"
                                        }
                                        S.TGlyph {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "expand_less"
                                            size: 15
                                            ink: botColArea.containsMouse ? "main" : "meta"
                                        }
                                    }
                                    MouseArea {
                                        id: botColArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: { sp.entry.f[`msg-${msgBox.modelData.seq}`] = false; sp.bump(); }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Item {
                visible: sp.boardLoaded && sp.hiddenRoleCount > 0
                width: parent.width
                height: 32
                S.TText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: sp.showRolePosts
                        ? "Hide system & monitor posts"
                        : `${sp.hiddenRoleCount} monitor ${sp.hiddenRoleCount === 1 ? "post" : "posts"} hidden · Show`
                    role: "meta"
                    size: 13
                    ink: roleToggleArea.containsMouse ? "sec" : "meta"
                    MouseArea {
                        id: roleToggleArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { sp.entry.f.showRole = !sp.showRolePosts; sp.bump(); }
                    }
                }
            }
        }
    }

    // Overlays: sticky bar on Board scroll + new-posts pill + soft bottom scroll fade
    over: Item {
        anchors.fill: parent

        Rectangle {
            id: stickyBar
            visible: sp.tab === "board" && (sp.flick.contentY > 86 || sp.jumpReturnSeq > 0)
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: 44
            color: S.DS.baseWarm
            Item {
                anchors { verticalCenter: parent.verticalCenter; left: parent.left; leftMargin: 20 }
                width: Math.min(parent.width - 40, 640)
                height: 32
                Item {
                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                    width: stickyTabs.implicitWidth + 6
                    height: 32
                    Rectangle { anchors.fill: parent; radius: S.DS.rControl + 2; color: S.DS.washWell }
                    Row {
                        id: stickyTabs
                        anchors.centerIn: parent
                        spacing: 2
                        ModeTab { text: "Team"; count: sp.workers.length > 0 ? sp.workers.length : sp.retired.length; active: false; onClicked: sp.setTab("team") }
                        ModeTab { text: "Board"; count: sp.boardTabCount; active: true; onClicked: sp.toTop() }
                        ModeTab { text: "Graph"; active: false; onClicked: sp.setTab("graph") }
                    }
                }
                Row {
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12 }
                    spacing: 8
                    Item {
                        visible: sp.jumpReturnSeq > 0
                        anchors.verticalCenter: parent.verticalCenter
                        width: backJumpRow.implicitWidth + 16
                        height: 26
                        Rectangle {
                            anchors.fill: parent
                            radius: S.DS.rControl
                            color: backJumpArea.containsMouse ? S.DS.washActive : S.DS.washSubtle
                            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                        }
                        Row {
                            id: backJumpRow
                            anchors.centerIn: parent
                            spacing: 4
                            S.TGlyph { anchors.verticalCenter: parent.verticalCenter; text: "undo"; size: 14; ink: "accent" }
                            S.TText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: `Back to #${sp.jumpReturnSeq}`
                                role: "meta"
                                size: 13
                                wght: 520
                                tabular: true
                                ink: "accent"
                            }
                        }
                        MouseArea { id: backJumpArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: sp.returnFromJump() }
                    }
                    S.TText {
                        visible: sp.jumpReturnSeq === 0 && (sp.filterMember.length > 0 || sp.filterChannel.length > 0)
                        anchors.verticalCenter: parent.verticalCenter
                        text: [sp.filterChannel ? `#${sp.filterChannel}` : "", sp.filterMember].filter(x => x).join(" · ") + " ×"
                        role: "meta"
                        size: 13
                        ink: clearFiltArea.containsMouse ? "main" : "meta"
                        MouseArea {
                            id: clearFiltArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: { sp.entry.f.member = ""; sp.entry.f.channel = ""; sp.bump(); sp.toTop(); }
                        }
                    }
                    S.TText {
                        visible: sp.jumpReturnSeq === 0 && sp.filterMember.length === 0 && sp.filterChannel.length === 0
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, 160)
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: sp.swarm?.title ?? ""
                        role: "meta"
                        size: 13
                        ink: "meta"
                    }
                }
            }
        }

        Item {
            visible: sp.tab === "board" && sp.boardLoaded && sp.unseenPosts > 0 && sp.flick.contentY > 140
            anchors { horizontalCenter: parent.horizontalCenter; top: stickyBar.visible ? stickyBar.bottom : parent.top; topMargin: 10 }
            width: pillRow.implicitWidth + 22
            height: 30
            S.MaterialSurface {
                anchors.fill: parent
                radius: S.DS.rPill
                role: 2
                fillColor: S.DS.accent
                edgeColor: "transparent"
                hovered: newPostsArea.containsMouse
                pressed: newPostsArea.pressed
            }
            Row {
                id: pillRow
                anchors.centerIn: parent
                spacing: 5
                S.TGlyph { anchors.verticalCenter: parent.verticalCenter; text: "arrow_upward"; size: 14; ink: "onAccent" }
                S.TText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: `${sp.unseenPosts} new ${sp.unseenPosts === 1 ? "post" : "posts"}`
                    role: "meta"
                    size: 13
                    wght: 560
                    ink: "onAccent"
                }
            }
            MouseArea {
                id: newPostsArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: sp.toTop()
            }
        }

        Rectangle {
            visible: sp.flick.contentHeight > sp.flick.height + 6 && sp.flick.contentY + sp.flick.height < sp.flick.contentHeight - 6
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: 34
            gradient: Gradient {
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.55; color: ColorUtils.transparentize(S.DS.baseWarm, 0.35) }
                GradientStop { position: 1.0; color: S.DS.baseWarm }
            }
        }
    }
}

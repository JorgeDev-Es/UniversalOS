import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.primitives
import qs.modules.tacit
import qs.modules.stratum as S
// factory-allow: legacy-widget-regression — modules/settings/* primitives are migrated to Stratum
import ".."
import "../../claude" as Praxis

Item {
    id: accountsPage
    property var root
    property var pageScroll
    property var pageColumn
    property var faceCopy
    property alias viewing: accPage.viewing
    implicitHeight: accPage.implicitHeight

    ColumnLayout {
        id: accPage
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 0

        Praxis.AccountsModel {
            id: accountsModel
            visible: false
        }
        readonly property var am: accountsModel
        readonly property bool fromHost: accountsModel.available
        // accounts.json in the shape of the host's state; it says nothing of installs or providers
        readonly property var saved: {
            const f = root.accountsSaved;
            if (!f || (!Array.isArray(f.accounts) && !f.status))
                return { accounts: [], keys: [] };
            const folders = f.defaults?.folders ?? {};
            const raw = Array.isArray(f.accounts) ? [...f.accounts] : [];
            for (const agent of ["claude", "codex", "antigravity", "pi", "opencode"]) {
                const pid = `${agent}-personal`;
                if (f.status?.[pid] && !raw.some(a => a.id === pid))
                    raw.push({ id: pid, agent: agent, label: "Personal", home: "" });
            }
            return {
                accounts: raw.map(a => Object.assign({}, a, f.status?.[a.id] ?? {}, {
                    personal: !(a.home ?? "").includes("/agent-host/accounts/"),
                    default: (f.default?.[a.agent] ?? `${a.agent}-personal`) === a.id,
                    folders: Object.keys(folders).filter(p => folders[p]?.run?.[a.agent]?.account === a.id)
                })),
                keys: (f.keys ?? []).map(k => Object.assign({}, k, { use: k.use ?? [], state: k.check?.state ?? k.state ?? "unchecked" }))
            };
        }
        readonly property var accounts: accPage.fromHost ? accountsModel.accounts : accPage.saved.accounts
        readonly property var keys: accPage.fromHost ? accountsModel.keys : accPage.saved.keys

        // The host answers a moment after the page opens; until then no state of the link shows.
        property bool settled: false
        readonly property bool down: accPage.settled && !(accountsModel.link?.connected ?? false)
        // connected, and its hello named no accounts feature: a host older than this page
        property bool old: false
        readonly property bool oldNow: (accountsModel.link?.connected ?? false) && !accountsModel.available
        onOldNowChanged: {
            if (accPage.oldNow) {
                oldWait.restart();
            } else {
                oldWait.stop();
                accPage.old = false;
            }
        }
        Timer {
            interval: 1500
            running: true
            onTriggered: accPage.settled = true
        }
        Timer {
            id: oldWait
            interval: 1200
            onTriggered: accPage.old = accPage.oldNow
        }
        // the host's state has arrived at least once
        property bool heard: false
        Connections {
            target: accountsModel
            function onAgentsChanged() { accPage.heard = true; }
            function onAccountsChanged() { accPage.heard = true; }
            function onSigninChanged() {
                const s = accountsModel.signin;
                if (s && accPage.pending[s.account])
                    accPage.put("pending", s.account, undefined);
                if (s?.step === "done" || s?.step === "cancelled")
                    accPage.put("started", s.account, undefined);
            }
            function onInstallChanged() {
                const i = accountsModel.install;
                if (i && accPage.installPending[i.agent])
                    accPage.put("installPending", i.agent, undefined);
            }
        }

        readonly property var shownAgents: accountsModel.agentOrder.filter(a => !!accountsModel.agents[a])
        readonly property string needsLine: accPage.shownAgents.filter(a => !accountsModel.readyAgents.includes(a))
            .map(a => root.agentNeed(a, accountsModel.stepOf(a, ""))).filter(s => s.length > 0).join(" · ")
        // PAM opens the keyring with the password the lock is given (pam_gnome_keyring); a fingerprint gives it none
        readonly property string lockedLine: "The keyring is locked; keys open when you unlock the screen with your password"

        // Repeaters take these by id, and get a new list only when the ids change: a state push
        // keeps every row, with whatever is typed into it.
        function keep(obj, name, value) {
            if (JSON.stringify(obj[name]) !== JSON.stringify(value))
                obj[name] = value;
        }
        readonly property var agentListNow: accountsModel.agentOrder.filter(a => accPage.fromHost ? !!accountsModel.agents[a]
            : accPage.accounts.some(x => x.agent === a))
        property var agentList: []
        onAgentListNowChanged: accPage.keep(accPage, "agentList", accPage.agentListNow)

        // ── reading
        function accountsOf(agent) { return accPage.accounts.filter(a => a.agent === agent); }
        function account(id) { return accPage.accounts.find(a => a.id === id) ?? null; }
        function defaultOf(agent) {
            const l = accPage.accountsOf(agent);
            return l.find(a => a.default) ?? l.find(a => a.personal) ?? l[0] ?? null;
        }
        function name(agent) { return accountsModel.agentName(agent); }
        // the page shows four rows (and Keys); one opened shows only that agent, or the keys
        property string viewing: ""
        onViewingChanged: root.revealPage()
        // who an agent is signed in as: the email and plan, or the providers it can use
        function whoOf(agent) {
            const a = accPage.defaultOf(agent);
            if (!a) return "";
            if (agent === "pi" || agent === "opencode")
                return (a.providers ?? []).filter(p => p.state === "ready" && (agent !== "pi" || p.via !== "file"))
                    .map(p => accPage.providerName(p.id, p.via)).join(", ");
            return [a.email ?? "", accPage.planText(a)].filter(s => s).join(" · ");
        }
        function providerName(id, via) {
            if (via === "oauth" && id === "openai")
                return "ChatGPT";
            const n = accountsModel.providerName(id);
            return n !== id ? n : ({ xai: "xAI", "kimi-coding": "Kimi", gitlab: "GitLab", modal: "Modal" })[id] ?? id;
        }
        // "a", "a and b", "a, b and c"
        function list(words) {
            return words.length > 1 ? `${words.slice(0, -1).join(", ")} and ${words[words.length - 1]}` : (words[0] ?? "");
        }
        function cap(s) { return s ? s.charAt(0).toUpperCase() + s.slice(1) : ""; }
        function keyProvider(a) {
            return accPage.keys.find(k => k.id === a?.key)?.provider ?? ({ claude: "anthropic", codex: "openai", antigravity: "google" })[a?.agent] ?? "";
        }
        function envOf(provider) { return accountsModel.providers.find(p => p.id === provider)?.env ?? {}; }
        // a key pi or opencode keeps in its own file, into the keyring and given to it (host key_import)
        function importKey(agent, provider) {
            const line = `import:${agent}|${provider}`;
            accPage.put("keyNotes", line, "Connecting…");
            accountsModel.send({ op: "key_import", agent: agent, provider: provider }, r => {
                if (r.ev === "key" && r.state !== "refused" && r.id) accPage.put("keyNotes", line, undefined);
                else accPage.put("keyNotes", line, r.ev === "key" ? "The key was refused" : `Not connected: ${r.message ?? ""}`);
            });
        }
        // a key pasted on an agent's page: kept, then given to that agent, in one step
        function pasteKey(agent, provider, secret) {
            const line = `paste:${agent}`;
            accPage.put("keyNotes", line, "Checking…");
            accountsModel.setKey(provider, "", secret, r => {
                if (r.ev === "key" && r.state !== "refused" && r.id) {
                    accountsModel.useKey(r.id, agent, true);
                    accPage.put("keyNotes", line, undefined);
                    if (accPage.open === line) accPage.open = "";
                } else
                    accPage.put("keyNotes", line, r.ev === "key" ? "The key was refused" : `Not saved: ${r.message ?? ""}`);
            });
        }
        // what an account signs in with: a plan, the Console, or a key by its last four
        function planText(a) {
            if (a.use === "key") {
                const k = accPage.keys.find(x => x.id === a.key);
                return `${accPage.providerName(accPage.keyProvider(a))} key` + (k?.last4 ? ` ••••${k.last4}` : "");
            }
            if (a.agent === "codex")
                return a.plan ? `ChatGPT · ${accPage.cap(a.plan)} plan` : "ChatGPT";
            if (a.agent === "antigravity")
                return a.plan || "Google";
            if (a.use === "console")
                return "Console";
            return a.plan ? `${accPage.cap(a.plan)} plan` : "";
        }
        // the line under an account's name when no sign-in is in progress
        function facts(a) {
            const words = [];
            const byProvider = a.agent === "pi" || a.agent === "opencode";
            switch (a.state) {
            case "ready": words.push(a.email ?? "", byProvider ? "" : accPage.planText(a)); break;
            case "signedOut": words.push(byProvider ? "Needs a provider" : "Not signed in"); break;
            case "noProvider": words.push("Needs a provider"); break;
            case "expired": words.push(a.since ? `Signed out on ${Qt.formatDate(new Date(a.since), "d MMM")}` : "Signed out"); break;
            case "noKey": words.push(`There is no ${accPage.providerName(accPage.keyProvider(a))} key for it`); break;
            case "keyRefused": words.push(`The ${accPage.providerName(accPage.keyProvider(a))} key was refused`); break;
            case "locked": words.push("Saved passwords are locked"); break;
            case "noKeyring": words.push("The keyring isn't running. Sign out and in again to start it."); break;
            case "checking": words.push("Checking…"); break;
            case "signingIn": words.push("Signing in…"); break;
            }
            if (a.state === "ready" && !words.some(w => w))
                words.push("Ready");
            if (accPage.accountsOf(a.agent).length > 1 && accPage.defaultOf(a.agent)?.id === a.id)
                words.push("default");
            const used = (a.folders ?? []).map(p => p.split("/").filter(s => s).pop() ?? p);
            if (used.length)
                words.push(`used in ${used.join(", ")}`);
            return words.filter(w => w).join(" · ");
        }

        // ── the one second line open on the page
        // rename:<account>, useKey:<account>, signOut:<account>[|<provider>], remove:<account>,
        // code:<account>, add:<agent>, key:<provider>, replace:<key>, removeKey:<key>
        property string open: ""
        // the account an open Add key line adds a key for (it then signs in with it), or ""
        property string keyFor: ""
        onOpenChanged: accPage.keyFor = ""
        function toggle(line) { accPage.open = accPage.open === line ? "" : line; }
        function put(map, key, value) {
            const o = Object.assign({}, accPage[map]);
            if (value === undefined)
                delete o[key];
            else
                o[key] = value;
            accPage[map] = o;
        }

        // ── signing in
        // by account: the sign-ins started here ({ method, provider, at }, for Try again and the
        // ten minutes), the ones the host has not reported on yet, and its refusals (the message)
        property var started: ({})
        property var pending: ({})
        property var refusals: ({})
        property double now: Date.now()
        Timer {
            interval: 15000
            repeat: true
            running: Object.keys(accPage.started).length > 0 && root.visible
            onTriggered: accPage.now = Date.now()
        }
        function signIn(id, method, provider) {
            accPage.put("started", id, { method: method, provider: provider, at: Date.now() });
            accPage.now = Date.now();
            accPage.put("refusals", id, undefined);
            accPage.put("pending", id, true);
            accPage.open = "";
            accountsModel.login(id, method, provider, r => {
                if (r.ev !== "error")
                    return;
                accPage.put("pending", id, undefined);
                accPage.put("refusals", id, r.message ?? "");
            });
        }
        // the way the last one began; a sign-in still open in the host is cancelled first
        function again(a, provider) {
            const s = accPage.started[a.id];
            const live = accountsModel.signin?.account === a.id && !accountsModel.ended(accountsModel.signin.step);
            if (live)
                accountsModel.cancel(a.id);
            accPage.signIn(a.id, s?.method ?? (provider ? "" : a.use === "console" ? "console" : "browser"), s?.provider ?? provider ?? "");
        }
        // Cancel: the host's sign-in, or only a refusal shown here
        function cancelSignIn(id) {
            accPage.put("started", id, undefined);
            accPage.put("pending", id, undefined);
            if (accPage.open === `code:${id}`)
                accPage.open = "";
            const refusedOnly = accPage.refusals[id] !== undefined && accountsModel.signin?.account !== id;
            accPage.put("refusals", id, undefined);
            if (!refusedOnly)
                accountsModel.cancel(id);
        }
        // a sign-in shown on an account's row, or for pi and opencode on the provider's row:
        // starting | waiting | code | device | busy | failed | late | ""
        function flowOf(id, provider) {
            const s = accountsModel.signin?.account === id ? accountsModel.signin : null;
            const p = s?.provider ?? accPage.started[id]?.provider ?? "";
            if (provider !== undefined && p !== provider)
                return "";
            const late = accPage.now - (accPage.started[id]?.at ?? accPage.now) >= 600000;
            switch (s?.step ?? "") {
            case "waiting":
            case "code":
                return late ? "late" : s.step;
            case "device":
            case "busy":
                return s.step;
            case "failed":
                return late ? "late" : "failed";
            }
            if (accPage.pending[id])
                return "starting";
            if (accPage.refusals[id] !== undefined)
                return "failed";
            return provider === undefined && accPage.account(id)?.state === "signingIn" ? "waiting" : "";
        }
        // the holder of a busy port: one of the host's sign-ins (an account or an agent), else
        // what the host could name
        function holder(h) {
            const held = accPage.account(h) ?? accPage.accounts.find(a => a.agent === h && a.state === "signingIn") ?? null;
            return { account: held, name: held ? accPage.name(held.agent) : h ? accPage.name(h) : "" };
        }
        function flowText(flow, id) {
            const s = accountsModel.signin?.account === id ? accountsModel.signin : null;
            switch (flow) {
            case "starting": return "Starting the sign-in…";
            case "waiting": return s?.opened === false && s.url ? "Open the page to sign in" : "Finish signing in in your browser…";
            case "code": return "Finish signing in in your browser…";
            case "device": return "Waiting for the code to be entered…";
            case "busy": {
                const who = accPage.holder(s?.holder ?? "").name;
                return who ? `Another sign-in is open (${who})` : "Another ChatGPT sign-in is open";
            }
            case "failed": {
                const why = s ? (s.message ?? "") : (accPage.refusals[id] ?? "");
                return "Sign-in didn't finish" + (why ? `: ${why}` : "");
            }
            case "late": return "Sign-in didn't finish in 10 minutes";
            }
            return "";
        }

        // ── accounts
        function check(id) { accountsModel.send({ op: "account_check", account: id }, accPage.noted(id, "check it")); }
        function setUse(id, use, key) {
            const req = { op: "account_set", account: id, use: use };
            if (key)
                req.key = key;
            accPage.open = "";
            accountsModel.send(req, accPage.noted(id, "change how it signs in"));
        }
        // pi's and opencode's rows, "<account>|<provider>": each connected provider, then one
        // being connected
        function providerRows(agent) {
            let rows = [];
            for (const a of accPage.accountsOf(agent)) {
                const ps = a.providers ?? [];
                rows = rows.concat(ps.map(p => `${a.id}|${p.id}`));
                const s = accountsModel.signin?.account === a.id ? accountsModel.signin : null;
                const p = s?.provider ?? accPage.started[a.id]?.provider ?? "";
                const live = s ? !["done", "cancelled"].includes(s.step) : (!!accPage.pending[a.id] || accPage.refusals[a.id] !== undefined);
                if (p && live && !ps.some(x => x.id === p))
                    rows.push(`${a.id}|${p}`);
            }
            return rows;
        }
        // Connect a provider: pi's and opencode's own sign-ins (pi's Claude plan is left out: it
        // bills as extra usage), then a key from Keys the agent can read
        function connectOptions(agent) {
            const have = (accPage.defaultOf(agent)?.providers ?? []).filter(p => !p.state || p.state === "ready").map(p => p.id);
            const oauth = agent === "pi"
                ? [["openai-codex", "ChatGPT"], ["github-copilot", "GitHub Copilot"], ["openrouter", "OpenRouter"], ["xai", "xAI"], ["kimi-coding", "Kimi"]]
                : [["opencode", "OpenCode Zen"], ["openai", "ChatGPT"], ["github-copilot", "GitHub Copilot"], ["gitlab", "GitLab"]];
            // the services it signs in to (keys are rows of their own on its page)
            return oauth.filter(o => !have.includes(o[0])).map(o => ({ value: `oauth:${o[0]}`, label: o[1] }));
        }
        function connect(agent, value) {
            const a = accPage.defaultOf(agent);
            const kind = value.split(":")[0];
            const id = value.split(":").slice(1).join(":");
            if (a && kind === "oauth")
                accPage.signIn(a.id, "", id);
        }

        // ── installs
        property var installPending: ({})
        property var installRefusals: ({})
        // what stands before an agent's accounts: notInstalled | needsNode | installing | ""
        function installStep(agent) {
            if (!accPage.fromHost)
                return "";
            const s = accountsModel.stepOf(agent, "");
            if (accPage.installPending[agent] && (s === "notInstalled" || s === "needsNode"))
                return "installing";
            return ["notInstalled", "needsNode", "installing"].includes(s) ? s : "";
        }
        function install(agent, withNode) {
            accPage.put("installRefusals", agent, undefined);
            accPage.put("installPending", agent, true);
            accountsModel.installAgent(agent, withNode, r => {
                if (r.ev !== "error")
                    return;
                accPage.put("installPending", agent, undefined);
                accPage.put("installRefusals", agent, r.message ?? "");
            });
        }
        function installFacts(agent, step) {
            const i = accountsModel.install?.agent === agent ? accountsModel.install : null;
            if (step === "installing")
                return i?.step === "running" ? (i.line ?? "") : "Starting the install…";
            const why = accPage.installRefusals[agent] ?? (i?.step === "failed" ? (i.line ?? "") : null);
            const failed = why !== null ? "The install didn't finish" + (why ? `: ${why}` : "") : "";
            if (step === "needsNode")
                return failed || `${accPage.name(agent)} needs one more install first. Installing both asks for your password.`;
            return failed;
        }

        // ── keys
        // no row for a provider without a key (four "Not set" rows led the list): it is in Add a key,
        // and a link to one (an account's Add key) puts its row here (extraProviders)
        readonly property var fixedProviders: []
        property var extraProviders: []
        // "k:<key>" for each key, "p:<provider>" for a provider with none
        readonly property var keyRowsNow: {
            const out = [];
            const provs = accPage.fixedProviders.concat(accPage.keys.map(k => k.provider), accPage.extraProviders)
                .filter((p, i, all) => all.indexOf(p) === i);
            for (const p of provs) {
                const ks = accPage.keys.filter(k => k.provider === p);
                if (ks.length > 0)
                    ks.forEach(k => out.push(`k:${k.id}`));
                else
                    out.push(`p:${p}`);
            }
            return out;
        }
        property var keyRows: []
        onKeyRowsNowChanged: accPage.keep(accPage, "keyRows", accPage.keyRowsNow)
        readonly property var keyProviders: accPage.keyRowsNow.map(r => r.startsWith("p:") ? r.slice(2)
            : (accPage.keys.find(k => `k:${k.id}` === r)?.provider ?? ""))
        // by add or replace line: "Checking…", or why nothing was stored
        property var keyNotes: ({})
        // by account id: why the host refused the last change to it, until the next change
        property var accountNotes: ({})
        // The reply of a change to an account or a key: the host's refusal goes on its row, and
        // nothing shows when it went through.
        function noted(id, what) {
            accPage.put("accountNotes", id, undefined);
            return r => { if (r.ev === "error") accPage.put("accountNotes", id, `Couldn't ${what}: ${r.message ?? ""}`); };
        }
        function keyNoted(line) {
            accPage.put("keyNotes", line, undefined);
            return r => { if (r.ev === "error") accPage.put("keyNotes", line, `Not changed: ${r.message ?? ""}`); };
        }
        function keyFacts(k) {
            const by = (k.use ?? []).filter(a => a === "pi" || a === "opencode").map(a => accPage.name(a))
                .concat(accPage.signsInWith(k.id).map(a => `${a.label} (${accPage.name(a.agent)})`));
            const state = accPage.fromHost && accountsModel.keyring === "locked" ? "locked until sign-in"
                : ({ ok: "works", refused: "refused", offline: "not checked: offline", unchecked: "not checked yet" })[k.state] ?? "";
            return ["Saved securely", `••••${k.last4}`, by.length ? `used by ${accPage.list(by)}` : "", state].filter(s => s).join(" · ");
        }
        function noKeyFacts(provider) {
            const env = accPage.envOf(provider);
            const who = ["pi", "opencode"].filter(a => env[a]).map(a => accPage.name(a));
            return who.length ? `Not set · works with ${accPage.list(who)}` : "Not set";
        }
        // The secret is only passed on: the line it came from was cleared by its caller, and the
        // reply's callback is made where it cannot see it.
        function saveKey(line, provider, old, secret) {
            accPage.put("keyNotes", line, "Checking…");
            const forAccount = line === accPage.open ? accPage.keyFor : "";
            accountsModel.setKey(provider, "", secret, accPage.keySaved(line, provider, old, forAccount));
        }
        function keySaved(line, provider, old, forAccount) {
            return r => {
                if (r.ev === "key" && r.state !== "refused" && r.id) {
                    if (old)
                        accPage.moveKey(old, r.id);
                    if (forAccount)
                        accountsModel.send({ op: "account_set", account: forAccount, use: "key", key: r.id });
                    accPage.put("keyNotes", line, undefined);
                    if (accPage.open === line)
                        accPage.open = "";
                    return;
                }
                accPage.put("keyNotes", line, r.ev === "key" ? `${accPage.providerName(provider)} refused this key` : `Not saved: ${r.message ?? ""}`);
            };
        }
        // a replaced key's accounts and agents move to the new one before it goes
        function moveKey(old, id) {
            for (const a of accPage.accounts.filter(x => x.key === old.id))
                accountsModel.send({ op: "account_set", account: a.id, key: id });
            for (const agent of old.use ?? [])
                accountsModel.useKey(id, agent, true);
            accountsModel.removeKey(old.id, true);
        }
        function checkKey(k, line) {
            accPage.put("keyNotes", line, "Checking…");
            accountsModel.checkKey(k.id, r => accPage.put("keyNotes", line, r.ev === "error" ? `Not checked: ${r.message ?? ""}` : undefined));
        }
        // by key: the accounts the host named when it refused to remove it
        property var keyUsers: ({})
        // the accounts that use a key now; one back on its plan may still name it
        function signsInWith(id) { return accPage.accounts.filter(a => a.use === "key" && a.key === id); }
        // A key an account signs in with is removed only after its confirm line, and so is one the
        // host refuses to remove because an account still names it. The confirm's Remove forces.
        function removeKey(k, sure) {
            if (!sure)
                accPage.put("keyUsers", k.id, undefined);
            if (!sure && accPage.signsInWith(k.id).length > 0) {
                accPage.open = `removeKey:${k.id}`;
                return;
            }
            accPage.open = "";
            accountsModel.removeKey(k.id, sure, r => {
                if (r.ev !== "error")
                    return;
                if ((r.usedBy ?? []).length > 0) {
                    accPage.put("keyUsers", k.id, r.usedBy);
                    accPage.open = `removeKey:${k.id}`;
                }
                else
                    accPage.put("keyNotes", `replace:${k.id}`, `Not removed: ${r.message ?? ""}`);
            });
        }
        // ── deep links: accounts:<agent>, accounts:keys, accounts:keys:<provider>, and
        // accounts:keys:<provider>:<account> for the key that account signs in with
        property string wanted: ""
        function goTo(anchor) {
            root.pageAnchor = "";
            // a link opens the page it lands on: the keys, or an agent's
            const first = String(anchor).split(":")[0];
            if (first === "keys") accPage.viewing = "keys";
            else if (accountsModel.agentOrder.includes(first)) accPage.viewing = first;   // the list may not be read yet
            accPage.wanted = anchor;
            seek.opened = false;
            seek.target = "";
            seek.left = 60;
            seek.restart();
        }
        Connections {
            target: root
            function onAnchorAsked(anchor) { accPage.goTo(anchor); }
        }
        Timer {
            id: seek
            property int left: 0
            property bool opened: false
            property string target: ""     // a key's row, when the anchor names a provider
            interval: 50
            repeat: true
            onTriggered: accPage.arrive()
        }
        function findAnchor(item, name) {
            if (item.objectName === name)
                return item;
            for (let i = 0; i < item.children.length; i++) {
                const hit = accPage.findAnchor(item.children[i], name);
                if (hit)
                    return hit;
            }
            return null;
        }
        // Waits for the host's state (or for it to be down), opens the provider's Add key line
        // (or, for an account with its own key, that key's Replace line), then scrolls once the
        // row is laid out. An Add line opened for an account makes the new key its sign-in.
        function arrive() {
            if (!accPage.heard && !accPage.down && --seek.left > 0)
                return;
            const parts = accPage.wanted.split(":");
            const provider = parts[0] === "keys" ? (parts[1] ?? "") : "";
            if (provider && !seek.opened) {
                seek.opened = true;
                const a = parts.length > 2 ? accPage.account(parts.slice(2).join(":")) : null;
                const own = a?.use === "key" ? accPage.keys.find(k => k.id === a.key && k.provider === provider) ?? null : null;
                const theirs = accPage.keys.filter(k => k.provider === provider);
                const row = own ?? theirs[theirs.length - 1] ?? null;
                seek.target = row ? `acc-anchor:key:${row.id}` : `acc-anchor:keys:${provider}`;
                if (accPage.fromHost) {
                    if (!row && !accPage.keyProviders.includes(provider))
                        accPage.extraProviders = [...accPage.extraProviders, provider];
                    accPage.open = own ? `replace:${own.id}` : `key:${provider}`;
                    accPage.keyFor = !own && a ? a.id : "";
                    return;   // the line is laid out by the next tick, and the scroll counts it
                }
            }
            const it = accPage.findAnchor(accPage, seek.target || `acc-anchor:${accPage.wanted}`);
            if (!it || !it.visible || it.height <= 0) {
                if (--seek.left <= 0)
                    seek.stop();
                return;
            }
            seek.stop();
            Qt.callLater(() => accPage.land(it));
        }
        // the focus scroll's rule (onActiveFocusItemChanged), then the arrival wash
        function land(it) {
            const y = it.mapToItem(pageColumn, 0, 0).y + pageColumn.y;
            if (y < pageScroll.contentY + 20)
                pageScroll.contentY = Math.max(0, y - 40);
            else if (y + it.height > pageScroll.contentY + pageScroll.height - 20)
                pageScroll.contentY = Math.min(pageScroll.contentHeight - pageScroll.height, y + it.height - pageScroll.height + 40);
            // a group washes its tile (Group.qml: title, tile, note), a row its hover inset
            const tile = it.title !== undefined && it.children.length > 1 ? it.children[1] : null;
            const target = tile ?? it;
            const inset = tile ? 0 : 4;
            const at = target.mapToItem(pageScroll.contentItem, 0, 0);
            wash.x = at.x + inset;
            wash.y = at.y + inset;
            wash.width = target.width - 2 * inset;
            wash.height = target.height - 2 * inset;
            wash.radius = tile ? Appearance.rounding.normal : Appearance.rounding.small;
            washFade.restart();
            if (it.focusAdd)
                it.focusAdd();
            root.anchorArrived(accPage.wanted);
        }
        Rectangle {
            id: wash
            parent: pageScroll.contentItem
            z: 1
            opacity: 0
            visible: opacity > 0
            color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.84)
            NumberAnimation on opacity {
                id: washFade
                running: false
                from: 1
                to: 0
                duration: 1200
                easing.type: Easing.OutCubic
            }
        }

        Component.onCompleted: {
            accPage.agentList = accPage.agentListNow;
            accPage.keyRows = accPage.keyRowsNow;
            if (root.pageAnchor.length > 0)
                accPage.goTo(root.pageAnchor);
        }

        readonly property var knownOtherAgents: ["codex", "antigravity", "opencode", "pi"]
        readonly property var otherAgents: {
            const live = accPage.agentList.filter(a => a !== "claude");
            const out = [...accPage.knownOtherAgents];
            for (const a of live)
                if (!out.includes(a))
                    out.push(a);
            return out;
        }
        function agentTagline(agent) {
            return ({
                codex: "OpenAI coding agent",
                antigravity: "Google coding agent",
                opencode: "Open-source coding agent",
                pi: "Lightweight coding agent"
            })[agent] ?? "Not set up";
        }

        property bool startingEngine: false
        property string engineStartError: ""
        onDownChanged: {
            if (!accPage.down) {
                accPage.startingEngine = false;
                accPage.engineStartError = "";
            }
        }
        Process {
            id: startEngineProc
            command: ["systemctl", "--user", "start", "agent-host.service"]
            stderr: StdioCollector { id: startEngineErr }
            onExited: code => {
                accPage.startingEngine = false;
                if (code !== 0)
                    accPage.engineStartError = "Couldn't start the agent engine. Try restarting your session.";
                else
                    accPage.engineStartError = "";
            }
        }
        S.TStratumBanner {
            Layout.fillWidth: true
            Layout.maximumWidth: 720
            Layout.topMargin: 16
            inset: 0
            shown: accPage.down
            tone: accPage.engineStartError.length > 0 ? "risk" : "accent"
            text: accPage.engineStartError.length > 0
                ? accPage.engineStartError
                : accPage.startingEngine
                    ? "Starting the agent engine…"
                    : accPage.accounts.length > 0
                        ? "Agent engine isn't running. Showing saved accounts — start it to make changes."
                        : "Agent engine isn't running. Start it to set up or sign in."
            primaryLabel: accPage.startingEngine ? "Starting…" : "Start engine"
            onPrimaryClicked: {
                if (accPage.startingEngine)
                    return;
                accPage.startingEngine = true;
                accPage.engineStartError = "";
                startEngineProc.running = true;
            }
        }
        Summary {
            visible: !accPage.down && accPage.viewing === "" && (accPage.old
                || (accPage.fromHost && (accountsModel.keyring === "locked" || !accountsModel.anyReady)))
            glyph: "diamond"
            title: accPage.old ? "The agent engine needs a restart"
                : accountsModel.anyReady ? `${accountsModel.readyAgents.length} of ${accPage.shownAgents.length} agents ready`
                : "No agent is ready yet"
            subtitle: accPage.old ? "Restart the computer to get the newer version"
                : accountsModel.keyring === "locked" ? accPage.lockedLine
                : accountsModel.anyReady ? accPage.needsLine
                : "Set up Claude Code or another agent below. Praxis and the notch use it."
            live: !accPage.old && accountsModel.anyReady
        }

        // ── the overview: warm Stratum Claude Code hero card, Other agents, Sign-ins & API keys
        ColumnLayout {
            id: recHeroWrap
            visible: accPage.viewing === "" && (accPage.agentList.includes("claude") || accPage.agentList.length === 0)
            Layout.fillWidth: true
            Layout.maximumWidth: 720
            Layout.topMargin: 24
            spacing: 10

            readonly property string agent: "claude"
            readonly property string stateNow: accPage.installStep("claude") || (accPage.defaultOf("claude")?.state ?? "")
            readonly property bool ready: recHeroWrap.stateNow === "ready"
            readonly property string need: {
                const n = root.agentNeed("claude", recHeroWrap.stateNow), nm = accPage.name("claude");
                if (!n.startsWith(nm + " ")) return n;
                const rest = n.slice(nm.length + 1).replace(/^is\s+/i, "");
                return rest.charAt(0).toUpperCase() + rest.slice(1);
            }

            S.TText {
                text: "Recommended"
                role: "meta"
                size: 13
                wght: 520
                ink: "meta"
            }

            Item {
                id: claudeHeroCard
                Layout.fillWidth: true
                implicitHeight: claudeHeroRow.implicitHeight + 24

                S.MaterialSurface {
                    anchors { fill: parent; leftMargin: -10; rightMargin: -10 }
                    radius: S.DS.rControl
                    role: 1
                    fillColor: S.DS.washSubtle
                    opacity: (!accPage.down && claudeHeroArea.containsMouse) ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                }

                MouseArea {
                    id: claudeHeroArea
                    anchors { fill: parent; leftMargin: -10; rightMargin: -10 }
                    enabled: !accPage.down
                    hoverEnabled: true
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: accPage.viewing = "claude"
                }

                RowLayout {
                    id: claudeHeroRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 14

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            S.TText {
                                text: "Claude Code"
                                role: "row"
                                size: 14.5
                                wght: 560
                                ink: accPage.down ? "faint" : "main"
                            }
                            S.TText {
                                visible: recHeroWrap.ready || recHeroWrap.stateNow === "checking"
                                text: recHeroWrap.ready ? "· Ready" : "· Checking…"
                                role: "meta"
                                size: 12.5
                                wght: 500
                                ink: recHeroWrap.ready ? "accent" : "meta"
                            }
                        }

                        S.TText {
                            Layout.fillWidth: true
                            text: "Best starting choice for everyday tasks and coding. Works on your files and lets you undo changes."
                            role: "meta"
                            size: 13
                            ink: accPage.down ? "faint" : "meta"
                            wrapMode: Text.Wrap
                            lineHeight: 1.3
                        }

                        S.TText {
                            Layout.fillWidth: true
                            visible: recHeroWrap.ready ? accPage.whoOf("claude").length > 0 : recHeroWrap.need.length > 0
                            text: recHeroWrap.ready ? accPage.whoOf("claude") : recHeroWrap.need
                            role: "meta"
                            size: 12
                            ink: "faint"
                            wrapMode: Text.Wrap
                        }
                    }

                    S.TButton {
                        Layout.alignment: Qt.AlignVCenter
                        text: recHeroWrap.ready ? "Manage" : "Set up"
                        variant: (accPage.down || recHeroWrap.ready) ? "subtle" : "primary"
                        compact: true
                        enabled: !accPage.down
                        onClicked: accPage.viewing = "claude"
                    }
                }

                Rectangle {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: 1
                    color: S.DS.hairlineSoft
                }
            }
        }

        TonalGroup {
            visible: accPage.viewing === ""
            maxWidth: 720
            title: "Other agents"
            Repeater {
                model: accPage.otherAgents
                SettingRow {
                    id: ov
                    required property string modelData
                    readonly property string agent: ov.modelData
                    readonly property string stateNow: accPage.installStep(ov.agent) || (accPage.defaultOf(ov.agent)?.state ?? "")
                    readonly property bool ready: ov.stateNow === "ready"
                    readonly property string need: {
                        const n = root.agentNeed(ov.agent, ov.stateNow), nm = accPage.name(ov.agent);
                        if (!n.startsWith(nm + " ")) return n;
                        const rest = n.slice(nm.length + 1).replace(/^is\s+/i, "");
                        return rest.charAt(0).toUpperCase() + rest.slice(1);
                    }
                    enabled: !accPage.down
                    label: accPage.name(ov.agent)
                    description: ov.ready ? (accPage.whoOf(ov.agent) || "Ready")
                        : ov.stateNow === "checking" ? "Checking…" : (ov.need || accPage.agentTagline(ov.agent))
                    onActivated: if (!accPage.down) accPage.viewing = ov.agent
                    control: Row {
                        spacing: 10
                        S.TText {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: ov.ready
                            text: "Ready"
                            role: "meta"
                            size: 13
                            wght: 520
                            ink: "accent"
                        }
                        S.TButton {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !ov.ready && ov.stateNow !== "checking"
                            text: "Set up"
                            variant: "subtle"
                            compact: true
                            enabled: !accPage.down
                            onClicked: accPage.viewing = ov.agent
                        }
                        S.TGlyph {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: ov.ready
                            text: "chevron_right"
                            size: 18
                            ink: "meta"
                        }
                    }
                }
            }
        }

        TonalGroup {
            visible: accPage.viewing === ""
            maxWidth: 720
            title: "Sign-ins & API keys"
            SettingRow {
                glyph: "key"
                label: "API keys"
                enabled: !accPage.down
                description: accPage.down
                    ? "Start the agent engine above · Use your own API key with supported agents"
                    : accPage.keys.length > 0
                        ? `${accPage.keys.length} saved securely · Use your own API key with supported agents`
                        : "Use your own API key with supported agents"
                onActivated: if (!accPage.down) accPage.viewing = "keys"
                control: S.TGlyph { text: "chevron_right"; size: 18; ink: accPage.down ? "faint" : "meta" }
            }
        }
        // back to AI agents overview
        BackLine {
            visible: accPage.viewing !== ""
            text: "AI agents"
            onClicked: accPage.viewing = ""
        }

        Repeater {
            model: ["claude", ...accPage.otherAgents]
            Group {
                id: ag
                required property string modelData
                readonly property string agent: ag.modelData
                readonly property var info: accountsModel.agents[ag.agent] ?? null
                readonly property string step: accPage.installStep(ag.agent)
                // pi and opencode list what they sign in to, one row per provider
                readonly property bool providerAgent: ag.agent === "pi" || ag.agent === "opencode"
                readonly property bool byProvider: ag.providerAgent && accPage.fromHost
                readonly property var idsNow: ag.byProvider ? accPage.providerRows(ag.agent) : accPage.accountsOf(ag.agent).map(a => a.id)
                property var ids: []
                onIdsNowChanged: accPage.keep(ag, "ids", ag.idsNow)
                Component.onCompleted: ag.ids = ag.idsNow
                objectName: `acc-anchor:${ag.agent}`
                title: accPage.name(ag.agent)
                visible: accPage.viewing === ag.agent
                // the agent's state on its heading's line: Ready, or what it needs in sand; its version
                // on hover (as a line under the list it read as an account)
                readonly property string stateNow: ag.step || (accPage.defaultOf(ag.agent)?.state ?? "")
                readonly property string need: {
                    const n = root.agentNeed(ag.agent, ag.stateNow), nm = accPage.name(ag.agent);
                    if (!n.startsWith(nm + " ")) return n;
                    const rest = n.slice(nm.length + 1).replace(/^is\s+/i, "");
                    return rest.charAt(0).toUpperCase() + rest.slice(1);
                }
                aside: ag.stateNow === "ready" ? "Ready" : ag.stateNow === "checking" ? "Checking…" : ag.need
                asideAttention: ag.stateNow !== "ready" && ag.stateNow !== "checking" && ag.need.length > 0
                asideTip: ag.info?.installed && ag.info.version ? `Version ${ag.info.version}` : ""

                property string pasteProvider: ""
                // Add another account: the way it signs in, its key, then its name
                property string addUse: "plan"
                property string addKey: ""
                property string addError: ""
                readonly property string addProvider: ag.agent === "claude" ? "anthropic" : ag.agent === "antigravity" ? "google" : "openai"
                readonly property var addKeys: accPage.keys.filter(k => k.provider === ag.addProvider)
                function add() {
                    const label = nameField.text.trim();
                    if (!label.length) {
                        ag.addError = "Enter a name for this account";
                        nameField.focusInput();
                        return;
                    }
                    if (ag.addUse === "key" && !ag.addKey) {
                        ag.addError = "Choose the key it signs in with";
                        return;
                    }
                    const use = ag.addUse;
                    ag.addError = "";
                    accountsModel.addAccount(ag.agent, label, use, use === "key" ? ag.addKey : "", r => {
                        if (r.ev !== "account") {
                            ag.addError = `Not added: ${r.message ?? ""}`;
                            return;
                        }
                        accPage.open = "";
                        if (use !== "key")
                            accPage.signIn(r.id, use === "console" ? "console" : "browser", "");
                    });
                }

                SettingRow {
                    visible: ag.step.length > 0
                    clickable: false
                    label: ag.step === "installing" ? `Installing ${accPage.name(ag.agent)}…`
                        : ag.step === "needsNode" ? "Needs one more install" : "Not installed"
                    description: accPage.installFacts(ag.agent, ag.step)
                    control: TextButton {
                        label: ag.step === "installing" ? "Cancel" : ag.step === "needsNode" ? "Install both" : "Install"
                        onPressed: {
                            if (ag.step !== "installing") {
                                accPage.install(ag.agent, ag.step === "needsNode");
                                return;
                            }
                            accPage.put("installPending", ag.agent, undefined);
                            accountsModel.cancelInstall(ag.agent);
                        }
                    }
                }
                Repeater {
                    model: ag.step || ag.byProvider ? [] : ag.ids
                    AccountBlock { page: accPage }
                }
                Repeater {
                    model: ag.step || !ag.byProvider ? [] : ag.ids
                    ProviderBlock { page: accPage }
                }

                SettingRow {
                    visible: accPage.fromHost && !ag.step && !ag.providerAgent
                    glyph: "add"
                    label: "Add another account"
                    onActivated: {
                        ag.addUse = "plan";
                        ag.addKey = "";
                        ag.addError = "";
                        accPage.toggle(`add:${ag.agent}`);
                    }
                }
                ChoiceRow {
                    visible: accPage.open === `add:${ag.agent}`
                    topRule: true
                    label: "Sign in with"
                    options: ag.agent === "claude"
                        ? [{ value: "plan", label: "Plan" }, { value: "console", label: "Console" }, { value: "key", label: "Key" }]
                        : [{ value: "plan", label: "Plan" }, { value: "key", label: "Key" }]
                    current: ag.addUse
                    onPicked: value => {
                        ag.addUse = value;
                        ag.addKey = value === "key" ? (ag.addKeys[0]?.id ?? "") : "";
                    }
                }
                ChoiceRow {
                    visible: accPage.open === `add:${ag.agent}` && ag.addUse === "key" && ag.addKeys.length > 0
                    topRule: true
                    asList: true
                    label: "Key"
                    options: ag.addKeys.map(k => ({ value: k.id, label: `${accPage.providerName(k.provider)} key ••••${k.last4}` }))
                    current: ag.addKey
                    onPicked: value => ag.addKey = value
                }
                SettingRow {
                    visible: accPage.open === `add:${ag.agent}` && ag.addUse === "key" && ag.addKeys.length === 0
                    topRule: true
                    clickable: false
                    label: `There is no ${accPage.providerName(ag.addProvider)} key yet`
                    control: TextButton {
                        label: "Add one"
                        onPressed: accPage.goTo(`keys:${ag.addProvider}`)
                    }
                }
                SettingRow {
                    visible: accPage.open === `add:${ag.agent}`
                    topRule: true
                    clickable: false
                    label: "Name"
                    description: ag.addError || (ag.agent === "claude"
                        ? "Shares settings, skills and history with Personal. Its connected tools are its own."
                        : ag.agent === "antigravity"
                        ? "Uses its own sign-in. Shares settings and skills with Personal."
                        : "Shares settings and sessions with Personal.")
                    onVisibleChanged: if (visible) {
                        nameField.text = "";
                        nameField.focusInput();
                    }
                    control: RowLayout {
                        spacing: 6
                        LineField {
                            id: nameField
                            placeholder: "Work"
                            onAccepted: ag.add()
                            onCancelled: accPage.open = ""
                        }
                        TextButton {
                            label: ag.addUse === "key" ? "Add" : "Sign in"
                            onPressed: ag.add()
                        }
                    }
                }

                // ── connecting pi or opencode to a service: sign in, a key you already have, or paste one
                // here (it was one "Choose" list whose key choice sent you off to Keys and back)
                ChoiceRow {
                    readonly property var choices: accPage.connectOptions(ag.agent)
                    visible: accPage.fromHost && !ag.step && ag.providerAgent && choices.length > 0
                    glyph: "login"
                    asList: true
                    label: "Sign in with a service"
                    description: ["signedOut", "noProvider"].includes(accPage.defaultOf(ag.agent)?.state ?? "")
                        ? `${accPage.name(ag.agent)} needs one before it can start a session` : "Opens your browser"
                    options: choices
                    current: ""
                    onPicked: value => accPage.connect(ag.agent, value)
                }
                Repeater {
                    model: !accPage.fromHost || ag.step || !ag.providerAgent ? []
                        : accPage.keys.filter(k => accPage.envOf(k.provider)[ag.agent] && !(k.use ?? []).includes(ag.agent))
                    SettingRow {
                        required property var modelData
                        glyph: "key"
                        clickable: false
                        label: `Your ${accPage.providerName(modelData.provider)} key`
                        description: `Saved securely · ••••${modelData.last4}`
                        control: TextButton { label: "Use"; onPressed: accountsModel.useKey(modelData.id, ag.agent, true, accPage.keyNoted(`paste:${ag.agent}`)) }
                    }
                }
                SettingRow {
                    visible: accPage.fromHost && !ag.step && ag.providerAgent
                    glyph: "add"
                    label: "Paste a key"
                    description: accPage.keyNotes[`paste:${ag.agent}`] ?? "From Anthropic, OpenAI, OpenRouter or Google"
                    onActivated: accPage.toggle(`paste:${ag.agent}`)
                }
                ChoiceRow {
                    visible: accPage.open === `paste:${ag.agent}`
                    label: "Service"
                    options: (accountsModel.providers ?? []).filter(x => x.env?.[ag.agent]).map(x => ({ value: x.id, label: x.name ?? x.id }))
                    current: ag.pasteProvider || (options[0]?.value ?? "")
                    onPicked: value => ag.pasteProvider = value
                }
                SettingRow {
                    visible: accPage.open === `paste:${ag.agent}`
                    clickable: false
                    label: "Key"
                    description: accPage.keyNotes[`paste:${ag.agent}`] ?? ""
                    onVisibleChanged: if (visible) pasteField.focusInput()
                    control: RowLayout {
                        spacing: 6
                        LineField {
                            id: pasteField
                            secret: true
                            placeholder: "Paste it here"
                            onTextChanged: if (text.length > 0 && accPage.keyNotes[`paste:${ag.agent}`] === "Paste an API key first") accPage.put("keyNotes", `paste:${ag.agent}`, undefined)
                            onAccepted: connectPasted.picked()
                            onCancelled: accPage.open = ""
                        }
                        Slab { text: "Cancel"; onPicked: accPage.open = "" }
                        Slab {
                            id: connectPasted
                            text: "Connect"
                            key: "↵"
                            tone: "default"
                            onPicked: {
                                const secret = pasteField.text.trim();
                                const provider = ag.pasteProvider || ((accountsModel.providers ?? []).find(x => x.env?.[ag.agent])?.id ?? "");
                                if (!secret.length) {
                                    accPage.put("keyNotes", `paste:${ag.agent}`, "Paste an API key first");
                                    pasteField.focusInput();
                                    return;
                                }
                                pasteField.text = "";
                                if (provider) accPage.pasteKey(ag.agent, provider, secret);
                            }
                        }
                    }
                }
            }
        }

        Group {
            objectName: "acc-anchor:keys"
            visible: accPage.viewing === "keys" && (accPage.fromHost || accPage.keys.length > 0)
            title: "Keys"
            note: "Keys are stored encrypted on this computer; an agent can read its key only while it runs."
            Repeater {
                model: accPage.keyRows
                KeyBlock { page: accPage }
            }
            ChoiceRow {
                readonly property var choices: accountsModel.providers.filter(p => !accPage.keyProviders.includes(p.id))
                    .map(p => ({ value: p.id, label: p.name ?? p.id }))
                visible: accPage.fromHost && choices.length > 0
                glyph: "add"
                asList: true
                label: "Add a key"
                description: "For your agents"
                options: choices
                current: ""
                onPicked: value => accPage.goTo(`keys:${value}`)
            }
        }
    }

    component AccountBlock: ColumnLayout {
        id: ab
        required property string modelData      // the account's id
        property var page: null
        // a hairline above, as a group's own rows have, unless it is the group's first (Group.firstRow)
        property bool topRule: !!ab.parent && ab.parent.firstRow !== undefined && ab.parent.firstRow !== null && ab.parent.firstRow !== ab
        readonly property var acct: ab.page.account(ab.modelData) ?? ({ id: ab.modelData, agent: "", label: "" })
        readonly property string flow: ab.page.flowOf(ab.modelData)
        readonly property string agentName: ab.page.name(ab.acct.agent)
        readonly property string provider: ab.page.keyProvider(ab.acct)
        readonly property var providerKeys: ab.page.keys.filter(k => k.provider === ab.provider)
        Layout.fillWidth: true
        spacing: 0
        function relayout() {}   // SettingRow calls this on its parent when it hides
        onVisibleChanged: if (parent && parent.relayout) Qt.callLater(parent.relayout)
        function rename() {
            const t = renameField.text.trim();
            if (t.length > 0 && t !== ab.acct.label)
                ab.page.am.rename(ab.modelData, t, ab.page.noted(ab.modelData, "rename it"));
            ab.page.open = "";
        }
        // its own key, while it signs in with one
        readonly property var ownKey: ab.acct.use === "key" ? ab.page.keys.find(k => k.id === ab.acct.key) ?? null : null
        // the row's buttons: a sign-in's Cancel, or Try again and Cancel, else what its state needs.
        // A key is replaced only when it is the account's own; without one it picks or adds one.
        readonly property var acts: {
            const a = ab.acct;
            const p = ab.page;
            if (["starting", "waiting", "code", "device", "busy"].includes(ab.flow))
                return [{ label: "Cancel", run: () => p.cancelSignIn(a.id) }];
            if (ab.flow === "failed" || ab.flow === "late")
                return [{ label: "Try again", run: () => p.again(a, "") }, { label: "Cancel", run: () => p.cancelSignIn(a.id) }];
            switch (a.state) {
            case "signedOut":
            case "expired":
                return a.use === "key" ? [] : [{ label: "Sign in", run: () => p.signIn(a.id, a.use === "console" ? "console" : "browser", "") }];
            case "noKey":
            case "keyRefused":
                if (ab.ownKey)
                    return [{ label: "Replace key", run: () => p.goTo(`keys:${ab.provider}:${a.id}`) }];
                if (ab.providerKeys.length > 0)
                    return [{ label: "Choose key", run: () => p.toggle(`useKey:${a.id}`) }];
                return [{ label: "Add key", run: () => p.goTo(`keys:${ab.provider}:${a.id}`) }];
            }
            return [];
        }
        readonly property var menu: {
            const a = ab.acct;
            const p = ab.page;
            return [
                p.accountsOf(a.agent).length > 1
                    ? { label: `Default for ${ab.agentName}`, checked: p.defaultOf(a.agent)?.id === a.id, run: () => p.am.makeDefault(a.id, p.noted(a.id, "make it the default")) } : null,
                { label: "Check again", run: () => p.check(a.id) },
                { label: "Rename…", run: () => p.toggle(`rename:${a.id}`) },
                a.use === "key" ? { label: "Use the plan instead", run: () => p.setUse(a.id, "plan", "") }
                    : { label: "Use a key instead…", run: () => p.toggle(`useKey:${a.id}`) },
                a.use !== "key" && (a.state === "ready" || a.state === "checking") ? { label: "Sign out", run: () => p.toggle(`signOut:${a.id}`) } : null,
                a.personal ? null : { label: "Remove account", run: () => p.toggle(`remove:${a.id}`) }
            ].filter(x => x);
        }

        SettingRow {
            // who you are first (the email), its name and plan under it; "Personal" on every row said nothing
            readonly property bool byEmail: !ab.flow && ab.acct.state === "ready" && (ab.acct.email ?? "").length > 0
            topRule: ab.topRule
            clickable: false
            label: byEmail ? ab.acct.email : (ab.acct.label ?? "")
            description: ab.flow ? ab.page.flowText(ab.flow, ab.modelData)
                : ab.page.accountNotes[ab.modelData] ? ab.page.accountNotes[ab.modelData]
                : byEmail ? [ab.acct.label ?? "", ab.page.planText(ab.acct)].filter(s => s).join(" · ")
                : ab.page.facts(ab.acct)
            control: RowLayout {
                spacing: 4
                TextButton {
                    visible: ab.page.fromHost && ab.acts.length > 0
                    label: ab.acts[0]?.label ?? ""
                    onPressed: ab.acts[0].run()
                }
                TextButton {
                    visible: ab.page.fromHost && ab.acts.length > 1
                    label: ab.acts[1]?.label ?? ""
                    onPressed: ab.acts[1].run()
                }
                RowMenu {
                    visible: ab.page.fromHost && !ab.flow
                    items: ab.menu
                }
            }
        }
        SignInLines {
            page: ab.page
            account: ab.acct
            flow: ab.flow
        }
        SettingRow {
            visible: ab.page.open === `rename:${ab.modelData}`
            topRule: true
            clickable: false
            label: "Name"
            onVisibleChanged: if (visible) {
                renameField.text = ab.acct.label ?? "";
                renameField.focusInput();
            }
            control: RowLayout {
                spacing: 6
                LineField {
                    id: renameField
                    onAccepted: ab.rename()
                    onCancelled: ab.page.open = ""
                }
                TextButton {
                    label: "Rename"
                    onPressed: ab.rename()
                }
            }
        }
        ChoiceRow {
            visible: ab.page.open === `useKey:${ab.modelData}`
            topRule: true
            asList: true
            label: "Sign in with"
            description: ab.providerKeys.length > 0 ? "" : `There is no ${ab.page.providerName(ab.provider)} key yet`
            options: ab.providerKeys.map(k => ({ value: k.id, label: `${ab.page.providerName(k.provider)} key ••••${k.last4}` }))
                .concat([{ value: "add", label: "Add a key in Keys" }])
            current: ""
            onPicked: value => {
                if (value === "add")
                    ab.page.goTo(`keys:${ab.provider}:${ab.modelData}`);
                else
                    ab.page.setUse(ab.modelData, "key", value);
            }
        }
        SettingRow {
            visible: ab.page.open === `signOut:${ab.modelData}`
            topRule: true
            clickable: false
            label: `Sign out of ${ab.acct.email || ab.acct.label}?`
            description: "Sessions stay."
            control: RowLayout {
                spacing: 10
                Slab {
                    text: "Sign out"
                    tone: "risk"
                    onPicked: {
                        ab.page.open = "";
                        ab.page.am.logout(ab.modelData, "", ab.page.noted(ab.modelData, "sign out"));
                    }
                }
                Slab {
                    text: "Keep"
                    tone: "default"
                    onPicked: ab.page.open = ""
                }
            }
        }
        SettingRow {
            visible: ab.page.open === `remove:${ab.modelData}`
            topRule: true
            clickable: false
            label: `Remove ${ab.acct.label}?`
            description: "Its running sessions close, its sign-in is deleted and its folder goes to the Trash."
            control: RowLayout {
                spacing: 10
                Slab {
                    text: "Remove"
                    tone: "risk"
                    onPicked: {
                        ab.page.open = "";
                        ab.page.am.remove(ab.modelData, ab.page.noted(ab.modelData, "remove it"));
                    }
                }
                Slab {
                    text: "Keep"
                    tone: "default"
                    onPicked: ab.page.open = ""
                }
            }
        }
    }

    // One provider pi or opencode reaches: signed in through it, a key from Keys, or a key in the
    // agent's own file (a fact; nothing here moves it). A provider being connected has a row too.
    component ProviderBlock: ColumnLayout {
        id: pb
        required property string modelData      // "<account id>|<provider id>"
        property var page: null
        // a hairline above, as a group's own rows have, unless it is the group's first (Group.firstRow)
        property bool topRule: !!pb.parent && pb.parent.firstRow !== undefined && pb.parent.firstRow !== null && pb.parent.firstRow !== pb
        readonly property string accountId: pb.modelData.split("|")[0]
        readonly property string pid: pb.modelData.split("|").slice(1).join("|")
        readonly property var acct: pb.page.account(pb.accountId) ?? ({ id: pb.accountId, agent: "", label: "", providers: [] })
        readonly property var prov: (pb.acct.providers ?? []).find(p => p.id === pb.pid) ?? null
        readonly property string flow: pb.page.flowOf(pb.accountId, pb.pid)
        readonly property string agentName: pb.page.name(pb.acct.agent)
        readonly property var key: pb.prov?.via === "key"
            ? pb.page.keys.find(k => k.provider === pb.pid && (k.use ?? []).includes(pb.acct.agent)) ?? null : null
        Layout.fillWidth: true
        spacing: 0
        function relayout() {}
        onVisibleChanged: if (parent && parent.relayout) Qt.callLater(parent.relayout)
        readonly property string facts: {
            const p = pb.prov;
            if (!p)
                return "";
            switch (p.state ?? "ready") {
            case "locked": return "The keyring is locked";
            case "refused":
            case "keyRefused": return "The key was refused";
            case "expired":
            case "signedOut": return "Signed out";
            }
            if (p.via === "file")
                return pb.page.keyNotes[`import:${pb.acct.agent}|${pb.pid}`]
                    ?? (pb.importable ? `In ${pb.agentName}'s own file, not connected here` : `In ${pb.agentName}'s own file`);
            if (p.via === "key")
                return "Your key from Keys" + (pb.key ? ` · ••••${pb.key.last4}` : "");
            return "Signed in";
        }
        // a key in pi's own file that Keys can hold (Modal, say, it cannot): pi alone does not count
        // its own file's keys (opencode's work as they are)
        readonly property bool importable: pb.prov?.via === "file" && pb.acct.agent === "pi" && pb.page.fromHost
            && (accountsModel.providers ?? []).some(x => x.id === pb.pid)
        readonly property var acts: {
            if (pb.importable)
                return [{ label: "Use here", run: () => pb.page.importKey(pb.acct.agent, pb.pid) }];
            if (["starting", "waiting", "code", "device", "busy"].includes(pb.flow))
                return [{ label: "Cancel", run: () => pb.page.cancelSignIn(pb.accountId) }];
            if (pb.flow === "failed" || pb.flow === "late")
                return [{ label: "Try again", run: () => pb.page.again(pb.acct, pb.pid) }, { label: "Cancel", run: () => pb.page.cancelSignIn(pb.accountId) }];
            if (pb.prov?.via === "oauth" && (pb.prov.state === "expired" || pb.prov.state === "signedOut"))
                return [{ label: "Sign in", run: () => pb.page.signIn(pb.accountId, "", pb.pid) }];
            return [];
        }
        readonly property var menu: pb.prov?.via === "oauth" ? [{ label: "Sign out", run: () => pb.page.toggle(`signOut:${pb.modelData}`) }]
            : pb.key ? [{ label: `Stop using this key with ${pb.agentName}`, run: () => pb.page.am.useKey(pb.key.id, pb.acct.agent, false, pb.page.noted(pb.accountId, "stop using the key")) }]
            : []

        SettingRow {
            topRule: pb.topRule
            clickable: false
            label: (pb.page.accountsOf(pb.acct.agent).length > 1 ? `${pb.acct.label} · ` : "") + pb.page.providerName(pb.pid, pb.prov?.via ?? "oauth")
            description: pb.flow ? pb.page.flowText(pb.flow, pb.accountId) : pb.page.accountNotes[pb.accountId] ?? pb.facts
            control: RowLayout {
                spacing: 4
                TextButton {
                    visible: pb.page.fromHost && pb.acts.length > 0
                    label: pb.acts[0]?.label ?? ""
                    onPressed: pb.acts[0].run()
                }
                TextButton {
                    visible: pb.page.fromHost && pb.acts.length > 1
                    label: pb.acts[1]?.label ?? ""
                    onPressed: pb.acts[1].run()
                }
                RowMenu {
                    visible: pb.page.fromHost && !pb.flow && pb.menu.length > 0
                    items: pb.menu
                }
            }
        }
        SignInLines {
            page: pb.page
            account: pb.acct
            flow: pb.flow
        }
        SettingRow {
            visible: pb.page.open === `signOut:${pb.modelData}`
            topRule: true
            clickable: false
            label: `Sign out of ${pb.page.providerName(pb.pid, "oauth")} in ${pb.agentName}?`
            description: "Sessions stay."
            control: RowLayout {
                spacing: 10
                Slab {
                    text: "Sign out"
                    tone: "risk"
                    onPicked: {
                        pb.page.open = "";
                        pb.page.am.logout(pb.accountId, pb.pid, pb.page.noted(pb.accountId, "sign out"));
                    }
                }
                Slab {
                    text: "Keep"
                    tone: "default"
                    onPicked: pb.page.open = ""
                }
            }
        }
    }

    // What a sign-in in progress needs under its row: Open it again and I have a code (Claude), the
    // code field, a device code to type elsewhere, or the ways out of a busy port.
    component SignInLines: ColumnLayout {
        id: sl
        property var page: null
        property var account: null
        property string flow: ""
        readonly property var signin: sl.page.am.signin?.account === sl.account?.id ? sl.page.am.signin : null
        readonly property bool coding: sl.flow === "code" || (sl.flow === "waiting" && sl.page.open === `code:${sl.account?.id}`)
        property string codeNote: ""
        property bool copied: false
        Layout.fillWidth: true
        spacing: 0
        function relayout() {}
        // the code goes to the host and the field is emptied in the same step
        function sendCode() {
            const c = codeField.text.trim();
            codeField.text = "";
            if (!c.length)
                return;
            sl.codeNote = "";
            sl.page.am.code(sl.account.id, c, r => {
                if (r.ev === "error")
                    sl.codeNote = `The code didn't go through: ${r.message ?? ""}`;
            });
        }
        readonly property var actions: {
            const p = sl.page;
            const a = sl.account;
            if (!a || !p.fromHost)
                return [];
            if (sl.flow === "waiting" && !sl.coding)
                return [
                    sl.signin?.url ? { label: sl.signin.opened === false ? "Open the page" : "Open it again", run: () => Qt.openUrlExternally(sl.signin.url) } : null,
                    a.agent === "claude" ? { label: "I have a code", run: () => p.open = `code:${a.id}` } : null
                ].filter(x => x);
            if (sl.flow === "busy") {
                const h = p.holder(sl.signin?.holder ?? "");
                return [
                    h.account ? { label: "Cancel it", run: () => { p.am.cancel(h.account.id); p.cancelSignIn(a.id); } }
                        : { label: "Try again", run: () => p.again(a, "") },
                    a.agent === "codex" ? { label: "Use a code instead", run: () => p.signIn(a.id, "device", "") } : null
                ].filter(x => x);
            }
            return [];
        }

        ActionLine {
            visible: sl.actions.length > 0
            items: sl.actions
        }
        SettingRow {
            visible: sl.coding
            topRule: true
            clickable: false
            label: "Code"
            description: sl.codeNote
            onVisibleChanged: if (visible) {
                codeField.text = "";
                codeField.focusInput();
            } else {
                codeField.text = "";
            }
            control: RowLayout {
                spacing: 6
                LineField {
                    id: codeField
                    implicitWidth: 250
                    placeholder: "Paste the code the page shows"
                    onAccepted: sl.sendCode()
                    onCancelled: if (sl.page.open === `code:${sl.account?.id}`) sl.page.open = ""
                }
                Slab {
                    text: "Finish"
                    key: "↵"
                    tone: "default"
                    onPicked: sl.sendCode()
                }
            }
        }
        SettingRow {
            visible: sl.flow === "device"
            topRule: true
            clickable: false
            label: `Enter ${sl.signin?.userCode ?? ""} at ${(sl.signin?.url ?? "").replace(/^https?:\/\//, "")}`
            control: TextButton {
                label: sl.copied ? "Copied" : "Copy"
                onPressed: {
                    Quickshell.clipboardText = sl.signin?.userCode ?? "";
                    sl.copied = true;
                    copiedReset.restart();
                }
            }
        }
        Timer {
            id: copiedReset
            interval: 1500
            onTriggered: sl.copied = false
        }
    }

    // One provider's key on the Accounts page, or the provider with none: its facts, the Add key or
    // Replace line, and the confirm for removing a key an account signs in with. The key is typed
    // into a LineField emptied by the handler that sends it, never a FieldRow, whose text binding
    // would keep the value.
    component KeyBlock: ColumnLayout {
        id: kb
        required property string modelData      // "k:<key id>", or "p:<provider>" for one with no key
        property var page: null
        // a hairline above, as a group's own rows have, unless it is the group's first (Group.firstRow)
        property bool topRule: !!kb.parent && kb.parent.firstRow !== undefined && kb.parent.firstRow !== null && kb.parent.firstRow !== kb
        readonly property var key: kb.modelData.startsWith("k:") ? kb.page.keys.find(k => `k:${k.id}` === kb.modelData) ?? null : null
        readonly property string provider: kb.key?.provider ?? (kb.modelData.startsWith("p:") ? kb.modelData.slice(2) : "")
        readonly property string line: kb.key ? `replace:${kb.key.id}` : `key:${kb.provider}`
        readonly property string note: kb.page.keyNotes[kb.line] ?? ""
        readonly property var env: kb.page.envOf(kb.provider)
        // for the remove confirm: the accounts that sign in with the key, and the others the host
        // named when it refused (back on their plan, still holding the key)
        readonly property var signers: !kb.key ? [] : kb.page.signsInWith(kb.key.id)
        readonly property var holders: !kb.key ? [] : (kb.page.keyUsers[kb.key.id] ?? []).map(id => kb.page.account(id))
            .filter(a => a && !kb.signers.some(s => s.id === a.id))
        // The provider's Add key line sits under its last key, or under its row when it has none.
        readonly property var providerKeys: kb.page.keys.filter(k => k.provider === kb.provider)
        readonly property bool addHere: !kb.key || kb.providerKeys[kb.providerKeys.length - 1]?.id === kb.key.id
        readonly property string addLine: `key:${kb.provider}`
        // the line open under this block: its key's Replace, or the provider's Add key
        readonly property string entry: kb.page.open === kb.line ? kb.line : kb.addHere && kb.page.open === kb.addLine ? kb.addLine : ""
        readonly property var addFor: kb.entry === kb.addLine && kb.page.keyFor ? kb.page.account(kb.page.keyFor) : null
        objectName: kb.key ? `acc-anchor:key:${kb.key.id}` : `acc-anchor:keys:${kb.provider}`
        Layout.fillWidth: true
        spacing: 0
        function relayout() {}
        function focusAdd() { keyField.focusInput(); }
        function who(accts) { return kb.page.list(accts.map(a => `${a.label} (${kb.page.name(a.agent)})`)); }
        function save() {
            const secret = keyField.text.trim();
            const line = kb.entry;
            if (!secret.length) {
                if (line.length > 0)
                    kb.page.put("keyNotes", line, "Paste a key first");
                keyField.focusInput();
                return;
            }
            keyField.text = "";
            if (line.length > 0)
                kb.page.saveKey(line, kb.provider, line === kb.line ? kb.key : null, secret);
        }
        readonly property var menu: !kb.key ? [] : [
            kb.env.pi ? { label: "Use with pi", checked: kb.key.use.includes("pi"), run: () => kb.page.am.useKey(kb.key.id, "pi", !kb.key.use.includes("pi"), kb.page.keyNoted(kb.line)) } : null,
            kb.env.opencode ? { label: "Use with opencode", checked: kb.key.use.includes("opencode"), run: () => kb.page.am.useKey(kb.key.id, "opencode", !kb.key.use.includes("opencode"), kb.page.keyNoted(kb.line)) } : null,
            { label: "Check again", run: () => kb.page.checkKey(kb.key, kb.line) },
            { label: "Replace…", run: () => kb.page.toggle(kb.line) },
            { label: "Remove", run: () => kb.page.removeKey(kb.key, false) }
        ].filter(x => x)

        SettingRow {
            topRule: kb.topRule
            clickable: false
            label: kb.key && kb.page.keys.filter(k => k.provider === kb.provider).length > 1 ? kb.key.label : kb.page.providerName(kb.provider)
            description: kb.note || (kb.key ? kb.page.keyFacts(kb.key) : kb.page.noKeyFacts(kb.provider))
            control: RowLayout {
                spacing: 4
                TextButton {
                    visible: kb.page.fromHost && !kb.key
                    label: kb.page.open === kb.line ? "Cancel" : "Add key"
                    onPressed: kb.page.toggle(kb.line)
                }
                RowMenu {
                    visible: kb.page.fromHost && !!kb.key
                    items: kb.menu
                }
            }
        }
        SettingRow {
            visible: kb.page.fromHost && kb.entry.length > 0
            topRule: true
            clickable: false
            label: kb.entry !== kb.line ? "Another key" : kb.key ? "New key" : "Key"
            // an Add line under a key row keeps its own Checking… and refusal here, not on that key
            description: (kb.entry !== kb.line ? kb.page.keyNotes[kb.entry] ?? "" : "")
                || (kb.addFor ? `${kb.addFor.label} (${kb.page.name(kb.addFor.agent)}) will sign in with it` : "")
            onVisibleChanged: if (visible)
                kb.focusAdd();
            else
                keyField.text = "";
            control: RowLayout {
                spacing: 6
                LineField {
                    id: keyField
                    implicitWidth: 240
                    secret: true
                    placeholder: "Paste the key"
                    onTextChanged: if (text.length > 0 && kb.entry.length > 0 && kb.page.keyNotes[kb.entry] === "Paste a key first") kb.page.put("keyNotes", kb.entry, undefined)
                    onAccepted: kb.save()
                    onCancelled: kb.page.open = ""
                }
                Slab {
                    text: "Save"
                    key: "↵"
                    tone: "default"
                    onPicked: kb.save()
                }
            }
        }
        SettingRow {
            visible: !!kb.key && kb.page.open === `removeKey:${kb.key.id}`
            topRule: true
            clickable: false
            label: [kb.signers.length > 0 ? `${kb.who(kb.signers)} sign${kb.signers.length > 1 ? "" : "s"} in with this key.` : "",
                    kb.holders.length > 0 ? `This key is still set on ${kb.who(kb.holders)}.` : ""]
                .filter(s => s.length > 0).join(" ") || "An account uses this key."
            control: RowLayout {
                spacing: 4
                Slab {
                    text: "Remove"
                    tone: "risk"
                    onPicked: kb.page.removeKey(kb.key, true)
                }
                Slab {
                    text: "Keep"
                    tone: "default"
                    onPicked: kb.page.open = ""
                }
            }
        }
    }

    // Buttons on a line of their own under the row they act for, where the row's label starts.
    component ActionLine: Item {
        id: al
        property var items: []      // [{ label, run }]
        Layout.fillWidth: true
        implicitHeight: 40
        RowLayout {
            x: 12
            spacing: 2
            Repeater {
                model: al.items
                TextButton {
                    required property var modelData
                    label: modelData.label
                    onPressed: modelData.run()
                }
            }
        }
    }
}

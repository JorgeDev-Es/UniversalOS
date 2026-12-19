// A session's title (agent-host's `name` when it sends one; these rules for a session it has not listed yet), the same in the rail, the header, the window and the notch: its own title, else the first thing
// asked, else the last. Words put around a request are left out (the desktop context; the browser's line and its list
// of pages, where the page on screen names the session when the question itself was cut off); breaks become spaces.
.pragma library

const browser = /^The user asks from their browser[^\n]*(?:\n|$)((?:[ \t]*- [^\n]*(?:\n|$))*)/;

function clean(t) {
    let s = String(t ?? "").replace(/\s*<desktop-context>[\s\S]*$/, "");
    const b = s.match(browser);
    if (b) s = s.slice(b[0].length).trim() || ((b[1].match(/^[ \t]*- (.+?): \S+ \(on screen\)/m) || [])[1] ?? "");
    return s.replace(/\s+/g, " ").trim();
}

// a request as a title: its first sentence when there is more, else the request; one the host cut short ends in "…"
function fromPrompt(p) {
    const s = clean(p);
    const first = s.match(/^.{12,}?[.!?](?=\s|$)/);
    const one = first && first[0].length < s.length ? first[0] : s.length >= 100 && !/[.!?…)"']$/.test(s) ? s.replace(/\s+\S*$/, "") + "…" : s;
    return short(one);
}

// past about 48 characters a sentence names its work by its first clause ("Go through the photos in this folder"), its
// asides in brackets left out; a clause under three words keeps the sentence
function short(t) {
    if (t.length <= 48) return t;
    const bare = t.replace(/\s*\([^)]*\)/g, "");
    const m = bare.match(/^(.+?)(?:[:;,]\s|\s[—–-]\s)/);
    const c = m && m[1].split(" ").length >= 3 ? m[1] : bare;
    return c.replace(/[.,;:]+$/, "");
}

// a request typed in lower case reads as a title with its first letter raised; a first word like "iPhone" or "tide.py",
// and a command or a path, are left as written
function of(s) {
    // agent-host sends the title worked out (shown_title, the same rules in Rust): nothing to do here
    if (s.name) return s.name;
    const t = fromPrompt(s.title) || fromPrompt(s.prompt) || fromPrompt(s.lastPrompt) || "Untitled";
    return /^[a-z][a-z']*(\s|$)/.test(t) && !/&&|[~\/\\|$]/.test(t) ? t.charAt(0).toUpperCase() + t.substring(1) : t;
}

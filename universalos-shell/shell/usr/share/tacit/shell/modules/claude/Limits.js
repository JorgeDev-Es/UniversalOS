// The plan's limits as words, from agent-host's per-account memory of Claude Code's rate_limit_event:
// { windows: { five_hour: { utilization, resetsAt, status }, seven_day: {...} }, status, at }.
// A window whose reset time has passed is over: it counts as unused (Host.qml re-reads the time every minute).

function windowName(key) {
    switch (key) {
    case "five_hour": return "5-hour limit";
    case "seven_day": return "weekly limit";
    case "seven_day_opus": return "weekly Opus limit";
    case "seven_day_sonnet": return "weekly Sonnet limit";
    }
    return String(key ?? "limit").replace(/_/g, " ") + " limit";
}

// "14:20" today, "tomorrow 09:00", the weekday within six days, else the date
function resetWords(sec) {
    if (!sec) return "";
    const d = new Date(sec * 1000), now = new Date();
    const hm = Qt.formatTime(d, "HH:mm");
    const day = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
    const that = new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
    // whole days between the two midnights, rounded: a day across a clock change is 23 or 25 hours
    const days = Math.round((that - day) / 86400000);
    if (days === 0) return hm;
    if (days === 1) return `tomorrow ${hm}`;
    if (days < 6) return `${Qt.formatDate(d, "ddd")} ${hm}`;
    return `${Qt.formatDate(d, "MMM d")} ${hm}`;
}

// the windows still running, each as { key, used (null when not said), resetsAt, status }
function windows(lim) {
    const w = lim?.windows ?? {}, now = Date.now() / 1000, out = [];
    for (const k of Object.keys(w)) {
        const x = w[k] ?? {};
        const at = Number(x.resetsAt ?? 0);
        if (at > 0 && at <= now) continue;               // reset: over
        out.push({ key: k, used: x.utilization === undefined || x.utilization === null ? null : Number(x.utilization), resetsAt: at, status: x.status ?? "allowed" });
    }
    return out;
}

// the window that matters most: among used-up ones the one that comes back last (nothing runs before it); else the
// fullest, a warning without a figure counting as near
function worst(lim) {
    const ws = windows(lim);
    const gone = ws.filter(w => w.status === "rejected");
    if (gone.length) return gone.reduce((a, b) => b.resetsAt > a.resetsAt ? b : a);
    let best = null;
    for (const w of ws) {
        const u = w.used ?? (w.status === "allowed_warning" ? 0.9 : 0);
        if (!best || u > (best.used ?? (best.status === "allowed_warning" ? 0.9 : 0))) best = w;
    }
    return best;
}

function limited(lim) { const w = worst(lim); return !!w && w.status === "rejected"; }

// "16% of the weekly limit used · resets Fri 18:00"; "" before Claude Code has said anything
function line(lim) {
    const w = worst(lim);
    if (!w) return "";
    const back = w.resetsAt ? ` · back ${resetWords(w.resetsAt)}` : "";
    if (w.status === "rejected") return `The ${windowName(w.key)} is used up${back}`;
    if (w.used === null) return w.status === "allowed_warning" ? `Near the ${windowName(w.key)}${back}` : "";
    return `${Math.round(w.used * 100)}% of the ${windowName(w.key)} used${w.resetsAt ? ` · resets ${resetWords(w.resetsAt)}` : ""}`;
}

// the box's short form, once it is worth a glance (half used, or a warning); a used-up limit is the card's to say
function short(lim) {
    const w = worst(lim);
    if (!w || w.status === "rejected") return "";
    const name = w.key === "five_hour" ? "5-hour" : w.key === "seven_day" ? "Week" : windowName(w.key).replace(/ limit$/, "");
    if (w.used === null) return w.status === "allowed_warning" ? `${name}: near` : "";
    if (w.used < 0.5 && w.status === "allowed") return "";
    return `${name} ${Math.round(w.used * 100)}%`;
}

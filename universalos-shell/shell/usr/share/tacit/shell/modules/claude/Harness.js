.pragma library

// Shared Tacit OS semantic helpers and harness metadata across Praxis surfaces.
// QML views prefer Stratum tokens (S.DS.accent, S.DS.risk, S.DS.success); warnInk supplies
// calibrated amber-gold for attention/waitlist states, and the fallbacks keep JS callers uniform.
const failInk = "#F06A78";
const failText = "#F6B8C0";
const warnInk = "#E8B458";
const passInk = "#84C498";

function name(tool) {
    return ({
        claude: "Claude Code",
        antigravity: "Antigravity",
        codex: "Codex",
        opencode: "OpenCode",
        pi: "Pi"
    })[tool] ?? (tool ? tool.charAt(0).toUpperCase() + tool.slice(1) : "Agent");
}

function shortName(tool) {
    return ({
        claude: "Claude",
        antigravity: "Antigravity",
        codex: "Codex",
        opencode: "OpenCode",
        pi: "Pi"
    })[tool] ?? name(tool);
}

// Distinct monochrome Material Symbols — zero collision with Bash "terminal", Edit "edit_note", or Settings gear
function glyph(tool) {
    return ({
        claude: "stacks",
        antigravity: "hub",
        codex: "deployed_code",
        opencode: "code",
        pi: "bolt"
    })[tool] ?? "smart_toy";
}

function tagline(tool) {
    return ({
        claude: "Workflows · Plan · Subagents",
        antigravity: "Swarms · Graph · Subagents",
        codex: "Skills · Diffs · Review",
        opencode: "Multi-provider · Build / Plan",
        pi: "Local / API · Fast tools"
    })[tool] ?? "";
}

function providerName(id) {
    const k = String(id ?? "").toLowerCase();
    return ({
        anthropic: "Anthropic",
        openai: "OpenAI",
        "openai-codex": "ChatGPT",
        "github-copilot": "GitHub Copilot",
        openrouter: "OpenRouter",
        google: "Google",
        opencode: "OpenCode Zen",
        local: "Local",
        ollama: "Ollama",
        deepseek: "DeepSeek"
    })[k] ?? (k ? k.charAt(0).toUpperCase() + k.slice(1) : "");
}

function splitModel(modelId) {
    const s = String(modelId ?? "").trim();
    const i = s.indexOf("/");
    if (i <= 0) return { provider: "", model: s };
    return { provider: s.slice(0, i), model: s.slice(i + 1) };
}

function sandboxLabel(sb) {
    const t = String(typeof sb === "string" ? sb : (sb?.type ?? "")).toLowerCase();
    if (t.includes("readonly") || t.includes("read-only")) return "Read-only";
    if (t.includes("full") || t.includes("danger")) return "Full access";
    if (t.includes("workspace")) return "Workspace write";
    return "Workspace write";
}

function approvalLabel(ap, reviewer) {
    if (reviewer === "auto_review") return "Auto review";
    const a = String(ap ?? "").toLowerCase();
    if (a === "untrusted") return "Ask untrusted";
    if (a === "never") return "Auto";
    if (a === "on-request" || a === "onrequest") return "Ask before actions";
    return "Ask before actions";
}

function codexModeLabel(mode) {
    switch (mode) {
    case "plan": return "Read-only · Plan";
    case "auto": return "Workspace · Auto";
    case "acceptEdits": return "Workspace · Ask";
    case "manual": case "default": return "Workspace · Untrusted";
    default: return "Workspace · Ask";
    }
}

// Honest OpenCode permission wording: actions ask even when edits auto-apply
function opencodeModeLabel(mode) {
    switch (mode) {
    case "plan": return "Plan · Read-only";
    case "auto": case "acceptEdits": return "Build · Ask actions";
    default: return "Build · Ask all";
    }
}

// Honest Pi permission wording (pi-gate.ts): auto and acceptEdits both allow edits and prompt on actions
function piModeLabel(mode) {
    switch (mode) {
    case "plan": return "Plan · Read-only";
    case "auto": case "acceptEdits": return "Approvals · Edits auto";
    case "bypassPermissions": return "Full access";
    default: return "Approvals · Ask";
    }
}

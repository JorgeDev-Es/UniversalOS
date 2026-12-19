// The words for an agent's steps: which kind a step is, how a line of them reads ("Ran 4 commands",
// "Read notes.txt"), its glyph, and how long something took ("2m 5s"). Used by ActivityGroup (a
// turn's steps) and AgentRow (an agent's newest step).

function kind(it) {
    if (it.kind === "thinking") return "think";
    switch (it.tool) {
    case "Agent": case "Task": case "invoke_subagent": case "define_subagent": return "agent";
    case "Workflow": return "workflow";
    case "Swarm": return "swarm";
    case "SwarmPost": return "swarm_post";
    case "SwarmBoard": return "swarm_board";
    case "SwarmWait": return "swarm_wait";
    case "SubagentHandback": case "StructuredOutput": return "report";
    case "Bash": case "BashOutput": case "KillShell": case "KillBash": case "Monitor": case "TaskOutput": case "TaskStop":
    case "shell": case "shell_command": case "exec_command": case "manage_task":
    case "run_command": case "command_status": case "send_command_input": case "read_terminal": return "run";
    case "Edit": case "MultiEdit": case "Write": case "NotebookEdit": case "apply_patch": case "patch":
    case "edit_file": case "write_file": case "replace_file_content": case "multi_replace_file_content":
    case "write_to_file": case "delete_file": return "edit";
    case "Read": case "view_image": case "read_file": case "view_file": case "view_file_outline": case "view_code_item": return "read";
    // pi and opencode pass the tools Praxis has no Claude name for through as they call them, in lower case
    case "Grep": case "Glob": case "LS": case "ToolSearch": case "grep": case "find": case "ls": case "list":
    case "grep_search": case "find_by_name": case "list_dir": case "ripgrep": return "search";
    case "WebSearch": case "websearch": case "codesearch": case "search_web": case "web_search": return "web";
    case "WebFetch": case "read_url_content": case "fetch_url": case "web_fetch": return "fetch";
    case "TaskCreate": case "TaskUpdate": case "TaskList": case "TaskGet": case "TodoWrite": case "update_plan":
    case "update_steps": case "update_focus": case "EnterPlanMode": case "ExitPlanMode": return "plan";
    }
    return "tool:" + (it.tool ?? "");
}

// A tool Praxis has no wording for, as plain words: an MCP server's "mcp__omnicord__send_message" is
// "omnicord · send message" and "ExitPlanMode" is "exit plan mode", not the identifier.
function plain(t) {
    const clean = String(t ?? "").replace(/^(?:default_api:|functions\.)/, "");
    const words = w => w.replace(/([a-z0-9])([A-Z])/g, "$1 $2").replace(/[_-]+/g, " ").toLowerCase().trim();
    const m = /^mcp__(.+?)__(.+)$/.exec(clean);
    return m ? `${words(m[1])} · ${words(m[2])}` : words(clean);
}

// The tools that have words of their own, as [done, done n times, now, name on a step's row]; null for the rest.
function named(t) {
    switch (t) {
    // the host's own tools (agent-host tacit_mcp.rs), which its prompt tells the model to call in every Praxis session
    case "mcp__tacit__choose": return ["Asked you to choose", n => `Asked you to choose ${n} times`, "Asking you to choose", "Choose"];
    case "mcp__tacit__mark": return ["Marked a file", n => `Marked ${n} files`, "Marking a file", "Mark"];
    case "mcp__tacit__claim": return ["Made a claim", n => `Made ${n} claims`, "Making a claim", "Claim"];
    case "mcp__tacit__hand_over": return ["Handed work to a helper", n => `Handed work to ${n} helpers`, "Handing work to a helper", "Hand over"];
    case "mcp__tacit__wait": return ["Waited for helpers", n => `Waited for helpers ${n} times`, "Waiting for helpers", "Wait"];
    case "mcp__tacit__children": return ["Listed the helpers", n => `Listed the helpers ${n} times`, "Listing the helpers", "Helpers"];
    case "Skill": return ["Used a skill", n => `Used ${n} skills`, "Using a skill", "Skill"];
    }
    return null;
}

// a tool's name on its row
function label(t) {
    const w = named(t)?.[3] ?? plain(t);
    return w.charAt(0).toUpperCase() + w.substring(1);
}

function checking(s) { return ["BashOutput", "Monitor", "KillShell", "KillBash", "TaskOutput", "TaskStop", "manage_task", "command_status", "send_command_input"].includes(s.tool); }

// What a turn did to one file, from what each step did to it ("write", "delete", else an edit): a file made
// and then edited was still made; one deleted and then written again was edited.
function kindOver(was, now) { return now === "delete" ? "delete" : was === undefined ? now : was === "delete" ? "edit" : was; }

// What one step did to one of its files. The host marks every file a Write gives "write", new or not; Claude Code's
// result says which ("The file … has been updated successfully." for one that was there): that one was edited.
function fileKind(step, f) {
    if (step.made === true) return "write";
    return f.kind === "write" && step.tool === "Write" && /^The file .* has been updated/.test(step.result ?? "") ? "edit" : f.kind;
}

// "Created", "Deleted" or "Edited" for a list of {kind} files, "Changed" when they differ
function changed(files) {
    const verbs = new Set(files.map(f => f.kind === "write" ? "Created" : f.kind === "delete" ? "Deleted" : "Edited"));
    return verbs.size === 0 ? "Edited" : verbs.size === 1 ? [...verbs][0] : "Changed";
}

function base(p) { return String(p ?? "").replace(/\/+$/, "").split("/").pop(); }

function says(k, all) {
    const steps = [];
    for (let i = 0; i < all.length; i++) if (k === "think" || all[i].kind !== "thinking") steps.push(all[i]);
    const n = steps.length;
    switch (k) {
    case "think": return "Thought";
    case "run": {
        // checking on a background action is not running one
        const checks = steps.filter(s => checking(s)).length;
        const ran = n - checks;
        if (!ran) return checks === 1 ? "Checked a running action" : `Checked running actions ${checks} times`;
        return ran === 1 ? "Ran an action" : `Ran ${ran} actions`;
    }
    case "agent": return n === 1 ? "Started an agent" : `Started ${n} agents`;
    case "workflow": return n === 1 ? "Ran a workflow" : `Ran ${n} workflows`;
    case "swarm": return n === 1 ? (steps[0]?.desc || "Updated the swarm") : `Updated the swarm ${n} times`;
    case "swarm_post": return n === 1 ? (steps[0]?.desc || "Posted on the board") : `Posted on the board ${n} times`;
    case "swarm_board": return n === 1 ? "Checked the board" : `Checked the board ${n} times`;
    case "swarm_wait": return n === 1 ? "Waited on the swarm" : `Waited on the swarm ${n} times`;
    case "edit": {
        const paths = [], kinds = {};
        for (const st of steps) for (const f of st.files ?? []) {
            if (!paths.includes(f.path)) paths.push(f.path);
            kinds[f.path] = kindOver(kinds[f.path], fileKind(st, f));
        }
        const verb = changed(paths.map(p => ({ kind: kinds[p] })));
        return paths.length === 1 ? `${verb} ${base(paths[0])}` : `${verb} ${paths.length || n} ${(paths.length || n) === 1 ? "file" : "files"}`;
    }
    case "read": {
        const paths = [...new Set(steps.map(s => s.summary ?? ""))];
        return n === 1 || (paths.length === 1 && paths[0].length) ? `Checked ${base(paths[0]) || "a file"}` : `Checked ${n} files`;
    }
    case "search": return n === 1 ? "Searched files" : `Searched ${n} times`;
    case "web": return n === 1 ? "Searched the web" : `Searched the web ${n} times`;
    case "fetch": return n === 1 ? "Read a web page" : `Read ${n} web pages`;
    case "plan": return "Updated the plan";
    case "report": return "Reported back";
    case "no": return steps[0]?.desc || "A step";
    case "held": return "A push";
    }
    const name = k.substring(5), known = named(name), w = plain(name) || "a tool";
    return known ? (n === 1 ? known[0] : known[1](n)) : n === 1 ? `Used ${w}` : `Used ${w} ${n} times`;
}

// The same line while its last step is still going: what it is doing now, not what it did ("Ran a
// command" read as done while the command ran, and while it waited for permission to run at all).
function doing(k, all) {
    const now = all[all.length - 1] ?? {};
    switch (k) {
    case "think": return "Thinking";
    case "run": return checking(now) ? "Checking a running action" : "Running an action";
    case "agent": return "Starting an agent";
    case "workflow": return "Running a workflow";
    case "swarm": return "Updating the swarm";
    case "swarm_post": return "Posting on the board";
    case "swarm_board": return "Checking the board";
    case "swarm_wait": return "Waiting on the swarm";
    case "edit": {
        const f = (now.files ?? [])[0]?.path ?? now.summary ?? "";
        return base(f) ? `Editing ${base(f)}` : "Editing";
    }
    case "read": return base(now.summary) ? `Checking ${base(now.summary)}` : "Checking files";
    case "search": return "Searching files";
    case "web": return "Searching the web";
    case "fetch": return "Reading a web page";
    case "plan": return "Updating the plan";
    case "report": return "Reporting back";
    }
    const name = k.substring(5);
    return named(name)?.[2] ?? `Using ${plain(name) || "a tool"}`;
}

// A command's own words ("Run the tests") in its line's tense: "Ran the tests" done, "Running the tests" while it runs;
// "" when it does not start with a verb known here, and the line keeps "Ran a command · …"
const irregular = { run: ["ran", "running"], read: ["read", "reading"], make: ["made", "making"], find: ["found", "finding"],
    get: ["got", "getting"], write: ["wrote", "writing"], set: ["set", "setting"], build: ["built", "building"],
    show: ["showed", "showing"], take: ["took", "taking"], stop: ["stopped", "stopping"], plan: ["planned", "planning"],
    put: ["put", "putting"], begin: ["began", "beginning"], tally: ["tallied", "tallying"], copy: ["copied", "copying"],
    classify: ["classified", "classifying"], identify: ["identified", "identifying"], verify: ["verified", "verifying"] };
const regular = ["list", "count", "check", "compute", "inspect", "group", "sort", "move", "create", "delete", "remove",
    "install", "test", "print", "search", "look", "open", "convert", "resize", "extract", "compare", "measure",
    "calculate", "analyze", "analyse", "scan", "fetch", "download", "update", "rename", "start", "add", "view", "display",
    "summarize", "summarise", "generate", "render", "report", "detect", "confirm", "ensure", "collect", "gather", "load",
    "parse", "match", "filter", "rank", "sample", "average", "split", "join", "merge", "clean", "format", "save", "export"];
function tensed(desc, past) {
    const m = String(desc ?? "").match(/^([A-Z][a-z]+)\b([\s\S]*)$/);
    if (!m) return "";
    const v = m[1].toLowerCase();
    let f = irregular[v];
    if (!f && regular.includes(v)) {
        const ing = v.endsWith("e") && !v.endsWith("ee") ? v.slice(0, -1) + "ing" : v + "ing";
        const ed = v.endsWith("e") ? v + "d" : /[^aeiou]y$/.test(v) ? v.slice(0, -1) + "ied" : v + "ed";
        f = [ed, ing];
    }
    if (!f) return "";
    const more = m[2].match(/\b(?:and|then)\s+([a-z]+)/g) ?? [];
    if (more.some(x => { const w = x.split(/\s+/).pop(); return !!irregular[w] || regular.includes(w); })) return "";
    const w = past ? f[0] : f[1];
    return w.charAt(0).toUpperCase() + w.slice(1) + m[2];
}

function glyph(k) {
    switch (k) {
    case "think": return "neurology";
    case "run": return "terminal";
    case "edit": return "edit_note";
    case "read": return "description";
    case "search": return "manage_search";
    case "web": case "fetch": return "language";
    case "plan": return "checklist";
    case "workflow": return "account_tree";
    case "swarm": return "hub";
    case "swarm_post": return "forum";
    case "swarm_board": return "inbox";
    case "swarm_wait": return "schedule";
    case "report": return "reply";
    case "no": return "back_hand";
    case "held": return "schedule";
    case "tool:Skill": return "bolt";
    case "tool:mcp__tacit__choose": return "checklist";
    case "tool:mcp__tacit__mark": return "bookmark";
    case "tool:mcp__tacit__claim": return "task_alt";
    case "tool:mcp__tacit__hand_over": return "smart_toy";
    case "tool:mcp__tacit__wait": return "hourglass_top";
    case "tool:mcp__tacit__children": return "groups";
    }
    return "widgets";
}

function span(ms) {
    const s = Math.max(0, Math.round(ms / 1000));
    return s < 60 ? `${s}s` : s < 3600 ? `${Math.floor(s / 60)}m ${s % 60}s` : `${Math.floor(s / 3600)}h ${Math.floor(s % 3600 / 60)}m`;
}

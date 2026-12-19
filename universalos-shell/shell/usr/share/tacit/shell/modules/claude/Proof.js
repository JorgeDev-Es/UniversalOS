// Proof of done: which commands check work, and how each ended, read from what the runner itself printed where it can
// be (a pipe, `|| true` or a background run makes the exit code say nothing); "passed" is never a guess.

const CODE = /\.(py|js|mjs|cjs|ts|mts|cts|tsx|jsx|rs|go|java|kt|kts|c|cc|cpp|cxx|h|hpp|cs|rb|php|swift|qml|sh|bash|lua|scala|dart|vue|svelte|zig|ex|exs|hs|ml|m|mm|sql|gradle|cmake|css|scss|html|ipynb|nix|tf|proto)$|(^|\/)(Makefile|Dockerfile|package\.json|Cargo\.toml|pyproject\.toml|go\.mod|requirements[^/]*\.txt|CMakeLists\.txt)$/i;
function isCode(p) { return CODE.test(String(p ?? "")); }

// the command's segments, each without what only prepares it (cd, env, timeout, runners like npx or uv run)
function segments(cmd) {
    return String(cmd ?? "").split(/&&|\|\||;|\||\n/).map(s => s.trim()
        .replace(/^\(+/, "")
        .replace(/^(cd\s+\S+\s*)$/, "")
        .replace(/^((env|timeout\s+\S+|nice|time)\s+)+/, "")
        .replace(/^([A-Z_][A-Z0-9_]*=\S*\s+)+/, "")
        .replace(/^(npx|bunx|pnpm exec|uv run|poetry run|pipenv run|bundle exec)\s+/, "")).filter(s => s.length);
}

const KINDS = [
    ["tests", /^(pytest|py\.test|python3? -m (pytest|unittest)|python3? \S*test\S*\.py|(npm|pnpm|yarn|bun) (run )?test\b|npm t\b|(pnpm|yarn) (-r |workspace \S+ )?test\b|bun test|deno test|node --test|(\.\/)?node_modules\/\.bin\/(jest|vitest|mocha)|jest|vitest|mocha|cargo (nextest run|test)|go test|ctest|make (test|check)\b|just test|bazel test|\.?\/?gradlew? (test|check)|mvn (test|verify)|rspec|phpunit|swift test|dotnet test|xcodebuild test|tox|nox|\.\/\S*test\S*\.sh)\b/],
    ["types", /^(tsc --noEmit|(npm|pnpm|yarn) (run )?(typecheck|type-check|tsc)\b|mypy|pyright|cargo check|go vet|python3? -m py_compile)\b/],
    ["lint", /^((npm|pnpm|yarn) (run )?lint\b|eslint|ruff check|ruff\b(?! format)|flake8|pylint|cargo clippy|golangci-lint|shellcheck|qmllint|stylelint|rubocop)\b/],
    ["build", /^((npm|pnpm|yarn|bun) (run )?build\b|cargo build|go build|cmake --build|make (all|build)\b|\.?\/?gradlew? (build|assemble)|mvn (package|install)|vite build|next build|swift build|dotnet build|xcodebuild\b(?! test))/]
];
// "Run the tests", "Build the app": the agent's own words for a step, when the command is its own script
function kindOfWords(desc) {
    const d = String(desc ?? "");
    if (/\b(run|running|rerun)\b.*\btests?\b|\btest suite\b/i.test(d)) return "tests";
    if (/\btype ?check/i.test(d)) return "types";
    if (/\blint/i.test(d)) return "lint";
    if (/^(build|rebuild|compile)\b/i.test(d)) return "build";
    return "";
}
function kind(it) {
    if (!["Bash", "exec_command", "shell", "shell_command"].includes(it.tool ?? "")) return "";
    const cmd = String(it.input ?? it.summary ?? "");
    // collecting or compiling tests runs none
    if (/--co\b|--collect-only|--no-run\b|--list\b/.test(cmd)) return "";
    for (const s of segments(cmd))
        for (const [k, re] of KINDS) if (re.test(s)) return k;
    return kindOfWords(it.desc);
}

// what a check's run said: { state: passed | failed | stopped | running | unrun | none | unknown, n }
function outcome(it, k) {
    const r = String(it.result ?? "");
    if (it.result === undefined) return { state: "stopped" };
    if (/Command running in background|running in the background/i.test(r)) return { state: "running" };
    if (/command not found|No module named '?(pytest|jest|vitest|mypy|ruff)|not installed|exit code 127/i.test(r)) return { state: "unrun" };
    if (/interrupted|was stopped|Killed/i.test(r) && it.error) return { state: "stopped" };
    let m;
    if (k === "tests") {
        if (/no tests ran|collected 0 items|No tests found|no test files/i.test(r)) return { state: "none" };
        if ((m = /(\d+) failed/.exec(r)) && Number(m[1]) > 0) return { state: "failed", n: Number(m[1]) };
        if ((m = /Tests?:\s+(\d+) failed/.exec(r))) return { state: "failed", n: Number(m[1]) };
        if (/test result: FAILED|^FAIL\b|^--- FAIL/m.test(r)) return { state: "failed" };
        if ((m = /(\d+) passed/.exec(r)) || (m = /Tests?:\s+(\d+) passed/.exec(r)) || (m = /test result: ok\. (\d+) passed/.exec(r))) return { state: "passed", n: Number(m[1]) };
        if (/^ok\s/m.test(r) && !/^FAIL/m.test(r)) return { state: "passed" };
    }
    // the exit code means something only when nothing came after the check in the same command
    const cmd = String(it.input ?? it.summary ?? "");
    const after = segments(cmd).length > 1 && !/&&\s*$/.test(cmd) && /\|\||\||;/.test(cmd);
    if (after && it.error !== true) return { state: "unknown" };
    return { state: it.error === true ? "failed" : "passed" };
}

// a command that changes code itself (sed -i, a formatter, writing a file): it makes earlier checks old
function changesCode(it) {
    if (!["Bash", "exec_command", "shell", "shell_command"].includes(it.tool ?? "") || it.error === true) return false;
    const c = String(it.input ?? it.summary ?? "");
    return /\bsed -i\b|\bperl -pi\b|\b(black|isort|prettier --write|cargo fmt|gofmt -w|rustfmt|ruff format|clang-format -i)\b|\bgit (checkout|restore|apply|cherry-pick|merge|rebase)\b|\bpatch\b/.test(c)
        || /(>|\btee\b)\s*\S+\.(py|js|ts|tsx|rs|go|qml|c|cpp|h|java|kt|rb|sh)\b/.test(c);
}

const NAMES = { tests: "tests", types: "the type check", lint: "lint", build: "the build" };
function said(c) {
    const name = c.kind === "tests" && c.n ? `${c.n} ${c.n === 1 ? "test" : "tests"}` : NAMES[c.kind];
    const verb = { passed: "passed", failed: "failed", stopped: "stopped", running: "still running", unrun: "could not run", none: "found no tests", unknown: "ran, result unclear" }[c.state] ?? c.state;
    return `${name} ${verb}${c.stale ? " before the last change" : ""}`;
}

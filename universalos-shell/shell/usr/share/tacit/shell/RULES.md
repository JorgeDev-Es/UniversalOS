# Tacit Engineering & OS Rules

Authoritative rules for every worker touching `tacit-shell`. Derived from the Tacit Constitution (`tacit-constitution.md`) and `RELEASE.md`.

## 1. Constitution Core & Owner Updates

- **The Mac of Linux:** A calm, complete computer for anyone. People never see packages, terminals, repositories, logs, or raw commands.
- **Audience (owner update):** Ordinary 4–8 GB PCs worldwide (x86 and ARM — Intel, AMD, NVIDIA). Everything works offline and on 4 GB RAM; AI makes it better, never makes it work.
- **Native:** Wayland only — zero X11 fallbacks. Tacit app bundles first; **Apps (owner update)** allows Flathub only as a last-resort backend behind Tacit's own front (Tacit bundles -> maker packages -> Thyris web apps -> Flathub last).
- **Dark only**, in Tacit's own design language (see `DESIGN.md`).
- **Any agent:** Works with whichever agent the person chooses. Content never gives orders; agents are sandboxed and never act as the person.
- **Every path finished:** start, working, needs you, done, failed, stopped, dismissed, reopened, after restart, offline, 4 GB, AI off. A feature missing a path is not done.

### Mandatory Section 9 Check (Before Coding)

Every plan, spec, or non-trivial brief must answer all 7 questions before work starts:

1. Which place does this live in, and does that place already exist?
2. What does the person see, in plain words, on every path (start, working, needs you, done, failed, stopped, dismissed, reopened, after restart, offline, 4 GB, AI off)?
3. Which kit parts or visual primitives does it use; which need an intentional design?
4. Which actions does it expose, with what they read and change, undo behavior, and risk?
5. How does an agent use it, and how does the person see the agent's work?
6. What leaves the machine, and what does it cost in memory and battery on 4 GB?
7. What test proves it works, and for risky parts, what test reproduces the failure first?

## 2. Every-Change Rules

- **Explicit path commits:** Always stage and commit by explicit path (`git add <paths>` + `git commit`). Never `git commit -a`.
- **Never touch the live desktop:** Never edit `~/.config/quickshell/tacit` directly; work only in your assigned git worktree.
- **Installed-OS portability ("works here" is not works):** Installs have no `~/dev`, no hand-made symlinks, and no user `~/.local/bin` helpers.
  - Resolve helpers via `$TACIT_BIN` (`Directories.tacitBin` in QML).
  - Launch the shell/apps via `qs -p "${TACIT_SHELL:-$HOME/.config/quickshell/tacit}"`.
  - Never hardcode personal paths (`/home/<user>`, `~/dev/`), secret-key shapes, or X11 commands (`xdotool`, `xclip`, `xsel`).
- **Never edit a running `.sh` script in place:** Write to a temporary sibling file and atomically `mv` it over the target.
- **No AI attribution:** Never put AI co-author trailers, model names, or AI attribution comments in commits or code.
- **Scope discipline:** Fix bugs freely; ask the owner before adding new user-facing features or altering protected chrome.

## 3. Quickshell & QML Traps

- **Never bare `qs -c tacit` in scripts:** Always invoke `qs -p "${TACIT_SHELL:-$HOME/.config/quickshell/tacit}"` so packaged installs and copies resolve predictably.
- **Shared-singleton side effects:** Gate desktop-shell-only side effects (tray, notifications, monitors, hardware daemons) behind explicit shell-only flags so standalone apps (`claude.qml`, `tacit-settings.qml`, etc.) importing `qs.services` do not trigger shell actions.
- **`Behavior.targetValue` over racing flags:** Read `Behavior.targetValue` rather than racing companion booleans to decide animation direction or rest state.
- **No toggled `undefined` anchors:** Do not dynamically toggle an anchor between an item edge and `undefined` in ways that leave stale geometry; use explicit states, `x`/`y`, or mutually consistent layouts.
- **Loaders:** Bind `visible: loader.active` (or guard `item !== null`) on `Loader`s so inactive loaders never leave stray geometry or click targets.
- **`FolderListModel`:** Always filter `FolderListModel` strictly to its target directory so stray parent/sibling entries do not leak into views.
- **`Socket` retries:** Use an `Instantiator` or clean reconnect timer on `Socket` rather than recreating broken inline connections mid-handler.
- **`TextEdit` + highlighter:** Never swap `TextEdit.text` and its syntax highlighter definition in the same tick (`QSyntaxHighlighter::rehighlightBlock` can crash on stale blocks).
- **`MultiEffect`:** Use `0.5` / `1.0` blur multipliers as required by Qt 6's `MultiEffect` rendering path; verify contrast on real wallpaper ground.
- **Click-outside dismissal:** Use `awayCatcher` vs `GlobalFocusGrab` deliberately — never stack conflicting focus grabs that swallow keyboard input or break popups.
- **Praxis card keys:** Card components (`modules/claude/*Card.qml`) must never declare `Shortcut {}` or `sequences:`; keys flow through `Composer.cardKey` -> `card.key(k)`.
- **Delegate null safety:** Guard `ListView.view ? ListView.view.width : 0` (and `GridView.view ? ...`) so delegate teardown never emits null-dereference errors.

## 4. Performance & Memory

- **Hidden windows cost zero CPU:** Gate every `Animation.Infinite` and repeating UI timer on `(Window.window?.visible ?? true)` (or `root.visible`).
- **Lazy popups:** Use `LazyLoader` for hidden popups and overlays; never add casual always-mapped `PanelWindow` / `FloatingWindow` instances.
- **Mutate models in place:** Update `ListModel` / `Repeater` models incrementally (O(N) in-place insert/remove/set/move), never quadratic scans or full model rebuilds on every poll.
- **Rust, not JS, for heavy work:** Scanning transcripts, diffing trees, indexing files, and parsing logs belong in `agent-host` or native helpers, not QML JS on the UI thread.
- **20-minute live soak gate:** Before Praxis go-live, pass a 20-minute live soak confirming flat RSS, bounded caches, and ~0% hidden-window CPU.
- **Never ship unverified ablations:** Any optimization or removal must be measured and verified before shipping.
- **Factory v2 verification (`docs/factory/PHASES.md`):** Run `./tools/factory/gate.sh --full --verify <pinax|praxis|ui|all>` for behavioral verification. Node `eval()` unit tests prove pure JS helpers only and never replace real `qs` / `agent-host` E2E verification (`tools/factory/verify/run_verify.py`). Every escaped bug must graduate into `tools/factory/anti-slop.mjs` or `tools/factory/verify/`.

## 5. OS & Upgrade Integrity

- **One shared action across entry points:** Reboot/updates, glass/blur, lock, volume, and agent lifecycle must call one canonical service/action from every surface (bar, notch, control panel, settings, shortcuts).
- **Upgrade-from-1.2.x migration tests:** Any change to persisted config, state files, or indexes must include a migration test loading real 1.2.x state cleanly with zero data loss.
- **Hardware & geometry matrix:** Verify x86 (Intel, AMD, NVIDIA) and ARM, fractional scaling (`125%`, `150%`), and narrow window widths.
- **Keyring & auth collateral checks:** Any change touching login, PAM, systemd user env, or accounts must verify login keyring unlock, GPG/SSH pinentry, and agent OAuth sign-in remain intact.
- **Compositor plugin safety:** Never use `doLater` in compositor plugins; test plugin unload in a VM with hidden windows present before shipping.
- **Supply chain:** Pin external versions/hashes in packages and installers; run a pre-release CVE check before tagging.
- **Release artifact sync:** Keep release notes (`notes.json`), website docs, and package versions (`PKGBUILD` `pkgver`/`pkgrel`) synchronized with shipped commits.

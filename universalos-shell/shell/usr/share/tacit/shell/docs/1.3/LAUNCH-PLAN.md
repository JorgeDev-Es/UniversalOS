# Tacit 1.3 — Introduction & Announcement Plan

Tacit 1.3 is the first release advertised outside the early community (`PLAN.md` D1). It is not another Linux distribution pitch and not an "AI OS" buzzword launch. The story is simpler and harder to fake: **a quiet computer built for your first AI agent, where you see what it is doing, can put file edits back, and nothing is paid, deleted, or sent to someone new without your yes.**

This document covers two halves:
1. How Tacit 1.3 introduces itself inside the operating system (upgraders vs. first-time installers).
2. How Tacit 1.3 is verified and announced directly to the public (skipping Ring 1 beta per release-owner decision), with ready-to-use copy drafts in Tacit's plain-words voice.

---

## 1. Core Positioning & Honest Guardrails

### What to lead with
- **One calm claim:** Your first AI agent on your own computer, walled by default, with clear controls (**Doing**, **Needs you**, **Put back**, **Stop everything**).
- **One coherent desktop:** Everything from window controls (`✕ ▬ ▢` and the small screen map) to Settings, Activity, Notifications, Software updates, Apps, Files, and Thyris shares one dark Stratum design.
- **Trust built into the OS:** Automatic restore point before every update, release channels (`Stable` / `Beta`), optional disk encryption (LUKS2) beside Windows, Move in from Windows or a Mac, and offline Help.
- **Measured lean engineering (not vague speed claims):**
  - Shipped stack reduced by **22.84 MiB (-26.4%)** across core binaries and runtime assets.
  - `agent-host` idle memory reduced from **264.6 MiB to 16.4 MiB (-93.8%)**, with a bounded 128 MiB media cache.
  - `praxisd` action engine boots in **18.1 ms**, holds **~23 MiB RSS**, and answers queries in under **2 ms**.

### Honest limits to state upfront (never hide these)
- **Local only in 1.3:** Agents run on your computer while it is awake. Cloud machines that keep working after you close the lid come after 1.3.
- **Install prerequisites:** UEFI only (no legacy BIOS), Secure Boot off, and BitLocker off if installing beside Windows.
- **Gràmma mail client (optional in 1.3):** Works today with IMAP and SMTP accounts. Direct Google sign-in awaits Google OAuth verification, so Gràmma ships as an optional package rather than a forced default.
- **What leaves your computer:** Whatever you send to an AI agent goes to the provider you chose and signed in to. Dictation (if enabled) goes to Google Gemini. Thyris checks sites with Google Safe Browsing. Basic launch health metrics stay off unless you explicitly opt in.

---

## 2. How Tacit 1.3 Introduces Itself Inside the OS

Do not add modal product tours, blinking coachmarks, or multi-slide marketing pop-ups. Tacit introduces 1.3 through its existing calm surfaces.

### A. Existing 1.2.20 Users (Upgrading)
1. **Background fetch & safe restart:** Updates download quietly; the notch offers **Tonight** or **Restart**, and a restore point is saved automatically before applying 1.3.
2. **First boot into 1.3:** The notch shows **"Updated to Tacit 1.3"**. Clicking it opens **What's new** (`tacit/notes.json`), written in plain English with zero package names or commands.
3. **Muscle-memory changes named early:** Because 1.3 moves window controls from the top-center line to the top-left `✕ ▬ ▢` controls (keeping the right-click screen map) and moves updates into their own **Settings › Software updates** page, both sit at the top of `notes.json` so upgraders understand the change in five seconds.
4. **Zero disruption to existing layouts:** Upgraders keep their existing pinned dock apps untouched.

### B. Brand-New Users (Fresh USB Install)
1. **Setup:** Try Tacit straight from the USB stick, then install on its own or beside Windows, with opt-in disk encryption explained in plain words.
2. **Welcome › Move in:** Bring documents, photos, browser bookmarks (wired straight into Thyris), and saved passwords from a Windows or Mac USB backup so day one does not feel like an empty room.
3. **Quiet first desktop:** Dusk ground, notch, dock (with Terminal unpinned on fresh installs so beginners are not greeted by a shell), and **Help** available offline anytime.
4. **Praxis Assistant first run (Gate 8 target: first result in under 10 minutes):**
   - Guided setup leads with one recommended agent (other agents tucked cleanly under *Other agents*).
   - Offers three safe starter tasks on the person's own files so their very first run demonstrates the full trust loop: **Doing -> Did -> Put back**.

---

## 3. Rollout Plan (Direct Public Launch — Ring 1 Beta Skipped)

Per release-owner decision, Tacit 1.3 skips Ring 1 Discord beta and ships directly from Ring 0 verification to public launch:

| Phase | Audience | Goal & Exit Criteria |
|---|---|---|
| **Ring 0 (VM + Local Hardware Verification)** | Release owner + `cef-build-x64` / `cef-build` + Book4 Edge | Push `release-1.3` branches, build x86_64 and aarch64 packages, verify `1.2.20 -> 1.3` offline upgrade + `tools/vm-smoke 1.3` (7/7 pass) + `tacit-rollback` + `bwrap` wall + `migrate.py` + test ISO Setup LUKS2 boot + Mac `aarch64` VM image, pass `tools/release-check 1.3`. |
| **Public Launch** | Everyone (existing users via Stable channel + signed ISO downloads) | Publish Stable packages (`x86_64` + `aarch64`), build & sign `1.3` ISO (`tools/iso` + `SHA256SUMS.sig`), pass `tools/release-check 1.3 --iso`, deploy `tacit-site` (`blog/tacit-1-3.html`, updated `release-notes.html`, `index.html`, `install.html`) and `tacit-relay`, post launch film and channel announcements simultaneously, monitor closely for 72h. |

---

## 4. Launch Day Choreography

Ship these five assets in the same hour so every link resolves to a real, signed release:

1. **Signed 1.3 ISO + Stable Repo Live** (`download.tacitos.co` + `mirror.tacitos.co` + second CDN mirror verified).
2. **Launch Film (90–100 seconds)** — real desktop screen recordings at 60 fps, uploaded natively to YouTube, X, and Reddit, and embedded on `tacitos.co`.
3. **Editorial Story Page (`tacitos.co/blog/tacit-1-3.html`)** — same wide two-column spread layout as `blog/tacit-1-2.html`, using real `1600×900` screenshots, honest limits, community credits, and checksummed download.
4. **Updated Release Notes (`tacitos.co/release-notes.html`)** — visual highlights + collapsible full change list + upgrade instructions.
5. **Tailored Community Posts** — Discord `#releases`, Reddit (`r/linux`, `r/unixporn`, Tacit sub), Hacker News (`Show HN`), and X.

---

## 5. Launch Film Shot List (95 Seconds, Real Desktop Only)

No 3D renders, no kinetic typography walls, no booming trailer music. Soft ambient bed, crisp UI sound or quiet silence, real cursor movement on Dusk wallpaper.

1. **0:00–0:12 — Quiet Arrival.** Empty Dusk desktop. Start typing directly on the desktop (no click required); search opens cleanly from the notch and opens Praxis.
2. **0:12–0:42 — The Assistant, With Boundaries Visible.**
   - Type a plain everyday task on a real messy folder (e.g. sorting receipts and drafting a short email summary).
   - Cut close to the live **Doing** list, then the **Outbox** holding the draft without sending it.
   - Click **Put back** on a file edit and show the file restored instantly in Pinax.
   - Briefly show **Stop everything** and the plain **Memory** page you can edit or clear.
3. **0:42–1:02 — One Stratum Desktop.**
   - Top-left `✕ ▬ ▢` window controls and right-click screen map snapping two windows side by side; show a third-party app wearing the matching Chameleon rim.
   - Open Activity monitor: real per-process CPU/memory/GPU rows, then drag the window cleanly from floating into tiling.
   - Open Notifications panel (clean grouped cards) and **Settings › Software updates** (apps split from system, Tonight by default).
4. **1:02–1:22 — Everyday Switching.**
   - Quick glimpse of **Move in** (importing bookmarks and files), **Apps** Discover/Installed installing a common app, **Thyris** smooth scrolling with top tabs and bookmarks bar, and offline **Help**.
5. **1:22–1:35 — Quiet End Card.**
   - Full Dusk desktop fades softly to dark ground.
   - Text: **Tacit 1.3** / *A quiet computer built for your first AI agent.* / *Free, open source, built on Arch Linux. Try it from a USB stick at tacitos.co.*

---

## 6. Ready-to-Use Copy Drafts (Humanized, Tacit Voice)

### A. Story Page Opening (`tacitos.co/blog/tacit-1-3.html`)

**Title:** Tacit 1.3: your computer, with an agent you can see and undo

**Header subtitle:** Praxis Assistant in its own walled space, one Stratum design across the desktop, new window controls, rollback-safe updates, disk encryption, Move in from Windows or a Mac, and offline Help.

**Lede:**
Tacit 1.3 is the release we built for people who want to try an AI agent without handing over their computer. Every task runs inside a walled box, shows what it is doing and what it changed, lets you put file edits back, and holds anything sent to another person in an outbox until you say yes. Alongside Praxis, the entire desktop now shares one quieter design, updates save a restore point first, and switching from Windows or a Mac takes minutes instead of a weekend.

**Spread headings (matching `blog/tacit-1-2.html` structure, 2 short paragraphs + real screenshot each):**
1. **Praxis Assistant: walled by default, easy to undo** (Screenshot: Praxis Assistant showing Doing, Did, Put back, and Outbox)
2. **One design across the whole desktop** (Screenshot: Activity monitor tiled beside Notifications and Settings)
3. **Quieter window controls in the top-left corner** (Screenshot: top-left `✕ ▬ ▢`, right-click screen map, and a third-party app with matching rim)
4. **Software updates you will not forget, with a way back** (Screenshot: Settings › Software updates splitting Apps from System + Release channel)
5. **More everyday apps, in one place** (Screenshot: Apps Discover and Installed)
6. **Encryption, Move in, and offline Help** (Screenshot: Setup encryption / Welcome Move in / Help)
7. **Faster and lighter underneath** (Real measured numbers: `-26.4%` smaller shipped stack, `-93.8%` `agent-host` idle RAM, Thyris smooth scrolling restored)
8. **And also** (Short plain bullet list + Discord community credits + link to full release notes)
9. **Honest limits in 1.3** (Local only while awake, UEFI + Secure Boot off, Gràmma optional while Gmail OAuth review completes)
10. **Get Tacit 1.3** (Settings › Software updates for upgraders; signed ISO + SHA-256 + USB guide for new installs)

---

### B. Discord Public Release Post (`#releases` / `#announcements`)

> **Tacit 1.3 is out**
>
> You can update now from **Settings › Software updates** (or wait for tonight while plugged in). New installs can grab the fresh ISO at https://tacitos.co/release-notes.html.
>
> **What is new in 1.3:**
> - **Praxis Assistant:** sits beside Projects in Praxis. Tasks run in their own walled box, show what they are doing and what changed, let you put file edits back, hold outbound messages in an outbox, and stop at once with Stop everything.
> - **Top-left window controls:** close, hide and fill sit cleanly in the top-left corner (`✕ ▬ ▢`), with the small screen map on right-click or hold, and a matching rim on third-party apps.
> - **Software updates & restore points:** updates now have their own page under **Settings › Software updates**, separate apps from the system, install tonight by default, save a restore point before each update, and include a Stable / Beta channel switch.
> - **One Stratum design:** Settings, Activity (with truthful per-process CPU, memory and GPU use plus drag-to-tile/float), Notifications, Control Panel, Notch, Dock and Apps all follow the same quiet dark language.
> - **More apps & Installed view:** Apps draws from Tacit bundles, pinned maker packages, Thyris web apps and optional Flathub, with a dedicated Installed list.
> - **Switching made easier:** Setup adds optional disk encryption (alone or beside Windows), Welcome can move files, bookmarks and passwords in from Windows or a Mac, and offline Help is built in.
> - **Faster & lighter:** Thyris smooth scrolling is back alongside a bookmarks bar and extension buttons, empty-desktop typing starts search right away, dock hover previews click through to focus, and idle background memory dropped sharply.
>
> **Good to know:** Agents run locally while your computer is awake (cloud machines come after 1.3). Gràmma mail is available as an optional install for IMAP/SMTP while Google finishes reviewing Gmail sign-in.
>
> Thanks to everyone who filed bugs and shaped the design. Full story and screenshots: https://tacitos.co/blog/tacit-1-3.html

---

### D. Reddit Launch Post (`r/linux` / Tacit community)

**Title:** Tacit 1.3 is out: a free Arch-based OS with a walled local AI assistant, unified Stratum desktop, and rollback-safe updates

Tacit is a free, open-source operating system built on Arch Linux with its own Wayland desktop, native apps, browser, typeface and icons.

Tacit 1.3 is the biggest step since 1.0. Instead of bolting a chatbot onto a desktop, we built an assistant into the OS with hard local boundaries and spent months making the rest of the desktop feel like one finished piece of software.

**What is new in 1.3**

- **Praxis Assistant (walled by default):** Runs alongside Projects in Praxis. Each task runs inside a `bubblewrap` sandbox, shows what it is doing and what it changed, lets you put file edits back in one click, holds external messages in an outbox, and blocks paying, deleting, or messaging someone new without explicit approval. Other programs on the machine cannot silently start or approve an agent either. Works with your own Claude Code, Codex, OpenCode, or Antigravity account, and nothing else in the OS depends on AI.
- **One Stratum design across the desktop:** Rebuilt Settings (19 pages), Activity monitor (real per-process CPU, memory and GPU usage, drags between floating and tiled), Notification Center, Control Panel, Notch, Dock, and Apps store under one dark design system with proper contrast on every wallpaper.
- **Top-left window controls:** Every window gets clean top-left close/hide/fill controls and a right-click screen map, with a matched rim for third-party GTK/Electron/Qt apps.
- **Updates you do not have to babysit:** **Settings › Software updates** splits apps from system updates, installs tonight while idle and charging by default, saves a restore point before every update so you can roll back at boot, and adds a Stable / Beta channel switch.
- **Easier move-in:** Setup now supports opt-in LUKS2 disk encryption (standalone or dual-boot beside Windows), Welcome imports files, browser bookmarks (straight into Thyris), and saved passwords from a Windows or Mac backup, and offline Help is built in.
- **Leaner underneath:** We trimmed 22.8 MiB (-26.4%) from the shipped stack, cut `agent-host` idle RAM from 264.6 MiB to 16.4 MiB (-93.8%), capped its media cache at 128 MiB, and restored smooth scrolling in Thyris along with a bookmarks bar and extension action buttons.

**Honest limits**

- Agents run on your own machine while it is awake (no background cloud runner in 1.3).
- UEFI only, Secure Boot off, and BitLocker off if installing beside Windows.
- Gràmma (our native mail client) ships as an optional package for IMAP/SMTP while Google OAuth verification is pending.
- **What leaves your computer:** Agent prompts go to whichever AI provider you sign in to. Dictation (if used) goes to Gemini. Thyris checks URLs with Google Safe Browsing. Basic install metrics are off by default unless you turn them on.

Story & screenshots: https://tacitos.co/blog/tacit-1-3.html
Download & install guide (try from USB first): https://tacitos.co/install.html
Source (GPL-3.0): https://github.com/tacit-os

---

### E. Hacker News (`Show HN`)

**Title:** Show HN: Tacit 1.3 – Arch-based desktop built for walled local AI agents

**First comment (factual, engineering-focused):**
Hi HN, we just shipped Tacit 1.3 (GPL-3.0, built on Arch Linux, Hyprland, Quickshell, Rust, and CEF).

The goal for 1.3 was to answer a practical question: what does an AI agent look like when the operating system enforces the boundaries instead of trusting the prompt?

A few technical details under the hood:
- **Sandbox & approval boundary (`tacit-agent-host`, Rust):** Each Assistant task runs inside a `bubblewrap` wall with read-only system binds, a scoped workspace, and per-session Unix sockets verified via `SO_PEERCRED` plus `/proc/<pid>/cgroup` so a sandboxed agent (or another local program) cannot approve its own prompts or steer another session. `never_always` actions (payments, destructive deletes, new external recipients) are enforced in Rust, not prompt text.
- **Action engine (`praxisd`, Rust):** Indexes desktop apps, files, windows, and Format-1 JSON action lists (`files`, `thyris`, `settings`, `store`, `system`, `calendar`, `mail`). Cold start is ~18 ms, idle RSS ~23 MiB, query latency <2 ms.
- **Out-of-process embedded web (`Tacit.Web` + `tacit-cef-host`):** Keeps `libcef.so` and `Qt6WebEngine` completely out of the Quickshell process (`ldd` verified at build time); web surfaces talk over a local broker with bounded memory limits.
- **Custom Hyprland frame plugin (`tacit-frame` v0.18):** Draws unified top-left controls and surface-matched rims across native and third-party windows while suppressing duplicate client titlebars cleanly.
- **Rollback-safe updates & release discipline:** Updates snapshot a restore point before applying and run against a pinned Arch archive day so upstream churn does not break compositor plugins. Every line in `notes.json` is gated by `tools/release-check` against real VM/hardware verification records.
- **Memory & binary diet:** Cut `agent-host` idle RSS from 264.6 MiB to 16.4 MiB (`malloc_trim(0)` + 128 MiB LRU media cache) and reduced shipped binaries by 26.4%.

Known limits: x86_64 ISO (UEFI, Secure Boot off), agents only run while the laptop is awake, and Gràmma mail is optional for IMAP/SMTP until Google finishes Gmail OAuth verification.

Story & screenshots: https://tacitos.co/blog/tacit-1-3.html
Source: https://github.com/tacit-os

Happy to answer questions about the sandboxing model, Hyprland/Quickshell architecture, or update rollback design.

---

### F. X / Short-Form Launch Thread (4 Posts Max, Attached to the 95s Film)

1. **Post 1 (attach 95s launch film):**
   Tacit 1.3 is out.

   A quiet, free Linux desktop built for your first AI agent. You see what it is doing, you can put file edits back, and nothing is paid, deleted or sent to someone new without your yes.

   Try it from a USB stick: https://tacitos.co/blog/tacit-1-3.html

2. **Post 2 (attach Praxis Assistant + Put back screenshot):**
   Praxis now has Assistant beside Projects. Every task runs in a walled space on your computer, holds messages in an outbox, and stops at once with Stop everything. Use Claude Code, Codex, OpenCode or Antigravity with your own account.

3. **Post 3 (attach Activity + Notifications + Software updates screenshot):**
   The rest of the desktop caught up too: one dark Stratum design across Settings, Activity (real per-process CPU/RAM/GPU), Notifications, Dock, Notch and Apps, top-left window controls, and Software updates that save a restore point before restarting.

4. **Post 4 (attach Move in / Install card):**
   Install it on its own or beside Windows with optional disk encryption, move your files and bookmarks in from Windows or a Mac, and check offline Help whenever you need it.

   Open source (GPL-3.0), built on Arch Linux. Full notes & signed ISO: https://tacitos.co/release-notes.html

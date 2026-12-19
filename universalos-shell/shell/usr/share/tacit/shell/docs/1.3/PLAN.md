# Tacit 1.3: plan (draft 4, 2026-11-17)

Sources: the owner's decisions today (assistant/DECISIONS.md), the other session's notes
(~/.claude/projects/-home-abdul/memory/index-tacit.md, ~/book4-edge/*.md), six blind reviews of the Assistant
(assistant/r1, r2), the open issues. Lines marked DECIDED are the owner's; everything else is my proposal.

## 1. What 1.3 is

- DECIDED: 1.3 is the version Tacit is advertised with. It has to be right in every way, and not another distro.
- DECIDED: it is for everyone, user friendly: people who want to get started with agents.
- DECIDED: the Assistant is in 1.3 (Tacit's answer to Grok Bot), on the person's own computer.
- DECIDED: every feature that makes Tacit easier and more user friendly is wanted in 1.3 (owner, 2026-11-17).
- DECIDED: rented per-use machines for agents come after 1.3. So 1.3 does not claim work while the laptop is closed.
- Proposed claim: "Your first AI agent, on a computer where you see everything it does, can put it back, and
  nothing is paid, deleted or sent to someone new without your yes."
- Not decided: a date or "when the gate passes"; whether the phone is in 1.3 (I propose after, with the cloud
  machine); how a beginner with no agent account gets a model on the first day.

## 2. The gate (a release that misses one is not 1.3)

1. Every screen of the first hour reviewed blind, 8 or more.
2. One design system: each state drawn one way in every app.
3. The update from 1.2.16 and a fresh install pass on the test VM and on at least 5 real computers of
   different makes (one NVIDIA, one beside Windows).
4. A week of daily use on those computers: no crash, no lost work, memory flat.
5. The Assistant's first-day tasks pass on a new install with no agent set up before, offline behaviour
   included, and its attack tests pass.
6. Tacit Daily and the Assistant's task suite are part of the gate, with limits.
7. No open "must" bug; each "needs info" bug reproduced or closed with its reporter.
8. A beginner who has never used an agent gets a first result within ten minutes of first start (watched, with
   five real people).

## 3. Step zero: one line of code

Users run release-1.2.16; `main` is 1,698 commits behind; the owner's desktop runs `main` plus 71 uncommitted
files; the new designs are copies in /var/tmp; agent-host has 16 uncommitted files. Bring main to the release
line, land or drop the 71 files with the owner, move the mocks and reviews into the repo, put the owner's
desktop on what users get. One session owns the plan and the tree.

## 4. Tracks

**A. Trust.** Updates that cannot break a computer, with a way back at start; Setup beside Windows and Linux,
and disk encryption; second screens, Wi-Fi after sleep, brightness; memory (idle, Thyris); pinned Hyprland
stays for 1.3.

**A2. Updates people do not forget (DECIDED in, owner 2026-11-17; asked by ygnk).** A notice in the panel's
pop-up ("12 updates are ready": Update tonight / Update now); a plain list in Settings of what will change, apps
apart from the system; apps from outside Tacit's own set included and marked; tonight by default when idle and
charging, never silent, and it says afterwards what changed; a restore point before each update and a way back;
the notice stays once a week has passed.

**B. One design system.** The kit (ink spread, one component per state, fields, words on icon actions); window
buttons with the small map; a sweep of every app.

**C. Praxis core and the Assistant.**
- Core: the engine's open speed checks and proof on x86; action lists for Pinax, Thyris, Settings, Store; the
  task model in agent-host.
- Assistant: Assistant | Projects in Praxis; each task in its own walled box, agents without tools of their own;
  three tiers (put back / held in an outbox / never "always"); the tiers promised only where Tacit's own actions
  enforce them, websites driven by screen are read-and-draft by default; one approval per job; the memory page
  the person owns; Stop everything; a record the agent cannot touch; the attack tests.
- First run for a beginner: one recommended agent, starting tasks to press on their own files, a first task
  that shows "what it is doing, what it did, Put back".

**D. The shell's surfaces from the councils.** Control panel (cp25), notch (notch18), dock (dock16), built live
and reviewed once more on the real thing.

**E. Apps.** Settings (new, with "AI agents"); Pinax (previews, drives, gallery, filter row); Thyris (tabs,
sound, extension popups, memory); Store; mail only if it passes the gate.

**E2. More apps in Apps, with Tacit as the only front (DECIDED as a direction, owner 2026-11-17: "adding more
apps to app store, and maybe integrating flathub or shelly as backend but we are the front").** Not decided:
which sources. Facts: Apps today installs sandboxed bundles made from Arch's signed packages; on 2026-10-08 the
owner ruled out Flatpak ("flatpak is shit") after measurements (starts 26 to 132 % slower, about twice the memory
for a small app, 5.8 GB against 1.2 GB for four apps); Zoom, Spotify, Discord and Steam are where people get
stuck. My proposal: (1) Tacit's own bundles first; (2) the popular AUR apps built by Tacit, not on the person's
computer; (3) Flathub only for apps that exist nowhere else, fetched the first time one is chosen and marked
"from Flathub"; (4) not Shelly underneath: it is young, was rewritten twice in a year, and carries its own
replacement for pacman's library, which could step around Tacit's pinned Arch day.

Research 2026-11-17 on getting apps Arch lacks without Flatpak's bundling (web searches found no new method this
year; mostly from what is known, untested): (a) a Tacit recipe that fetches the maker's own package (.deb,
tarball, AppImage) at install time and unpacks it into a Tacit bundle, the same trick Flathub and the AUR use for
closed apps; (b) closed apps that have a full web version (Spotify, Discord, Zoom, Slack, Teams, WhatsApp) as an
app window through Thyris; (c) Chaotic-AUR (prebuilt AUR, rebuilt hourly, third-party, x86 only): not advised
with a pinned Arch day; (d) Distrobox and Nix: too heavy for beginners. Proposed order: Arch bundle, then (a),
then (b), then Flathub last. Next: try (a) and (b) on five apps in the VM.

**F. Asked for by people.** Gathered 2026-11-17 in FEATURE-REQUESTS.md. Proposed for 1.3: a place that shows
every installed app; updates people do not forget (a gentle notice, one click, AUR apps included); reset and roll
back; a font size setting; smoothness as a measured gate. Thyris's extension pop-ups and bookmarks bar go in track E.

**G. The launch.** A public beta to Discord first; site, film, story page, ISO.

## 5. Order

1. Step zero, and A's update and Setup work.
2. B, the kit.
3. C's core and walls, and D's three surfaces, side by side.
4. The Assistant's pages and first run; E, app by app, each through design before code.
5. Beta, a week of use, the gate, the launch.

## 6. Out of 1.3

DECIDED: rented per-use machines. Proposed: the phone (with the cloud machine); a compositor change; Mac
images unless a tester is ready; learning from what the person does; outside agents through the protocol;
payments and bookings; mail if it is not at the gate.

## 7. Gaps nobody has planned yet

Found while reading everything. Each is a thing an advertised release needs that no document covers.

**Getting in**
1. A way to try Tacit without installing it (the stick's Try Tacit exists; nothing for a person who will not
   make a stick: a demo in the browser, a video walk, or a ready VM image).
2. Moving in from Windows or a Mac: files, bookmarks, passwords, sign-ins. A beginner's first day is an empty
   computer otherwise.
3. The apps ordinary people need on day one: documents, video calls, printing, their cloud drive, games. Four
   installs from Apps are reported broken (#113).

**Being for everyone**
4. Languages and keyboards beyond English and German, and typing in scripts that need an input method.
5. Accessibility: a screen reader, larger text, contrast, keyboard-only use. Not in any plan.
6. Help inside Tacit: what to do when stuck, in plain words, without Discord.

**Staying safe and legal**
7. The hole found on 2026-10-26 and not fixed: any program run by the person can start an agent and approve
   its asks. It must be closed before an agent is advertised to beginners.
8. An outside security look at the Assistant before advertising it.
9. Terms, a privacy page that matches what the Assistant sends to a model, licences of everything shipped,
   and the names (a check on "Praxis" was left open).
10. Backups and getting back: a restore point before updates, what happens when the disk is full.

**Running it**
11. Load: the package server and mirror on launch day (an update server "slow or down" was already a bug).
12. One person holds the signing key and the cloud sign-in, and it lapses often. A second way in.
13. A beta channel and a staged release, so a bad build reaches ten people before everyone.
14. Knowing if it works: the site runs no analytics and Tacit reports nothing. Decide what is counted, with
    consent, or the launch cannot be judged.
15. Support at scale: a bug report from inside Tacit with its logs, a status page, who answers.

**The project**
16. How Tacit earns, or what it costs a month once people arrive.
17. Contributors: lorenz, yugaaank, A Mad Dev. A way to work together, credit that is right (the publish tool
    put three people's work under one name), a public roadmap.
18. ARM: the owner's own computer and lorenz's Mac are ARM, and the ARM packages are broken.
19. The window buttons still need the compositor plugin, the part that broke 1.2.14 to 1.2.16.
20. What the release is called in the advert: "1.3" or a name.

## 8. Decisions needed from the owner, in order

1. Step zero: go, and which session owns the plan.
2. A date, or the gate.
3. How a beginner gets a model on the first day.
4. The phone: in 1.3 as a web page, or after.
5. Which gaps in section 7 are in 1.3. My pick as must-haves: 2, 3, 6, 7, 9, 10, 11, 13, 14.

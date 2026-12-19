# Playbook: `/journey` (Adversarial User-Flow, Lifecycle & UX Review)

Use for independent review of any user-facing feature before it ships. `gate.sh` proves the code runs, `/interrogate` tries to break the mechanics, the blind council judges pixels. This lens asks the question none of them do: **can a real person use this on a normal day, get interrupted, make mistakes, and still end up fine?**

The reviewer behaves like a rushed, non-technical person who has never seen the code. No insider knowledge, no reading source to excuse a confusing screen.

## Proof-or-Dismiss Rule

Every finding must be one of:

1. **Proven defect:** exact `file:line` plus a concrete reproducer written as user actions ("open a routine, edit the schedule, click Desk, come back") and what actually happened (log, state dump, or 1:1 screenshot).
2. **Concrete contract breach:** exact `file:line` or screen against a rule in the Constitution (§2 person in charge, §4 words, §7 every path finished) or `DESIGN.md`.

No "what if" essays. If you cannot reproduce it, drop it or mark it UNVERIFIED.

## Lifecycle matrix (Constitution §7)

Walk every state against every interruption. Record the result of each cell (OK / defect id / not applicable).

States: first run with no AI account · start · working · needs you · done · failed · stopped · dismissed · reopened · after window close · after daemon restart · after machine sleep · offline · AI off · returning user with 1.2.x data.

Interruptions: double-submit or rapid Enter · close the window mid-task, mid-approval, mid-export, mid-undo · leave a screen with unsaved edits (routine, document, rule) · daemon disconnects and reconnects mid-stream · file moved, renamed or deleted while it is open, pinned, queued or being exported · switch Assistant/Projects mid-task · change layout (split, full size, narrow) mid-turn · stop then reopen quickly · two tasks plus one approval at once.

## Per-surface checks

For every surface (Desk, Document, Web, Table, PDF/Image, Files, Routines, Memory, Connected apps, Recent activity, All earlier, floating pill and drawer, notch and screenshot entry points):

- **First run / empty:** says what this is and what to do next, in plain words, without fabricated data.
- **Working:** the person can tell it is working, what it is doing, and how to stop it.
- **Failed:** says what happened, what was left unchanged, and one clear next step, in the place the person is looking.
- **Recovery:** after any interruption the person lands somewhere sensible with nothing silently lost.
- **Dead ends:** every screen has a visible way forward and a way back; Escape and Back never discard work or an approval.
- **Looks done but isn't:** any success message that is not backed by a real write, send or save is a P1.

## Undo and safety mental model

- Does the wording of Put back match what it really restores? When it keeps a file the person edited, does it say so?
- When something is blocked (approval drift, secret in a rule, outside allowed folder, private tab), does the person keep what they typed and know what to do?
- Can an irreversible action be reached by accident (Enter, double-click, Stop all, default focus)?

## Naive-user walkthroughs

Write the walkthrough as a transcript: what the person sees, what they think it means, what they click, what happens. At least: first launch with no AI; "organize my Downloads"; "search jobs for me" with the real browser; write a document, go full size, ask for a change, undo it; set a weekly routine, close everything, come back Monday; approve an email, then discover it drifted.

## Output

Findings as P0 (data loss, wrong action taken, stuck with no way out), P1 (confusing, misleading, or a dead end), P2 (rough edge), each with reproducer and a suggested fix. Include the filled lifecycle matrix.

## Ratchet rule (mandatory)

Every proven P0/P1 found by this lens must become a benchmark task (`tools/factory/bench/bench_assistant_ux.py`, T29+) or a check in `tools/factory/verify/verify_<app>.py` before the fix is accepted, so the factory catches that class permanently.

# Owner decisions on the Assistant

- 2026-11-17: "we can allow users to rent vm to their agents." A rented machine for a person's agents is
  allowed as part of Tacit. Not yet decided: its price and who hosts it, whether it is in 1.3, and whether it
  holds the person's sign-ins or leaves signed-in steps to their own desktop.
- 2026-11-17: owner's idea for the edge: rent the bare minimum, by use, sized to what the agent needs for
  that task (not a monthly machine). My proposal in reply: a per-task box that is both the safety wall and the
  billing unit; an always-on part that is only a clock, record and outbox (no machine); machines started per
  step, sized by the task's declared actions, suspended while waiting, billed by the second; price shown before
  a task starts; built on a host that already does this (Cloudflare, where Tacit already is, or similar), not
  on Tacit-owned servers. Not costed with real prices; model time, not compute, is the larger cost.
- 2026-11-17: the rented, per-use machines come AFTER 1.3 (owner: "ok we do after 1.3"). 1.3's Assistant runs
  on the person's own computer only and must not claim work while the laptop is closed. Costing done the same
  day (Cloudflare rates): about $0.0004 a file task, $0.013 a 15-minute browser task, $0.54 a suspended two-day
  job, $1.40 a month for ordinary use; the model, payment fees and engineering are the larger costs.
- 2026-11-17: the buyer for 1.3 is everyone, user friendly: "people who want to get started with agents"
  (beginners to agents, not only people who already run them). So the first run must work for someone with no
  agent account, in plain words, and teach by doing.
- 2026-11-17: the owner's reason for the cloud machine: "users can continue from their phone mobile app". The
  goal is continuing from the phone; the cloud machine is the means when the person's computer is off. Noted in
  reply: a phone can also steer the person's own computer through a relay while it is on (T3 Code's way), which
  needs no cloud machine.

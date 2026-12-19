# Tacit Third-Party & Component Licences

Tacit 1.3 combines Tacit's own shell, apps, and services with open-source components. Full upstream licence texts are shipped under `/usr/share/licenses/` on every installed system.

| Component | Role in Tacit | Licence |
|---|---|---|
| Tacit shell, Settings, Files (Pinax), Apps (Store), Welcome, Help | Desktop shell and first-party apps | GPL-3.0-or-later |
| `agent-host` & `praxisd` | Local agent supervisor and instant search engine | GPL-3.0-or-later |
| `tacit-relay` | Optional Clef relay worker | MIT / GPL-3.0-or-later |
| Quickshell | Wayland QML shell runtime | LGPL-3.0-only |
| Hyprland | Wayland compositor | BSD-3-Clause |
| Qt 6 (QtQuick, QtQuick.Controls, QtNetwork) | UI framework | LGPL-3.0-only / GPL-3.0-only |
| Arch Linux base system & Linux kernel | Base OS and kernel | GPL-2.0-only & respective package licences |
| Bubblewrap (`bwrap`) | Unprivileged app and agent sandboxing | LGPL-2.0-or-later |
| Material Symbols Rounded | UI icons | Apache-2.0 |
| Tacit Sans / JetBrains Mono | UI and code typefaces | OFL-1.1 |
| Python standard library & Node.js runtime | System scripts and tests | PSF-2.0 / MIT |

## Attribution note

Parts of Tacit's early shell layout originated from `end-4/dots-hyprland` (`illogical-impulse`, GPL-3.0). Their GPL-3.0 licence and attribution are preserved in the repository and package metadata.

## Trademark checkpoint

Formal trademark clearance for the name **"Praxis"** is tracked as an open pre-launch owner legal checkpoint (`docs/1.3/PLAN.md` §7 Gap #9).

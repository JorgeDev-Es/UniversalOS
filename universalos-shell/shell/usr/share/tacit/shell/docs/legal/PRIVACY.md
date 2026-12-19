# Tacit Privacy Statement

This statement describes in plain words what stays on your computer and what leaves it when you use Tacit 1.3.

## 1. What stays strictly on your computer

- **Your files and folders** stay on your computer.
- **Local search (`praxisd`)** indexes your apps and files locally on your machine and never uploads filenames or file contents.
- **Settings, preferences, and keyring secrets** stay on your computer (API keys and sign-in tokens stay in your system keyring and are exposed only to an agent while it runs).
- **Praxis task history, Outbox, Memory, and the activity record** are stored locally under your user configuration and state folders.

## 2. What goes to your chosen AI agent provider

Tacit does not run a hidden AI cloud behind your back. When you set up an agent (such as Claude Code, Codex, Antigravity, pi, or opencode) and ask it to do a task:

- Your prompt and the context required for that task are sent directly to the AI provider you chose and signed in to, governed by that provider's privacy policy and terms.
- If no agent is set up, or if you are offline, nothing is sent.

## 3. Optional Clef relay (`tacit-relay`)

Tacit's optional Clef relay handles short helper actions (such as download naming, notification summaries, or optional fallback routing when enabled):

- **Default policy:** Palette search routing stays 100% local (`ROUTE_POLICY="rules_only"` by default), making zero relay AI calls for Palette queries.
- **Zero user text retention:** `tacit-relay` stores zero user prompts, responses, or request logs (`observability.enabled: false`, `logpush: false`).

## 4. Optional launch metrics (`scripts/metrics/optin-metrics.py`)

- **Off by default.** Nothing is sent unless you explicitly opt in.
- Before opting in, you can run `scripts/metrics/optin-metrics.py --preview` to inspect the exact 6-field anonymous JSON payload (`schema`, `version`, `arch`, `ram_gb_bucket`, `channel`, `first_result_under_10m_bool`).
- Tacit never collects filenames, prompts, usernames, hostnames, emails, or IP addresses in metrics.
- You can turn metrics off at any time with `--disable`.

## 5. System updates

When Tacit checks for updates (`tacit-fetch-updates`), it fetches signed package lists from Tacit's package repository and configured Arch Linux mirrors. Standard HTTP mirror requests include the package database path and user agent; no personal files or account details are sent.

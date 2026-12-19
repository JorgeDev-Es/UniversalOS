#!/usr/bin/env python3
"""Tacit opt-in launch metrics (OFF by default).

- Never sends anything unless explicit opt-in consent is enabled in metrics.json.
- Strict 6-field anonymous schema: schema, version, arch, ram_gb_bucket, channel, first_result_under_10m_bool.
- Zero filenames, zero prompts, zero usernames, zero hostnames, zero emails, zero IPs.
"""

from __future__ import annotations

import argparse
import json
import os
import platform
import sys
import tempfile
import urllib.request
from pathlib import Path
from typing import Any
from urllib.parse import urlparse

DEFAULT_ENDPOINT = "https://metrics.tacitos.co/v1/ping"
ALLOWED_PAYLOAD_KEYS = (
    "schema",
    "version",
    "arch",
    "ram_gb_bucket",
    "channel",
    "first_result_under_10m_bool",
)


def default_config_path() -> Path:
    xdg = os.environ.get("XDG_CONFIG_HOME")
    base = Path(xdg) if xdg else Path.home() / ".config"
    return base / "tacit" / "metrics.json"


def load_config(path: Path) -> dict[str, Any]:
    """Fail closed: missing or invalid config always means enabled=False."""
    if not path.is_file() or os.path.islink(path):
        return {"enabled": False}
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
        if isinstance(raw, dict):
            return {"enabled": raw.get("enabled") is True}
    except (OSError, json.JSONDecodeError):
        pass
    return {"enabled": False}


def save_config(path: Path, enabled: bool) -> None:
    if os.path.islink(path) or os.path.islink(path.parent):
        raise ValueError("Refusing to write metrics config through a symbolic link")
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=".metrics.", suffix=".tmp", dir=str(path.parent))
    try:
        os.chmod(tmp_name, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            json.dump({"enabled": bool(enabled)}, fh, indent=2)
            fh.write("\n")
            fh.flush()
            os.fsync(fh.fileno())
        os.replace(tmp_name, path)
    except Exception:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        raise


def detect_version(release_file: Path) -> str:
    if release_file.is_file():
        try:
            text = release_file.read_text(encoding="utf-8").strip()
            if text:
                return text.splitlines()[0].strip()[:32]
        except OSError:
            pass
    return "1.3.0"


def detect_ram_bucket(meminfo_path: Path = Path("/proc/meminfo")) -> str:
    total_kb = 0
    if meminfo_path.is_file():
        try:
            for line in meminfo_path.read_text(encoding="utf-8", errors="ignore").splitlines():
                if line.startswith("MemTotal:"):
                    parts = line.split()
                    if len(parts) >= 2 and parts[1].isdigit():
                        total_kb = int(parts[1])
                    break
        except OSError:
            total_kb = 0
    gb = total_kb / (1024 * 1024) if total_kb > 0 else 0
    if gb <= 0:
        return "unknown"
    if gb <= 4.5:
        return "<=4gb"
    if gb <= 9.0:
        return "8gb"
    if gb <= 18.0:
        return "16gb"
    return "32gb+"


def detect_channel(channel_file: Path) -> str:
    if channel_file.is_file():
        try:
            ch = channel_file.read_text(encoding="utf-8").strip().lower()
            if ch in ("stable", "beta"):
                return ch
        except OSError:
            pass
    return "stable"


def build_payload(
    *,
    release_file: Path = Path("/usr/share/tacit/release"),
    channel_file: Path = Path("/var/lib/tacit/channel"),
    first_result_under_10m: bool = False,
) -> dict[str, Any]:
    payload = {
        "schema": 1,
        "version": detect_version(release_file),
        "arch": platform.machine() or "unknown",
        "ram_gb_bucket": detect_ram_bucket(),
        "channel": detect_channel(channel_file),
        "first_result_under_10m_bool": bool(first_result_under_10m),
    }
    # Defensive invariant: never emit any field outside the strict anonymous allowlist.
    return {k: payload[k] for k in ALLOWED_PAYLOAD_KEYS}


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Tacit opt-in anonymous launch metrics (off by default).")
    parser.add_argument("--config", default="", help="Override metrics.json path")
    parser.add_argument("--release-file", default="/usr/share/tacit/release", help="Override Tacit release file")
    parser.add_argument("--channel-file", default="/var/lib/tacit/channel", help="Override channel state file")
    parser.add_argument(
        "--first-result-under-10m",
        action="store_true",
        help="Record whether a beginner reached a first result within 10 minutes",
    )
    parser.add_argument("--endpoint", default=DEFAULT_ENDPOINT, help="HTTPS metrics endpoint")
    parser.add_argument("--dry-run", action="store_true", help="Check consent and show payload without network send")
    parser.add_argument("--json", action="store_true", help="Output JSON")

    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--status", action="store_true", help="Show whether opt-in metrics are enabled or disabled")
    group.add_argument("--enable", action="store_true", help="Opt in to sending anonymous launch metrics")
    group.add_argument("--disable", action="store_true", help="Opt out of sending anonymous launch metrics")
    group.add_argument("--preview", action="store_true", help="Print the exact minimal anonymous JSON payload")
    group.add_argument("--send", action="store_true", help="Send the anonymous payload (refuses unless opted in)")

    args = parser.parse_args(argv)
    cfg_path = Path(args.config) if args.config else default_config_path()

    if args.status:
        cfg = load_config(cfg_path)
        if args.json:
            print(json.dumps({"enabled": cfg["enabled"], "config": str(cfg_path)}))
        else:
            print("enabled" if cfg["enabled"] else "disabled")
        return 0

    if args.enable:
        save_config(cfg_path, True)
        if args.json:
            print(json.dumps({"enabled": True, "config": str(cfg_path)}))
        else:
            print("Anonymous launch metrics enabled. You can turn them off any time.")
        return 0

    if args.disable:
        save_config(cfg_path, False)
        if args.json:
            print(json.dumps({"enabled": False, "config": str(cfg_path)}))
        else:
            print("Anonymous launch metrics disabled.")
        return 0

    payload = build_payload(
        release_file=Path(args.release_file),
        channel_file=Path(args.channel_file),
        first_result_under_10m=args.first_result_under_10m,
    )

    if args.preview:
        print(json.dumps(payload, indent=2))
        return 0

    if args.send:
        cfg = load_config(cfg_path)
        if not cfg["enabled"]:
            msg = "Metrics are off by default. Nothing was sent. Run with --enable to opt in."
            if args.json:
                print(json.dumps({"sent": False, "reason": "disabled", "message": msg}))
            else:
                print(msg, file=sys.stderr)
            return 1

        parsed = urlparse(args.endpoint)
        if parsed.scheme != "https" or not parsed.netloc:
            print("Refusing non-HTTPS metrics endpoint.", file=sys.stderr)
            return 2

        if args.dry_run:
            print(json.dumps({"sent": False, "dry_run": True, "endpoint": args.endpoint, "payload": payload}))
            return 0

        body = json.dumps(payload).encode("utf-8")
        req = urllib.request.Request(
            args.endpoint,
            data=body,
            headers={"Content-Type": "application/json", "User-Agent": f"tacit-metrics/{payload['version']}"},
            method="POST",
        )
        try:
            with urllib.request.urlopen(req, timeout=5) as resp:
                ok = 200 <= resp.status < 300
                if args.json:
                    print(json.dumps({"sent": ok, "status": resp.status, "payload": payload}))
                return 0 if ok else 1
        except Exception as exc:
            if args.json:
                print(json.dumps({"sent": False, "error": str(exc)}))
            else:
                print(f"Could not send metrics: {exc}", file=sys.stderr)
            return 1

    return 0


if __name__ == "__main__":
    raise SystemExit(main())

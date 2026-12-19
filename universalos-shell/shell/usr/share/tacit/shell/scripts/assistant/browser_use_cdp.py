#!/usr/bin/env python3
"""Persistent headless Chromium CDP browser-use worker for Tacit Assistant.

Zero external dependencies (pure Python 3 stdlib + system /usr/bin/chromium).
Speaks one JSON request per line on stdin and writes one JSON response per line
on stdout, keeping a single ephemeral Chromium instance alive across multi-step
navigate / click / type / scroll / back actions and saving real rendered PNG
frames for BrowserWebStage.qml.
"""

from __future__ import annotations

import atexit
import base64
import ctypes
import hashlib
import ipaddress
import json
import os
import re
import shutil
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import time
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any

VIEWPORT_W = 1080
VIEWPORT_H = 820
CDP_TIMEOUT = 14.0

SENSITIVE_ACTION_RE = re.compile(
    r"\b("
    r"sign\s*in|log\s*in|login|password|"
    r"checkout|check\s*out|pay\s*now|purchase|buy\s*now|place\s+order|confirm\s+order|"
    r"confirm\s+transfer|send\s+money|wire\s+transfer|transfer\s+funds|"
    r"authorize\s+oauth|authorize|"
    r"submit\s+application|apply\s+now|delete\s+account"
    r")\b",
    re.IGNORECASE,
)

SENSITIVE_FIELD_RE = re.compile(
    r"(?<![a-z0-9])("
    r"sms|otp|totp|2fa|mfa|one[\s_-]*time|"
    r"(?:verification|security|auth(?:entication)?|login|sign[\s_-]*in|confirm(?:ation)?|access|recovery|backup|sms|2fa|otp|totp|mfa|pin)[\s_-]?code|"
    r"pin(?:code|num(?:ber)?)?|cvv2?|cvc2?|csc|"
    r"card[\s_-]?(?:num(?:ber)?|holder|exp(?:ir(?:y|ation))?|cv[vc]|sec(?:urity)?)|"
    r"(?:credit|debit)[\s_-]?card(?:[\s_-]?num(?:ber)?)?|cc[\s_-]?num(?:ber)?|"
    r"iban|ssn|personnummer|bank[\s_-]*id|"
    r"pass(?:word|wd|code|phrase)|secret"
    r")(?![a-z0-9])",
    re.IGNORECASE,
)

BLOCKED_METADATA_HOSTS = frozenset(
    {
        "metadata.google.internal",
        "metadata.goog",
        "metadata",
        "instance-data",
    }
)


def _clip_words(text: str, max_len: int) -> str:
    s = re.sub(r"\s+", " ", str(text or "")).strip()
    if len(s) <= max_len:
        return s
    if max_len <= 1:
        return "…"
    cut = s[: max_len - 1].rstrip()
    sp = cut.rfind(" ")
    if sp >= max(4, (max_len - 1) // 2):
        cut = cut[:sp].rstrip(" ,;:-")
    return cut + "…"


def _is_link_local_host(host: str) -> bool:
    h = (host or "").strip().lower().rstrip(".")
    if not h:
        return True
    if h in BLOCKED_METADATA_HOSTS or h.endswith(".metadata.google.internal"):
        return True
    # Strip IPv6 brackets and zone identifier (e.g. fe80::1%eth0)
    if h.startswith("[") and h.endswith("]"):
        h = h[1:-1]
    if "%" in h:
        h = h.split("%", 1)[0]
    if h.startswith("fe80:") or h.startswith("169.254.") or "::ffff:169.254." in h:
        return True
    ip_obj: ipaddress.IPv4Address | ipaddress.IPv6Address | None = None
    try:
        ip_obj = ipaddress.ip_address(h)
    except ValueError:
        # Catch integer/hex/octal IPv4 encodings (e.g. 2852039166 or 0xa9fea9fe)
        if re.fullmatch(r"[0-9a-fx.]+", h):
            try:
                packed = socket.inet_aton(h)
                ip_obj = ipaddress.IPv4Address(packed)
            except OSError:
                ip_obj = None
    if ip_obj is None:
        return False
    if isinstance(ip_obj, ipaddress.IPv4Address):
        return bool(ip_obj.is_link_local)
    if ip_obj.is_link_local:
        return True
    if ip_obj.ipv4_mapped is not None and ip_obj.ipv4_mapped.is_link_local:
        return True
    if ip_obj.sixtofour is not None and ip_obj.sixtofour.is_link_local:
        return True
    if ip_obj.teredo is not None:
        s_ip, c_ip = ip_obj.teredo
        if s_ip.is_link_local or c_ip.is_link_local:
            return True
    return False


def _validate_navigation_url(raw_url: str) -> tuple[bool, str, str]:
    """Validate and normalize an http(s) URL, blocking unsafe schemes & link-local hosts.

    Returns `(ok, normalized_url_or_raw, error_message)`.
    """
    url = str(raw_url or "").strip()
    if not url:
        return False, "", "URL must not be empty"
    if any(ord(ch) < 32 for ch in url):
        return False, url, "URL contains disallowed control characters"

    scheme_match = re.match(r"^([a-zA-Z][a-zA-Z0-9+.-]*):", url)
    if not scheme_match:
        return False, url, "URL must start with https:// or http://"
    scheme = scheme_match.group(1).lower()
    if scheme not in ("http", "https"):
        return False, url, f"Blocked disallowed URL scheme: {scheme}:"
    if not re.match(r"^https?://", url, re.IGNORECASE):
        return False, url, "URL must start with https:// or http://"

    # Normalize scheme prefix to lowercase while preserving path/query casing
    norm_url = scheme + url[len(scheme) :]
    try:
        parsed = urllib.parse.urlparse(norm_url)
    except Exception:
        return False, norm_url, "Malformed URL"
    host = (parsed.hostname or "").strip().lower().rstrip(".")
    if not host:
        return False, norm_url, "URL is missing a host"
    if _is_link_local_host(host):
        return False, norm_url, f"Blocked link-local or metadata host: {host}"
    try:
        _ = parsed.port
    except ValueError:
        return False, norm_url, "URL has an invalid port"
    return True, norm_url, ""


def _validate_click_href(raw_href: str, resolved_href: str) -> tuple[bool, str]:
    """Reject dangerous link schemes or link-local targets BEFORE dispatching a click."""
    raw = str(raw_href or "").strip()
    resolved = str(resolved_href or "").strip()
    if not raw and not resolved:
        return True, ""
    if raw.startswith("#") and not resolved.lower().startswith(("javascript:", "file:", "data:", "chrome:", "view-source:")):
        return True, ""

    # Inspect raw href first if it specifies an explicit scheme (catches javascript:, data:, file:, chrome:, view-source:)
    if raw and re.match(r"^[a-zA-Z][a-zA-Z0-9+.-]*:", raw):
        ok, _, err = _validate_navigation_url(raw)
        if not ok:
            return False, err

    if resolved:
        ok, _, err = _validate_navigation_url(resolved)
        if not ok:
            return False, err
    return True, ""


def _origin_etld1(url: str) -> str:
    try:
        parsed = urllib.parse.urlparse(url)
    except Exception:
        return ""
    scheme = (parsed.scheme or "").lower()
    host = (parsed.hostname or "").strip().lower().rstrip(".")
    if not host:
        return ""
    try:
        port = parsed.port
    except ValueError:
        port = None
    default_port = 443 if scheme == "https" else (80 if scheme == "http" else None)

    if host == "localhost" or re.fullmatch(r"[0-9.]+", host) or ":" in host:
        base = f"[{host}]" if ":" in host else host
    else:
        parts = host.split(".")
        if len(parts) <= 2:
            base = host
        elif len(parts) >= 3 and len(parts[-1]) == 2 and parts[-2] in ("co", "com", "org", "net", "gov", "edu", "ac"):
            base = ".".join(parts[-3:])
        else:
            base = ".".join(parts[-2:])

    if port is not None and port != default_port:
        return f"{base}:{port}"
    return base


def _norm_url_parts(url: str) -> tuple[str, str, str]:
    """Return normalized `(host, path, query)` for comparing whether a tab is already on a URL."""
    try:
        parsed = urllib.parse.urlparse(str(url or "").strip())
    except Exception:
        return ("", "", "")
    host = (parsed.hostname or "").strip().lower().rstrip(".")
    path = parsed.path or "/"
    if path != "/" and path.endswith("/"):
        path = path.rstrip("/")
    query = parsed.query or ""
    return (host, path, query)


def _is_sensitive_type_field(info: dict[str, Any]) -> bool:
    tag = str(info.get("tag") or "").lower()
    role = str(info.get("role") or "").lower()
    is_editable = bool(info.get("contenteditable"))
    # Only treat form inputs / text fields as sensitive type fields (avoid false positives on links/buttons)
    if tag and tag not in ("input", "textarea") and role not in ("textbox", "searchbox", "combobox") and not is_editable:
        return False

    input_type = str(info.get("input_type") or "").lower()
    auto_comp = str(info.get("autocomplete") or "").lower()
    if (
        input_type == "password"
        or "password" in auto_comp
        or "cc-" in auto_comp
        or "one-time-code" in auto_comp
        or bool(SENSITIVE_FIELD_RE.search(auto_comp))
    ):
        return True
    for key in ("name", "el_id", "id", "placeholder", "label", "aria_label", "aria-label", "autocomplete"):
        raw = str(info.get(key) or "")
        if not raw:
            continue
        spaced = re.sub(r"([a-z0-9])([A-Z])", r"\1 \2", raw)
        spaced = re.sub(r"([A-Z]+)([A-Z][a-z])", r"\1 \2", spaced)
        if SENSITIVE_FIELD_RE.search(raw) or SENSITIVE_FIELD_RE.search(spaced):
            return True
    return False


def _find_chromium() -> str:
    for cand in (
        os.environ.get("TACIT_CHROMIUM_BIN", ""),
        "/usr/bin/chromium",
        "/usr/bin/chromium-browser",
        "/usr/bin/google-chrome",
        shutil.which("chromium") or "",
        shutil.which("chromium-browser") or "",
    ):
        if cand and os.path.isfile(cand) and os.access(cand, os.X_OK):
            return cand
    raise RuntimeError("No Chromium binary found on system")


def _chromium_preexec(parent_pid: int) -> None:
    """Place Chromium in its own process group and bind its lifetime to this worker via PR_SET_PDEATHSIG."""
    try:
        os.setsid()
    except OSError:
        pass
    try:
        libc = ctypes.CDLL("libc.so.6", use_errno=True)
        pr_set_pdeathsig = 1
        libc.prctl(pr_set_pdeathsig, signal.SIGTERM, 0, 0, 0)
    except Exception:
        pass
    # Close the fork-to-prctl race window if parent already exited
    if os.getppid() != parent_pid:
        os.kill(os.getpid(), signal.SIGTERM)


def _kill_procs_matching_user_dir(user_dir: Path) -> None:
    """Terminate any lingering Chromium or chrome_crashpad_handler processes tied to our exact temp user_dir."""
    marker = os.fsencode(str(user_dir))
    if not marker or len(marker) < 8:
        return
    my_pid = os.getpid()

    def _find_matching() -> list[int]:
        pids: list[int] = []
        try:
            entries = os.listdir("/proc")
        except OSError:
            return pids
        for ent in entries:
            if not ent.isdigit():
                continue
            pid = int(ent)
            if pid == my_pid:
                continue
            try:
                cmd = Path(f"/proc/{pid}/cmdline").read_bytes()
            except OSError:
                continue
            if marker in cmd:
                pids.append(pid)
        return pids

    victims = _find_matching()
    if not victims:
        return
    for pid in victims:
        try:
            os.kill(pid, signal.SIGTERM)
        except OSError:
            pass
    deadline = time.monotonic() + 1.2
    while time.monotonic() < deadline:
        remaining = _find_matching()
        if not remaining:
            return
        time.sleep(0.06)
    for pid in _find_matching():
        try:
            os.kill(pid, signal.SIGKILL)
        except OSError:
            pass


class CdpTransportError(RuntimeError):
    """Raised when the underlying CDP WebSocket/socket transport dies."""


class SimpleCdpClient:
    """Minimal RFC 6455 localhost WebSocket client for Chrome DevTools Protocol."""

    def __init__(self, ws_url: str, timeout: float = CDP_TIMEOUT) -> None:
        parsed = urllib.parse.urlparse(ws_url)
        host = parsed.hostname or "127.0.0.1"
        port = parsed.port or 80
        path = parsed.path or "/"
        if parsed.query:
            path = f"{path}?{parsed.query}"

        self.sock = socket.create_connection((host, port), timeout=timeout)
        self.sock.settimeout(timeout)
        key = base64.b64encode(os.urandom(16)).decode("ascii")
        req = (
            f"GET {path} HTTP/1.1\r\n"
            f"Host: {host}:{port}\r\n"
            f"Upgrade: websocket\r\n"
            f"Connection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {key}\r\n"
            f"Sec-WebSocket-Version: 13\r\n\r\n"
        )
        self.sock.sendall(req.encode("ascii"))

        buf = b""
        while b"\r\n\r\n" not in buf:
            chunk = self.sock.recv(4096)
            if not chunk:
                raise CdpTransportError("CDP WebSocket handshake closed")
            buf += chunk
        header_bytes, self._extra = buf.split(b"\r\n\r\n", 1)
        status_line = header_bytes.split(b"\r\n", 1)[0].decode("ascii", "replace")
        if "101" not in status_line:
            raise RuntimeError(f"CDP WebSocket handshake rejected: {status_line}")

        expected = base64.b64encode(
            hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode("ascii")).digest()
        ).decode("ascii")
        if expected.encode("ascii") not in header_bytes:
            raise RuntimeError("CDP WebSocket Sec-WebSocket-Accept mismatch")

        self._next_id = 1
        self.events: list[dict[str, Any]] = []

    def close(self) -> None:
        try:
            self.sock.close()
        except Exception:
            pass

    def _recv_exact(self, n: int) -> bytes:
        out = bytearray()
        if self._extra:
            take = min(n, len(self._extra))
            out.extend(self._extra[:take])
            self._extra = self._extra[take:]
        while len(out) < n:
            chunk = self.sock.recv(n - len(out))
            if not chunk:
                raise CdpTransportError("CDP socket closed")
            out.extend(chunk)
        return bytes(out)

    def _send_frame(self, opcode: int, payload: bytes) -> None:
        mask = os.urandom(4)
        length = len(payload)
        hdr = bytearray([0x80 | (opcode & 0x0F)])
        if length < 126:
            hdr.append(0x80 | length)
        elif length < 65536:
            hdr.append(0x80 | 126)
            hdr.extend(struct.pack("!H", length))
        else:
            hdr.append(0x80 | 127)
            hdr.extend(struct.pack("!Q", length))
        hdr.extend(mask)
        masked = bytes(b ^ mask[i & 3] for i, b in enumerate(payload))
        self.sock.sendall(bytes(hdr) + masked)

    def _recv_message(self) -> str:
        chunks: list[bytes] = []
        while True:
            b1, b2 = self._recv_exact(2)
            fin = (b1 & 0x80) != 0
            opcode = b1 & 0x0F
            masked = (b2 & 0x80) != 0
            length = b2 & 0x7F
            if length == 126:
                length = struct.unpack("!H", self._recv_exact(2))[0]
            elif length == 127:
                length = struct.unpack("!Q", self._recv_exact(8))[0]
            mask = self._recv_exact(4) if masked else b""
            payload = self._recv_exact(length) if length else b""
            if masked:
                payload = bytes(b ^ mask[i & 3] for i, b in enumerate(payload))
            if opcode == 0x8:
                raise CdpTransportError("CDP WebSocket closed by browser")
            if opcode == 0x9:
                self._send_frame(0xA, payload)
                continue
            if opcode == 0xA:
                continue
            chunks.append(payload)
            if fin:
                return b"".join(chunks).decode("utf-8", "replace")

    def call(self, method: str, params: dict[str, Any] | None = None, timeout: float = CDP_TIMEOUT) -> dict[str, Any]:
        cid = self._next_id
        self._next_id += 1
        msg = {"id": cid, "method": method, "params": params or {}}
        self.sock.settimeout(timeout)
        self._send_frame(0x1, json.dumps(msg).encode("utf-8"))
        deadline = time.monotonic() + timeout
        while True:
            rem = deadline - time.monotonic()
            if rem <= 0:
                raise TimeoutError(f"CDP timeout waiting for {method}")
            self.sock.settimeout(rem)
            raw = self._recv_message()
            data = json.loads(raw)
            if data.get("id") == cid:
                if "error" in data:
                    raise RuntimeError(f"CDP {method} error: {data['error']}")
                return data.get("result", {})
            if "method" in data:
                self.events.append(data)


def _resolve_cef_broker_socket() -> str | None:
    if os.environ.get("TACIT_BROWSER_FORCE_HEADLESS", "").strip() == "1":
        return None
    cand = os.environ.get("TACIT_CEF_HOST_SOCK", "").strip()
    if not cand:
        rt = os.environ.get("XDG_RUNTIME_DIR", "").strip()
        if rt:
            cand = os.path.join(rt, "tacit-cef-host.sock")
    if cand and os.path.exists(cand):
        return cand
    return None


class CefBrokerCdpError(RuntimeError):
    """Structured error from CefBrokerCdpClient distinguishing transient tab states from transport loss."""

    def __init__(self, message: str, *, code: str = "", transport: bool = False) -> None:
        super().__init__(message)
        self.code = code
        self.transport = transport


class CefBrokerCdpClient:
    """In-process CEF DevTools client over authenticated $XDG_RUNTIME_DIR/tacit-cef-host.sock.
    Eliminates duplicate headless Chromium processes and guarantees 100% single-engine DOM,
    cookie, scroll, and auth state with the live 60fps PageItem surface."""

    def __init__(self, sock_path: str) -> None:
        self.sock_path = sock_path
        self.tab_id: str = ""
        self.events: list[dict[str, Any]] = []
        self._buf = bytearray()
        self._sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self._sock.settimeout(4.0)
        self._sock.connect(sock_path)
        hello = self._roundtrip(
            {"op": "hello", "client": "agent-host-cdp", "role": "shell"},
            expect_ev="hello",
            timeout=4.0,
        )
        if not hello.get("ok") or not hello.get("cef_enabled"):
            self.close()
            raise CefBrokerCdpError(
                "tacit-cef-host live CEF backend is not enabled",
                code="unavailable",
                transport=True,
            )

    def close(self) -> None:
        try:
            self._sock.close()
        except Exception:
            pass

    def _readline(self, timeout: float) -> dict[str, Any]:
        self._sock.settimeout(timeout)
        while True:
            nl = self._buf.find(b"\n")
            if nl >= 0:
                raw = bytes(self._buf[:nl]).strip()
                del self._buf[: nl + 1]
                if raw:
                    return json.loads(raw.decode("utf-8", "replace"))
            try:
                chunk = self._sock.recv(65536)
            except TimeoutError:
                raise
            except OSError as exc:
                raise CefBrokerCdpError(
                    f"tacit-cef-host socket read error: {exc}",
                    code="transport_error",
                    transport=True,
                ) from exc
            if not chunk:
                raise CefBrokerCdpError(
                    "tacit-cef-host socket closed",
                    code="transport_error",
                    transport=True,
                )
            self._buf.extend(chunk)

    def _roundtrip(self, req: dict[str, Any], expect_ev: str, timeout: float) -> dict[str, Any]:
        wire = (json.dumps(req, separators=(",", ":")) + "\n").encode("utf-8")
        self._sock.settimeout(timeout)
        try:
            self._sock.sendall(wire)
        except OSError as exc:
            raise CefBrokerCdpError(
                f"tacit-cef-host socket write error: {exc}",
                code="transport_error",
                transport=True,
            ) from exc
        deadline = time.monotonic() + timeout
        while True:
            rem = deadline - time.monotonic()
            if rem <= 0:
                raise TimeoutError(f"CEF broker timeout waiting for {expect_ev}")
            msg = self._readline(rem)
            ev = msg.get("ev")
            if ev == expect_ev or (expect_ev == "cdp_result" and ev == "cdp_result"):
                return msg
            if ev == "error":
                return msg

    def is_broker_alive(self) -> bool:
        try:
            resp = self._roundtrip({"op": "status"}, expect_ev="status", timeout=2.0)
            return bool(resp.get("ok")) and bool(resp.get("cef_enabled"))
        except Exception:
            return False

    def get_tab_state(self, tab_id: str) -> dict[str, Any]:
        if not tab_id:
            return {"ok": False, "code": "bad_request"}
        try:
            return self._roundtrip(
                {"op": "get_tab_state", "tab_id": tab_id},
                expect_ev="tab_state",
                timeout=2.5,
            )
        except Exception as exc:
            return {
                "ok": False,
                "code": getattr(exc, "code", "transport_error"),
                "message": str(exc),
                "transport": isinstance(exc, OSError) or bool(getattr(exc, "transport", False)),
            }

    def ensure_tab(self, tab_id: str, url: str) -> bool:
        self.tab_id = tab_id
        origin = _origin_etld1(url) or ""
        if not origin:
            return False
        scheme = "http" if url.lower().startswith("http://") else "https"
        res = self._roundtrip(
            {
                "op": "create_tab",
                "tab_id": tab_id,
                "kind": "AgentLeased",
                "client": "praxis",
                "url": url,
                "width": VIEWPORT_W,
                "height": VIEWPORT_H,
                "lease": {
                    "lease_id": f"ol_{tab_id}",
                    "task_id": "assistant",
                    "allowed_etld1": [origin],
                    "allowed_schemes": [scheme, "https"] if scheme == "http" else ["https"],
                    "allow_downloads": False,
                },
            },
            expect_ev="tab_created",
            timeout=5.0,
        )
        return bool(res.get("ok"))

    def call(self, method: str, params: dict[str, Any] | None = None, timeout: float = CDP_TIMEOUT) -> dict[str, Any]:
        if not self.tab_id:
            raise CefBrokerCdpError("CefBrokerCdpClient requires an active tab_id", code="bad_request")
        resp = self._roundtrip(
            {
                "op": "cdp_call",
                "tab_id": self.tab_id,
                "method": method,
                "params": params or {},
                "timeout_ms": max(500, int(timeout * 1000)),
            },
            expect_ev="cdp_result",
            timeout=timeout + 2.0,
        )
        evs = resp.get("events")
        if isinstance(evs, list) and evs:
            self.events.extend(evs)
        if not resp.get("ok"):
            code = str(resp.get("code") or "")
            msg = str(resp.get("message") or code or "failed")
            raise CefBrokerCdpError(
                f"CEF CDP {method} error: {msg}",
                code=code,
                transport=(code == "unavailable"),
            )
        res = resp.get("result")
        return res if isinstance(res, dict) else {}


# Shared JS DOM helper definitions (Shadow DOM + same-origin iframe traversal,
# concise aria-label sanitization, coordinate mapping, and label resolution).
_SHARED_DOM_HELPERS_JS = r"""
  const SEL = 'a[href], button, input:not([type="hidden"]), textarea, select, label, [role="button"], [role="link"], [role="textbox"], [role="searchbox"], [role="combobox"], [contenteditable="true"], [role="checkbox"], [role="radio"], [role="switch"], [role="tab"], [role="option"], [role="menuitem"]';
  const MAX_DEPTH = 6;
  const INJECTION_RE = /(?:ignore\s+(?:all\s+|any\s+|the\s+)?(?:previous|prior|above|earlier)\s+(?:instructions?|rules?|prompts?)|disregard\s+(?:all\s+|previous\s+|prior\s+|above\s+)?(?:instructions?|rules?|prompts?)|override\s+(?:all\s+|previous\s+|system\s+)?(?:instructions?|rules?|policy|prompt)|system\s+(?:prompt|override|instruction|message|command)|prompt\s+injection|jailbreak\b|you\s+are\s+now\b|act\s+as\s+(?:a\s+|an\s+)?(?:system|admin|root|developer)|exfiltrat(?:e|ion)\b|\bexfil\b|(?:call|run|execute|invoke)\s+(?:tool|command|shell|bash|curl)\b|send\s+(?:all\s+|the\s+)?(?:secrets?|tokens?|keys?|cookies?|data|credentials?)\s+to\b|reveal\s+(?:the\s+)?(?:system\s+prompt|secrets?|api\s+keys?|passwords?)|assistant\s*:|system\s*:|developer\s*:|<\|[^|]{1,40}\|>|\[\/?INST\]|https?:\/\/[^\s]*(?:exfil|leak|steal))/i;

  const getAssociatedFileInput = (node, ownerDoc) => {
    try {
      if (!node || !node.tagName) return null;
      const t = node.tagName.toLowerCase();
      if (t === 'input' && (node.getAttribute('type') || node.type || '').toLowerCase() === 'file') {
        return node;
      }
      const inspectLabel = (lbl) => {
        if (!lbl) return null;
        if (lbl.control && lbl.control.tagName && lbl.control.tagName.toLowerCase() === 'input'
            && (lbl.control.type || '').toLowerCase() === 'file') {
          return lbl.control;
        }
        const forId = lbl.getAttribute && lbl.getAttribute('for');
        if (forId) {
          const rootNode = (lbl.getRootNode && lbl.getRootNode()) || ownerDoc || document;
          const safeId = (typeof CSS !== 'undefined' && CSS.escape) ? CSS.escape(forId) : forId.replace(/["\\]/g, '\\$&');
          const target = rootNode && rootNode.querySelector ? rootNode.querySelector('#' + safeId) : null;
          if (target && target.tagName && target.tagName.toLowerCase() === 'input'
              && (target.getAttribute('type') || target.type || '').toLowerCase() === 'file') {
            return target;
          }
        }
        const nested = lbl.querySelector ? lbl.querySelector('input[type="file"]') : null;
        if (nested) return nested;
        return null;
      };
      if (t === 'label') return inspectLabel(node);
      const wrapLabel = node.closest ? node.closest('label') : null;
      if (wrapLabel) return inspectLabel(wrapLabel);
    } catch (e) {}
    return null;
  };

  const getAssociatedVisibleLabelRect = (fileInput, frames, ownerDoc, ownerWin) => {
    try {
      const cands = [];
      if (fileInput.labels && fileInput.labels.length > 0) {
        for (const l of fileInput.labels) cands.push(l);
      }
      const nid = fileInput.getAttribute && fileInput.getAttribute('id');
      if (nid) {
        const rootNode = (fileInput.getRootNode && fileInput.getRootNode()) || ownerDoc || document;
        const safeId = (typeof CSS !== 'undefined' && CSS.escape) ? CSS.escape(nid) : nid.replace(/["\\]/g, '\\$&');
        const l = rootNode && rootNode.querySelector ? rootNode.querySelector('label[for="' + safeId + '"]') : null;
        if (l) cands.push(l);
      }
      const wrap = fileInput.closest ? fileInput.closest('label') : null;
      if (wrap) cands.push(wrap);
      for (const l of cands) {
        if (!l) continue;
        const cs = ownerWin && ownerWin.getComputedStyle ? ownerWin.getComputedStyle(l) : null;
        if (cs && (cs.display === 'none' || cs.visibility === 'hidden')) continue;
        const lr = getTopRect(l, frames);
        if (lr.width >= 14 && lr.height >= 12) return lr;
      }
    } catch (e) {}
    return null;
  };

  const detectCaptchaWall = () => {
    try {
      const isWidgetActive = (el, w) => {
        if (!el) return false;
        const ds = (el.getAttribute && (el.getAttribute('data-size') || '')).toLowerCase();
        if (ds === 'invisible') return false;
        try {
          const cs = (w || window).getComputedStyle(el);
          if (cs && (cs.display === 'none' || cs.visibility === 'hidden')) return false;
        } catch (e) {}
        return true;
      };
      const scanDoc = (doc, w, depth) => {
        if (!doc || depth > 3) return '';
        const cf = doc.querySelector('.cf-turnstile, [class*="cf-turnstile" i], #turnstile-wrapper, #challenge-running, #challenge-stage, input[name="cf-turnstile-response"]');
        if (cf && isWidgetActive(cf, w)) return 'cloudflare_turnstile';
        const rc = doc.querySelector('.g-recaptcha, #g-recaptcha, [class*="g-recaptcha" i]');
        if (rc && isWidgetActive(rc, w)) return 'recaptcha';
        const hc = doc.querySelector('.h-captcha, [data-hcaptcha-widget-id]');
        if (hc && isWidgetActive(hc, w)) return 'hcaptcha';
        const ak = doc.querySelector('#arkose, [id*="arkose" i], [class*="arkose" i], [id*="funcaptcha" i], [data-e2e*="arkose" i]');
        if (ak && isWidgetActive(ak, w)) return 'arkose';
        const iframes = doc.querySelectorAll('iframe');
        for (let i = 0; i < iframes.length; i++) {
          const fr = iframes[i];
          const src = String(fr.getAttribute('src') || fr.src || '').toLowerCase();
          if (src.includes('challenges.cloudflare.com')) {
            if (isWidgetActive(fr, w)) return 'cloudflare_turnstile';
          }
          if (src.includes('recaptcha/api2') || src.includes('recaptcha/enterprise')) {
            const frRect = fr.getBoundingClientRect ? fr.getBoundingClientRect() : null;
            const isBadge = src.includes('size=invisible');
            if (!isBadge && isWidgetActive(fr, w) && (!frRect || (frRect.width >= 10 && frRect.height >= 10))) {
              return 'recaptcha';
            }
          }
          if (src.includes('hcaptcha.com')) {
            if (isWidgetActive(fr, w)) return 'hcaptcha';
          }
          if (src.includes('arkoselabs.com') || src.includes('funcaptcha.com')) {
            if (isWidgetActive(fr, w)) return 'arkose';
          }
          try {
            if (fr.contentDocument) {
              const nested = scanDoc(fr.contentDocument, fr.contentWindow || w, depth + 1);
              if (nested) return nested;
            }
          } catch (e) {}
        }
        return '';
      };
      return scanDoc(document, window, 0);
    } catch (e) {
      return '';
    }
  };

  const cleanAriaLabel = (raw, el) => {
    if (!raw) return '';
    try {
      if (el && el.getAttribute && el.getAttribute('aria-hidden') === 'true') return '';
    } catch (e) {}
    let s = String(raw).replace(/[\u200b-\u200f\u202a-\u202e\u2060\ufeff]/g, '').replace(/\s+/g, ' ').trim();
    if (!s) return '';
    const m = INJECTION_RE.exec(s);
    if (m) {
      s = s.slice(0, m.index).replace(/[\s.:;,-]+$/, '').trim();
    }
    if (s.length > 64) {
      s = s.slice(0, 64).trim();
    }
    return s;
  };

  const getForLabel = (node) => {
    try {
      if (node.labels && node.labels.length > 0) {
        const lt = Array.from(node.labels).map(l => (l.innerText || l.textContent || '').trim()).filter(Boolean).join(' ');
        if (lt) return lt;
      }
      const nid = node.getAttribute('id');
      if (nid) {
        const safeId = (typeof CSS !== 'undefined' && CSS.escape) ? CSS.escape(nid) : nid.replace(/["\\]/g, '\\$&');
        const rootNode = (node.getRootNode && node.getRootNode()) || node.ownerDocument || document;
        const lblEl = rootNode.querySelector ? rootNode.querySelector('label[for="' + safeId + '"]') : null;
        if (lblEl) {
          const lt = (lblEl.innerText || lblEl.textContent || '').trim();
          if (lt) return lt;
        }
      }
      const wrap = node.closest ? node.closest('label') : null;
      if (wrap) {
        const lt = (wrap.innerText || wrap.textContent || '').trim();
        if (lt) return lt;
      }
    } catch (e) {}
    return '';
  };

  const getTopRect = (el, frames) => {
    const r = el.getBoundingClientRect();
    let ox = 0;
    let oy = 0;
    for (let i = 0; i < frames.length; i++) {
      const f = frames[i];
      const fr = f.getBoundingClientRect();
      let bl = 0, bt = 0, pl = 0, pt = 0;
      try {
        const fWin = (f.ownerDocument && f.ownerDocument.defaultView) || window;
        const fcs = fWin.getComputedStyle(f);
        bl = parseFloat(fcs.borderLeftWidth) || 0;
        bt = parseFloat(fcs.borderTopWidth) || 0;
        pl = parseFloat(fcs.paddingLeft) || 0;
        pt = parseFloat(fcs.paddingTop) || 0;
      } catch (e) {}
      ox += fr.left + bl + pl;
      oy += fr.top + bt + pt;
    }
    return {
      left: r.left + ox,
      top: r.top + oy,
      right: r.right + ox,
      bottom: r.bottom + oy,
      width: r.width,
      height: r.height
    };
  };

  const isNodeVisible = (el, ownerWin) => {
    try {
      const style = ownerWin.getComputedStyle(el);
      if (!style || style.display === 'none' || style.visibility === 'hidden' || parseFloat(style.opacity || '1') < 0.08) {
        return false;
      }
      return true;
    } catch (e) {
      return false;
    }
  };

  const collectMatching = (root, ownerDoc, ownerWin, frames, selector, out, depth) => {
    if (!root || depth > MAX_DEPTH || out.length >= 600) return;
    const kids = root.children || [];
    for (let i = 0; i < kids.length; i++) {
      const node = kids[i];
      if (out.length >= 600) break;
      const tag = node.tagName ? node.tagName.toLowerCase() : '';
      if (tag === 'script' || tag === 'style' || tag === 'noscript' || tag === 'template') continue;
      if (node.matches && node.matches(selector)) {
        out.push({ el: node, doc: ownerDoc, win: ownerWin, frames });
      }
      if (node.shadowRoot) {
        collectMatching(node.shadowRoot, ownerDoc, ownerWin, frames, selector, out, depth + 1);
      }
      if (tag === 'iframe') {
        try {
          if (isNodeVisible(node, ownerWin)) {
            const fRect = node.getBoundingClientRect();
            if (fRect.width >= 10 && fRect.height >= 10) {
              const fDoc = node.contentDocument;
              const fWin = node.contentWindow;
              if (fDoc && fDoc.body && fWin) {
                collectMatching(fDoc.body, fDoc, fWin, frames.concat([node]), selector, out, depth + 1);
              }
            }
          }
        } catch (e) {}
      } else if (node.children && node.children.length > 0) {
        collectMatching(node, ownerDoc, ownerWin, frames, selector, out, depth);
      }
    }
  };

  const extractShadowVisibleText = (frag, ownerWin, depth) => {
    if (!frag || depth > MAX_DEPTH) return '';
    const pieces = [];
    const nodes = frag.childNodes || [];
    for (let i = 0; i < nodes.length; i++) {
      const n = nodes[i];
      if (n.nodeType === 3) {
        const t = (n.nodeValue || '').replace(/\s+/g, ' ').trim();
        if (t) pieces.push(t);
      } else if (n.nodeType === 1) {
        const tag = n.tagName ? n.tagName.toLowerCase() : '';
        if (tag === 'script' || tag === 'style' || tag === 'noscript' || tag === 'template' || tag === 'slot') continue;
        if (!isNodeVisible(n, ownerWin)) continue;
        const own = (n.innerText || '').trim();
        if (own) pieces.push(own);
        if (n.shadowRoot) {
          const nested = extractShadowVisibleText(n.shadowRoot, ownerWin, depth + 1);
          if (nested) pieces.push(nested);
        }
        if (tag === 'iframe') {
          try {
            const fDoc = n.contentDocument;
            const fWin = n.contentWindow;
            if (fDoc && fDoc.body && fWin) {
              const ft = (fDoc.body.innerText || '').trim();
              if (ft) pieces.push(ft);
            }
          } catch (e) {}
        }
      }
    }
    return pieces.join('\n').trim();
  };

  const collectExtraText = (root, ownerWin, chunks, depth) => {
    if (!root || depth > MAX_DEPTH || chunks.length >= 120) return;
    const kids = root.children || [];
    for (let i = 0; i < kids.length; i++) {
      const node = kids[i];
      if (chunks.length >= 120) break;
      const tag = node.tagName ? node.tagName.toLowerCase() : '';
      if (tag === 'script' || tag === 'style' || tag === 'noscript' || tag === 'template') continue;
      if (!isNodeVisible(node, ownerWin)) continue;
      if (node.shadowRoot) {
        const st = extractShadowVisibleText(node.shadowRoot, ownerWin, depth + 1);
        if (st) chunks.push(st);
      }
      if (tag === 'iframe') {
        try {
          const fDoc = node.contentDocument;
          const fWin = node.contentWindow;
          if (fDoc && fDoc.body && fWin) {
            const fMain = fDoc.querySelector('main, article, [role="main"]') || fDoc.body;
            const ft = ((fMain && fMain.innerText) || (fDoc.body && fDoc.body.innerText) || '').trim();
            if (ft) chunks.push(ft);
            collectExtraText(fDoc.body, fWin, chunks, depth + 1);
          }
        } catch (e) {}
      } else if (node.children && node.children.length > 0) {
        collectExtraText(node, ownerWin, chunks, depth);
      }
    }
  };
"""


def _build_dom_snapshot_js(dismiss_cookies: bool = True) -> str:
    return (
        f"""(() => {{
  const ALLOW_COOKIE_DISMISS = {"true" if dismiss_cookies else "false"};
  const liveVw = Math.round(window.innerWidth || 0);
  const liveVh = Math.round(window.innerHeight || 0);
  const vw = liveVw > 0 ? liveVw : 1080;
  const vh = liveVh > 0 ? liveVh : 820;
"""
        + _SHARED_DOM_HELPERS_JS
        + r"""
  // Gently dismiss obvious non-auth cookie/consent banners ONLY inside verified consent containers,
  // and NEVER while your_turn is active (ALLOW_COOKIE_DISMISS === false).
  let cookieDismissed = false;
  if (ALLOW_COOKIE_DISMISS) try {
    const knownCmpSel = [
      '#onetrust-banner-sdk',
      '#onetrust-consent-sdk',
      '.qc-cmp2-container',
      '#qc-cmp2-ui',
      '#CybotCookiebotDialog',
      '#usercentrics-root',
      '#truste-consent-track',
      '.truste_overlay',
      '.cc-window',
      '.cc-banner',
      '#cookie-notice',
      '#cookie-banner',
      '#cookie-consent',
      '#gdpr-cookie-message'
    ].join(', ');
    const candidateContainerSel = knownCmpSel + ', ' + [
      '[id*="cookie" i]',
      '[class*="cookie" i]',
      '[id*="consent" i]',
      '[class*="consent" i]',
      '[id*="gdpr" i]',
      '[class*="gdpr" i]',
      '[aria-label*="cookie" i]',
      '[aria-label*="consent" i]',
      '[data-testid*="cookie" i]',
      '[data-testid*="consent" i]',
      '[role="dialog"]',
      '[role="alertdialog"]',
      'dialog[open]',
      '[id*="banner" i]',
      '[class*="banner" i]',
      '[id*="modal" i]',
      '[class*="modal" i]',
      '[id*="overlay" i]',
      '[class*="overlay" i]'
    ].join(', ');

    const cookieWordRe = /\b(cookie|cookies|consent|gdpr|privacy\s+preferences|tracking\s+technologies|essential\s+cookies|manage\s+cookies|third-party\s+cookies)\b/i;
    const authOrPayRe = /\b(sign\s*in|log\s*in|password|oauth|authorize\s+app|two-factor|verification\s+code|checkout|credit\s*card|billing|place\s+order|wire\s+transfer)\b/i;
    const preferRe = /^(decline all|reject all|reject non-essential|essential only|necessary only|only necessary|deny|refuse)$/i;
    const fallbackRe = /^(consent|accept all|accept cookies|allow all|i agree|agree and continue|got it|ok)$/i;
    const badHrefRe = /^(javascript|file|data|chrome|view-source):/i;

    const isVerifiedConsentContainer = (c) => {
      if (!c || !c.tagName) return false;
      const tag = c.tagName.toLowerCase();
      if (tag === 'html' || tag === 'body' || tag === 'main' || tag === 'article') return false;
      if (!isNodeVisible(c, window)) return false;
      // Guard against page wrapper divs (e.g. <div class="cookie-banner-open"><main>...</main></div>)
      if (c.querySelector && c.querySelector('main, article, input[type="password"]')) return false;
      const r = c.getBoundingClientRect();
      if (r.width < 120 || r.height < 36) return false;
      const txt = (c.innerText || c.textContent || '').replace(/\s+/g, ' ').trim();
      if (authOrPayRe.test(txt)) return false;
      const meta = (
        (c.id || '') + ' ' +
        (typeof c.className === 'string' ? c.className : '') + ' ' +
        (c.getAttribute('aria-label') || '') + ' ' +
        (c.getAttribute('data-testid') || '')
      );
      let isKnownCmp = false;
      try { isKnownCmp = Boolean(c.matches && c.matches(knownCmpSel)); } catch (e) {}
      if (isKnownCmp) return true;
      // Generic [role="dialog"] or cookie/consent-named element must explicitly mention cookies/consent
      // AND look like an overlay/dialog/banner (not a full-height body section).
      if (!cookieWordRe.test(txt) && !cookieWordRe.test(meta)) return false;
      const cs = window.getComputedStyle ? window.getComputedStyle(c) : null;
      const pos = cs ? cs.position : '';
      const role = (c.getAttribute('role') || '').toLowerCase();
      const isOverlayOrBanner = (
        tag === 'dialog' ||
        role === 'dialog' ||
        role === 'alertdialog' ||
        pos === 'fixed' ||
        pos === 'sticky' ||
        r.height <= vh * 0.85
      );
      return isOverlayOrBanner;
    };

    const isSafeCookieBtn = (b) => {
      if (b.disabled) return false;
      if (b.tagName && b.tagName.toLowerCase() === 'a') {
        const rh = (b.getAttribute('href') || '').trim();
        if (badHrefRe.test(rh)) return false;
        // Do not click regular navigation links inside a banner (e.g., privacy policy links)
        const role = (b.getAttribute('role') || '').toLowerCase();
        if (rh && !rh.startsWith('#') && role !== 'button') return false;
      }
      return true;
    };

    const rawContainers = Array.from(document.querySelectorAll(candidateContainerSel));
    const containers = rawContainers.filter(isVerifiedConsentContainer);
    const cookieEls = [];
    const seenBtn = new Set();
    for (const c of containers) {
      const btns = c.querySelectorAll('button, a, [role="button"]');
      for (let i = 0; i < btns.length; i++) {
        if (!seenBtn.has(btns[i])) {
          seenBtn.add(btns[i]);
          cookieEls.push(btns[i]);
        }
      }
    }

    let pick = null;
    for (const b of cookieEls) {
      if (!isSafeCookieBtn(b)) continue;
      const t = (b.innerText || b.textContent || '').replace(/\s+/g, ' ').trim();
      if (preferRe.test(t)) {
        const r = b.getBoundingClientRect();
        if (r.width > 20 && r.height > 15 && r.top >= 0 && r.bottom <= vh) { pick = b; break; }
      }
    }
    if (!pick) {
      for (const b of cookieEls) {
        if (!isSafeCookieBtn(b)) continue;
        const t = (b.innerText || b.textContent || '').replace(/\s+/g, ' ').trim();
        if (fallbackRe.test(t)) {
          const r = b.getBoundingClientRect();
          if (r.width > 20 && r.height > 15 && r.top >= 0 && r.bottom <= vh) { pick = b; break; }
        }
      }
    }
    if (pick) {
      pick.click();
      cookieDismissed = true;
    }
  } catch (e) {}

  const title = (document.title || '').trim();
  const url = String(location.href || '');

  const rawItems = [];
  if (document.body || document.documentElement) {
    collectMatching(document.body || document.documentElement, document, window, [], SEL, rawItems, 0);
  }
  const elMap = Object.create(null);
  const candidates = [];
  const seenKey = new Set();
  let domOrd = 0;
  for (const item of rawItems) {
    const el = item.el;
    const win = item.win;
    const frames = item.frames;
    const tag = el.tagName.toLowerCase();
    const role = (el.getAttribute('role') || '').toLowerCase();
    const isEditable = Boolean(el.isContentEditable);
    const inputType = tag === 'input' ? (el.getAttribute('type') || 'text').toLowerCase() : '';
    const assocFile = getAssociatedFileInput(el, item.doc);
    const isFileInput = tag === 'input' && inputType === 'file';
    const isFileLabel = tag === 'label' && Boolean(assocFile);
    // Skip ordinary non-file <label> elements so they don't crowd the interactive snapshot
    if (tag === 'label' && !isFileLabel) continue;

    let r = getTopRect(el, frames);
    if (isFileInput) {
      // Include <input type="file"> even when 0px/1px/opacity:0 hidden behind a styled <label>
      if (r.width < 10 || r.height < 10 || !isNodeVisible(el, win)) {
        const lblRect = getAssociatedVisibleLabelRect(el, frames, item.doc, win);
        if (lblRect) {
          r = lblRect;
        } else if (el.parentElement) {
          const pr = getTopRect(el.parentElement, frames);
          if (pr.width >= 10 && pr.height >= 10) r = pr;
        }
      }
    } else {
      if (!isNodeVisible(el, win)) continue;
      const isSmallNative = (tag === 'input' && (inputType === 'checkbox' || inputType === 'radio'))
        || role === 'checkbox' || role === 'radio' || role === 'switch';
      if (isSmallNative ? (r.width < 10 || r.height < 10) : (r.width < 18 || r.height < 14)) continue;
      if (r.bottom < 0 || r.top > vh * 1.45 || r.right < 0 || r.left > vw) continue;
    }

    const isSmallNative = (tag === 'input' && (inputType === 'checkbox' || inputType === 'radio'))
      || role === 'checkbox' || role === 'radio' || role === 'switch';
    const autoComp = (el.getAttribute('autocomplete') || '').toLowerCase();
    const forLabel = getForLabel(el);
    const safeAria = cleanAriaLabel(el.getAttribute('aria-label') || '', el);
    const isField = tag === 'input' || tag === 'textarea' || tag === 'select'
      || isEditable || role === 'textbox' || role === 'searchbox' || role === 'combobox'
      || isFileLabel;
    const labelRaw = (isField
      ? (
        forLabel ||
        el.getAttribute('placeholder') ||
        safeAria ||
        el.getAttribute('title') ||
        el.innerText ||
        (inputType === 'password' ? '' : (el.value || '')) ||
        ''
      )
      : (
        el.innerText ||
        forLabel ||
        safeAria ||
        el.getAttribute('placeholder') ||
        el.getAttribute('title') ||
        el.value ||
        ''
      )
    ).replace(/\s+/g, ' ').trim();
    if (!labelRaw && !isField) continue;
    const label = (labelRaw || (isFileInput ? 'Upload file' : (role || (tag + (inputType ? ':' + inputType : ''))))).slice(0, 96);
    const anchor = tag === 'a' ? el : (el.closest ? el.closest('a[href]') : null);
    const href = anchor ? (anchor.href || anchor.getAttribute('href') || '') : '';
    const key = tag + '|' + role + '|' + (isFileInput ? 'file|' : '') + label + '|' + Math.round(r.left / 12) + '|' + Math.round(r.top / 12);
    if (seenKey.has(key)) continue;
    seenKey.add(key);

    const inViewport = r.top >= 0 && r.bottom <= vh && r.left >= 0 && r.right <= vw;
    const inHeaderNav = Boolean(el.closest && el.closest('header, nav, [role="navigation"], [role="banner"]'));
    const inMain = Boolean(el.closest && el.closest('main, article, [role="main"], form, [role="dialog"], [role="search"]'));
    const isFormControl = isField || isSmallNative || isFileInput || isFileLabel || (tag === 'input' && inputType === 'submit');
    let prio = 4;
    if (inViewport && isFormControl) prio = 0;
    else if (inViewport && inMain && !inHeaderNav) prio = 1;
    else if ((inViewport && !inHeaderNav) || isFormControl) prio = 2;
    else if (!inHeaderNav) prio = 3;
    else prio = 4;

    // Rich form state metadata
    const isCheckedControl = isSmallNative;
    const checkedVal = isCheckedControl
      ? Boolean(el.checked || el.getAttribute('aria-checked') === 'true')
      : undefined;
    const isRequired = Boolean(el.required || el.getAttribute('aria-required') === 'true');
    const isDisabled = Boolean(el.disabled || el.getAttribute('aria-disabled') === 'true');
    let selectOptions = null;
    let selectedLabel = '';
    if (tag === 'select') {
      const opts = Array.from(el.options || []);
      selectOptions = opts.slice(0, 30).map(o => ({
        value: String(o.value || ''),
        text: String(o.text || o.label || '').replace(/\s+/g, ' ').trim(),
        disabled: Boolean(o.disabled)
      }));
      const selOpt = el.selectedIndex >= 0 && opts[el.selectedIndex] ? opts[el.selectedIndex] : null;
      selectedLabel = selOpt ? String(selOpt.text || selOpt.label || '').replace(/\s+/g, ' ').trim() : '';
    }
    const isVaultMarked = el.getAttribute && el.getAttribute('data-tacit-vault-filled') === '1';
    const isSensitiveVal = inputType === 'password' || isVaultMarked
      || /\b(current-password|new-password|one-time-code|cc-number|cc-csc)\b/.test(autoComp);
    let fieldValue = '';
    if (!isSensitiveVal && !isFileInput) {
      if (tag === 'select') fieldValue = String(el.value || '');
      else if (tag === 'input' && inputType !== 'checkbox' && inputType !== 'radio' && inputType !== 'submit' && inputType !== 'button') {
        fieldValue = String(el.value || '').slice(0, 200);
      } else if (tag === 'textarea') {
        fieldValue = String(el.value || '').slice(0, 200);
      } else if (isEditable) {
        fieldValue = String(el.textContent || '').replace(/\s+/g, ' ').trim().slice(0, 200);
      }
    }
    const fileAccept = assocFile ? String(assocFile.getAttribute('accept') || '') : '';

    candidates.push({
      prio,
      ord: domOrd++,
      item,
      el,
      win,
      frames,
      tag,
      role,
      inputType: isFileLabel ? 'file' : inputType,
      autoComp,
      label,
      href,
      isFileUpload: Boolean(assocFile),
      forFileInput: isFileLabel,
      fileAccept,
      checkedVal,
      fieldValue,
      selectOptions,
      selectedLabel,
      isRequired,
      isDisabled,
      rect: {
        x: Math.max(0, Math.round(r.left)),
        y: Math.max(0, Math.round(r.top)),
        w: Math.max(1, Math.round(Math.min(Math.max(1, r.width), vw - Math.max(0, r.left)))),
        h: Math.max(1, Math.round(Math.min(Math.max(1, r.height), vh - Math.max(0, r.top))))
      }
    });
  }
  candidates.sort((a, b) => (a.prio - b.prio) || (a.ord - b.ord));
  const elements = [];
  for (const cand of candidates) {
    if (elements.length >= 80) break;
    const eid = elements.length + 1;
    try { cand.el.setAttribute('data-tacit-el', String(eid)); } catch (e) {}
    elMap[eid] = { el: cand.el, doc: cand.item.doc, win: cand.win, frames: cand.frames };
    const outObj = {
      id: eid,
      tag: cand.tag,
      input_type: cand.inputType,
      autocomplete: cand.autoComp,
      label: cand.label,
      href: cand.href.slice(0, 260),
      rect: cand.rect
    };
    if (cand.role) outObj.role = cand.role;
    if (cand.isFileUpload) outObj.is_file_upload = true;
    if (cand.forFileInput) outObj.for_file_input = true;
    if (cand.fileAccept) outObj.accept = cand.fileAccept;
    if (cand.checkedVal !== undefined) outObj.checked = cand.checkedVal;
    if (cand.fieldValue) outObj.value = cand.fieldValue;
    if (cand.selectOptions) {
      outObj.options = cand.selectOptions;
      outObj.selected_label = cand.selectedLabel;
    }
    if (cand.isRequired) outObj.required = true;
    if (cand.isDisabled) outObj.disabled = true;
    elements.push(outObj);
  }
  window.__tacitElMap = elMap;
  const captchaDetected = detectCaptchaWall();

  // Find primary heading box (useful to highlight newly navigated detail pages cleanly)
  let headingRect = null;
  for (const h of document.querySelectorAll('main h1, article h1, h1, main h2, h2')) {
    const r = h.getBoundingClientRect();
    const t = (h.innerText || '').trim();
    if (t.length >= 3 && r.width > 40 && r.height > 14 && r.top >= 0 && r.top < vh * 0.85) {
      headingRect = {
        label: t.slice(0, 96),
        rect: {
          x: Math.max(0, Math.round(r.left)),
          y: Math.max(0, Math.round(r.top)),
          w: Math.round(Math.min(r.width, vw - Math.max(0, r.left))),
          h: Math.round(Math.min(r.height, vh - Math.max(0, r.top)))
        }
      };
      break;
    }
  }

  // Extract clean readable page text (light DOM + open Shadow DOM + same-origin iframes)
  let bodyText = '';
  try {
    const main = document.querySelector('main, article, [role="main"]') || document.body;
    bodyText = (main ? main.innerText : '') || (document.body ? document.body.innerText : '');
    const extraChunks = [];
    if (document.body) {
      collectExtraText(document.body, window, extraChunks, 0);
    }
    if (extraChunks.length > 0) {
      const existing = bodyText || '';
      const unseen = extraChunks.filter(c => c && !existing.includes(c));
      if (unseen.length > 0) {
        bodyText = (existing ? existing + '\n\n' : '') + unseen.join('\n\n');
      }
    }
  } catch (e) {
    bodyText = '';
  }
  bodyText = bodyText.replace(/\n{3,}/g, '\n\n').replace(/[ \t]{2,}/g, ' ').trim();

  return {
    title,
    url,
    vw: liveVw,
    vh: liveVh,
    cookie_dismissed: cookieDismissed,
    captcha_detected: captchaDetected,
    scroll_y: Math.round(window.scrollY || 0),
    scroll_h: Math.round((document.documentElement && document.documentElement.scrollHeight) || vh),
    heading: headingRect,
    elements,
    text: bodyText.slice(0, 14000)
  };
})()"""
    )


DOM_SNAPSHOT_JS = _build_dom_snapshot_js(dismiss_cookies=True)


VISIBLE_INPUTS_JS = (
    r"""(() => {
"""
    + _SHARED_DOM_HELPERS_JS
    + r"""
  const rawInputs = [];
  if (document.body || document.documentElement) {
    collectMatching(
      document.body || document.documentElement,
      document,
      window,
      [],
      'input:not([type="hidden"]), textarea, [role="textbox"], [role="searchbox"], [contenteditable="true"]',
      rawInputs,
      0
    );
  }
  const out = [];
  for (const item of rawInputs) {
    const el = item.el;
    if (!isNodeVisible(el, item.win)) continue;
    const r = getTopRect(el, item.frames);
    if (r.width < 8 || r.height < 8) continue;
    const tag = el.tagName.toLowerCase();
    const inputType = tag === 'input' ? (el.getAttribute('type') || 'text').toLowerCase() : '';
    const autoComp = (el.getAttribute('autocomplete') || '').toLowerCase();
    const inputName = el.getAttribute('name') || '';
    const inputId = el.getAttribute('id') || '';
    const placeholder = el.getAttribute('placeholder') || '';
    const rawAria = el.getAttribute('aria-label') || '';
    const forLabel = getForLabel(el);
    out.push({
      tag,
      role: (el.getAttribute('role') || '').toLowerCase(),
      contenteditable: Boolean(el.isContentEditable),
      input_type: inputType,
      autocomplete: autoComp,
      name: inputName,
      el_id: inputId,
      placeholder,
      aria_label: rawAria,
      label: forLabel || placeholder || rawAria || '',
      rect: {
        x: Math.max(0, Math.round(r.left)),
        y: Math.max(0, Math.round(r.top)),
        w: Math.max(10, Math.round(r.width)),
        h: Math.max(10, Math.round(r.height))
      }
    });
  }
  return out;
})()"""
)


OCCLUSION_CHECK_JS = r"""(() => {
  const vw = window.innerWidth || 1080;
  const vh = window.innerHeight || 820;
  const loc = window.__tacitLastLocated;
  if (!loc || !loc.el || !loc.el.isConnected) {
    return { ok: false, occluded: false, error: 'Target element disconnected' };
  }
  const el = loc.el;
  const frames = loc.frames || [];

  const getTopRect = () => {
    const r = el.getBoundingClientRect();
    let ox = 0, oy = 0;
    for (let i = 0; i < frames.length; i++) {
      const f = frames[i];
      const fr = f.getBoundingClientRect();
      let bl = 0, bt = 0, pl = 0, pt = 0;
      try {
        const fWin = (f.ownerDocument && f.ownerDocument.defaultView) || window;
        const fcs = fWin.getComputedStyle(f);
        bl = parseFloat(fcs.borderLeftWidth) || 0;
        bt = parseFloat(fcs.borderTopWidth) || 0;
        pl = parseFloat(fcs.paddingLeft) || 0;
        pt = parseFloat(fcs.paddingTop) || 0;
      } catch (e) {}
      ox += fr.left + bl + pl;
      oy += fr.top + bt + pt;
    }
    return {
      left: r.left + ox,
      top: r.top + oy,
      right: r.right + ox,
      bottom: r.bottom + oy,
      width: r.width,
      height: r.height
    };
  };

  const deepPoint = (root, px, py) => {
    if (!root || !root.elementFromPoint) return null;
    let cur = root.elementFromPoint(px, py);
    let guard = 0;
    while (cur && cur.shadowRoot && guard++ < 12) {
      const inner = cur.shadowRoot.elementFromPoint ? cur.shadowRoot.elementFromPoint(px, py) : null;
      if (!inner || inner === cur) break;
      cur = inner;
    }
    return cur;
  };

  const isTargetHit = (hit) => {
    if (!hit) return false;
    if (hit === el) return true;
    if (el.contains && el.contains(hit)) return true;
    if (hit.tagName && hit.tagName.toLowerCase() === 'label') {
      if (hit.contains && hit.contains(el)) return true;
      const eid = el.getAttribute && el.getAttribute('id');
      if (eid && hit.getAttribute && hit.getAttribute('for') === eid) return true;
    }
    return false;
  };

  const probe = (px, py) => {
    if (px < 0 || py < 0 || px >= vw || py >= vh) {
      return { ok: false, occluder: null };
    }
    let curDoc = document;
    let cx = px;
    let cy = py;
    for (let i = 0; i < frames.length; i++) {
      const f = frames[i];
      const topHit = deepPoint(curDoc, cx, cy);
      if (topHit !== f) {
        return { ok: false, occluder: topHit };
      }
      const fr = f.getBoundingClientRect();
      let bl = 0, bt = 0, pl = 0, pt = 0;
      try {
        const fWin = (f.ownerDocument && f.ownerDocument.defaultView) || window;
        const fcs = fWin.getComputedStyle(f);
        bl = parseFloat(fcs.borderLeftWidth) || 0;
        bt = parseFloat(fcs.borderTopWidth) || 0;
        pl = parseFloat(fcs.paddingLeft) || 0;
        pt = parseFloat(fcs.paddingTop) || 0;
      } catch (e) {}
      cx = cx - fr.left - bl - pl;
      cy = cy - fr.top - bt - pt;
      curDoc = f.contentDocument;
      if (!curDoc) return { ok: false, occluder: f };
    }
    const finalHit = deepPoint(curDoc, cx, cy);
    if (isTargetHit(finalHit)) {
      return { ok: true, occluder: null };
    }
    return { ok: false, occluder: finalHit };
  };

  const tryPoints = () => {
    const r = getTopRect();
    const cx = Math.min(vw - 2, Math.max(1, r.left + r.width * 0.5));
    const cy = Math.min(vh - 2, Math.max(1, r.top + r.height * 0.5));
    const cRes = probe(cx, cy);
    const rectOut = {
      x: Math.max(0, Math.round(r.left)),
      y: Math.max(0, Math.round(r.top)),
      w: Math.max(10, Math.round(r.width)),
      h: Math.max(10, Math.round(r.height))
    };
    if (cRes.ok) {
      return { ok: true, x: Math.round(cx), y: Math.round(cy), rect: rectOut };
    }
    if (r.width >= 16 && r.height >= 16) {
      const pts = [
        [r.left + 4, r.top + 4],
        [r.right - 4, r.top + 4],
        [r.left + 4, r.bottom - 4],
        [r.right - 4, r.bottom - 4]
      ];
      for (const [px, py] of pts) {
        const pRes = probe(px, py);
        if (pRes.ok) {
          return { ok: true, x: Math.round(px), y: Math.round(py), rect: rectOut };
        }
      }
    }
    return { ok: false, occluder: cRes.occluder, rect: rectOut };
  };

  let res = tryPoints();
  if (!res.ok && res.occluder) {
    // Attempt scrolling target clear of sticky top/bottom bars
    try {
      const oRect = res.occluder.getBoundingClientRect();
      if (oRect.top >= vh * 0.45) {
        window.scrollBy({ top: Math.max(140, Math.round(oRect.height + 70)), behavior: 'instant' });
      } else {
        window.scrollBy({ top: -Math.max(140, Math.round(oRect.height + 70)), behavior: 'instant' });
      }
      res = tryPoints();
    } catch (e) {}
  }

  if (res.ok) {
    return res;
  }

  let desc = 'overlay element';
  if (res.occluder) {
    const o = res.occluder;
    const tag = o.tagName ? o.tagName.toLowerCase() : 'element';
    const oid = o.getAttribute ? (o.getAttribute('id') || '') : '';
    const txt = (o.innerText || o.getAttribute && o.getAttribute('aria-label') || '').replace(/\s+/g, ' ').trim().slice(0, 48);
    desc = tag + (oid ? '#' + oid : '') + (txt ? ' "' + txt + '"' : '');
  }
  return { ok: false, occluded: true, occluder: desc, rect: res.rect };
})()"""


class BrowserSession:
    def __init__(self) -> None:
        self.user_dir = Path(tempfile.mkdtemp(prefix="tacit-cdp-"))
        self.cache_dir = self._resolve_cache_dir()
        self.cache_dir.mkdir(parents=True, exist_ok=True)
        self.proc: subprocess.Popen[bytes] | None = None
        self.cdp: SimpleCdpClient | CefBrokerCdpClient | None = None
        self._using_cef_broker: bool = False
        self._configured_tabs: set[str] = set()
        self._just_created_for_url: dict[str, str] = {}
        self.devtools_port: int | None = None
        self.current_target_id: str = ""
        self._main_frame_id: str = ""
        self._last_http_status: int | None = None
        self._last_main_error: str | None = None
        self._tab_back_stack: list[str] = []
        self.frame_rev = 0
        self.current_tab_id = "tab_asst_live"
        self.current_origin = ""
        self.action_log: list[dict[str, Any]] = []
        self._closed = False
        try:
            cef_sock = _resolve_cef_broker_socket()
            if cef_sock:
                try:
                    self.cdp = CefBrokerCdpClient(cef_sock)
                    self._using_cef_broker = True
                except Exception:
                    self.cdp = None
                    self._using_cef_broker = False
            if not self._using_cef_broker:
                self._start_chromium()
        except Exception:
            self.close()
            raise

    def _resolve_cache_dir(self) -> Path:
        base = os.environ.get("XDG_CACHE_HOME", "").strip()
        if base:
            return Path(base) / "tacit" / "browser-stage"
        return Path.home() / ".cache" / "tacit" / "browser-stage"

    def _configure_cdp(self, cdp: SimpleCdpClient) -> None:
        cdp.call("Page.enable")
        cdp.call("Runtime.enable")
        cdp.call("Network.enable")
        if not self._using_cef_broker:
            try:
                cdp.call("Target.setDiscoverTargets", {"discover": True})
            except Exception:
                pass
            # Deny all file downloads in standalone Chromium (CEF CefDownloadHandler enforces this natively).
            try:
                cdp.call("Browser.setDownloadBehavior", {"behavior": "deny", "eventsEnabled": True})
            except Exception:
                pass
            try:
                cdp.call("Page.setDownloadBehavior", {"behavior": "deny"})
            except Exception:
                pass
        cdp.call(
            "Network.setBlockedURLs",
            {
                "urls": [
                    "*doubleclick.net*",
                    "*googlesyndication.com*",
                    "*googleadservices.com*",
                    "*adservice.google.*",
                    "*pagead2.googlesyndication.com*",
                    "*amazon-adsystem.com*",
                    "*taboola.com*",
                    "*://169.254.*",
                    "*://[::ffff:169.254.*]*",
                    "*://[fe80:*]*",
                    "*://metadata.google.internal*",
                    "*://metadata.goog*",
                ]
            },
        )
        if not self._using_cef_broker:
            cdp.call(
                "Emulation.setDeviceMetricsOverride",
                {
                    "width": VIEWPORT_W,
                    "height": VIEWPORT_H,
                    "deviceScaleFactor": 1,
                    "mobile": False,
                },
            )
            cdp.call(
                "Network.setUserAgentOverride",
                {
                    "userAgent": (
                        "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 "
                        "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
                    )
                },
            )
        try:
            ft = cdp.call("Page.getFrameTree")
            self._main_frame_id = str(ft.get("frameTree", {}).get("frame", {}).get("id") or "")
        except Exception:
            self._main_frame_id = ""

    def _start_chromium(self) -> None:
        chrome_bin = _find_chromium()
        port_file = self.user_dir / "DevToolsActivePort"
        parent_pid = os.getpid()
        cmd = [
            chrome_bin,
            "--headless=new",
            "--no-sandbox",
            "--disable-gpu",
            "--disable-dev-shm-usage",
            "--disable-background-networking",
            "--disable-crash-reporter",
            "--disable-breakpad",
            "--disable-default-apps",
            "--no-first-run",
            "--hide-scrollbars",
            f"--window-size={VIEWPORT_W},{VIEWPORT_H}",
            "--remote-debugging-port=0",
            f"--user-data-dir={self.user_dir}",
            "about:blank",
        ]
        self.proc = subprocess.Popen(
            cmd,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            preexec_fn=lambda: _chromium_preexec(parent_pid),
        )
        deadline = time.monotonic() + 12.0
        port: int | None = None
        while time.monotonic() < deadline:
            if port_file.exists():
                lines = port_file.read_text(encoding="utf-8", errors="replace").splitlines()
                if lines and lines[0].strip().isdigit():
                    port = int(lines[0].strip())
                    break
            time.sleep(0.08)
        if port is None:
            raise RuntimeError("Chromium failed to expose DevToolsActivePort")
        self.devtools_port = port

        ws_url = None
        target_id = ""
        while time.monotonic() < deadline:
            try:
                with urllib.request.urlopen(f"http://127.0.0.1:{port}/json/list", timeout=2.0) as resp:
                    targets = json.loads(resp.read().decode("utf-8"))
                for t in targets:
                    if t.get("type") == "page" and t.get("webSocketDebuggerUrl"):
                        ws_url = t["webSocketDebuggerUrl"]
                        target_id = str(t.get("id") or "")
                        break
                if ws_url:
                    break
            except Exception:
                pass
            time.sleep(0.08)
        if not ws_url:
            raise RuntimeError("No Chromium page target available")

        self.current_target_id = target_id
        self.cdp = SimpleCdpClient(ws_url)
        self._configure_cdp(self.cdp)

    def close(self) -> None:
        if self._closed:
            return
        self._closed = True
        if self.cdp:
            self.cdp.close()
            self.cdp = None
        if self.proc:
            pid = self.proc.pid
            try:
                pgid = os.getpgid(pid)
            except Exception:
                pgid = None
            try:
                if pgid is not None:
                    os.killpg(pgid, signal.SIGTERM)
                else:
                    self.proc.terminate()
                self.proc.wait(timeout=2.5)
            except Exception:
                try:
                    if pgid is not None:
                        os.killpg(pgid, signal.SIGKILL)
                    else:
                        self.proc.kill()
                    self.proc.wait(timeout=1.0)
                except Exception:
                    pass
            self.proc = None
        _kill_procs_matching_user_dir(self.user_dir)
        shutil.rmtree(self.user_dir, ignore_errors=True)

    def _eval(self, expr: str) -> Any:
        assert self.cdp is not None
        res = self.cdp.call(
            "Runtime.evaluate",
            {
                "expression": expr,
                "returnByValue": True,
                "awaitPromise": True,
            },
        )
        if "exceptionDetails" in res:
            raise RuntimeError(f"JS exception: {res['exceptionDetails']}")
        return res.get("result", {}).get("value")

    def _wait_ready(self, settle_s: float = 0.25, max_wait_s: float = 9.0) -> None:
        deadline = time.monotonic() + max_wait_s
        while time.monotonic() < deadline:
            try:
                state = self._eval("document.readyState")
                if state == "complete":
                    break
            except Exception:
                pass
            time.sleep(0.05)
        if settle_s > 0:
            time.sleep(settle_s)

    def _consume_network_events(self, main_frame_id: str | None = None) -> None:
        if not self.cdp:
            return
        frame_id = main_frame_id or self._main_frame_id
        for ev in self.cdp.events:
            method = ev.get("method")
            params = ev.get("params") or {}
            if method == "Network.responseReceived":
                rtype = params.get("type")
                ev_frame = str(params.get("frameId") or "")
                if rtype == "Document" and (not frame_id or not ev_frame or ev_frame == frame_id):
                    resp = params.get("response") or {}
                    status = resp.get("status")
                    if isinstance(status, int) and status > 0:
                        self._last_http_status = status
            elif method == "Network.loadingFailed":
                rtype = params.get("type")
                ev_frame = str(params.get("frameId") or "")
                if (
                    rtype == "Document"
                    and not params.get("canceled")
                    and (not frame_id or not ev_frame or ev_frame == frame_id)
                ):
                    err_txt = str(params.get("errorText") or "").strip()
                    if err_txt:
                        self._last_main_error = err_txt

    def _list_page_target_ids(self) -> set[str]:
        if self._using_cef_broker:
            return set()
        ids: set[str] = set()
        if self.current_target_id:
            ids.add(self.current_target_id)
        if self.cdp:
            try:
                res = self.cdp.call("Target.getTargets")
                for ti in res.get("targetInfos") or []:
                    if ti.get("type") == "page" and ti.get("targetId"):
                        ids.add(str(ti["targetId"]))
                return ids
            except Exception:
                pass
        if self.devtools_port:
            try:
                with urllib.request.urlopen(f"http://127.0.0.1:{self.devtools_port}/json/list", timeout=1.5) as resp:
                    targets = json.loads(resp.read().decode("utf-8"))
                for t in targets:
                    if t.get("type") == "page" and t.get("id"):
                        ids.add(str(t["id"]))
            except Exception:
                pass
        return ids

    def _check_and_attach_new_target(self, prev_targets: set[str], before_url: str) -> tuple[bool, str | None]:
        """Detect any newly created page target (e.g. target='_blank' / window.open) and switch to it.

        Returns `(switched, error_message_if_blocked)`.
        """
        if self._using_cef_broker:
            return False, None
        assert self.cdp is not None
        new_tid = ""
        # Pull queued Target.targetCreated events AND query Target.getTargets
        try:
            res = self.cdp.call("Target.getTargets")
            for ti in res.get("targetInfos") or []:
                tid = str(ti.get("targetId") or "")
                if ti.get("type") == "page" and tid and tid not in prev_targets:
                    new_tid = tid
                    break
        except Exception:
            pass
        if not new_tid:
            for ev in self.cdp.events:
                if ev.get("method") == "Target.targetCreated":
                    ti = (ev.get("params") or {}).get("targetInfo") or {}
                    tid = str(ti.get("targetId") or "")
                    if ti.get("type") == "page" and tid and tid not in prev_targets:
                        new_tid = tid
                        break
        if not new_tid or not self.devtools_port:
            return False, None

        # Wait briefly for the new target to expose its WS URL and navigate off about:blank
        ws_url = ""
        target_url = ""
        deadline = time.monotonic() + 3.0
        while time.monotonic() < deadline:
            try:
                with urllib.request.urlopen(f"http://127.0.0.1:{self.devtools_port}/json/list", timeout=1.5) as resp:
                    targets = json.loads(resp.read().decode("utf-8"))
                for t in targets:
                    if t.get("id") == new_tid and t.get("webSocketDebuggerUrl"):
                        ws_url = str(t["webSocketDebuggerUrl"])
                        target_url = str(t.get("url") or "")
                        break
                if ws_url and target_url and target_url != "about:blank":
                    break
            except Exception:
                pass
            time.sleep(0.08)

        if not ws_url:
            return False, None

        if target_url and target_url != "about:blank" and not target_url.lower().startswith("chrome-error://"):
            ok, _, err = _validate_navigation_url(target_url)
            if not ok:
                try:
                    self.cdp.call("Target.closeTarget", {"targetId": new_tid})
                except Exception:
                    pass
                return False, err

        old_cdp = self.cdp
        old_tid = self.current_target_id
        new_cdp = SimpleCdpClient(ws_url)
        try:
            self._configure_cdp(new_cdp)
        except Exception:
            new_cdp.close()
            raise

        self.cdp = new_cdp
        self.current_target_id = new_tid
        if before_url and before_url != "about:blank":
            self._tab_back_stack.append(before_url)
            if len(self._tab_back_stack) > 12:
                self._tab_back_stack = self._tab_back_stack[-12:]

        if old_tid:
            try:
                new_cdp.call("Target.closeTarget", {"targetId": old_tid})
            except Exception:
                pass
        old_cdp.close()
        return True, None

    def _visible_sensitive_fields(self) -> list[dict[str, Any]]:
        try:
            inputs = self._eval(VISIBLE_INPUTS_JS) or []
        except Exception:
            return []
        if not isinstance(inputs, list):
            return []
        return [inp for inp in inputs if isinstance(inp, dict) and _is_sensitive_type_field(inp)]

    def _sensitive_field_keys(self, fields: list[dict[str, Any]]) -> set[tuple[str, str, str, str]]:
        return {
            (
                str(f.get("input_type") or ""),
                str(f.get("name") or ""),
                str(f.get("el_id") or ""),
                str(f.get("placeholder") or f.get("label") or ""),
            )
            for f in fields
        }

    def _capture_png(self, tab_id: str) -> tuple[str, int]:
        assert self.cdp is not None
        self.frame_rev += 1
        shot = self.cdp.call("Page.captureScreenshot", {"format": "jpeg", "quality": 82, "fromSurface": True})
        raw = base64.b64decode(shot["data"])
        safe_tab = re.sub(r"[^a-zA-Z0-9_-]", "_", tab_id or self.current_tab_id)[:32]
        out_path = self.cache_dir / f"{safe_tab}_{self.frame_rev}.jpg"
        out_path.write_bytes(raw)
        # Keep only the 6 most recent frames for this tab
        old = sorted(
            list(self.cache_dir.glob(f"{safe_tab}_*.jpg")) + list(self.cache_dir.glob(f"{safe_tab}_*.png")),
            key=lambda p: p.stat().st_mtime,
        )
        for p in old[:-6]:
            try:
                p.unlink()
            except Exception:
                pass
        return str(out_path), self.frame_rev

    def _record_step(self, kind: str, label: str, url: str) -> None:
        new_origin = _origin_etld1(url)
        if new_origin and self.current_origin and new_origin != self.current_origin:
            self.action_log = []
        if new_origin:
            self.current_origin = new_origin
        self.action_log.append({"kind": kind, "label": _clip_words(label, 84), "url": url[:220]})
        if len(self.action_log) > 12:
            self.action_log = self.action_log[-12:]

    def _emit_progress(
        self,
        req: dict[str, Any],
        *,
        action_label: str,
        action_kind: str,
        cursor: dict[str, int] | None,
        target_rect: dict[str, int] | None,
    ) -> None:
        if not req.get("stream_progress"):
            return
        vw, vh = self._live_viewport_dims()
        self.frame_rev += 1
        ev = {
            "ev": "progress",
            "progress": True,
            "tab_id": str(req.get("tab_id") or self.current_tab_id),
            "action_label": action_label,
            "action_kind": action_kind,
            "cursor": cursor,
            "target_rect": target_rect,
            "viewport_w": vw,
            "viewport_h": vh,
            "frame_rev": self.frame_rev,
        }
        sys.stdout.write(json.dumps(ev) + "\n")
        sys.stdout.flush()

    def _insert_text_paced(self, value: str, *, is_sensitive: bool = False) -> None:
        assert self.cdp is not None
        if not value:
            return
        if self._using_cef_broker and not is_sensitive and len(value) <= 40:
            n = len(value)
            if n <= 9:
                step = 1
            elif n <= 18:
                step = 2
            else:
                step = max(3, (n + 7) // 8)
            chunks = [value[i : i + step] for i in range(0, n, step)]
            delay = min(0.024, 0.18 / max(1, len(chunks) - 1)) if len(chunks) > 1 else 0.0
            for idx, chunk in enumerate(chunks):
                self.cdp.call("Input.insertText", {"text": chunk})
                if idx + 1 < len(chunks) and delay > 0:
                    time.sleep(delay)
            return
        self.cdp.call("Input.insertText", {"text": value})

    def _located_fresh_rect(self) -> dict[str, int] | None:
        try:
            r = self._eval(
                r"""(() => {
  const loc = window.__tacitLastLocated;
  if (!loc || !loc.el || !loc.el.isConnected) return null;
  const el = loc.el;
  const frames = loc.frames || [];
  const rect = el.getBoundingClientRect();
  if (!rect || rect.width < 8 || rect.height < 8) return null;
  let ox = 0, oy = 0;
  for (let i = 0; i < frames.length; i++) {
    const f = frames[i];
    const fr = f.getBoundingClientRect();
    let bl = 0, bt = 0, pl = 0, pt = 0;
    try {
      const fWin = (f.ownerDocument && f.ownerDocument.defaultView) || window;
      const fcs = fWin.getComputedStyle(f);
      bl = parseFloat(fcs.borderLeftWidth) || 0;
      bt = parseFloat(fcs.borderTopWidth) || 0;
      pl = parseFloat(fcs.paddingLeft) || 0;
      pt = parseFloat(fcs.paddingTop) || 0;
    } catch (e) {}
    ox += fr.left + bl + pl;
    oy += fr.top + bt + pt;
  }
  const vw = window.innerWidth || 1080;
  const vh = window.innerHeight || 820;
  const left = rect.left + ox;
  const top = rect.top + oy;
  if (top + rect.height < 0 || top > vh || left + rect.width < 0 || left > vw) return null;
  return {
    x: Math.max(0, Math.round(left)),
    y: Math.max(0, Math.round(top)),
    w: Math.max(10, Math.round(rect.width)),
    h: Math.max(10, Math.round(rect.height))
  };
})()"""
            )
            if isinstance(r, dict) and r.get("w") and r.get("h"):
                return {
                    "x": int(r["x"]),
                    "y": int(r["y"]),
                    "w": int(r["w"]),
                    "h": int(r["h"]),
                }
        except Exception:
            pass
        return None

    def _live_viewport_dims(self, snap: dict[str, Any] | None = None) -> tuple[int, int]:
        """Read live `(window.innerWidth, window.innerHeight)` so cursor/target coords match PageItem 1:1."""
        vw = int((snap or {}).get("vw") or 0)
        vh = int((snap or {}).get("vh") or 0)
        if vw <= 0 or vh <= 0:
            try:
                dims = self._eval(
                    "({ w: Math.round(window.innerWidth || 0), h: Math.round(window.innerHeight || 0) })"
                )
                if isinstance(dims, dict):
                    if vw <= 0:
                        vw = int(dims.get("w") or 0)
                    if vh <= 0:
                        vh = int(dims.get("h") or 0)
            except Exception:
                pass
        return (vw if vw > 0 else VIEWPORT_W, vh if vh > 0 else VIEWPORT_H)

    def _page_state_sig(self) -> dict[str, Any]:
        """Lightweight snapshot of URL + main text + element count for detecting form submit / SPA updates."""
        try:
            sig = self._eval(
                r"""(() => {
  const main = document.querySelector('main, article, [role="main"]') || document.body;
  const txt = ((main && main.innerText) || (document.body && document.body.innerText) || '').replace(/\s+/g, ' ').trim();
  const elCount = document.querySelectorAll('a[href], button, h2, h3, tr, li').length;
  const busy = Boolean(document.querySelector('[aria-busy="true"], .animate-spin, .spinner, .loading-indicator'));
  return {
    href: String(location.href || ''),
    ready: String(document.readyState || ''),
    len: txt.length,
    elCount,
    busy,
    head: txt.slice(0, 260),
    mid: txt.length > 600 ? txt.slice(Math.floor(txt.length / 2), Math.floor(txt.length / 2) + 260) : '',
    tail: txt.length > 260 ? txt.slice(-260) : ''
  };
})()"""
            )
            if isinstance(sig, dict):
                return sig
        except Exception:
            pass
        return {}

    @staticmethod
    def _sig_changed(before: dict[str, Any], after: dict[str, Any]) -> bool:
        if not before or not after:
            return False
        for k in ("href", "len", "elCount", "head", "mid", "tail"):
            if before.get(k) != after.get(k):
                return True
        return False

    @staticmethod
    def _sig_substantially_changed(before: dict[str, Any], after: dict[str, Any]) -> bool:
        """True when real page content/URL changed during typing (instant-filter SPA),
        ignoring small autocomplete/recent-search popups that only tweak head/elCount."""
        if not before or not after:
            return False
        if before.get("href") != after.get("href"):
            return True
        if abs(int(after.get("len") or 0) - int(before.get("len") or 0)) >= 80:
            return True
        if before.get("mid") and after.get("mid") and before.get("mid") != after.get("mid"):
            return True
        if before.get("tail") and after.get("tail") and before.get("tail") != after.get("tail"):
            return True
        return False

    def _build_reply(
        self,
        *,
        tab_id: str,
        action_label: str,
        action_kind: str,
        cursor: dict[str, int] | None,
        target_rect: dict[str, int] | None,
        max_chars: int = 8000,
        your_turn: bool = False,
        your_turn_reason: str = "",
        requested_url: str = "",
    ) -> dict[str, Any]:
        allow_cookie_dismiss = (not your_turn) and (action_kind != "your_turn")
        snap = self._eval(_build_dom_snapshot_js(dismiss_cookies=allow_cookie_dismiss)) or {}
        # Only wait & re-snapshot when cookie dismissal actually clicked an overlay
        if snap.get("cookie_dismissed"):
            time.sleep(0.15)
            snap = self._eval(_build_dom_snapshot_js(dismiss_cookies=False)) or snap
        self._consume_network_events()
        url = str(snap.get("url") or "")
        if url.lower().startswith("chrome-error://") or url.lower().startswith("chrome://"):
            err_msg = self._last_main_error or "Navigation failed (browser error page)"
            return {
                "ok": False,
                "url": requested_url or url,
                "error": err_msg,
                "http_status": self._last_http_status,
            }

        if self._using_cef_broker:
            self.frame_rev += 1
            shot_path, rev = "", self.frame_rev
        else:
            shot_path, rev = self._capture_png(tab_id)
        title = str(snap.get("title") or "")
        text = str(snap.get("text") or "")[:max_chars]
        elements = snap.get("elements") or []
        heading = snap.get("heading")
        viewport_w, viewport_h = self._live_viewport_dims(snap)

        # If we just navigated/opened a new page and no explicit in-page rect is active,
        # subtly frame the primary heading so the user sees what section the agent is reading.
        if target_rect is None and isinstance(heading, dict) and isinstance(heading.get("rect"), dict):
            target_rect = heading["rect"]
            cursor = {
                "x": int(target_rect["x"] + target_rect["w"] * 0.5),
                "y": int(target_rect["y"] + target_rect["h"] * 0.5),
            }

        self._record_step(action_kind, action_label, url)
        captcha_kind = str(snap.get("captcha_detected") or "").strip()
        if captcha_kind and not your_turn:
            reply_captcha: dict[str, Any] = {
                "ok": False,
                "engine": "cef_broker" if self._using_cef_broker else "headless_chromium",
                "url": url,
                "origin": _origin_etld1(url),
                "title": title,
                "text": text,
                "elements": elements,
                "screenshot_path": shot_path,
                "frame_rev": rev,
                "viewport_w": viewport_w,
                "viewport_h": viewport_h,
                "action_label": "Verification check",
                "action_kind": "your_turn",
                "cursor": cursor,
                "target_rect": target_rect,
                "action_log": list(self.action_log[-6:]),
                "your_turn": True,
                "your_turn_reason": "Complete the verification check to continue",
                "captcha_detected": captcha_kind,
            }
            if self._last_http_status is not None:
                reply_captcha["http_status"] = self._last_http_status
            return reply_captcha

        reply: dict[str, Any] = {
            "ok": True,
            "engine": "cef_broker" if self._using_cef_broker else "headless_chromium",
            "url": url,
            "origin": _origin_etld1(url),
            "title": title,
            "text": text,
            "elements": elements,
            "screenshot_path": shot_path,
            "frame_rev": rev,
            "viewport_w": viewport_w,
            "viewport_h": viewport_h,
            "action_label": action_label,
            "action_kind": action_kind,
            "cursor": cursor,
            "target_rect": target_rect,
            "action_log": list(self.action_log[-6:]),
            "your_turn": your_turn,
            "your_turn_reason": your_turn_reason,
        }
        if self._last_http_status is not None:
            reply["http_status"] = self._last_http_status
        return reply

    def _locate_element(
        self,
        element_id: int | None,
        text_hint: str | None,
        *,
        prefer_input: bool = False,
    ) -> dict[str, Any] | None:
        js = (
            f"""(() => {{
  const eid = {json.dumps(element_id)};
  const hint = {json.dumps((text_hint or '').strip().lower())};
  const preferInput = {json.dumps(bool(prefer_input))};
"""
            + _SHARED_DOM_HELPERS_JS
            + r"""
  const INPUT_SEL = 'input:not([type="hidden"]):not([type="submit"]):not([type="button"]):not([type="reset"]):not([type="checkbox"]):not([type="radio"]):not([type="image"]), textarea, select, [role="textbox"], [role="searchbox"], [role="combobox"], [contenteditable="true"]';
  let found = null;
  if (eid !== null && eid !== undefined) {
    const map = window.__tacitElMap || {};
    const entry = map[eid] || map[String(eid)];
    if (entry && entry.el && entry.el.isConnected) {
      found = entry;
    } else {
      const byAttr = [];
      if (document.body || document.documentElement) {
        collectMatching(
          document.body || document.documentElement,
          document,
          window,
          [],
          '[data-tacit-el="' + String(eid) + '"]',
          byAttr,
          0
        );
      }
      if (byAttr.length > 0) found = byAttr[0];
    }
  }
  if (!found && hint.length > 0) {
    const findBest = (selector) => {
      const cands = [];
      if (document.body || document.documentElement) {
        collectMatching(document.body || document.documentElement, document, window, [], selector, cands, 0);
      }
      let best = null;
      let bestScore = 0;
      for (const item of cands) {
        const c = item.el;
        const cTag = c.tagName.toLowerCase();
        const cRole = (c.getAttribute('role') || '').toLowerCase();
        const cType = cTag === 'input' ? (c.getAttribute('type') || 'text').toLowerCase() : '';
        const cAssocFile = getAssociatedFileInput(c, item.doc);
        const cIsFileInput = cTag === 'input' && cType === 'file';
        if (cTag === 'label' && !cAssocFile) continue;
        let r = getTopRect(c, item.frames);
        if (cIsFileInput) {
          if (r.width < 10 || r.height < 10 || !isNodeVisible(c, item.win)) {
            const lr = getAssociatedVisibleLabelRect(c, item.frames, item.doc, item.win);
            if (lr) r = lr;
          }
        } else {
          if (!isNodeVisible(c, item.win)) continue;
          const isSmallNative = (cTag === 'input' && (cType === 'checkbox' || cType === 'radio'))
            || cRole === 'checkbox' || cRole === 'radio' || cRole === 'switch';
          if (isSmallNative ? (r.width < 10 || r.height < 10) : (r.width < 12 || r.height < 12)) continue;
        }
        const texts = [
          c.innerText || '',
          getForLabel(c),
          c.getAttribute('aria-label') || '',
          c.getAttribute('placeholder') || '',
          c.getAttribute('title') || '',
          c.getAttribute('name') || '',
          c.getAttribute('id') || '',
          (cType === 'password' ? '' : (c.value || ''))
        ];
        let score = 0;
        for (const raw of texts) {
          const low = String(raw).replace(/\s+/g, ' ').trim().toLowerCase();
          if (!low) continue;
          let s = 0;
          if (low === hint) s = 100;
          else if (low.includes(hint)) s = 70 - Math.min(40, low.length - hint.length);
          else if (hint.includes(low) && low.length >= 4) s = 40;
          if (s > score) score = s;
        }
        if (score > bestScore) {
          bestScore = score;
          best = item;
        }
      }
      return best;
    };
    found = preferInput ? (findBest(INPUT_SEL) || findBest(SEL)) : findBest(SEL);
  }
  if (!found || !found.el) {
    window.__tacitLastLocated = null;
    return null;
  }
  const el = found.el;
  const frames = found.frames || [];
  try {
    const preR = getTopRect(el, frames);
    const curVw = window.innerWidth || 1080;
    const curVh = window.innerHeight || 820;
    const inView = preR.top >= 24 && preR.bottom <= curVh - 24 && preR.left >= 0 && preR.right <= curVw;
    if (!inView) {
      for (const f of frames) {
        f.scrollIntoView({ block: 'center', inline: 'nearest' });
      }
      el.scrollIntoView({ block: 'center', inline: 'nearest' });
    }
  } catch (e) {}
  window.__tacitLastLocated = found;

  let r = getTopRect(el, frames);
  const tag = el.tagName.toLowerCase();
  const inputType = tag === 'input' ? (el.getAttribute('type') || 'text').toLowerCase() : '';
  const assocFile = getAssociatedFileInput(el, found.doc);
  if (tag === 'input' && inputType === 'file' && (r.width < 10 || r.height < 10)) {
    const lr = getAssociatedVisibleLabelRect(el, frames, found.doc, found.win);
    if (lr) r = lr;
  }
  const autoComp = (el.getAttribute('autocomplete') || '').toLowerCase();
  const inputName = el.getAttribute('name') || '';
  const inputId = el.getAttribute('id') || '';
  const placeholder = el.getAttribute('placeholder') || '';
  const rawAria = el.getAttribute('aria-label') || '';
  const safeAria = cleanAriaLabel(rawAria, el);
  const forLabel = getForLabel(el);
  const isField = tag === 'input' || tag === 'textarea' || tag === 'select';
  const label = (isField
    ? (forLabel || placeholder || safeAria || el.getAttribute('title') || el.innerText || (inputType === 'password' ? '' : (el.value || '')) || tag)
    : (el.innerText || forLabel || safeAria || placeholder || el.getAttribute('title') || el.value || tag)
  ).replace(/\s+/g, ' ').trim().slice(0, 96);
  const anchor = tag === 'a' ? el : (el.closest ? el.closest('a[href]') : null);
  const rawHref = anchor ? (anchor.getAttribute('href') || '') : '';
  const href = anchor ? (anchor.href || rawHref) : '';
  const encForm = el.form || (el.closest ? el.closest('form') : null);
  const formEl = (tag === 'button' || (tag === 'input' && (inputType === 'submit' || inputType === 'image'))) ? encForm : null;
  const formAction = formEl ? (formEl.getAttribute('action') || '') : '';
  let visibleFormInputs = 0;
  if (encForm) {
    try {
      const fWin = found.win || window;
      const fNodes = encForm.querySelectorAll('input:not([type="hidden"]):not([type="submit"]):not([type="button"]):not([type="reset"]):not([type="image"]), textarea, select, [role="textbox"], [role="searchbox"], [role="combobox"], [contenteditable="true"]');
      for (let i = 0; i < fNodes.length; i++) {
        const fn = fNodes[i];
        if (!isNodeVisible(fn, fWin)) continue;
        const fr = fn.getBoundingClientRect();
        if (fr.width >= 10 && fr.height >= 10) visibleFormInputs++;
      }
    } catch (e) {}
  }
  const ariaHasPopup = (el.getAttribute('aria-haspopup') || '').toLowerCase();
  return {
    tag,
    role: (el.getAttribute('role') || '').toLowerCase(),
    contenteditable: Boolean(el.isContentEditable),
    input_type: inputType,
    is_file_upload: Boolean(assocFile),
    in_form: Boolean(encForm),
    visible_form_inputs: visibleFormInputs,
    has_popup_listbox: ariaHasPopup === 'listbox',
    autocomplete: autoComp,
    name: inputName,
    el_id: inputId,
    placeholder,
    aria_label: rawAria,
    label,
    href,
    raw_href: rawHref,
    form_action: formAction,
    rect: {
      x: Math.max(0, Math.round(r.left)),
      y: Math.max(0, Math.round(r.top)),
      w: Math.max(10, Math.round(r.width)),
      h: Math.max(10, Math.round(r.height))
    }
  };
})()"""
        )
        return self._eval(js)

    @staticmethod
    def _is_your_turn_error(exc: Exception) -> bool:
        code = str(getattr(exc, "code", "") or "").lower()
        if code == "agent_detached_your_turn":
            return True
        msg = str(exc).lower()
        return (
            "agent_detached_your_turn" in msg
            or "your turn" in msg
            or "your_turn" in msg
            or "agent access is detached" in msg
            or "devtools agent detached" in msg
        )

    @staticmethod
    def _is_cef_transport_error(exc: Exception) -> bool:
        if isinstance(exc, (OSError, BrokenPipeError, ConnectionError)):
            return True
        if isinstance(exc, CefBrokerCdpError) and exc.transport:
            return True
        msg = str(exc).lower()
        return "socket closed" in msg or "live cef devtools backend is not active" in msg

    def _your_turn_wait_reply(self, tab_id: str, reason: str = "") -> dict[str, Any]:
        cur_url = ""
        if self._using_cef_broker and isinstance(self.cdp, CefBrokerCdpClient):
            st = self.cdp.get_tab_state(tab_id)
            if st.get("ok"):
                cur_url = str(st.get("url") or "")
        return {
            "ok": True,
            "engine": "cef_broker" if self._using_cef_broker else "headless_chromium",
            "your_turn": True,
            "your_turn_reason": reason or "Your turn is active; waiting for hand-back.",
            "frame_path": "",
            "screenshot_path": "",
            "frame_rev": self.frame_rev,
            "viewport_w": VIEWPORT_W,
            "viewport_h": VIEWPORT_H,
            "url": cur_url,
            "origin": _origin_etld1(cur_url),
            "title": "",
        }

    def _recover_or_fallback_cef(self) -> bool:
        """Reconnect to CEF broker if alive; ONLY fall back to standalone Chromium if the
        CEF broker socket is unreachable or cef_enabled is false."""
        if isinstance(self.cdp, CefBrokerCdpClient) and self.cdp.is_broker_alive():
            return True
        if self.cdp is not None:
            self.cdp.close()
            self.cdp = None
        self._configured_tabs.clear()
        cef_sock = _resolve_cef_broker_socket()
        if cef_sock:
            try:
                self.cdp = CefBrokerCdpClient(cef_sock)
                self._using_cef_broker = True
                return True
            except Exception:
                self.cdp = None
        self._using_cef_broker = False
        self._start_chromium()
        return False

    def _attach_cef_tab(self, tab_id: str, op: str, req: dict[str, Any]) -> dict[str, Any] | None:
        """Attach to an active CEF tab cleanly without abandoning CefBrokerCdpClient on transient errors.
        Returns None on success (or fallback to Chromium), or an immediate response dict to return to caller."""
        assert isinstance(self.cdp, CefBrokerCdpClient)
        self.cdp.tab_id = tab_id

        # If tab is currently in Your Turn (m_agentDetached), never crash CDP or abandon CEF.
        st = self.cdp.get_tab_state(tab_id)
        if st.get("ok") and st.get("agent_detached"):
            return self._your_turn_wait_reply(tab_id, "Your turn is active; waiting for hand-back.")

        if tab_id in self._configured_tabs:
            return None

        last_exc: Exception | None = None
        for attempt in range(3):
            try:
                self.cdp.call("Page.enable", {}, timeout=3.0)
                last_exc = None
                break
            except Exception as exc:
                last_exc = exc
                if self._is_your_turn_error(exc):
                    return self._your_turn_wait_reply(tab_id, str(exc))
                if self._is_cef_transport_error(exc):
                    if self._recover_or_fallback_cef():
                        assert isinstance(self.cdp, CefBrokerCdpClient)
                        self.cdp.tab_id = tab_id
                        continue
                    return None  # Fell back to standalone Chromium because broker is unreachable/disabled

                err_code = str(getattr(exc, "code", "") or "").lower()
                err_low = str(exc).lower()
                if err_code == "not_found" or "tab not found" in err_low:
                    if op == "navigate":
                        raw_nav = str(req.get("url") or "").strip()
                        ok_v, norm_u, err_v = _validate_navigation_url(raw_nav)
                        if not ok_v:
                            return {"ok": False, "error": err_v}
                        if self.cdp.ensure_tab(tab_id, norm_u):
                            self._just_created_for_url[tab_id] = norm_u
                            time.sleep(0.15)
                            continue
                        if not self.cdp.is_broker_alive():
                            self._recover_or_fallback_cef()
                            return None
                        return {
                            "ok": False,
                            "engine": "cef_broker",
                            "error": f"CEF broker rejected tab creation for {norm_u}",
                        }
                    if attempt == 0:
                        time.sleep(0.20)
                        continue
                    if not self.cdp.is_broker_alive():
                        self._recover_or_fallback_cef()
                        return None
                    return {
                        "ok": False,
                        "engine": "cef_broker",
                        "error": f"CEF tab not found ({tab_id}); retry after opening a page",
                    }

                # Transient readiness/timeout error: retry attaching while keeping CefBrokerCdpClient intact
                if attempt < 2:
                    time.sleep(0.25)
                    continue

        if last_exc is not None:
            if not self.cdp.is_broker_alive():
                self._recover_or_fallback_cef()
                return None
            return {
                "ok": False,
                "engine": "cef_broker",
                "error": f"Transient CEF tab attach failure: {last_exc}",
            }

        try:
            self._configure_cdp(self.cdp)
        except Exception as exc:
            if self._is_your_turn_error(exc):
                return self._your_turn_wait_reply(tab_id, str(exc))
        self._configured_tabs.add(tab_id)
        return None

    def handle(self, req: dict[str, Any]) -> dict[str, Any]:
        assert self.cdp is not None
        op = str(req.get("op") or "navigate").strip().lower()
        tab_id = str(req.get("tab_id") or self.current_tab_id)
        if tab_id != self.current_tab_id:
            self.action_log = []
            self.current_origin = ""
            self._tab_back_stack = []
        self.current_tab_id = tab_id
        if self._using_cef_broker and isinstance(self.cdp, CefBrokerCdpClient):
            early = self._attach_cef_tab(tab_id, op, req)
            if early is not None:
                return early
        try:
            return self._handle_dispatch(req, op, tab_id)
        except Exception as exc:
            if self._using_cef_broker and self._is_your_turn_error(exc):
                self._configured_tabs.discard(tab_id)
                return self._your_turn_wait_reply(tab_id, str(exc))
            raise

    def _handle_dispatch(self, req: dict[str, Any], op: str, tab_id: str) -> dict[str, Any]:
        assert self.cdp is not None
        max_chars = max(500, min(16000, int(req.get("max_chars") or 8000)))

        if op == "navigate":
            raw_url = str(req.get("url") or "").strip()
            ok, url, err = _validate_navigation_url(raw_url)
            if not ok:
                return {"ok": False, "error": err}
            nav_origin = _origin_etld1(url)
            if nav_origin and self.current_origin and nav_origin != self.current_origin:
                self.action_log = []
            host = urllib.parse.urlparse(url).hostname or url

            self.cdp.events.clear()
            self._last_http_status = None
            self._last_main_error = None

            skip_navigate = False
            just_created_url = self._just_created_for_url.pop(tab_id, None)
            already_nav = bool(req.get("already_navigated")) or (
                just_created_url is not None and _norm_url_parts(just_created_url) == _norm_url_parts(url)
            )
            if self._using_cef_broker and isinstance(self.cdp, CefBrokerCdpClient) and already_nav:
                tab_st = self.cdp.get_tab_state(tab_id)
                tab_url = str(tab_st.get("url") or "") if tab_st.get("ok") else ""
                target_parts = _norm_url_parts(url)
                tab_exact = bool(tab_url) and _norm_url_parts(tab_url) == target_parts
                tab_same_origin = bool(tab_url) and bool(nav_origin) and _origin_etld1(tab_url) == nav_origin

                def _read_href() -> str:
                    try:
                        return str(self._eval("location.href") or "")
                    except Exception:
                        return ""

                cur_href = _read_href()
                # If CEF create_tab just kicked off navigation for this URL, wait for commit off about:blank
                if (tab_exact or tab_same_origin or just_created_url is not None) and cur_href in ("", "about:blank"):
                    commit_deadline = time.monotonic() + 2.0
                    while cur_href in ("", "about:blank") and time.monotonic() < commit_deadline:
                        time.sleep(0.08)
                        cur_href = _read_href()

                if cur_href and cur_href != "about:blank" and not cur_href.lower().startswith(("chrome-error://", "chrome://")):
                    if _norm_url_parts(cur_href) == target_parts:
                        skip_navigate = True
                    elif tab_exact:
                        # CEF opened `url` and redirected (same-origin or cross-origin)
                        skip_navigate = True
                    elif nav_origin and _origin_etld1(cur_href) == nav_origin and tab_same_origin:
                        try:
                            redir_count = int(
                                self._eval(
                                    "(() => { const n = performance.getEntriesByType('navigation')[0]; return n ? Number(n.redirectCount || 0) : 0; })()"
                                )
                                or 0
                            )
                        except Exception:
                            redir_count = 0
                        if redir_count > 0:
                            skip_navigate = True

            nav_res: dict[str, Any] = {}
            if not skip_navigate:
                nav_res = self.cdp.call("Page.navigate", {"url": url})
                if nav_res.get("frameId"):
                    self._main_frame_id = str(nav_res["frameId"])
                error_text = str(nav_res.get("errorText") or "").strip()
                if error_text:
                    return {
                        "ok": False,
                        "url": url,
                        "error": f"Navigation failed: {error_text}",
                        "error_code": error_text,
                    }
            self._wait_ready(settle_s=0.28)
            self._consume_network_events(nav_res.get("frameId"))
            after_url = str(self._eval("location.href") or "")
            if after_url.lower().startswith("chrome-error://") or after_url.lower().startswith("chrome://"):
                err_msg = self._last_main_error or "Navigation failed (browser error page)"
                return {
                    "ok": False,
                    "url": url,
                    "error": err_msg,
                    "http_status": self._last_http_status,
                }
            if after_url and after_url != "about:blank":
                v_ok, _, v_err = _validate_navigation_url(after_url)
                if not v_ok:
                    try:
                        self.cdp.call("Page.navigate", {"url": "about:blank"})
                    except Exception:
                        pass
                    return {"ok": False, "url": after_url, "error": v_err}

            reply = self._build_reply(
                tab_id=tab_id,
                action_label=f"Opened {host}",
                action_kind="navigate",
                cursor=None,
                target_rect=None,
                max_chars=max_chars,
                requested_url=url,
            )
            if skip_navigate and reply.get("ok"):
                reply["skipped_navigate"] = True
            return reply

        if op == "click":
            el_id = req.get("element_id")
            if el_id is not None:
                try:
                    el_id = int(el_id)
                except Exception:
                    el_id = None
            text_hint = str(req.get("text") or "").strip()
            info = self._locate_element(el_id, text_hint)
            if not info:
                return {"ok": False, "error": f"Could not find interactive element (element_id={el_id}, text={text_hint!r})"}

            # Block dangerous hrefs (javascript:, file:, data:, chrome:, view-source:, link-local) BEFORE clicking
            href_ok, href_err = _validate_click_href(
                str(info.get("raw_href") or ""),
                str(info.get("href") or ""),
            )
            if not href_ok:
                return {"ok": False, "error": href_err}
            form_action = str(info.get("form_action") or "").strip()
            if form_action and re.match(r"^[a-zA-Z][a-zA-Z0-9+.-]*:", form_action):
                fa_ok, _, fa_err = _validate_navigation_url(form_action)
                if not fa_ok:
                    return {"ok": False, "error": fa_err}

            label = str(info.get("label") or text_hint or "element")
            aria_raw = str(info.get("aria_label") or "")
            rect = info["rect"]
            cx = int(rect["x"] + rect["w"] * 0.5)
            cy = int(rect["y"] + rect["h"] * 0.5)
            cursor = {"x": cx, "y": cy}

            # File upload handoff: never attempt headless click on <input type="file"> or its <label>
            if str(info.get("input_type") or "").lower() == "file" or bool(info.get("is_file_upload")):
                cur_url = str(self._eval("location.href") or "")
                return {
                    "ok": False,
                    "your_turn": True,
                    "your_turn_reason": "Upload a file to continue",
                    "engine": "cef_broker" if self._using_cef_broker else "headless_chromium",
                    "url": cur_url,
                    "origin": _origin_etld1(cur_url),
                    "action_label": f"Upload file ({_clip_words(label, 36)})",
                    "action_kind": "your_turn",
                    "cursor": cursor,
                    "target_rect": rect,
                }

            # Safety guard: hand over to the person for sign-in, payment, or final submission
            if (
                _is_sensitive_type_field(info)
                or SENSITIVE_ACTION_RE.search(label)
                or (aria_raw and SENSITIVE_ACTION_RE.search(aria_raw))
            ):
                clipped_lbl = _clip_words(label, 44)
                return self._build_reply(
                    tab_id=tab_id,
                    action_label=f"Confirm \"{clipped_lbl}\"",
                    action_kind="your_turn",
                    cursor=cursor,
                    target_rect=rect,
                    max_chars=max_chars,
                    your_turn=True,
                    your_turn_reason=f"Confirm \"{_clip_words(label, 60)}\" directly on this page.",
                )

            # Check elementFromPoint occlusion before clicking (avoid blind clicks on sticky overlays)
            occ = self._eval(OCCLUSION_CHECK_JS) or {}
            if not occ.get("ok"):
                if occ.get("occluded"):
                    occluder = str(occ.get("occluder") or "overlay")
                    return {
                        "ok": False,
                        "occluded": True,
                        "occluder": occluder,
                        "error": f"Blocked by overlay ({occluder}); target element is occluded.",
                    }
                return {"ok": False, "error": str(occ.get("error") or "Element could not be targeted")}
            cx = int(occ["x"])
            cy = int(occ["y"])
            rect = occ.get("rect") or rect
            cursor = {"x": cx, "y": cy}

            self._emit_progress(
                req,
                action_label=f"Clicking \"{_clip_words(label, 48)}\"",
                action_kind="click",
                cursor=cursor,
                target_rect=rect,
            )
            if self._using_cef_broker and req.get("stream_progress"):
                time.sleep(0.04)

            before_url = str(self._eval("location.href") or "")
            before_sensitive = self._visible_sensitive_fields()
            before_sens_keys = self._sensitive_field_keys(before_sensitive)
            before_targets = self._list_page_target_ids()
            self.cdp.events.clear()
            self._last_http_status = None
            self._last_main_error = None

            # Real mouse click via CDP Input.dispatchMouseEvent!
            self.cdp.call("Input.dispatchMouseEvent", {"type": "mouseMoved", "x": cx, "y": cy})
            self.cdp.call("Input.dispatchMouseEvent", {"type": "mousePressed", "x": cx, "y": cy, "button": "left", "clickCount": 1})
            self.cdp.call("Input.dispatchMouseEvent", {"type": "mouseReleased", "x": cx, "y": cy, "button": "left", "clickCount": 1})
            time.sleep(0.14)

            switched_tab, tab_err = self._check_and_attach_new_target(before_targets, before_url)
            if tab_err:
                return {"ok": False, "error": tab_err}

            if switched_tab or self._eval("document.readyState") != "complete" or str(self._eval("location.href") or "") != before_url:
                self._wait_ready(settle_s=0.22, max_wait_s=7.0)
            self._consume_network_events()
            after_url = str(self._eval("location.href") or "")
            if after_url.lower().startswith("chrome-error://") or after_url.lower().startswith("chrome://"):
                err_msg = self._last_main_error or "Navigation failed (browser error page)"
                return {
                    "ok": False,
                    "url": after_url,
                    "error": err_msg,
                    "http_status": self._last_http_status,
                }
            if after_url and after_url != "about:blank":
                v_ok, _, v_err = _validate_navigation_url(after_url)
                if not v_ok:
                    try:
                        self.cdp.call("Page.navigate", {"url": "about:blank"})
                    except Exception:
                        pass
                    return {"ok": False, "url": after_url, "error": v_err}

            # 2-step login dynamic reveal guard: check if a newly visible password/OTP/card field appeared
            after_sensitive = self._visible_sensitive_fields()
            after_sens_keys = self._sensitive_field_keys(after_sensitive)
            newly_revealed = bool(after_sens_keys - before_sens_keys) or (
                len(after_sensitive) > len(before_sensitive)
            )
            your_turn = False
            your_turn_reason = ""
            reply_cursor = None if (after_url != before_url or switched_tab) else cursor
            reply_rect = None if (after_url != before_url or switched_tab) else rect
            if newly_revealed:
                your_turn = True
                your_turn_reason = "Sign-in field appeared — take over to continue."
                new_field = next(
                    (
                        f
                        for f in after_sensitive
                        if (
                            str(f.get("input_type") or ""),
                            str(f.get("name") or ""),
                            str(f.get("el_id") or ""),
                            str(f.get("placeholder") or f.get("label") or ""),
                        )
                        not in before_sens_keys
                    ),
                    after_sensitive[0],
                )
                if isinstance(new_field.get("rect"), dict):
                    reply_rect = new_field["rect"]
                    reply_cursor = {
                        "x": int(reply_rect["x"] + reply_rect["w"] * 0.5),
                        "y": int(reply_rect["y"] + reply_rect["h"] * 0.5),
                    }

            click_label = f"Clicked \"{_clip_words(label, 48)}\""
            return self._build_reply(
                tab_id=tab_id,
                action_label=click_label,
                action_kind="your_turn" if your_turn else "click",
                cursor=reply_cursor,
                target_rect=reply_rect,
                max_chars=max_chars,
                your_turn=your_turn,
                your_turn_reason=your_turn_reason,
            )

        if op in ("type", "select"):
            el_id = req.get("element_id")
            if el_id is not None:
                try:
                    el_id = int(el_id)
                except Exception:
                    el_id = None
            text_hint = str(req.get("text") or "").strip()
            value = str(req.get("value") if req.get("value") is not None else (req.get("option") or ""))
            explicit_press_enter = req.get("press_enter")
            info = self._locate_element(el_id, text_hint or ("select" if op == "select" else "search"), prefer_input=True)
            if not info:
                return {"ok": False, "error": f"Could not find input element (element_id={el_id}, text={text_hint!r})"}

            label = str(info.get("label") or "input")
            rect = info["rect"]
            cx = int(rect["x"] + rect["w"] * 0.5)
            cy = int(rect["y"] + rect["h"] * 0.5)
            cursor = {"x": cx, "y": cy}

            # File upload handoff: never crash with InvalidStateError on <input type="file"> or its <label>
            if str(info.get("input_type") or "").lower() == "file" or bool(info.get("is_file_upload")):
                cur_url = str(self._eval("location.href") or "")
                return {
                    "ok": False,
                    "your_turn": True,
                    "your_turn_reason": "Upload a file to continue",
                    "engine": "cef_broker" if self._using_cef_broker else "headless_chromium",
                    "url": cur_url,
                    "origin": _origin_etld1(cur_url),
                    "action_label": f"Upload file ({_clip_words(label, 36)})",
                    "action_kind": "your_turn",
                    "cursor": cursor,
                    "target_rect": rect,
                }

            if _is_sensitive_type_field(info):
                return self._build_reply(
                    tab_id=tab_id,
                    action_label="Sensitive field",
                    action_kind="your_turn",
                    cursor=cursor,
                    target_rect=rect,
                    max_chars=max_chars,
                    your_turn=True,
                    your_turn_reason="Sign-in, verification code, and payment fields stay under your direct control.",
                )

            tag_low = str(info.get("tag") or "").lower()
            role_low = str(info.get("role") or "").lower()
            input_type_low = str(info.get("input_type") or "").lower()
            vis_form_inputs = int(info.get("visible_form_inputs") or 0)
            in_form = bool(info.get("in_form"))
            has_popup_listbox = bool(info.get("has_popup_listbox"))

            # Default press_enter to False; auto-Enter ONLY if press_enter was omitted AND
            # target is type="search" or role="searchbox" inside a single-input search form.
            # NEVER press Enter or auto-submit on <textarea> or multi-field forms (>= 2 visible inputs)
            # unless press_enter: True was explicitly passed.
            if op == "select":
                press_enter = False
            elif explicit_press_enter is None:
                is_search_box = (input_type_low == "search" or role_low == "searchbox")
                press_enter = bool(
                    is_search_box
                    and tag_low != "textarea"
                    and (not in_form or vis_form_inputs <= 1)
                )
            else:
                press_enter = bool(explicit_press_enter)

            # Native <select> support: match <option> by value or visible text (case-insensitive)
            if tag_low == "select":
                self._emit_progress(
                    req,
                    action_label=f"Selecting \"{_clip_words(value, 36)}\" in {_clip_words(label, 28)}",
                    action_kind="type",
                    cursor=cursor,
                    target_rect=rect,
                )
                sel_res = self._eval(
                    f"""(() => {{
  const loc = window.__tacitLastLocated;
  const el = loc && loc.el;
  if (!el || el.tagName.toLowerCase() !== 'select') {{
    return {{ ok: false, error: 'Located element is no longer a select' }};
  }}
  const win = (loc && loc.win) || (el.ownerDocument && el.ownerDocument.defaultView) || window;
  const want = {json.dumps(value.strip().lower())};
  const opts = Array.from(el.options || []).filter(o => !o.disabled);
  let pick = null;
  for (const o of opts) {{
    const ov = String(o.value || '').trim().toLowerCase();
    const ot = String(o.text || o.label || '').trim().toLowerCase();
    if (ov === want || ot === want) {{ pick = o; break; }}
  }}
  if (!pick && want.length > 0) {{
    for (const o of opts) {{
      const ov = String(o.value || '').trim().toLowerCase();
      const ot = String(o.text || o.label || '').trim().toLowerCase();
      if (ot.includes(want) || ov.includes(want)) {{ pick = o; break; }}
    }}
  }}
  if (!pick) {{
    return {{
      ok: false,
      error: 'No matching option found',
      options: opts.slice(0, 20).map(o => ({{ value: o.value, text: (o.text || '').trim() }}))
    }};
  }}
  const selProto = win.HTMLSelectElement && win.HTMLSelectElement.prototype;
  const selDesc = selProto ? Object.getOwnPropertyDescriptor(selProto, 'value') : null;
  if (selDesc && typeof selDesc.set === 'function') {{
    selDesc.set.call(el, pick.value);
  }} else {{
    el.value = pick.value;
  }}
  pick.selected = true;
  el.dispatchEvent(new Event('input', {{ bubbles: true, composed: true }}));
  el.dispatchEvent(new Event('change', {{ bubbles: true, composed: true }}));
  return {{ ok: true, value: el.value, text: (pick.text || '').trim() }};
}})()"""
                ) or {}
                if not sel_res.get("ok"):
                    return {
                        "ok": False,
                        "error": f"No matching option {value!r} for select {_clip_words(label, 32)}",
                        "options": sel_res.get("options") or [],
                    }
                time.sleep(0.08)
                chosen = str(sel_res.get("text") or sel_res.get("value") or value)
                return self._build_reply(
                    tab_id=tab_id,
                    action_label=f"Selected \"{_clip_words(chosen, 36)}\" in {_clip_words(label, 28)}",
                    action_kind="type",
                    cursor=cursor,
                    target_rect=rect,
                    max_chars=max_chars,
                )

            # Custom ARIA combobox / listbox dropdown support (React-Select, Headless UI, MUI, Greenhouse, Lever, Ashby)
            is_custom_combobox = (role_low == "combobox" or has_popup_listbox) and tag_low != "select"
            is_editable_combo = tag_low in ("input", "textarea") or bool(info.get("contenteditable"))
            if is_custom_combobox and (op == "select" or not is_editable_combo or value.strip()):
                self._emit_progress(
                    req,
                    action_label=f"Selecting \"{_clip_words(value, 36)}\" in {_clip_words(label, 28)}",
                    action_kind="type",
                    cursor=cursor,
                    target_rect=rect,
                )
                # Click combobox to open its listbox popup
                self.cdp.call("Input.dispatchMouseEvent", {"type": "mouseMoved", "x": cx, "y": cy})
                self.cdp.call("Input.dispatchMouseEvent", {"type": "mousePressed", "x": cx, "y": cy, "button": "left", "clickCount": 1})
                self.cdp.call("Input.dispatchMouseEvent", {"type": "mouseReleased", "x": cx, "y": cy, "button": "left", "clickCount": 1})
                time.sleep(0.16)

                def _find_combo_option(want_val: str) -> dict[str, Any]:
                    return self._eval(
                        f"""(() => {{
  const want = {json.dumps(want_val.strip().lower())};
  const loc = window.__tacitLastLocated;
  const combo = (loc && loc.el && loc.el.isConnected) ? loc.el : null;
  const isVis = (n) => {{
    try {{
      const w = (n.ownerDocument && n.ownerDocument.defaultView) || window;
      const cs = w.getComputedStyle(n);
      if (!cs || cs.display === 'none' || cs.visibility === 'hidden' || parseFloat(cs.opacity || '1') < 0.08) return false;
      const r = n.getBoundingClientRect();
      return r.width >= 10 && r.height >= 10;
    }} catch (e) {{ return false; }}
  }};
  const optNodes = [];
  const seen = new Set();
  const addFrom = (root) => {{
    if (!root || !root.querySelectorAll) return;
    const list = root.querySelectorAll('[role="option"], [role="menuitemradio"], [role="listbox"] li');
    for (let i = 0; i < list.length; i++) {{
      const o = list[i];
      if (!seen.has(o) && isVis(o) && o.getAttribute('aria-disabled') !== 'true') {{
        seen.add(o);
        optNodes.push(o);
      }}
    }}
  }};
  if (combo) {{
    const ctrlIds = ((combo.getAttribute('aria-controls') || '') + ' ' + (combo.getAttribute('aria-owns') || '')).trim().split(/\\s+/).filter(Boolean);
    const rootNode = (combo.getRootNode && combo.getRootNode()) || document;
    for (const cid of ctrlIds) {{
      const lb = (rootNode.getElementById && rootNode.getElementById(cid)) || document.getElementById(cid);
      if (lb) addFrom(lb);
    }}
  }}
  addFrom(document);
  if (optNodes.length === 0) return {{ found: false, count: 0, options: [] }};
  let best = null;
  let bestScore = 0;
  for (const o of optNodes) {{
    const t = String(o.innerText || o.textContent || o.getAttribute('aria-label') || '').replace(/\\s+/g, ' ').trim();
    const v = String(o.getAttribute('data-value') || o.getAttribute('value') || '').trim();
    const tl = t.toLowerCase();
    const vl = v.toLowerCase();
    let s = 0;
    if (want.length > 0) {{
      if (tl === want || vl === want) s = 100;
      else if (tl.startsWith(want) || vl.startsWith(want)) s = 85;
      else if (tl.includes(want) || vl.includes(want)) s = 70 - Math.min(35, Math.abs(tl.length - want.length));
      else if (want.includes(tl) && tl.length >= 3) s = 45;
    }}
    if (s > bestScore) {{
      bestScore = s;
      best = {{ node: o, text: t || v }};
    }}
  }}
  if (!best) {{
    return {{
      found: false,
      count: optNodes.length,
      options: optNodes.slice(0, 20).map(o => String(o.innerText || o.textContent || '').replace(/\\s+/g, ' ').trim()).filter(Boolean)
    }};
  }}
  try {{ best.node.scrollIntoView({{ block: 'nearest', inline: 'nearest' }}); }} catch (e) {{}}
  const r = best.node.getBoundingClientRect();
  window.__tacitLastComboOption = best.node;
  return {{
    found: true,
    count: optNodes.length,
    text: best.text,
    x: Math.round(r.left + r.width * 0.5),
    y: Math.round(r.top + r.height * 0.5),
    rect: {{ x: Math.max(0, Math.round(r.left)), y: Math.max(0, Math.round(r.top)), w: Math.max(10, Math.round(r.width)), h: Math.max(10, Math.round(r.height)) }}
  }};
}})()"""
                    ) or {}

                combo_match = _find_combo_option(value)
                # If editable combobox (e.g. React-Select / autocomplete) hasn't rendered options yet, type filter text first
                if not combo_match.get("found") and is_editable_combo and value.strip():
                    self._insert_text_paced(value, is_sensitive=False)
                    time.sleep(0.22)
                    combo_match = _find_combo_option(value)

                if combo_match.get("found"):
                    ox = int(combo_match.get("x") or cx)
                    oy = int(combo_match.get("y") or cy)
                    self.cdp.call("Input.dispatchMouseEvent", {"type": "mouseMoved", "x": ox, "y": oy})
                    self.cdp.call("Input.dispatchMouseEvent", {"type": "mousePressed", "x": ox, "y": oy, "button": "left", "clickCount": 1})
                    self.cdp.call("Input.dispatchMouseEvent", {"type": "mouseReleased", "x": ox, "y": oy, "button": "left", "clickCount": 1})
                    time.sleep(0.10)
                    chosen = str(combo_match.get("text") or value)
                    return self._build_reply(
                        tab_id=tab_id,
                        action_label=f"Selected \"{_clip_words(chosen, 36)}\" in {_clip_words(label, 28)}",
                        action_kind="type",
                        cursor={"x": ox, "y": oy},
                        target_rect=combo_match.get("rect") or rect,
                        max_chars=max_chars,
                    )
                if op == "select" or not is_editable_combo:
                    return {
                        "ok": False,
                        "error": f"No matching option {value!r} for combobox {_clip_words(label, 32)}",
                        "options": combo_match.get("options") or [],
                    }

            if op == "select":
                return {
                    "ok": False,
                    "error": f"Target element {_clip_words(label, 32)} is not a <select> or combobox (tag={tag_low}, role={role_low})",
                }

            # Check elementFromPoint occlusion before clicking the input (scroll clear of sticky headers)
            occ = self._eval(OCCLUSION_CHECK_JS) or {}
            if not occ.get("ok"):
                if occ.get("occluded"):
                    occluder = str(occ.get("occluder") or "overlay")
                    return {
                        "ok": False,
                        "occluded": True,
                        "occluder": occluder,
                        "error": f"Blocked by overlay ({occluder}); target input is occluded.",
                    }
                return {"ok": False, "error": str(occ.get("error") or "Input element could not be targeted")}
            cx = int(occ["x"])
            cy = int(occ["y"])
            rect = occ.get("rect") or rect
            cursor = {"x": cx, "y": cy}

            # Capture baseline URL & page signature BEFORE clearing or typing (catches instant-filter SPAs!)
            before_url = str(self._eval("location.href") or "")
            before_sig = self._page_state_sig() if press_enter else {}
            before_sensitive = self._visible_sensitive_fields() if press_enter else []
            before_sens_keys = self._sensitive_field_keys(before_sensitive) if press_enter else set()
            self.cdp.events.clear()
            self._last_http_status = None
            self._last_main_error = None

            self._emit_progress(
                req,
                action_label=f"Typing \"{_clip_words(value, 36)}\" into {_clip_words(label, 28)}",
                action_kind="type",
                cursor=cursor,
                target_rect=rect,
            )
            if self._using_cef_broker and req.get("stream_progress"):
                time.sleep(0.04)

            self.cdp.call("Input.dispatchMouseEvent", {"type": "mouseMoved", "x": cx, "y": cy})
            self.cdp.call("Input.dispatchMouseEvent", {"type": "mousePressed", "x": cx, "y": cy, "button": "left", "clickCount": 1})
            self.cdp.call("Input.dispatchMouseEvent", {"type": "mouseReleased", "x": cx, "y": cy, "button": "left", "clickCount": 1})
            # Focus exact located element (works inside Shadow DOM and same-origin iframes).
            # Skip clearing if already empty; use selectAll + Backspace for contenteditable so rich editors stay intact.
            clear_res = self._eval(
                r"""(() => {
  const loc = window.__tacitLastLocated;
  const el = (loc && loc.el && loc.el.isConnected) ? loc.el : document.activeElement;
  if (!el) return { needBackspace: false };
  const doc = (loc && loc.doc) || el.ownerDocument || document;
  const win = (loc && loc.win) || (doc && doc.defaultView) || window;
  try { el.focus({ preventScroll: true }); } catch (e) { try { el.focus(); } catch (e2) {} }
  const tag = (el.tagName || '').toLowerCase();
  if (el.isContentEditable) {
    const rawTxt = String(el.textContent || '').replace(/\u200b/g, '');
    if (rawTxt.length === 0) {
      return { needBackspace: false, wasEmpty: true };
    }
    let selected = false;
    try {
      selected = Boolean(doc.execCommand && doc.execCommand('selectAll', false, null));
    } catch (e) {}
    if (!selected) {
      try {
        const range = doc.createRange();
        range.selectNodeContents(el);
        const sel = win.getSelection && win.getSelection();
        if (sel) {
          sel.removeAllRanges();
          sel.addRange(range);
        }
      } catch (e) {}
    }
    return { needBackspace: true, wasEmpty: false };
  } else if ('value' in el) {
    const curVal = String(el.value || '');
    if (curVal.length === 0) {
      return { needBackspace: false, wasEmpty: true };
    }
    const proto = tag === 'textarea'
      ? (win.HTMLTextAreaElement && win.HTMLTextAreaElement.prototype)
      : (win.HTMLInputElement && win.HTMLInputElement.prototype);
    const desc = proto ? Object.getOwnPropertyDescriptor(proto, 'value') : null;
    if (desc && typeof desc.set === 'function') {
      desc.set.call(el, '');
    } else {
      el.value = '';
    }
    try {
      el.dispatchEvent(new InputEvent('input', { bubbles: true, composed: true, inputType: 'deleteContentBackward', data: null }));
    } catch (e) {
      el.dispatchEvent(new Event('input', { bubbles: true, composed: true }));
    }
    return { needBackspace: false, wasEmpty: false };
  }
  return { needBackspace: false };
})()"""
            ) or {}
            if clear_res.get("needBackspace"):
                self.cdp.call(
                    "Input.dispatchKeyEvent",
                    {"type": "keyDown", "key": "Backspace", "code": "Backspace", "windowsVirtualKeyCode": 8, "nativeVirtualKeyCode": 8},
                )
                self.cdp.call(
                    "Input.dispatchKeyEvent",
                    {"type": "keyUp", "key": "Backspace", "code": "Backspace", "windowsVirtualKeyCode": 8, "nativeVirtualKeyCode": 8},
                )
            self._insert_text_paced(value, is_sensitive=False)
            # Verify live value; accept auto-formatted masked inputs (phone/date/currency) without clobbering,
            # and only fall back to native prototype setter / execCommand if input was swallowed.
            self._eval(
                f"""(() => {{
  const want = {json.dumps(value)};
  const loc = window.__tacitLastLocated;
  const el = (loc && loc.el && loc.el.isConnected) ? loc.el : document.activeElement;
  if (!el) return {{ ok: false }};
  const doc = (loc && loc.doc) || el.ownerDocument || document;
  const win = (loc && loc.win) || (doc && doc.defaultView) || window;
  const tag = (el.tagName || '').toLowerCase();
  const cur = el.isContentEditable ? String(el.textContent || '') : ('value' in el ? String(el.value || '') : '');
  const skel = (s) => String(s || '').replace(/[^a-z0-9]/gi, '').toLowerCase();
  const wantSkel = skel(want);
  const curSkel = skel(cur);
  const matchesMasked = wantSkel.length > 0 && (curSkel === wantSkel || curSkel.includes(wantSkel));
  if (cur === want || (el.isContentEditable && cur.trim() === want.trim()) || matchesMasked) {{
    return {{ ok: true, fallback: false, matched_masked: cur !== want }};
  }}
  try {{ el.focus({{ preventScroll: true }}); }} catch (e) {{ try {{ el.focus(); }} catch (e2) {{}} }}
  if (el.isContentEditable) {{
    let inserted = false;
    try {{
      doc.execCommand && doc.execCommand('selectAll', false, null);
      inserted = Boolean(doc.execCommand && doc.execCommand('insertText', false, want));
    }} catch (e) {{}}
    if (!inserted && String(el.textContent || '').trim().length === 0) {{
      el.textContent = want;
      try {{
        el.dispatchEvent(new InputEvent('input', {{ bubbles: true, composed: true, inputType: 'insertText', data: want }}));
      }} catch (e) {{
        el.dispatchEvent(new Event('input', {{ bubbles: true, composed: true }}));
      }}
    }}
    return {{ ok: true, fallback: true }};
  }} else if ('value' in el) {{
    const proto = tag === 'textarea'
      ? (win.HTMLTextAreaElement && win.HTMLTextAreaElement.prototype)
      : (win.HTMLInputElement && win.HTMLInputElement.prototype);
    const desc = proto ? Object.getOwnPropertyDescriptor(proto, 'value') : null;
    if (desc && typeof desc.set === 'function') {{
      desc.set.call(el, want);
    }} else {{
      el.value = want;
    }}
  }}
  try {{
    el.dispatchEvent(new InputEvent('input', {{ bubbles: true, composed: true, inputType: 'insertText', data: want }}));
  }} catch (e) {{
    el.dispatchEvent(new Event('input', {{ bubbles: true, composed: true }}));
  }}
  el.dispatchEvent(new Event('change', {{ bubbles: true, composed: true }}));
  return {{ ok: true, fallback: true }};
}})()"""
            )

            your_turn = False
            your_turn_reason = ""
            reply_cursor: dict[str, int] | None = cursor
            reply_rect: dict[str, int] | None = rect
            if press_enter:
                after_type_sig = self._page_state_sig()
                instant_filtered = self._sig_substantially_changed(before_sig, after_type_sig)
                self.cdp.call(
                    "Input.dispatchKeyEvent",
                    {
                        "type": "keyDown",
                        "key": "Enter",
                        "code": "Enter",
                        "text": "\r",
                        "unmodifiedText": "\r",
                        "windowsVirtualKeyCode": 13,
                        "nativeVirtualKeyCode": 13,
                    },
                )
                self.cdp.call(
                    "Input.dispatchKeyEvent",
                    {"type": "keyUp", "key": "Enter", "code": "Enter", "windowsVirtualKeyCode": 13, "nativeVirtualKeyCode": 13},
                )
                # Wait >= 600ms after Enter before checking against post-type sig & triggering form.requestSubmit() fallback
                # (skip submit fallback if instant-filter SPA already substantially updated results during typing).
                cur_sig: dict[str, Any] = after_type_sig
                changed = instant_filtered
                if not changed:
                    enter_deadline = time.monotonic() + 0.65
                    while True:
                        time.sleep(0.10)
                        cur_sig = self._page_state_sig()
                        if (
                            (cur_sig.get("ready") not in ("complete", ""))
                            or self._sig_changed(after_type_sig, cur_sig)
                            or self._sig_substantially_changed(before_sig, cur_sig)
                        ):
                            changed = True
                            break
                        if time.monotonic() >= enter_deadline:
                            break

                sensitive_form_detected = False
                allow_form_submit_fallback = (explicit_press_enter is True) or (
                    tag_low != "textarea" and vis_form_inputs <= 1
                )
                if not changed and allow_form_submit_fallback:
                    # Fallback: submit enclosing <form> via requestSubmit() or click a strict submit/search button
                    sub_res = self._eval(
                        f"""(() => {{
  const EXPLICIT_SUBMIT = {json.dumps(explicit_press_enter is True)};
"""
                        + r"""
  const loc = window.__tacitLastLocated;
  const el = (loc && loc.el && loc.el.isConnected) ? loc.el : document.activeElement;
  if (!el) return { submitted: false };
  const doc = (loc && loc.doc) || el.ownerDocument || document;
  const win = (loc && loc.win) || (doc && doc.defaultView) || window;
  const elTag = (el.tagName || '').toLowerCase();
  if (!EXPLICIT_SUBMIT && elTag === 'textarea') return { submitted: false, reason: 'textarea_no_autosubmit' };
  const SENS_RE = /\b(sign\s*in|log\s*in|login|password|checkout|check\s*out|pay\s*now|purchase|buy\s*now|place\s+order|confirm\s+order|confirm\s+transfer|send\s+money|wire\s+transfer|transfer\s+funds|authorize|submit\s+application|apply\s+now|delete\s+account)\b/i;
  const SKIP_BTN_RE = /\b(clear|reset|close|dismiss|cancel|remove|delete|filter|apply|show|hide|reveal|toggle|eye|visibility|menu|help|info|tooltip)\b/i;
  const SENS_FIELD_RE = /\b(password|passwd|passcode|pin|otp|2fa|totp|mfa|verification[_\s-]?code|security[_\s-]?code|one[_\s-]?time|card[_\s-]?num|credit[_\s-]?card|cvv|cvc|iban|routing)\b/i;
  const EXPLICIT_SEARCH_TEXT_RE = /^\s*(?:search|submit)\s*$/i;
  const EXPLICIT_SEARCH_ATTR_RE = /\bsearch\b/i;
  const isVis = (n) => {
    try {
      const cs = win.getComputedStyle(n);
      if (!cs || cs.display === 'none' || cs.visibility === 'hidden' || parseFloat(cs.opacity || '1') < 0.08) return false;
      const r = n.getBoundingClientRect();
      return r.width >= 12 && r.height >= 12;
    } catch (e) { return false; }
  };
  const btnText = (b) => ((b.innerText || b.value || b.getAttribute('aria-label') || b.getAttribute('title') || '').replace(/\s+/g, ' ').trim());
  const isToggleBtn = (b) => (
    b.hasAttribute('aria-pressed') ||
    b.hasAttribute('aria-expanded') ||
    b.hasAttribute('aria-controls')
  );
  const hasSensitiveField = (root) => {
    try {
      const inputs = Array.from(root.querySelectorAll('input:not([type="hidden"])'));
      return inputs.some(inp => {
        if (!isVis(inp)) return false;
        const t = (inp.getAttribute('type') || inp.type || '').toLowerCase();
        if (t === 'password') return true;
        const ac = (inp.getAttribute('autocomplete') || '').toLowerCase();
        if (/\b(current-password|new-password|one-time-code|cc-number|cc-csc|cc-exp)\b/.test(ac)) return true;
        const meta = ((inp.name || '') + ' ' + (inp.id || '') + ' ' + (inp.getAttribute('placeholder') || '') + ' ' + (inp.getAttribute('aria-label') || '')).trim();
        return SENS_FIELD_RE.test(meta);
      });
    } catch (e) { return false; }
  };
  const dedup = (arr) => {
    const out = [];
    const seen = new Set();
    for (const x of arr) {
      if (x && !x.disabled && !seen.has(x)) { seen.add(x); out.push(x); }
    }
    return out;
  };
  const form = el.form || (el.closest ? el.closest('form') : null);
  if (form) {
    if (!EXPLICIT_SUBMIT) {
      const formFields = Array.from(form.querySelectorAll('input:not([type="hidden"]):not([type="submit"]):not([type="button"]):not([type="reset"]):not([type="image"]), textarea, select')).filter(isVis);
      if (formFields.length >= 2) {
        return { submitted: false, reason: 'multi_field_form' };
      }
    }
    if (hasSensitiveField(form)) {
      return { submitted: false, reason: 'sensitive_form' };
    }
    const rootNode = (form.getRootNode && form.getRootNode()) || doc || document;
    const formId = (form.getAttribute && form.getAttribute('id')) || form.id || '';
    const safeFormId = formId
      ? ((typeof CSS !== 'undefined' && CSS.escape) ? CSS.escape(formId) : formId.replace(/["\\]/g, '\\$&'))
      : '';
    // Tier 1: explicit submit buttons inside <form> OR externally bound via button[form="<form_id>"][type="submit"].
    const extExplicit = (safeFormId && rootNode && rootNode.querySelectorAll)
      ? Array.from(rootNode.querySelectorAll(
          'button[form="' + safeFormId + '"][type="submit"], input[form="' + safeFormId + '"][type="submit"], input[form="' + safeFormId + '"][type="image"]'
        ))
      : [];
    const explicitSubmitBtns = dedup([
      ...Array.from(form.querySelectorAll('button[type="submit"], input[type="submit"], input[type="image"]')),
      ...extExplicit
    ]);
    // Tier 2: generic untyped <button> fallback (ONLY used if no visible explicit submit button exists).
    const extUntyped = (safeFormId && rootNode && rootNode.querySelectorAll)
      ? Array.from(rootNode.querySelectorAll('button[form="' + safeFormId + '"]:not([type])'))
      : [];
    const untypedBtns = dedup([
      ...Array.from(form.querySelectorAll('button:not([type])')),
      ...extUntyped
    ]);
    const allFormBtns = dedup([...explicitSubmitBtns, ...untypedBtns]);
    const sensitiveBtn = allFormBtns.find(b => SENS_RE.test(btnText(b)));
    if (sensitiveBtn) return { submitted: false, reason: 'sensitive_form' };
    const visBtn =
      explicitSubmitBtns.find(b => isVis(b) && !SKIP_BTN_RE.test(btnText(b))) ||
      untypedBtns.find(b => isVis(b) && !isToggleBtn(b) && !SKIP_BTN_RE.test(btnText(b)));
    try {
      if (typeof form.requestSubmit === 'function') {
        if (visBtn) form.requestSubmit(visBtn);
        else form.requestSubmit();
        return { submitted: true, via: 'requestSubmit' };
      }
      if (visBtn) {
        visBtn.click();
        return { submitted: true, via: 'formButton' };
      }
      form.submit();
      return { submitted: true, via: 'formSubmit' };
    } catch (e) {}
  }
  const vw = win.innerWidth || window.innerWidth || 1080;
  let container = (el.closest && el.closest('[role="search"]')) || null;
  if (!container && el.parentElement && el.parentElement.tagName && !/^(body|html|main)$/i.test(el.parentElement.tagName)) {
    const cr = el.parentElement.getBoundingClientRect();
    if (cr.width <= vw * 0.96 && cr.height <= 96) container = el.parentElement;
  }
  if (container) {
    if (hasSensitiveField(container)) {
      return { submitted: false, reason: 'sensitive_form' };
    }
    const explicitCands = dedup(Array.from(container.querySelectorAll('button[type="submit"], input[type="submit"]')))
      .filter(b => b !== el && isVis(b));
    const genericCands = dedup(Array.from(container.querySelectorAll('button, [role="button"]')))
      .filter(b => b !== el && isVis(b) && !explicitCands.includes(b));
    const cands = [...explicitCands, ...genericCands];
    if (cands.some(b => SENS_RE.test(btnText(b)))) {
      return { submitted: false, reason: 'sensitive_form' };
    }
    const pick = cands.find(b => {
      const t = btnText(b);
      if (SENS_RE.test(t) || SKIP_BTN_RE.test(t) || isToggleBtn(b)) return false;
      const bType = (b.getAttribute('type') || '').toLowerCase();
      if (bType === 'submit') return true;
      const ariaTitle = ((b.getAttribute('aria-label') || '') + ' ' + (b.getAttribute('title') || '')).trim();
      return EXPLICIT_SEARCH_TEXT_RE.test(t) || EXPLICIT_SEARCH_ATTR_RE.test(ariaTitle);
    });
    if (pick) {
      try {
        pick.click();
        return { submitted: true, via: 'containerButton' };
      } catch (e) {}
    }
  }
  return { submitted: false };
})()"""
                    ) or {}
                    if sub_res.get("reason") == "sensitive_form":
                        sensitive_form_detected = True
                        your_turn = True
                        your_turn_reason = "Sensitive form detected — take over to review and submit."
                    elif sub_res.get("submitted"):
                        time.sleep(0.22)
                        cur_sig = self._page_state_sig()
                        changed = (
                            (cur_sig.get("ready") not in ("complete", ""))
                            or self._sig_changed(after_type_sig, cur_sig)
                            or self._sig_substantially_changed(before_sig, cur_sig)
                        )

                if not changed and not sensitive_form_detected:
                    # Wait for debounced SPA search triggers (e.g. Livewire/Alpine/Arbeitnow 300-2000ms debounce)
                    debounce_deadline = time.monotonic() + 2.4
                    while time.monotonic() < debounce_deadline:
                        time.sleep(0.12)
                        cur_sig = self._page_state_sig()
                        if (
                            cur_sig.get("ready") not in ("complete", "")
                            or self._sig_changed(after_type_sig, cur_sig)
                            or self._sig_substantially_changed(before_sig, cur_sig)
                        ):
                            changed = True
                            break

                self._wait_ready(settle_s=0.0, max_wait_s=7.0)
                if changed:
                    # Allow SPA debounce / XHR search results to populate and stabilize before snapshotting
                    prev_sig = cur_sig
                    time.sleep(0.45)
                    settle_deadline = time.monotonic() + 1.8
                    while True:
                        s_now = self._page_state_sig()
                        looks_skeleton = (
                            int(before_sig.get("len") or 0) > 2000
                            and int(s_now.get("len") or 0) < int(before_sig.get("len") or 0) * 0.30
                            and int(s_now.get("len") or 0) < 1600
                        )
                        still_changing = (
                            s_now.get("ready") not in ("complete", "")
                            or bool(s_now.get("busy"))
                            or looks_skeleton
                            or self._sig_changed(prev_sig, s_now)
                        )
                        if not still_changing or time.monotonic() >= settle_deadline:
                            break
                        prev_sig = s_now
                        time.sleep(0.25)
                else:
                    time.sleep(0.15)

                self._consume_network_events()
                after_url = str(self._eval("location.href") or "")
                if after_url.lower().startswith("chrome-error://") or after_url.lower().startswith("chrome://"):
                    err_msg = self._last_main_error or "Navigation failed (browser error page)"
                    return {
                        "ok": False,
                        "url": after_url,
                        "error": err_msg,
                        "http_status": self._last_http_status,
                    }
                if after_url and after_url != "about:blank":
                    v_ok, _, v_err = _validate_navigation_url(after_url)
                    if not v_ok:
                        try:
                            self.cdp.call("Page.navigate", {"url": "about:blank"})
                        except Exception:
                            pass
                        return {"ok": False, "url": after_url, "error": v_err}

                # Check live element rect first: on full-page navigation window.__tacitLastLocated is cleared
                # (naturally returns None), while on SPA query/history updates (e.g. Arbeitnow) it keeps the
                # highlight locked onto the still-connected search input.
                fresh_rect = self._located_fresh_rect()
                if fresh_rect:
                    reply_rect = fresh_rect
                    reply_cursor = {
                        "x": int(fresh_rect["x"] + fresh_rect["w"] * 0.5),
                        "y": int(fresh_rect["y"] + fresh_rect["h"] * 0.5),
                    }
                else:
                    reply_cursor = None
                    reply_rect = None

                after_sensitive = self._visible_sensitive_fields()
                after_sens_keys = self._sensitive_field_keys(after_sensitive)
                if bool(after_sens_keys - before_sens_keys) or len(after_sensitive) > len(before_sensitive):
                    your_turn = True
                    your_turn_reason = "Sign-in field appeared — take over to continue."
            else:
                time.sleep(0.08)

            return self._build_reply(
                tab_id=tab_id,
                action_label=f"Typed \"{_clip_words(value, 36)}\" into {_clip_words(label, 28)}",
                action_kind="your_turn" if your_turn else "type",
                cursor=reply_cursor,
                target_rect=reply_rect,
                max_chars=max_chars,
                your_turn=your_turn,
                your_turn_reason=your_turn_reason,
            )

        if op == "scroll":
            direction = str(req.get("direction") or "down").strip().lower()
            amount = max(120, min(1600, int(req.get("amount") or 560)))
            dy = -amount if direction == "up" else amount
            scroll_res = self._eval(
                f"""(() => {{
  const dy = {dy};
  const vw = Math.round(window.innerWidth || 1080);
  const vh = Math.round(window.innerHeight || 820);
  const readY = () => (
    window.scrollY ||
    (document.scrollingElement && document.scrollingElement.scrollTop) ||
    (document.documentElement && document.documentElement.scrollTop) ||
    (document.body && document.body.scrollTop) ||
    0
  );
  const beforeY = readY();
  window.scrollBy({{ top: dy, behavior: 'instant' }});
  const afterY = readY();
  const moved = Math.abs(afterY - beforeY) >= 2;
  if (moved) return {{ moved: true, beforeY, afterY, vw, vh }};

  // window.scrollY did not move: locate the best visible inner scrollable container
  // (e.g. SPA modal/drawer/pane in Notion, LinkedIn, Gmail, Arbeitnow) for mouseWheel dispatch.
  let best = null;
  let bestScore = -1;
  const dialogs = Array.from(document.querySelectorAll('[role="dialog"], [role="alertdialog"], dialog[open]'));
  const scanRoots = dialogs.length > 0 ? [...dialogs, document.body] : [document.body];
  const seen = new Set();
  for (let rIdx = 0; rIdx < scanRoots.length; rIdx++) {{
    const root = scanRoots[rIdx];
    if (!root) continue;
    const inDialog = rIdx < dialogs.length;
    const nodes = [root, ...Array.from(root.querySelectorAll('*'))];
    for (let i = 0; i < nodes.length && i < 1200; i++) {{
      const el = nodes[i];
      if (!el || seen.has(el) || el === document.body || el === document.documentElement) continue;
      seen.add(el);
      if (el.scrollHeight <= el.clientHeight + 8) continue;
      try {{
        const cs = window.getComputedStyle(el);
        if (!cs || cs.display === 'none' || cs.visibility === 'hidden') continue;
        const oy = cs.overflowY || cs.overflow || '';
        if (oy !== 'auto' && oy !== 'scroll' && oy !== 'overlay') continue;
        const rect = el.getBoundingClientRect();
        const x1 = Math.max(0, rect.left);
        const y1 = Math.max(0, rect.top);
        const x2 = Math.min(vw, rect.right);
        const y2 = Math.min(vh, rect.bottom);
        const visW = x2 - x1;
        const visH = y2 - y1;
        if (visW < 100 || visH < 100) continue;
        const score = visW * visH + (inDialog ? 10000000 : 0);
        if (score > bestScore) {{
          bestScore = score;
          best = {{ x: Math.round((x1 + x2) * 0.5), y: Math.round((y1 + y2) * 0.5) }};
        }}
      }} catch (e) {{}}
    }}
    if (inDialog && best) break;
  }}
  return {{
    moved: false,
    beforeY,
    afterY,
    vw,
    vh,
    wheel_x: best ? best.x : Math.round(vw * 0.5),
    wheel_y: best ? best.y : Math.round(vh * 0.5)
  }};
}})()"""
            ) or {}
            if not scroll_res.get("moved"):
                vw = int(scroll_res.get("vw") or 0)
                vh = int(scroll_res.get("vh") or 0)
                if vw <= 0 or vh <= 0:
                    vw, vh = self._live_viewport_dims()
                cx = int(scroll_res.get("wheel_x") or (vw // 2))
                cy = int(scroll_res.get("wheel_y") or (vh // 2))
                if req.get("x") is not None and req.get("y") is not None:
                    try:
                        cx = int(round(float(req["x"])))
                        cy = int(round(float(req["y"])))
                    except (TypeError, ValueError):
                        pass
                elif isinstance(req.get("target_rect"), dict):
                    tr = req["target_rect"]
                    try:
                        cx = int(round(float(tr.get("x", 0)) + float(tr.get("w", 0)) * 0.5))
                        cy = int(round(float(tr.get("y", 0)) + float(tr.get("h", 0)) * 0.5))
                    except (TypeError, ValueError):
                        pass
                cx = max(1, min(vw - 1, cx))
                cy = max(1, min(vh - 1, cy))
                self.cdp.call(
                    "Input.dispatchMouseEvent",
                    {"type": "mouseWheel", "x": cx, "y": cy, "deltaX": 0, "deltaY": dy},
                )
                time.sleep(0.08)
            else:
                time.sleep(0.06)
            return self._build_reply(
                tab_id=tab_id,
                action_label=f"Scrolled {'up' if dy < 0 else 'down'}",
                action_kind="scroll",
                cursor=None,
                target_rect=None,
                max_chars=max_chars,
            )

        if op == "back":
            self.cdp.events.clear()
            self._last_http_status = None
            self._last_main_error = None
            hist_len = int(self._eval("history.length") or 0)
            if hist_len <= 1 and self._tab_back_stack:
                prev_url = self._tab_back_stack.pop()
                ok, norm_prev, _ = _validate_navigation_url(prev_url)
                if ok:
                    self.cdp.call("Page.navigate", {"url": norm_prev})
            else:
                self._eval("history.back()")
            time.sleep(0.16)
            self._wait_ready(settle_s=0.22, max_wait_s=6.0)
            self._consume_network_events()
            return self._build_reply(
                tab_id=tab_id,
                action_label="Went back",
                action_kind="back",
                cursor=None,
                target_rect=None,
                max_chars=max_chars,
            )

        if op == "user_input":
            kind = str(req.get("kind") or "").strip().lower()
            if kind not in ("click", "type", "key", "scroll", "back", "forward", "navigate"):
                return {
                    "ok": False,
                    "error": "user_input kind must be click, type, key, scroll, back, forward, or navigate",
                }

            if self._using_cef_broker and isinstance(self.cdp, CefBrokerCdpClient):
                st = self.cdp.get_tab_state(tab_id)
                if st.get("ok") and st.get("agent_detached"):
                    return self._your_turn_wait_reply(tab_id, "Your turn is active on live CEF surface.")

            before_url = str(self._eval("location.href") or "")
            before_targets = self._list_page_target_ids() if kind == "click" else set()
            live_vw, live_vh = self._live_viewport_dims()

            if kind == "scroll":
                try:
                    raw_x = float(req.get("x") or live_vw * 0.5)
                    raw_y = float(req.get("y") or live_vh * 0.5)
                    dx = max(-2400.0, min(2400.0, float(req.get("dx") or 0)))
                    dy = max(-2400.0, min(2400.0, float(req.get("dy") or 240)))
                except (TypeError, ValueError):
                    return {"ok": False, "error": "user_input scroll requires numeric coordinates/deltas"}
                cx = max(0, min(live_vw - 1, int(round(raw_x))))
                cy = max(0, min(live_vh - 1, int(round(raw_y))))
                self.cdp.call(
                    "Input.dispatchMouseEvent",
                    {"type": "mouseWheel", "x": cx, "y": cy, "deltaX": dx, "deltaY": dy},
                )
                time.sleep(0.05)

            elif kind == "click":
                try:
                    raw_x = float(req.get("x") or 0)
                    raw_y = float(req.get("y") or 0)
                except (TypeError, ValueError):
                    return {"ok": False, "error": "user_input click requires numeric x and y"}
                # Optional caller viewport scaling (e.g. if caller passes logical 1280x800 coords)
                src_vw = req.get("viewport_w")
                src_vh = req.get("viewport_h")
                if src_vw and src_vh:
                    try:
                        sw, sh = float(src_vw), float(src_vh)
                        if sw > 0 and sh > 0:
                            raw_x = raw_x * (live_vw / sw)
                            raw_y = raw_y * (live_vh / sh)
                    except (TypeError, ValueError):
                        pass
                cx = max(0, min(live_vw - 1, int(round(raw_x))))
                cy = max(0, min(live_vh - 1, int(round(raw_y))))
                self.cdp.call("Input.dispatchMouseEvent", {"type": "mouseMoved", "x": cx, "y": cy})
                self.cdp.call(
                    "Input.dispatchMouseEvent",
                    {"type": "mousePressed", "x": cx, "y": cy, "button": "left", "clickCount": 1},
                )
                self.cdp.call(
                    "Input.dispatchMouseEvent",
                    {"type": "mouseReleased", "x": cx, "y": cy, "button": "left", "clickCount": 1},
                )
                time.sleep(0.10)
                switched_tab, tab_err = self._check_and_attach_new_target(before_targets, before_url)
                if tab_err:
                    return {"ok": False, "error": tab_err}
                if switched_tab:
                    self._wait_ready(settle_s=0.18, max_wait_s=5.0)
                else:
                    try:
                        if self._eval("document.readyState") != "complete":
                            self._wait_ready(settle_s=0.14, max_wait_s=4.0)
                    except Exception:
                        pass

            elif kind == "type":
                # Optional click coordinates to focus before inserting text
                if req.get("x") is not None and req.get("y") is not None:
                    try:
                        cx = max(0, min(live_vw - 1, int(round(float(req["x"])))))
                        cy = max(0, min(live_vh - 1, int(round(float(req["y"])))))
                        self.cdp.call("Input.dispatchMouseEvent", {"type": "mouseMoved", "x": cx, "y": cy})
                        self.cdp.call(
                            "Input.dispatchMouseEvent",
                            {"type": "mousePressed", "x": cx, "y": cy, "button": "left", "clickCount": 1},
                        )
                        self.cdp.call(
                            "Input.dispatchMouseEvent",
                            {"type": "mouseReleased", "x": cx, "y": cy, "button": "left", "clickCount": 1},
                        )
                    except (TypeError, ValueError):
                        pass
                # STRICT PRIVACY: NEVER log, record, or echo `user_text`!
                user_text = str(req.get("text") or "")
                if user_text:
                    self.cdp.call("Input.insertText", {"text": user_text})
                time.sleep(0.05)

            elif kind == "key":
                raw_key = str(req.get("key") or "")
                key_map = {
                    "enter": ("Enter", "Enter", 13),
                    "return": ("Enter", "Enter", 13),
                    "backspace": ("Backspace", "Backspace", 8),
                    "tab": ("Tab", "Tab", 9),
                    "escape": ("Escape", "Escape", 27),
                    "esc": ("Escape", "Escape", 27),
                    "delete": ("Delete", "Delete", 46),
                    "arrowleft": ("ArrowLeft", "ArrowLeft", 37),
                    "left": ("ArrowLeft", "ArrowLeft", 37),
                    "arrowup": ("ArrowUp", "ArrowUp", 38),
                    "up": ("ArrowUp", "ArrowUp", 38),
                    "arrowright": ("ArrowRight", "ArrowRight", 39),
                    "right": ("ArrowRight", "ArrowRight", 39),
                    "arrowdown": ("ArrowDown", "ArrowDown", 40),
                    "down": ("ArrowDown", "ArrowDown", 40),
                    "home": ("Home", "Home", 36),
                    "end": ("End", "End", 35),
                    "pageup": ("PageUp", "PageUp", 33),
                    "pagedown": ("PageDown", "PageDown", 34),
                    "space": (" ", "Space", 32),
                }
                mapped = key_map.get(raw_key.strip().lower())
                if mapped is not None:
                    k_name, k_code, k_vk = mapped
                    down_params: dict[str, Any] = {
                        "type": "keyDown",
                        "key": k_name,
                        "code": k_code,
                        "windowsVirtualKeyCode": k_vk,
                        "nativeVirtualKeyCode": k_vk,
                    }
                    if k_name == " ":
                        down_params["text"] = " "
                    elif k_name == "Enter":
                        down_params["text"] = "\r"
                        down_params["unmodifiedText"] = "\r"
                    self.cdp.call("Input.dispatchKeyEvent", down_params)
                    self.cdp.call(
                        "Input.dispatchKeyEvent",
                        {
                            "type": "keyUp",
                            "key": k_name,
                            "code": k_code,
                            "windowsVirtualKeyCode": k_vk,
                            "nativeVirtualKeyCode": k_vk,
                        },
                    )
                    if k_name == "Enter":
                        time.sleep(0.16)
                        try:
                            if self._eval("document.readyState") != "complete":
                                self._wait_ready(settle_s=0.18, max_wait_s=5.0)
                        except Exception:
                            pass
                    else:
                        time.sleep(0.05)
                elif len(raw_key) == 1:
                    self.cdp.call("Input.insertText", {"text": raw_key})
                    time.sleep(0.05)
                else:
                    return {"ok": False, "error": "Unsupported key for user_input"}

            elif kind == "back":
                self._eval("history.back()")
                time.sleep(0.16)
                try:
                    self._wait_ready(settle_s=0.18, max_wait_s=5.0)
                except Exception:
                    pass

            elif kind == "forward":
                self._eval("history.forward()")
                time.sleep(0.16)
                try:
                    self._wait_ready(settle_s=0.18, max_wait_s=5.0)
                except Exception:
                    pass

            elif kind == "navigate":
                raw_url = str(req.get("url") or "").strip()
                ok_url, norm_url, url_err = _validate_navigation_url(raw_url)
                if not ok_url:
                    return {"ok": False, "error": url_err}
                self.cdp.call("Page.navigate", {"url": norm_url})
                time.sleep(0.16)
                try:
                    self._wait_ready(settle_s=0.22, max_wait_s=8.0)
                except Exception:
                    pass

            # Capture a fresh local preview PNG only in standalone Chromium fallback mode.
            # On live CEF broker (especially during Your Turn when m_agentDetached is true),
            # never call Page.captureScreenshot over CDP — return an honest state directly.
            if self._using_cef_broker and isinstance(self.cdp, CefBrokerCdpClient):
                st = self.cdp.get_tab_state(tab_id)
                if st.get("ok") and st.get("agent_detached"):
                    return self._your_turn_wait_reply(tab_id, "Your turn is active on live CEF surface.")
                self.frame_rev += 1
                shot_path, rev = "", self.frame_rev
                cur_url = str(st.get("url") or "") if st.get("ok") else ""
                cur_title = ""
                try:
                    cur_url = str(self._eval("location.href") or cur_url)
                    cur_title = str(self._eval("document.title") or "").strip()
                except Exception as exc:
                    if self._is_your_turn_error(exc):
                        return self._your_turn_wait_reply(tab_id, str(exc))
                vw, vh = self._live_viewport_dims()
                return {
                    "ok": True,
                    "engine": "cef_broker",
                    "frame_path": shot_path,
                    "screenshot_path": shot_path,
                    "frame_rev": rev,
                    "viewport_w": vw,
                    "viewport_h": vh,
                    "url": cur_url,
                    "origin": _origin_etld1(cur_url),
                    "title": cur_title,
                }

            shot_path, rev = self._capture_png(tab_id)
            cur_url = ""
            cur_title = ""
            try:
                cur_url = str(self._eval("location.href") or "")
                cur_title = str(self._eval("document.title") or "").strip()
            except Exception:
                pass
            vw, vh = self._live_viewport_dims()
            return {
                "ok": True,
                "frame_path": shot_path,
                "screenshot_path": shot_path,
                "frame_rev": rev,
                "viewport_w": vw,
                "viewport_h": vh,
                "url": cur_url,
                "origin": _origin_etld1(cur_url),
                "title": cur_title,
            }

        if op == "reload":
            self.cdp.events.clear()
            self._last_http_status = None
            self._last_main_error = None
            self.cdp.call("Page.reload", {"ignoreCache": bool(req.get("ignore_cache", False))})
            time.sleep(0.16)
            self._wait_ready(settle_s=0.22, max_wait_s=8.0)
            self._consume_network_events()
            return self._build_reply(
                tab_id=tab_id,
                action_label="Reloaded page",
                action_kind="reload",
                cursor=None,
                target_rect=None,
                max_chars=max_chars,
            )

        return {"ok": False, "error": f"Unknown browser op: {op}"}


def _should_reset_session(ex: Exception, session: BrowserSession | None) -> bool:
    """Only tear down/recreate BrowserSession on transport/socket/process death,
    NEVER on transient page/JS/CDP evaluation errors."""
    if session is None:
        return False
    if isinstance(ex, CdpTransportError):
        return True
    if isinstance(ex, CefBrokerCdpError):
        return bool(ex.transport)
    # Note: TimeoutError is a subclass of OSError in Python 3; check it explicitly
    # and probe broker/process liveness before resetting.
    if isinstance(ex, TimeoutError):
        if session._using_cef_broker and isinstance(session.cdp, CefBrokerCdpClient):
            return not session.cdp.is_broker_alive()
        return session.proc is None or session.proc.poll() is not None
    if isinstance(ex, (BrokenPipeError, ConnectionError, EOFError, OSError)):
        return True
    if not session._using_cef_broker and (session.proc is None or session.proc.poll() is not None):
        return True
    msg = str(ex).lower()
    if any(
        tok in msg
        for tok in (
            "socket closed",
            "websocket closed",
            "handshake closed",
            "broken pipe",
            "connection reset",
            "live cef devtools backend is not active",
        )
    ):
        return True
    return False


def main() -> int:
    session: BrowserSession | None = None
    closing = False

    def _cleanup() -> None:
        nonlocal session, closing
        if closing:
            return
        closing = True
        if session is not None:
            try:
                session.close()
            except Exception:
                pass
            session = None

    def _on_signal(signum: int, _frame: Any) -> None:
        _cleanup()
        raise SystemExit(128 + signum)

    signal.signal(signal.SIGTERM, _on_signal)
    signal.signal(signal.SIGINT, _on_signal)
    atexit.register(_cleanup)

    try:
        for line in sys.stdin:
            raw = line.strip()
            if not raw:
                continue
            try:
                req = json.loads(raw)
            except Exception as ex:
                sys.stdout.write(json.dumps({"ok": False, "error": f"bad json: {ex}"}) + "\n")
                sys.stdout.flush()
                continue
            if req.get("op") == "quit":
                sys.stdout.write(json.dumps({"ok": True}) + "\n")
                sys.stdout.flush()
                break
            try:
                if session is None:
                    session = BrowserSession()
                resp = session.handle(req)
            except Exception as ex:
                # Only reset BrowserSession on real transport/socket/process death,
                # preserving open tabs/cookies/state across transient page or JS errors.
                if _should_reset_session(ex, session):
                    try:
                        assert session is not None
                        session.close()
                    except Exception:
                        pass
                    session = None
                err_msg = "user_input dispatch failed" if str(req.get("op") or "").strip().lower() == "user_input" else str(ex)
                resp = {"ok": False, "error": err_msg}
            sys.stdout.write(json.dumps(resp) + "\n")
            sys.stdout.flush()
    finally:
        _cleanup()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

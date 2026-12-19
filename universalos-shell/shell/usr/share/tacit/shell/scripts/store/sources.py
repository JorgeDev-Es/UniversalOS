#!/usr/bin/env python3
"""Multi-source backend resolution for Tacit Apps (stored.py / bundle.py).

Strict source priority order (Tacit is always the single front):
  1. arch_bundle    - Arch signed packages in a Tacit sandboxed bundle (primary, fast, native)
  2. maker_recipe   - Pinned maker package (.deb / .tar.* / .AppImage) with SHA-256 verification
  3. thyris_webapp  - Dedicated Thyris app window for everyday web apps (works on x86 and ARM)
  4. flathub        - Opt-in last resort only, clearly marked "From Flathub" (never silent, never Shelly)
"""
import contextlib
import glob
import hashlib
import json
import os
import re
import shlex
import shutil
import stat
import struct
import subprocess
import tarfile
import time
import urllib.parse

HOME = os.path.expanduser("~")
WEBAPPS_DIR = os.path.join(HOME, ".local/share/tacit/webapps")
APPS_DIR = os.path.join(HOME, ".local/share/applications")
STATE_DIR = os.path.join(HOME, ".local/state/tacit")
FLATHUB_OPTIN = os.path.join(STATE_DIR, "flathub-enabled")
FLATHUB_GOT = os.path.join(STATE_DIR, "store-flathub")
RECIPES_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "recipes.json")

SOURCE_ORDER = ("arch_bundle", "maker_recipe", "thyris_webapp", "flathub")

SOURCE_LABELS = {
    "arch_bundle": "Tacit bundle",
    "maker_recipe": "Maker package",
    "thyris_webapp": "Web app",
    "flathub": "From Flathub",
    "system": "System app",
}

# Everyday web apps launched cleanly in dedicated Thyris app windows (day-1 support on x86 and ARM).
THYRIS_WEBAPPS = {
    "spotify": {
        "name": "Spotify",
        "line": "Stream music, playlists and podcasts.",
        "like": "Music streaming",
        "developer": "Spotify",
        "url": "https://open.spotify.com",
        "homepage": "https://open.spotify.com",
        "flathub_id": "com.spotify.Client",
        "native_x86_only": True,
        "glyph": "music_note",
        "categories": ["Audio", "Music", "AudioVideo"],
        "keywords": ["spotify", "music", "songs", "playlists", "podcasts", "stream", "listen"],
        "free": False,
    },
    "discord": {
        "name": "Discord",
        "line": "Voice, video and text chat with friends and communities.",
        "like": "Voice and chat",
        "developer": "Discord",
        "url": "https://discord.com/app",
        "homepage": "https://discord.com",
        "flathub_id": "com.discordapp.Discord",
        "native_x86_only": True,
        "glyph": "forum",
        "categories": ["Chat", "InstantMessaging", "Network"],
        "keywords": ["discord", "chat", "voice", "call", "video", "gaming", "communities"],
        "free": False,
    },
    "zoom": {
        "name": "Zoom",
        "line": "Video meetings and screen sharing.",
        "like": "Video meetings",
        "developer": "Zoom",
        "url": "https://app.zoom.us/wc",
        "homepage": "https://zoom.us",
        "flathub_id": "us.zoom.Zoom",
        "native_x86_only": True,
        "glyph": "videocam",
        "categories": ["VideoConference", "Telephony", "Network"],
        "keywords": ["zoom", "video", "meeting", "meetings", "call", "calls", "conference"],
        "free": False,
    },
    "slack": {
        "name": "Slack",
        "line": "Team channels, messages and quick huddles.",
        "like": "Team chat",
        "developer": "Slack",
        "url": "https://app.slack.com/client",
        "homepage": "https://slack.com",
        "flathub_id": "com.slack.Slack",
        "native_x86_only": True,
        "glyph": "tag",
        "categories": ["Chat", "InstantMessaging", "Office"],
        "keywords": ["slack", "team", "chat", "work", "channels", "messages"],
        "free": False,
    },
    "teams": {
        "name": "Microsoft Teams",
        "line": "Work meetings, chats and shared channels.",
        "like": "Work meetings",
        "developer": "Microsoft",
        "url": "https://teams.microsoft.com",
        "homepage": "https://www.microsoft.com/microsoft-teams",
        "flathub_id": "com.github.IsmaelMartinez.teams_for_linux",
        "icon_url": "https://www.google.com/s2/favicons?domain=teams.microsoft.com&sz=128",
        "glyph": "groups",
        "categories": ["VideoConference", "Chat", "Office"],
        "keywords": ["teams", "microsoft", "meeting", "meetings", "work", "video", "call"],
        "free": False,
    },
    "whatsapp": {
        "name": "WhatsApp",
        "line": "Messages and calls linked to your phone.",
        "like": "Messages",
        "developer": "WhatsApp",
        "url": "https://web.whatsapp.com",
        "homepage": "https://www.whatsapp.com",
        "flathub_id": "com.rtosta.zapzap",
        "icon_url": "https://static.whatsapp.net/rsrc.php/y1/r/FJbTMJqMap7.svg",
        "glyph": "chat",
        "categories": ["Chat", "InstantMessaging"],
        "keywords": ["whatsapp", "chat", "message", "messages", "phone", "family", "call"],
        "free": False,
    },
    "notion": {
        "name": "Notion",
        "line": "Notes, docs, lists and project pages in one place.",
        "like": "Notes and docs",
        "developer": "Notion",
        "url": "https://www.notion.so",
        "homepage": "https://www.notion.so",
        "icon_url": "https://www.notion.so/front-static/logo-ios.png",
        "shots": [
            {"url": "https://www.notion.com/front-static/meta/homepage-dollywood.jpg", "caption": "Notion workspace"},
        ],
        "arch_conflict": True,  # Arch extra/notion is the unrelated Ion3 tiling window manager
        "glyph": "description",
        "categories": ["Office", "WordProcessor", "TextEditor"],
        "keywords": ["notion", "notes", "wiki", "docs", "documents", "write", "tasks"],
        "free": False,
    },
    "google-docs": {
        "name": "Google Docs",
        "line": "Write and share documents online.",
        "like": "Like Word",
        "developer": "Google",
        "url": "https://docs.google.com",
        "homepage": "https://docs.google.com",
        "icon_url": "https://www.gstatic.com/images/branding/product/2x/docs_2020q4_48dp.png",
        "shots": [
            {"url": "https://lh3.googleusercontent.com/IiFEbz_dcLIKBLVIMfIhq2KOiT0C98fB7hCBEwf7BOHjWJ3Gin_FEqbQngrLIc1hvSYn25R6V3iQYKLqb3XijtVzVvQk1FuF_Aaw=w1200-e365", "caption": "Google Docs"},
        ],
        "glyph": "article",
        "categories": ["Office", "WordProcessor"],
        "keywords": ["google", "docs", "document", "documents", "write", "word", "letter"],
        "free": False,
    },
    "google-drive": {
        "name": "Google Drive",
        "line": "Your files, folders and shared drives online.",
        "like": "Cloud drive",
        "developer": "Google",
        "url": "https://drive.google.com",
        "homepage": "https://drive.google.com",
        "icon_url": "https://www.gstatic.com/images/branding/product/2x/drive_2020q4_48dp.png",
        "shots": [
            {"url": "https://lh3.googleusercontent.com/_HSqqBvJJpopAd2znZ8-VHWZ2-470iy7MSjVhdcJfXMF3-caNsWDwJrHQkBxbdGVg_tfsiAWOTpIzVJjARBVeHSlwXWxhQPULyP4=w1200-e365", "caption": "Google Drive"},
        ],
        "glyph": "cloud",
        "categories": ["Office", "Network"],
        "keywords": ["google", "drive", "cloud", "files", "storage", "backup", "sheets"],
        "free": False,
    },
}

# Last-resort Flathub catalog entries for apps unavailable via Arch bundles, maker recipes, or Thyris web apps.
FLATHUB_FALLBACKS = {
    "com.valvesoftware.Steam": {
        "pkg": "steam-flathub",
        "app_id": "com.valvesoftware.Steam",
        "name": "Steam",
        "line": "Play and manage your PC game library.",
        "like": "PC games",
        "developer": "Valve",
        "homepage": "https://store.steampowered.com",
        "categories": ["Game"],
        "keywords": ["steam", "game", "games", "gaming", "play", "valve"],
        "free": False,
        "arches": ["x86_64"],
    },
    "com.stremio.Stremio": {
        "pkg": "stremio",
        "app_id": "com.stremio.Stremio",
        "name": "Stremio",
        "line": "Organise and watch films and series in one place.",
        "like": "Media centre",
        "developer": "Stremio",
        "homepage": "https://www.stremio.com",
        "categories": ["Video", "AudioVideo"],
        "keywords": ["stremio", "video", "movies", "films", "watch", "stream"],
        "free": True,
        "arches": ["x86_64"],
    },
    "md.obsidian.Obsidian": {
        "pkg": "obsidian-flathub",
        "app_id": "md.obsidian.Obsidian",
        "name": "Obsidian",
        "line": "Notes that link to each other, saved as plain files.",
        "like": "Linked notes",
        "developer": "Obsidian",
        "homepage": "https://obsidian.md",
        "categories": ["Office", "TextEditor"],
        "keywords": ["obsidian", "notes", "markdown", "write"],
        "free": False,
        "arches": ["x86_64", "aarch64"],
    },
    "com.spotify.Client": {
        "pkg": "spotify-flathub",
        "app_id": "com.spotify.Client",
        "name": "Spotify (Desktop)",
        "line": "Official Spotify desktop app for x86_64 PCs.",
        "like": "Music streaming",
        "developer": "Spotify",
        "homepage": "https://open.spotify.com",
        "categories": ["Audio", "Music", "AudioVideo"],
        "keywords": ["spotify", "music", "desktop", "native", "songs", "podcasts"],
        "free": False,
        "arches": ["x86_64"],
    },
    "com.discordapp.Discord": {
        "pkg": "discord-flathub",
        "app_id": "com.discordapp.Discord",
        "name": "Discord (Desktop)",
        "line": "Official Discord desktop app for x86_64 PCs.",
        "like": "Voice and chat",
        "developer": "Discord",
        "homepage": "https://discord.com",
        "categories": ["Chat", "InstantMessaging", "Network"],
        "keywords": ["discord", "chat", "voice", "desktop", "native", "gaming"],
        "free": False,
        "arches": ["x86_64"],
    },
    "com.slack.Slack": {
        "pkg": "slack-flathub",
        "app_id": "com.slack.Slack",
        "name": "Slack (Desktop)",
        "line": "Official Slack desktop app for x86_64 PCs.",
        "like": "Team chat",
        "developer": "Slack",
        "homepage": "https://slack.com",
        "categories": ["Chat", "InstantMessaging", "Office"],
        "keywords": ["slack", "team", "chat", "desktop", "native", "work"],
        "free": False,
        "arches": ["x86_64"],
    },
    "us.zoom.Zoom": {
        "pkg": "zoom-flathub",
        "app_id": "us.zoom.Zoom",
        "name": "Zoom (Desktop)",
        "line": "Official Zoom desktop app for x86_64 PCs.",
        "like": "Video meetings",
        "developer": "Zoom",
        "homepage": "https://zoom.us",
        "categories": ["VideoConference", "Telephony", "Network"],
        "keywords": ["zoom", "video", "meeting", "desktop", "native", "call"],
        "free": False,
        "arches": ["x86_64"],
    },
}

SHA256_RE = re.compile(r"^[0-9a-fA-F]{64}$")
SAFE_ID_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,120}$")


def current_arch():
    return os.uname().machine


def write_json_atomic(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = f"{path}.{os.getpid()}.tmp"
    try:
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(data, f, indent=1)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, path)
    except BaseException:
        with contextlib.suppress(OSError):
            os.unlink(tmp)
        raise


def load_maker_recipes(path=None):
    """Loads verified pinned maker-package recipes from scripts/store/recipes.json."""
    target = path or os.environ.get("TACIT_STORE_RECIPES") or RECIPES_FILE
    try:
        with open(target, encoding="utf-8") as f:
            raw = json.load(f)
        recipes = raw.get("recipes", {}) if isinstance(raw, dict) else {}
        return recipes if isinstance(recipes, dict) else {}
    except (OSError, ValueError):
        return {}


def verify_recipe(recipe, arch=None):
    """Validates a maker-package recipe strictly before allowing fetch/unpack.
    Refuses floating 'latest' versions, non-HTTPS URLs, or missing/invalid SHA-256."""
    arch = arch or current_arch()
    if not isinstance(recipe, dict):
        return None, "invalid recipe"
    pkg_for_arch = recipe.get("arches", {}).get(arch)
    if not isinstance(pkg_for_arch, dict):
        return None, "arch"
    version = str(pkg_for_arch.get("version") or recipe.get("version") or "").strip()
    if not version or version.lower() in ("latest", "edge", "nightly", "rolling", "auto"):
        return None, "unpinned version"
    url = str(pkg_for_arch.get("url") or "").strip()
    parsed = urllib.parse.urlparse(url)
    if parsed.scheme != "https" or not parsed.netloc:
        return None, "recipe url must use https"
    sha256 = str(pkg_for_arch.get("sha256") or "").strip().lower()
    if not SHA256_RE.match(sha256):
        return None, "recipe missing valid sha256"
    kind = str(pkg_for_arch.get("kind") or "").strip().lower()
    if kind not in ("deb", "tar", "appimage"):
        return None, f"unsupported recipe kind: {kind}"
    merged = dict(recipe)
    merged.update(pkg_for_arch)
    merged["version"] = version
    merged["sha256"] = sha256
    merged["kind"] = kind
    merged["url"] = url
    return merged, ""


def maker_recipe_for(pkg, arch=None, recipes=None):
    all_recipes = recipes if recipes is not None else load_maker_recipes()
    raw = all_recipes.get(pkg)
    if not raw:
        return None
    verified, _ = verify_recipe(raw, arch=arch)
    return verified


def resolve_source(pkg, arch_avail, arch=None, recipes=None, webapps=None, flathubs=None):
    """Resolves the winning source for `pkg` using Tacit's strict priority order:
    1. arch_bundle -> 2. maker_recipe -> 3. thyris_webapp -> 4. flathub -> None.
    """
    arch = arch or current_arch()
    wmap = webapps if webapps is not None else THYRIS_WEBAPPS
    if pkg in arch_avail and not wmap.get(pkg, {}).get("arch_conflict"):
        return "arch_bundle"
    if maker_recipe_for(pkg, arch=arch, recipes=recipes) is not None:
        return "maker_recipe"
    if pkg in wmap:
        return "thyris_webapp"
    fmap = flathubs if flathubs is not None else flathub_by_pkg()
    fb = fmap.get(pkg)
    if fb and (not fb.get("arches") or arch in fb["arches"]):
        return "flathub"
    return None


def flathub_by_pkg():
    out = {}
    for app_id, entry in FLATHUB_FALLBACKS.items():
        e = dict(entry, app_id=app_id)
        out[e["pkg"]] = e
    return out


# ---- Thyris web-app install / list / remove -------------------------------------------------------------------

def thyris_launcher():
    """Finds the Thyris browser executable without hardcoding personal paths."""
    dirs = []
    tacit_bin = os.environ.get("TACIT_BIN")
    if tacit_bin:
        dirs.append(tacit_bin)
    dirs.append(os.path.join(HOME, ".local", "bin"))
    for d in dirs:
        for name in ("thyris", "opsis-new-engine"):
            cand = os.path.join(d, name)
            if os.path.isfile(cand) and os.access(cand, os.X_OK):
                return cand
    for name in ("thyris", "opsis-new-engine"):
        found = shutil.which(name)
        if found:
            return found
    return "thyris"


def webapp_desktop_id(pkg):
    return f"tacit-webapp-{pkg}"


def installed_webapps():
    out = {}
    for p in glob.glob(os.path.join(WEBAPPS_DIR, "*.json")):
        try:
            with open(p, encoding="utf-8") as f:
                data = json.load(f)
            pkg = data.get("pkg")
            if pkg and SAFE_ID_RE.match(pkg):
                out[pkg] = data
        except (OSError, ValueError):
            continue
    return out


def _is_within(path, parent_dir):
    """Returns True only if both abspath and realpath of `path` stay strictly inside `parent_dir`."""
    p_abs = os.path.abspath(parent_dir)
    t_abs = os.path.abspath(path)
    if t_abs != p_abs and not t_abs.startswith(p_abs + os.sep):
        return False
    p_real = os.path.realpath(p_abs)
    t_real = os.path.realpath(t_abs)
    return t_real == p_real or t_real.startswith(p_real + os.sep)


def _safe_desktop_value(value, field_name):
    s = str(value or "")
    if "\n" in s or "\r" in s or "\x00" in s:
        raise ValueError(f"invalid control character in desktop {field_name}")
    return s


def refresh_desktop_db(apps_dir=APPS_DIR):
    """Runs update-desktop-database when present; never fails if desktop-file-utils is absent."""
    if shutil.which("update-desktop-database"):
        with contextlib.suppress(OSError, subprocess.TimeoutExpired):
            subprocess.run(["update-desktop-database", apps_dir], capture_output=True, timeout=30)


def install_webapp(pkg, entry=None, icon_path=None):
    """Installs a Thyris web-app launcher entry and metadata atomically."""
    if not isinstance(pkg, str) or not SAFE_ID_RE.match(pkg):
        return {"result": "failed", "detail": "invalid app id"}
    spec = entry or THYRIS_WEBAPPS.get(pkg)
    if not spec:
        return {"result": "unavailable"}
    try:
        url = _safe_desktop_value(str(spec.get("url") or "").strip(), "url")
        name = _safe_desktop_value(spec["name"], "name")
        line = _safe_desktop_value(spec.get("line", ""), "comment")
        raw_icon = icon_path if (icon_path and os.path.isfile(icon_path)) else (spec.get("icon") or "web-browser")
        icon = _safe_desktop_value(raw_icon, "icon")
        cats_list = [_safe_desktop_value(c, "category") for c in spec.get("categories", ["Network"])]
    except (KeyError, ValueError) as e:
        return {"result": "failed", "detail": str(e)}
    parsed = urllib.parse.urlparse(url)
    if parsed.scheme != "https" or not parsed.netloc:
        return {"result": "failed", "detail": "web app url must use https"}
    desktop_id = webapp_desktop_id(pkg)
    desktop_path = os.path.join(APPS_DIR, f"{desktop_id}.desktop")
    meta_path = os.path.join(WEBAPPS_DIR, f"{pkg}.json")
    if not _is_within(desktop_path, APPS_DIR) or not _is_within(meta_path, WEBAPPS_DIR):
        return {"result": "failed", "detail": "unsafe destination path"}
    browser = thyris_launcher()
    cats = ";".join(cats_list) + ";"
    desktop_body = "\n".join([
        "[Desktop Entry]",
        "Type=Application",
        "Version=1.0",
        f"Name={name}",
        f"Comment={line}",
        f"Exec={shlex.quote(browser)} --app={shlex.quote(url)} --app-id={shlex.quote(desktop_id)} --app-name={shlex.quote(name)}",
        f"Icon={icon}",
        f"Categories={cats}",
        "Terminal=false",
        "StartupNotify=true",
        f"StartupWMClass={desktop_id}",
        f"X-Tacit-WebApp={pkg}",
        f"X-Tacit-WebApp-Url={url}",
        "",
    ])
    os.makedirs(APPS_DIR, exist_ok=True)
    tmp_desktop = f"{desktop_path}.{os.getpid()}.tmp"
    try:
        with open(tmp_desktop, "w", encoding="utf-8") as f:
            f.write(desktop_body)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp_desktop, desktop_path)
        meta = {
            "pkg": pkg,
            "name": name,
            "url": url,
            "desktop": f"{desktop_id}.desktop",
            "desktop_path": desktop_path,
            "source": "thyris_webapp",
            "installed": int(time.time()),
        }
        write_json_atomic(meta_path, meta)
    except OSError as e:
        for p in (tmp_desktop, desktop_path, meta_path):
            with contextlib.suppress(OSError):
                os.unlink(p)
        return {"result": "failed", "detail": str(e)}
    refresh_desktop_db(APPS_DIR)
    return {"result": "ok", "desktop": f"{desktop_id}.desktop"}


def remove_webapp(pkg):
    """Removes a Thyris web app cleanly; leaves user browser data untouched."""
    if not isinstance(pkg, str) or not SAFE_ID_RE.match(pkg):
        return {"result": "failed", "detail": "invalid app id"}
    meta_path = os.path.join(WEBAPPS_DIR, f"{pkg}.json")
    canonical_desktop = os.path.join(APPS_DIR, f"{webapp_desktop_id(pkg)}.desktop")
    desktop_path = canonical_desktop
    if not _is_within(meta_path, WEBAPPS_DIR) or not _is_within(canonical_desktop, APPS_DIR):
        return {"result": "failed", "detail": "unsafe path"}
    if os.path.exists(meta_path):
        try:
            with open(meta_path, encoding="utf-8") as f:
                meta = json.load(f)
            recorded = meta.get("desktop_path")
            if isinstance(recorded, str) and recorded:
                # Never trust arbitrary paths from JSON: only allow files strictly inside APPS_DIR with .desktop suffix
                if _is_within(recorded, APPS_DIR) and recorded.endswith(".desktop") and not os.path.islink(recorded):
                    desktop_path = recorded
                else:
                    return {"result": "failed", "detail": "refused unsafe desktop path"}
        except (OSError, ValueError):
            pass
    if not os.path.exists(meta_path) and not os.path.exists(desktop_path):
        return {"result": "not-removable"}
    if _is_within(desktop_path, APPS_DIR):
        with contextlib.suppress(OSError):
            os.unlink(desktop_path)
    with contextlib.suppress(OSError):
        os.unlink(meta_path)
    refresh_desktop_db(APPS_DIR)
    return {"result": "ok"}


# ---- Opt-in Flathub fallback (never Shelly, never silent) -----------------------------------------------------

def flatpak_available():
    return shutil.which("flatpak") is not None


def flathub_opted_in():
    return os.path.exists(FLATHUB_OPTIN)


def set_flathub_optin(enabled=True):
    if enabled:
        write_json_atomic(FLATHUB_OPTIN, {"enabled": True, "at": int(time.time())})
    else:
        with contextlib.suppress(OSError):
            os.unlink(FLATHUB_OPTIN)


def flathub_installed():
    """Returns {pkg: app_id} for Flathub apps installed through Tacit Store (or present in flatpak)."""
    out = {}
    by_app_id = {v["app_id"]: k for k, v in flathub_by_pkg().items()}
    try:
        with open(FLATHUB_GOT, encoding="utf-8") as f:
            saved = json.load(f)
        if isinstance(saved, dict):
            out.update({k: v for k, v in saved.items() if isinstance(k, str) and isinstance(v, str)})
    except (OSError, ValueError):
        pass
    if flatpak_available():
        try:
            res = subprocess.run(
                ["flatpak", "list", "--app", "--columns=application"],
                capture_output=True, text=True, timeout=15,
            )
            if res.returncode == 0:
                live = {line.strip() for line in res.stdout.splitlines() if line.strip()}
                for aid in live:
                    if aid in by_app_id:
                        out[by_app_id[aid]] = aid
                # Drop stale records of uninstalled flatpaks
                out = {k: v for k, v in out.items() if v in live}
        except (OSError, subprocess.TimeoutExpired):
            pass
    return out


def remember_flathub(pkg, app_id, keep):
    cur = {}
    try:
        with open(FLATHUB_GOT, encoding="utf-8") as f:
            raw = json.load(f)
        if isinstance(raw, dict):
            cur = raw
    except (OSError, ValueError):
        pass
    if keep:
        cur[pkg] = app_id
    else:
        cur.pop(pkg, None)
    write_json_atomic(FLATHUB_GOT, cur)


def install_flathub(pkg, entry, allow_flathub=False, emit=None):
    """Installs a Flathub fallback app ONLY when flatpak is present and the user opted in."""
    emit = emit or (lambda obj: None)
    if not flatpak_available():
        return {"result": "flathub_unavailable"}
    if not allow_flathub and not flathub_opted_in():
        return {
            "result": "flathub_optin",
            "plan": {
                "can": False,
                "why": "flathub_optin",
                "source": "flathub",
                "sourceLabel": SOURCE_LABELS["flathub"],
                "appId": entry["app_id"],
                "name": entry["name"],
            },
        }
    if allow_flathub and not flathub_opted_in():
        set_flathub_optin(True)
    app_id = entry["app_id"]
    emit({"progress": 0.05, "phase": "Connecting to Flathub"})
    try:
        subprocess.run(
            ["flatpak", "remote-add", "--user", "--if-not-exists", "flathub", "https://dl.flathub.org/repo/flathub.flatpakrepo"],
            capture_output=True, text=True, timeout=60,
        )
        emit({"progress": 0.2, "phase": f"Installing {entry['name']} from Flathub"})
        proc = subprocess.run(
            ["flatpak", "install", "--user", "-y", "flathub", app_id],
            capture_output=True, text=True, timeout=600,
        )
    except subprocess.TimeoutExpired:
        return {"result": "offline"}
    except OSError as e:
        return {"result": "failed", "detail": str(e)}
    if proc.returncode == 0:
        remember_flathub(pkg, app_id, True)
        try:
            import importlib.util as _ilu
            _spec = _ilu.spec_from_file_location("app_align", os.path.join(os.path.dirname(os.path.abspath(__file__)), "app_align.py"))
            if _spec and _spec.loader:
                _mod = _ilu.module_from_spec(_spec)
                _spec.loader.exec_module(_mod)
                _mod.ensure_flatpak_overrides()
                _mod.align_flatpak(app_id)
        except Exception:
            pass
        emit({"progress": 1.0, "phase": "Installed"})
        return {"result": "ok"}
    err = (proc.stderr or proc.stdout or "").lower()
    if "no remote" in err or "could not resolve" in err or "network" in err:
        return {"result": "offline"}
    if "no space" in err or "disk" in err:
        return {"result": "space"}
    return {"result": "failed", "detail": (proc.stderr or proc.stdout or "").strip()[-200:]}


def remove_flathub(pkg):
    inst = flathub_installed()
    app_id = inst.get(pkg)
    if not app_id:
        return {"result": "not-removable"}
    if not flatpak_available():
        return {"result": "flathub_unavailable"}
    try:
        proc = subprocess.run(["flatpak", "uninstall", "--user", "-y", app_id], capture_output=True, text=True, timeout=180)
    except (OSError, subprocess.TimeoutExpired):
        return {"result": "failed"}
    if proc.returncode == 0:
        remember_flathub(pkg, app_id, False)
        return {"result": "ok"}
    return {"result": "failed"}


# ---- Maker-package recipe installer (pinned version + SHA-256 verified into a Tacit bundle) -------------------

def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def fetch_verified_file(url, expected_sha256, dst):
    """Downloads `url` to `dst.part`, verifies exact SHA-256 before moving into place,
    and deletes `.part` on any error or checksum mismatch."""
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    if os.path.exists(dst) and sha256_file(dst) == expected_sha256.lower():
        return dst, None
    part = dst + ".part"
    r = subprocess.run(
        ["curl", "-fsSL", "--connect-timeout", "30", "--speed-limit", "1024", "--speed-time", "60", "-o", part, url],
        capture_output=True, text=True,
    )
    if r.returncode != 0:
        with contextlib.suppress(OSError):
            os.unlink(part)
        return None, {23: "space", 22: "failed"}.get(r.returncode, "offline")
    got = sha256_file(part)
    if got != expected_sha256.lower():
        with contextlib.suppress(OSError):
            os.unlink(part)
        return None, "checksum"
    os.replace(part, dst)
    return dst, None


def _check_archive_member(name, root_dir, linkname=None, is_symlink=False, is_hardlink=False):
    """Validates a single archive member path and link target stay strictly inside `root_dir`."""
    if not name or "\x00" in name:
        return False, "invalid empty or NUL member name"
    cleaned = name.lstrip("./") if name.startswith("./") else name
    if name.startswith("/") or cleaned.startswith("/"):
        return False, f"archive member uses absolute path: {name}"
    parts = [p for p in name.split("/") if p and p != "."]
    if any(p == ".." for p in parts):
        return False, f"archive member escapes root: {name}"
    dest = os.path.abspath(os.path.join(root_dir, *parts)) if parts else os.path.abspath(root_dir)
    root_abs = os.path.abspath(root_dir)
    if dest != root_abs and not dest.startswith(root_abs + os.sep):
        return False, f"archive member escapes root: {name}"
    if is_symlink and linkname is not None:
        if "\x00" in linkname or linkname.startswith("/"):
            return False, f"archive symlink points outside root: {name} -> {linkname}"
        target_abs = os.path.abspath(os.path.join(os.path.dirname(dest), linkname))
        if target_abs != root_abs and not target_abs.startswith(root_abs + os.sep):
            return False, f"archive symlink escapes root: {name} -> {linkname}"
    if is_hardlink and linkname is not None:
        if "\x00" in linkname or linkname.startswith("/") or ".." in linkname.split("/"):
            return False, f"archive hardlink escapes root: {name} -> {linkname}"
        target_abs = os.path.abspath(os.path.join(root_abs, linkname))
        if target_abs != root_abs and not target_abs.startswith(root_abs + os.sep):
            return False, f"archive hardlink escapes root: {name} -> {linkname}"
    return True, ""


def validate_tar_archive(archive_path, root_dir):
    """Pre-validates every member of a tar archive (including .tar.zst via bsdtar) before extraction."""
    try:
        with tarfile.open(archive_path, "r:*") as tf:
            for m in tf.getmembers():
                if m.isdev() or m.isfifo():
                    return False, f"archive contains special device/fifo: {m.name}"
                ok, err = _check_archive_member(
                    m.name, root_dir,
                    linkname=m.linkname if (m.issym() or m.islnk()) else None,
                    is_symlink=m.issym(),
                    is_hardlink=m.islnk(),
                )
                if not ok:
                    return False, err
        return True, ""
    except (tarfile.TarError, OSError):
        pass
    # Fallback for formats stdlib tarfile cannot decode (e.g. .tar.zst): inspect via bsdtar -tvf
    r = subprocess.run(["bsdtar", "-tvf", archive_path], capture_output=True, text=True, errors="replace")
    if r.returncode != 0:
        return False, r.stderr.strip()[-200:] or "could not inspect archive"
    for line in r.stdout.splitlines():
        if not line.strip():
            continue
        mode = line[0]
        if mode in ("b", "c", "p"):
            return False, f"archive contains special device/fifo: {line}"
        parts = line.split(None, 8)
        if len(parts) < 9:
            return False, f"unrecognized archive listing line: {line}"
        rest = parts[8]
        if mode == "l" and " -> " in rest:
            name, target = rest.split(" -> ", 1)
            ok, err = _check_archive_member(name, root_dir, linkname=target, is_symlink=True)
        elif mode == "h" and " link to " in rest:
            name, target = rest.split(" link to ", 1)
            ok, err = _check_archive_member(name, root_dir, linkname=target, is_hardlink=True)
        else:
            ok, err = _check_archive_member(rest, root_dir)
        if not ok:
            return False, err
    return True, ""


def _sanitize_unpacked_tree(root_dir):
    """Strips setuid/setgid bits and verifies no symlink or special file escapes `root_dir`."""
    root_real = os.path.realpath(root_dir)
    for dirpath, dirnames, filenames in os.walk(root_dir, followlinks=False):
        for entry in list(dirnames) + list(filenames):
            full = os.path.join(dirpath, entry)
            st = os.lstat(full)
            if stat.S_ISLNK(st.st_mode):
                target = os.readlink(full)
                if target.startswith("/"):
                    return False, f"unpacked symlink uses absolute path: {entry} -> {target}"
                resolved = os.path.realpath(full)
                if resolved != root_real and not resolved.startswith(root_real + os.sep):
                    return False, f"unpacked symlink escapes root: {entry} -> {target}"
            elif stat.S_ISREG(st.st_mode) or stat.S_ISDIR(st.st_mode):
                bad_bits = stat.S_ISUID | stat.S_ISGID
                if st.st_mode & bad_bits:
                    os.chmod(full, stat.S_IMODE(st.st_mode) & ~bad_bits)
            else:
                return False, f"unpacked archive contains unsupported special file: {entry}"
    return True, ""


def find_appimage_squashfs_offset(archive_path):
    """Locates the embedded SquashFS superblock offset in an AppImage purely by reading bytes (never executes it)."""
    def valid_superblock(f, offset):
        f.seek(offset)
        hdr = f.read(48)
        if len(hdr) < 48 or hdr[:4] != b"hsqs":
            return False
        s_major, s_minor = struct.unpack_from("<HH", hdr, 28)
        bytes_used = struct.unpack_from("<Q", hdr, 40)
        return s_major == 4 and s_minor == 0 and bytes_used[0] > 0

    try:
        size = os.path.getsize(archive_path)
        with open(archive_path, "rb") as f:
            head = f.read(64)
            # Standard Type-2 AppImage: SquashFS begins immediately after the ELF section header table
            if len(head) >= 64 and head[:4] == b"\x7fELF":
                ei_class = head[4]
                if ei_class == 2:  # ELF64
                    e_shoff = struct.unpack_from("<Q", head, 40)[0]
                    e_shentsize, e_shnum = struct.unpack_from("<HH", head, 58)
                    elf_end = e_shoff + e_shentsize * e_shnum
                    if 0 < elf_end < size and valid_superblock(f, elf_end):
                        return elf_end
                elif ei_class == 1:  # ELF32
                    e_shoff = struct.unpack_from("<I", head, 32)[0]
                    e_shentsize, e_shnum = struct.unpack_from("<HH", head, 46)
                    elf_end = e_shoff + e_shentsize * e_shnum
                    if 0 < elf_end < size and valid_superblock(f, elf_end):
                        return elf_end
            # Raw SquashFS or non-standard runtime padding: scan for valid SquashFS v4 superblock
            pos = 0
            chunk_size = 1 << 20
            while pos < size:
                f.seek(pos)
                buf = f.read(chunk_size + 48)
                if not buf:
                    break
                idx = 0
                while True:
                    found = buf.find(b"hsqs", idx)
                    if found < 0:
                        break
                    cand = pos + found
                    if cand < size - 48 and valid_superblock(f, cand):
                        return cand
                    idx = found + 4
                pos += chunk_size
    except OSError:
        return None
    return None


def unpack_maker_archive(kind, archive_path, root_dir):
    """Safely unpacks a verified .deb, .tar.*, or .AppImage into `root_dir` purely as data.
    Never executes downloaded binaries, never preserves setuid/owner bits, and rejects path traversal."""
    os.makedirs(root_dir, exist_ok=True)
    if kind == "tar":
        ok, err = validate_tar_archive(archive_path, root_dir)
        if not ok:
            return False, err
        r = subprocess.run(
            ["bsdtar", "-xf", archive_path, "-C", root_dir, "--no-same-owner", "--no-same-permissions"],
            capture_output=True, text=True,
        )
        if r.returncode != 0:
            return False, r.stderr.strip()[-200:]
        return _sanitize_unpacked_tree(root_dir)
    if kind == "deb":
        stage = root_dir + ".deb-extract"
        shutil.rmtree(stage, ignore_errors=True)
        os.makedirs(stage, exist_ok=True)
        try:
            listing = subprocess.run(["bsdtar", "-tf", archive_path], capture_output=True, text=True, errors="replace")
            if listing.returncode != 0:
                return False, listing.stderr.strip()[-200:]
            data_members = [
                m.strip() for m in listing.stdout.splitlines()
                if re.fullmatch(r"(?:\./)?data\.tar(?:\.[A-Za-z0-9]+)?", m.strip())
            ]
            if not data_members:
                return False, "deb package missing data.tar"
            r = subprocess.run(
                ["bsdtar", "-xf", archive_path, "-C", stage, "--no-same-owner", "--no-same-permissions", data_members[0]],
                capture_output=True, text=True,
            )
            if r.returncode != 0:
                return False, r.stderr.strip()[-200:]
            data_tar = os.path.join(stage, os.path.basename(data_members[0]))
            if not os.path.isfile(data_tar):
                return False, "deb package missing extracted data.tar"
            ok, err = validate_tar_archive(data_tar, root_dir)
            if not ok:
                return False, err
            r2 = subprocess.run(
                ["bsdtar", "-xf", data_tar, "-C", root_dir, "--no-same-owner", "--no-same-permissions"],
                capture_output=True, text=True,
            )
            if r2.returncode != 0:
                return False, r2.stderr.strip()[-200:]
            return _sanitize_unpacked_tree(root_dir)
        finally:
            shutil.rmtree(stage, ignore_errors=True)
    if kind == "appimage":
        offset = find_appimage_squashfs_offset(archive_path)
        if offset is None:
            return False, "appimage does not contain a valid squashfs image"
        if not shutil.which("unsquashfs"):
            return False, "unsquashfs is not installed"
        opt_dir = os.path.join(root_dir, "opt", "appimage")
        os.makedirs(opt_dir, exist_ok=True)
        try:
            r = subprocess.run(
                ["unsquashfs", "-o", str(offset), "-no-xattrs", "-d", opt_dir, "-f", archive_path],
                capture_output=True, text=True,
            )
        except OSError as e:
            return False, str(e)
        if r.returncode != 0:
            return False, r.stderr.strip()[-200:]
        return _sanitize_unpacked_tree(root_dir)
    return False, f"unsupported kind: {kind}"

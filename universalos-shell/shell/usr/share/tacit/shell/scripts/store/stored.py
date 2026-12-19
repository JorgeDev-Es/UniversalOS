#!/usr/bin/env python3
"""stored.py: the Apps window's backend (store.qml). One JSON object per line on stdout.

  stored.py home                 the curated page: feature, jobs, picks, with each app's facts
  stored.py search <words>       desktop apps that match, best first
  stored.py app <package>        one app in full: screenshots, description, what's new, then again with whether it can be
                                 got (a second line: working that out can wait on the network); --hero stops at the first
  stored.py install <package>    gets it: progress lines, then {"result": ...}
  stored.py remove <package>     removes it, then {"result": ...}

Where things come from: names, icons, screenshots, descriptions and release notes from Arch's signed app catalogue
(archlinux-appstream-data, /usr/share/swcatalog), matched to packages by its pkgname field; versions, sizes,
licences, what is installed and what this computer can install from pacman itself; the store's own words (jobs, who
each app suits, the feature) from assets/store/editorial.json. Installs and removals go through pkexec, so the
password prompt is the desktop's own (the shell's polkit agent).

Never `pacman -Sy`: refreshing the package lists without updating the system is what leaves an Arch system half
updated. An install that would upgrade anything already installed is refused ("needs a system update first").
"""
import glob, gzip, hashlib, importlib.util, json, os, re, shutil, signal, struct, subprocess, sys, threading, time, urllib.parse, urllib.request
import xml.etree.ElementTree as ET
from concurrent.futures import ThreadPoolExecutor

SHELL = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
EDITORIAL = os.path.join(SHELL, "assets", "store", "editorial.json")
PERMISSIONS = os.path.join(SHELL, "assets", "store", "permissions.json")   # what each bundle may reach (bundle.py's PERMS)
CATALOGUE = "/usr/share/swcatalog"
CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "tacit-store")
LANG = "{http://www.w3.org/XML/1998/namespace}lang"
INDEX_VERSION = 6

_SOURCES = None


def load_sources():
    """Loads sibling sources.py safely even under `python3 -I` (isolated mode)."""
    global _SOURCES
    if _SOURCES is None:
        path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "sources.py")
        spec = importlib.util.spec_from_file_location("tacit_store_sources", path)
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        _SOURCES = mod
    return _SOURCES


def out(obj):
    print(json.dumps(obj, separators=(",", ":")), flush=True)


def run(cmd, timeout=60):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, env=dict(os.environ, LC_ALL="C")).stdout
    except (OSError, subprocess.TimeoutExpired):
        return ""


def scratch(dst):
    """a name beside dst for this process and thread alone, with dst's extension: a file another helper is still writing
    is never at dst, so nobody reads half a picture. The finished file is moved onto dst with os.replace"""
    stem, ext = os.path.splitext(dst)
    return f"{stem}.{os.getpid()}-{threading.get_ident()}{ext}"


# ---- the catalogue ---------------------------------------------------------------------------------------------

def english(c, tag):
    for e in c.findall(tag):
        if e.get(LANG) in (None, "en", "en-GB", "en-US"):
            return (e.text or "").strip()
    return ""


def paragraphs(desc):
    if desc is None:
        return []
    out_ = []
    for e in desc:
        if e.tag == "p" and (e.text or "").strip():
            out_.append(" ".join(e.text.split()))
        elif e.tag in ("ul", "ol"):
            items = [" ".join((li.text or "").split()) for li in e if (li.text or "").strip()]
            if items:
                out_.append(" · ".join(items))
    return out_


def component(c, origin):
    pkg = c.findtext("pkgname") or ""
    desc = next((d for d in c.findall("description") if d.get(LANG) is None), None)
    icon_el = None
    for want_w in ("128", "64", None):
        icon_el = next(
            (i for i in c.findall("icon") if i.get("type") == "cached" and (want_w is None or i.get("width") == want_w)),
            None,
        )
        if icon_el is not None:
            break
    icon_dir = f"{icon_el.get('width') or '128'}x{icon_el.get('height') or icon_el.get('width') or '128'}" if icon_el is not None else ""
    icon_path = f"{CATALOGUE}/icons/{origin}/{icon_dir}/{icon_el.text}" if icon_el is not None and icon_el.text else ""
    shots = []
    sc = c.find("screenshots")
    for s in (list(sc) if sc is not None else []):
        src = next((i.text for i in s if i.tag == "image" and i.get("type") == "source" and i.get(LANG) is None), None)
        cap = next(((x.text or "").strip() for x in s if x.tag == "caption" and x.get(LANG) is None), "")
        if src:
            shots.append({"url": src.strip(), "caption": cap})
    rel = c.find("releases")
    release = None
    if rel is not None and len(rel):
        r0 = rel[0]
        rd = next((d for d in r0.findall("description") if d.get(LANG) is None), None)
        release = {"version": r0.get("version") or "", "notes": paragraphs(rd)}
    cats = c.find("categories")
    categories = [(x.text or "").strip() for x in (cats if cats is not None else []) if (x.text or "").strip()]
    keywords = []
    for k in c.findall("keywords"):
        if k.get(LANG) in (None, "en"):
            keywords += [(w.text or "").strip().lower() for w in k if (w.text or "").strip()]
    return pkg, {
        "id": c.findtext("id") or "", "name": english(c, "name"), "summary": english(c, "summary"),
        "developer": english(c, "developer_name") or (c.find("developer").findtext("name") if c.find("developer") is not None else "") or "",
        "license": c.findtext("project_license") or "",
        "homepage": next(((u.text or "").strip() for u in c.findall("url") if u.get("type") == "homepage"), ""),
        "desktop": next(((l.text or "").strip() for l in c.findall("launchable") if l.get("type") == "desktop-id"), ""),
        "icon": icon_path,
        "shots": shots, "release": release, "description": paragraphs(desc), "keywords": keywords, "categories": categories,
    }


def load_index():
    files = [f"{CATALOGUE}/xml/{r}.xml.gz" for r in ("core", "extra", "multilib") if os.path.exists(f"{CATALOGUE}/xml/{r}.xml.gz")]
    stamp = [INDEX_VERSION] + [os.path.getmtime(f) for f in files]
    path = os.path.join(CACHE, "index.json")
    try:
        cached = json.load(open(path))
        if cached.get("stamp") == stamp:
            return cached["apps"]
    except (OSError, ValueError):
        pass
    apps = {}
    for f in files:
        root = ET.parse(gzip.open(f)).getroot()
        origin = root.get("origin") or ""
        for c in root:
            if c.get("type") != "desktop-application":
                continue
            pkg, info = component(c, origin)
            if not pkg:
                continue
            # a package with several apps (LibreOffice: Base, Calc, … and "LibreOffice"): keep the umbrella one,
            # whose name is the shortest
            if pkg in apps and len(apps[pkg]["name"] or "~" * 99) <= len(info["name"] or "~" * 99):
                continue
            apps[pkg] = info
    os.makedirs(CACHE, exist_ok=True)
    tmp = path + ".tmp"
    json.dump({"stamp": stamp, "apps": apps}, open(tmp, "w"))
    os.replace(tmp, path)
    return apps


# ---- pacman ------------------------------------------------------------------------------------------------------

def available():
    return set(run(["pacman", "-Slq"]).split())


def installed():
    src = load_sources()
    return set(run(["pacman", "-Qq"]).split()) | bundles() | set(src.installed_webapps()) | set(src.flathub_installed())


# ---- Tacit's sandbox (bundle.py) ----------------------------------------------------------------------------------
# Apps come as bundles: in their own folder, run walled off from the system and the user's other files, got and removed
# with no password. Only an app that needs parts of the system itself (a service, device rules) goes through pacman.

BUNDLE = [sys.executable, "-I", os.path.join(os.path.dirname(os.path.abspath(__file__)), "bundle.py")]
BUNDLES = os.path.join(os.path.expanduser("~"), ".local/share/tacit/bundles")


def bundles():
    return {os.path.basename(os.path.dirname(m)) for m in glob.glob(os.path.join(BUNDLES, "*/manifest.json"))}


def bundle_source(pkg):
    try:
        return json.load(open(os.path.join(BUNDLES, pkg, "manifest.json"))).get("source", "arch_bundle")
    except (OSError, ValueError):
        return "arch_bundle"


def owned_apps():
    src = load_sources()
    return bundles() | got() | set(src.installed_webapps()) | set(src.flathub_installed())


# The apps got here through pacman (the few that need the system), one name a line: a bundle is known by its folder,
# but a pacman package does not say where it came from. Your apps lists both, the editorial's or not (Discord
# 2026-10-22: an app found by search and got here was missing from Your apps while its page said On this computer).
GOT = os.path.join(os.path.expanduser("~"), ".local/state/tacit/store-got")


def got():
    try:
        return set(open(GOT).read().split())
    except OSError:
        return set()


# Apps brought the whole system up to date under the running desktop (Get X and the updates): a restart finishes it.
# Marked with this start's boot id, so it holds until the computer restarts, closed Apps or not: Your apps and the app's
# page say it, and the notch keeps a quiet mark for it (the shell's Updates.restartDue).
RESTART = os.path.join(os.path.expanduser("~"), ".local/state/tacit/restart-needed")
BOOT_ID = "/proc/sys/kernel/random/boot_id"


def boot_id():
    try:
        return open(BOOT_ID).read().strip()
    except OSError:
        return ""


def restart_needed():
    try:
        return open(RESTART).read().strip() == boot_id() != ""
    except OSError:
        return False


def mark_restart():
    os.makedirs(os.path.dirname(RESTART), exist_ok=True)
    tmp = RESTART + ".tmp"
    open(tmp, "w").write(boot_id() + "\n")
    os.replace(tmp, RESTART)


def remember(pkg, keep):
    names = (got() | {pkg}) if keep else (got() - {pkg})
    os.makedirs(os.path.dirname(GOT), exist_ok=True)
    tmp = GOT + ".tmp"
    open(tmp, "w").write("".join(n + "\n" for n in sorted(names)))
    os.replace(tmp, GOT)


def bundle_desktop(pkg):
    """the launcher a bundle made for itself, for an app the catalogue gives no desktop-id: its own name, else its only one"""
    try:
        ids = json.load(open(os.path.join(BUNDLES, pkg, "manifest.json"))).get("ids", [])
    except (OSError, ValueError):
        return ""
    return pkg if pkg in ids else ids[0] if len(ids) == 1 else ""


def bundle_version(pkg):
    """the version in a bundle's own folder, as facts() words a version; "" for an app that is not one. The lists' newest,
    which facts() gives, can be ahead of it: a bundle is brought up to date only at a start"""
    try:
        v = json.load(open(os.path.join(BUNDLES, pkg, "manifest.json"))).get("version", "")
    except (OSError, ValueError):
        return ""
    return v.split(":")[-1].rsplit("-", 1)[0]


def bundles_waiting():
    """the bundles open now with an update that waits for their next start (bundle.py list), for Your apps to say"""
    if not bundles():
        return []
    return [j["app"] for j in map(json.loads, run(BUNDLE + ["list"]).splitlines()) if j.get("waiting")]


def bundle_plan(pkg):
    """the sandbox's plan in the window's words, or None when the app cannot be a bundle"""
    try:
        j = json.loads(run(BUNDLE + ["plan", pkg], timeout=180).strip().splitlines()[-1])
    except (ValueError, IndexError):
        return None
    if j.get("step") == "refused":
        return {"can": False, "why": j["why"], "count": 0} if j["why"] in ("offline", "space") else None
    need = round(j["size"] / 1e6)
    os.makedirs(BUNDLES, exist_ok=True)
    free = shutil.disk_usage(BUNDLES).free // 1_000_000
    if need + 500 > free:
        return {"can": False, "why": "space", "count": len(j["packages"]), "need": need, "freeMB": free}
    return {"can": True, "count": len(j["packages"]), "download": round(j["download"] / 1e6), "need": need}


# Stop (SIGTERM from the window): the helper under it is told to stop and the result is "stopped". Once the root pacman has
# started nothing is stopped: it cannot be signalled from here, and breaking its pipe would end it half way through
STOP = {"asked": False, "child": None, "firm": False}


class Stopped(Exception):
    pass


def on_term(sig, frame):
    STOP["asked"] = True
    child = STOP["child"]
    if child is None:
        if not STOP["firm"]:
            raise Stopped()       # nothing has been started yet that would need undoing
        return
    try:
        child.terminate()
    except OSError:
        pass                      # root's pacman: let it finish


def bundle_install(pkg):
    """get `pkg` as a bundle, saying its progress; its outcome, or "system" when it has to go through pacman"""
    # what it says on the way out (a failure's reason, a traceback) is kept rather than dropped: a failure said only "Couldn't
    # install it" (Discord 2026-10-22, Hadi: every app)
    log = os.path.join(os.path.expanduser("~"), ".cache/tacit-store/bundle.log")
    os.makedirs(os.path.dirname(log), exist_ok=True)
    proc = subprocess.Popen(BUNDLE + ["install", pkg], stdout=subprocess.PIPE, stderr=open(log, "w"), text=True, errors="replace")
    STOP["child"] = proc
    result = "failed"
    for line in proc.stdout:
        try:
            j = json.loads(line)
        except ValueError:
            continue
        st = j.get("step")
        if st == "lists":
            out({"progress": 0.03, "phase": "Getting the latest list"})
        elif st == "fetch" and j.get("of"):
            out({"progress": 0.05 + 0.75 * j["bytes"] / j["of"], "phase": f"Downloading {round(j['bytes'] / 1e6)} of {round(j['of'] / 1e6)} MB"})
        elif st == "fetch":        # all of it was here already: only checked
            out({"progress": 0.05 + 0.75 * j["done"] / max(1, j["total"]), "phase": f"Downloading {j['done']} of {j['total']}"})
        elif st in ("unpack", "caches"):
            out({"progress": 0.85 if st == "unpack" else 0.95, "phase": "Installing"})
        elif st == "done":
            result = "ok"
        elif st == "refused":
            result = {"installed": "ok"}.get(j["why"], j["why"])
    proc.wait()
    STOP["child"] = None
    return "stopped" if STOP["asked"] and result not in ("ok", "stopped") else result       # killed by the stop: it said nothing


def mib(text):
    m = re.match(r"([\d.]+)\s*(B|KiB|MiB|GiB)", text or "")
    if not m:
        return 0
    return round(float(m.group(1)) * {"B": 1 / 1048576, "KiB": 1 / 1024, "MiB": 1, "GiB": 1024}[m.group(2)] * 1.048576)   # MB


def facts(pkgs):
    """version, download and installed size (MB), licences from the repos, for several packages in one call"""
    res, cur = {}, None
    for line in run(["pacman", "-Si", *pkgs], timeout=120).splitlines():
        if ":" not in line:
            continue
        k, v = (x.strip() for x in line.split(":", 1))
        if k == "Name":
            cur = res.setdefault(v, {})
        elif cur is not None and k == "Version":
            cur["version"] = v.split(":")[-1].rsplit("-", 1)[0]
        elif cur is not None and k == "Download Size":
            cur["download"] = mib(v)
        elif cur is not None and k == "Installed Size":
            cur["size"] = mib(v)
        elif cur is not None and k == "Licenses":
            cur["licenses"] = v
    return res


def free_license(spdx):
    s = (spdx or "").lower()
    return bool(s) and "proprietary" not in s and "licenseref" not in s


# ---- pictures ----------------------------------------------------------------------------------------------------

USER_AGENT = "Mozilla/5.0 (X11; Linux aarch64) TacitApps/1.3"

# Explicit Arch pkgname -> Flathub AppStream ID for packages whose Arch AppStream lacks screenshots or uses legacy IDs.
FLATHUB_MEDIA_MAP = {
    "audacity": "org.audacityteam.Audacity",
    "code": "com.visualstudio.code",
    "discord": "com.discordapp.Discord",
    "libreoffice-fresh": "org.libreoffice.LibreOffice",
    "libreoffice-still": "org.libreoffice.LibreOffice",
    "obsidian": "md.obsidian.Obsidian",
    "signal-desktop": "org.signal.Signal",
    "thunderbird": "org.mozilla.Thunderbird",
}
_RDNS_ID_RE = re.compile(r"^[A-Za-z0-9_-]+(?:\.[A-Za-z0-9_-]+){2,}$")
_FLATHUB_LOCK = threading.Lock()
_FLATHUB_MEM = None


def _flathub_store_path():
    return os.path.join(CACHE, "flathub-media.json")


def _load_flathub_cache():
    global _FLATHUB_MEM
    if _FLATHUB_MEM is None:
        try:
            data = json.load(open(_flathub_store_path()))
            _FLATHUB_MEM = data if isinstance(data, dict) else {}
        except (OSError, ValueError):
            _FLATHUB_MEM = {}
    return _FLATHUB_MEM


def _save_flathub_cache(cache):
    try:
        os.makedirs(CACHE, exist_ok=True)
        tmp = scratch(_flathub_store_path())
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(cache, f)
        os.replace(tmp, _flathub_store_path())
    except OSError:
        pass


def flathub_id_for(pkg, cat_entry=None, meta=None):
    """Canonical Flathub AppStream ID for icon/screenshot fallback, if known."""
    meta = meta or {}
    if meta.get("app_id"):
        return meta["app_id"]
    if meta.get("flathub_id"):
        return meta["flathub_id"]
    if pkg in FLATHUB_MEDIA_MAP:
        return FLATHUB_MEDIA_MAP[pkg]
    cid = (cat_entry or {}).get("id", "")
    if cid and not cid.endswith(".desktop") and _RDNS_ID_RE.match(cid):
        return cid
    return ""


def flathub_media_cached(app_id):
    if not app_id:
        return None
    with _FLATHUB_LOCK:
        return _load_flathub_cache().get(app_id)


def flathub_media(app_id):
    """Fetches & caches official icon + screenshot URLs from Flathub's AppStream API (zero network on hit)."""
    if not app_id:
        return {"icon": "", "shots": []}
    now = int(time.time())
    with _FLATHUB_LOCK:
        cached = _load_flathub_cache().get(app_id)
    if isinstance(cached, dict):
        # Retry negative lookups after 24h; keep valid hits permanently.
        if cached.get("icon") or cached.get("shots") or (now - cached.get("ts", 0)) < 86400:
            return cached
    host = "flathub.org"
    if offline() or host in FAILED_HOSTS:
        return {"icon": "", "shots": []}
    res = {"icon": "", "shots": [], "ts": now}
    try:
        req = urllib.request.Request(f"https://flathub.org/api/v2/appstream/{app_id}", headers={"User-Agent": USER_AGENT})
        with urllib.request.urlopen(req, timeout=12) as r:
            d = json.loads(r.read())
        REACHED.append(host)
        res["icon"] = str(d.get("icon") or "")
        shots = []
        for s in d.get("screenshots", [])[:4]:
            sizes = s.get("sizes") or []
            if not sizes:
                continue
            best = max(sizes, key=lambda x: int(x.get("width") or 0))
            src = str(best.get("src") or "").strip()
            if src:
                shots.append({"url": src, "caption": str(s.get("caption") or "").strip()})
        res["shots"] = shots
    except urllib.error.HTTPError:
        REACHED.append(host)
    except OSError as e:
        if isinstance(e, urllib.error.URLError):
            FAILED_HOSTS.add(host)
        return {"icon": "", "shots": []}
    except Exception:
        return {"icon": "", "shots": []}
    with _FLATHUB_LOCK:
        cache = _load_flathub_cache()
        cache[app_id] = res
        _save_flathub_cache(cache)
    return res


def remote_icon_cached(url):
    if not url:
        return ""
    dst = os.path.join(CACHE, "icons", "web-" + hashlib.sha1(url.encode()).hexdigest()[:20] + ".png")
    return dst if os.path.exists(dst) else ""


def remote_icon(url):
    """Downloads a remote PNG/ICO/SVG app icon once and normalizes it to a transparent 128x128 PNG."""
    if not url:
        return ""
    dst = os.path.join(CACHE, "icons", "web-" + hashlib.sha1(url.encode()).hexdigest()[:20] + ".png")
    if os.path.exists(dst):
        return dst
    host = urllib.parse.urlparse(url).netloc
    if offline() or host in FAILED_HOSTS:
        return ""
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    ext = os.path.splitext(urllib.parse.urlparse(url).path)[1].lower()
    if ext not in (".png", ".svg", ".ico", ".webp", ".jpg", ".jpeg"):
        ext = ".img"
    me = f"{os.getpid()}.{threading.get_ident()}"
    raw = f"{dst}.{me}{ext}"
    tmp = f"{dst}.{me}.tmp.png"
    try:
        req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
        with urllib.request.urlopen(req, timeout=15) as r, open(raw, "wb") as f:
            f.write(r.read(8 * 1024 * 1024))
        REACHED.append(host)
        cmd = ["magick", "-background", "none"]
        if ext == ".svg":
            cmd += ["-density", "384", raw]
        else:
            cmd += [raw + "[0]"]
        cmd += ["-resize", "128x128>", "-strip", tmp]
        subprocess.run(cmd, capture_output=True, timeout=30)
        if os.path.exists(tmp):
            os.replace(tmp, dst)
    except urllib.error.HTTPError:
        REACHED.append(host)
    except OSError as e:
        if isinstance(e, urllib.error.URLError):
            FAILED_HOSTS.add(host)
    except Exception:
        pass
    finally:
        for p in (raw, tmp):
            if os.path.exists(p):
                os.remove(p)
    return dst if os.path.exists(dst) else ""


def resolve_icon(pkg, cat, meta=None, convert=True, fetch_remote=False):
    """Resolves a local cached PNG icon: Arch swcatalog -> base pkg swcatalog -> explicit icon_url -> Flathub API."""
    c = cat.get(pkg, {})
    local_src = c.get("icon", "")
    if not local_src and pkg.endswith("-flathub"):
        local_src = cat.get(pkg[:-8], {}).get("icon", "")
    if local_src:
        p = (icon_png if convert else icon_ready)(local_src)
        if p:
            return p
    meta = meta or {}
    icon_url = meta.get("icon_url", "")
    if icon_url:
        p = remote_icon(icon_url) if fetch_remote else remote_icon_cached(icon_url)
        if p:
            return p
    fid = flathub_id_for(pkg, c, meta)
    if fid:
        fm = flathub_media(fid) if fetch_remote else flathub_media_cached(fid)
        ficon = (fm or {}).get("icon", "")
        if ficon:
            p = remote_icon(ficon) if fetch_remote else remote_icon_cached(ficon)
            if p:
                return p
    return ""


def cached_app_shots(pkg, cat, meta=None, limit=4):
    """Returns already-cached local screenshot paths for `pkg` without touching the network."""
    c = cat.get(pkg, {})
    meta = meta or {}
    raw = list(c.get("shots", []))
    if not raw and pkg.endswith("-flathub"):
        raw = list(cat.get(pkg[:-8], {}).get("shots", []))
    if meta.get("shots"):
        raw.extend(meta["shots"])
    if not raw:
        fid = flathub_id_for(pkg, c, meta)
        fm = flathub_media_cached(fid) if fid else None
        if fm and fm.get("shots"):
            raw.extend(fm["shots"])
    out_shots = []
    for x in raw[:limit]:
        p = shot_cached(x.get("url", ""))
        if p:
            out_shots.append({"path": p, "caption": x.get("caption", "")})
    return out_shots


def fetch_app_shots(pkg, cat, meta=None, limit=4):
    """Fetches real app screenshots: Arch swcatalog + curated webapp shots, falling back to Flathub when empty or 404."""
    c = cat.get(pkg, {})
    meta = meta or {}
    raw = list(c.get("shots", []))
    if not raw and pkg.endswith("-flathub"):
        raw = list(cat.get(pkg[:-8], {}).get("shots", []))
    if meta.get("shots"):
        raw.extend(meta["shots"])
    shots = []
    if raw:
        cand = raw[:limit]
        with ThreadPoolExecutor(min(4, len(cand))) as pool:
            paths = list(pool.map(shot, [x["url"] for x in cand]))
        shots = [{"path": p, "caption": x.get("caption", "")} for p, x in zip(paths, cand) if p]
    if not shots:
        fid = flathub_id_for(pkg, c, meta)
        if fid:
            fm_shots = flathub_media(fid).get("shots", [])[:limit]
            if fm_shots:
                with ThreadPoolExecutor(min(4, len(fm_shots))) as pool:
                    paths = list(pool.map(shot, [x["url"] for x in fm_shots]))
                shots = [{"path": p, "caption": x.get("caption", "")} for p, x in zip(paths, fm_shots) if p]
    return shots


def icon_png(src):
    """the catalogue's icons are JPEG XL, which Qt cannot read: converted once, kept"""
    if not src or not os.path.exists(src):
        return ""
    dst = os.path.join(CACHE, "icons", os.path.basename(src).rsplit(".", 1)[0] + ".png")
    if not os.path.exists(dst):
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        part = scratch(dst)
        try:
            subprocess.run(["magick", src, part], capture_output=True, timeout=30)
            if os.path.exists(part):
                os.replace(part, dst)
        finally:
            if os.path.exists(part):
                os.remove(part)
    return dst if os.path.exists(dst) else ""


# Pictures come from many sites, so one dead site is not "offline": give up only when two different hosts failed to connect and none has answered
FAILED_HOSTS, REACHED = set(), []


def offline():
    return len(FAILED_HOSTS) >= 2 and not REACHED


def shot_cached(url, wide=1600):
    """returns the local cached screenshot path if already downloaded, else "" (never touches the network)."""
    if not url:
        return ""
    name = hashlib.sha1(url.encode()).hexdigest()[:20] + ("" if wide == 1600 else f"-w{wide}")
    dst = os.path.join(CACHE, "shots", name + ".jpg")
    return dst if os.path.exists(dst) else ""


def shot(url, wide=1600):
    """a screenshot from the developer's own site, kept at most `wide` px wide as JPEG; "" when it cannot be had.
    Pictures shown across the whole window (the issue, an app's cover) are kept at up to 2560 px"""
    name = hashlib.sha1(url.encode()).hexdigest()[:20] + ("" if wide == 1600 else f"-w{wide}")
    dst = os.path.join(CACHE, "shots", name + ".jpg")
    if os.path.exists(dst):
        return dst
    host = urllib.parse.urlparse(url).netloc
    if offline() or host in FAILED_HOSTS:
        return ""
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    # per process and thread: the home and app backends, and the prefetch threads, can fetch the same picture at once
    me = f"{os.getpid()}.{threading.get_ident()}"
    raw = f"{dst}.{me}.download"
    tmp = f"{dst}.{me}.tmp.jpg"
    try:
        req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
        with urllib.request.urlopen(req, timeout=20) as r, open(raw, "wb") as f:
            f.write(r.read(40 * 1024 * 1024))
        REACHED.append(host)
        subprocess.run(["magick", raw + "[0]", "-resize", f"{wide}x>", "-quality", "88", tmp], capture_output=True, timeout=60)
        if os.path.exists(tmp):
            os.replace(tmp, dst)
    except urllib.error.HTTPError:
        REACHED.append(host)
    except OSError as e:
        if isinstance(e, urllib.error.URLError):
            FAILED_HOSTS.add(host)
    except Exception:
        pass
    finally:
        for p in (raw, tmp):
            if os.path.exists(p):
                os.remove(p)
    return dst if os.path.exists(dst) else ""


# ---- what the window gets ----------------------------------------------------------------------------------------

def image_size(path):
    """Fast pure-Python image dimensions for PNG, JPEG, and WebP (avoids spawning ImageMagick identify)."""
    if not path:
        return None
    try:
        with open(path, "rb") as f:
            head = f.read(32)
            if len(head) >= 24 and head[:8] == b"\x89PNG\r\n\x1a\n" and head[12:16] == b"IHDR":
                return struct.unpack(">II", head[16:24])
            if len(head) >= 30 and head[:4] == b"RIFF" and head[8:12] == b"WEBP":
                chunk = head[12:16]
                if chunk == b"VP8X":
                    w = 1 + int.from_bytes(head[24:27], "little")
                    h = 1 + int.from_bytes(head[27:30], "little")
                    return (w, h)
                if chunk == b"VP8 " and head[23:26] == b"\x9d\x01\x2a":
                    w, h = struct.unpack("<HH", head[26:30])
                    return (w & 0x3FFF, h & 0x3FFF)
                if chunk == b"VP8L" and head[20] == 0x2F:
                    bits = struct.unpack("<I", head[21:25])[0]
                    return ((bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1)
            if len(head) >= 2 and head[:2] == b"\xff\xd8":
                f.seek(2)
                while True:
                    b = f.read(1)
                    if not b:
                        break
                    while b == b"\xff":
                        b = f.read(1)
                    if not b:
                        break
                    marker = b[0]
                    if marker in (0xD8, 0xD9, 0x01) or 0xD0 <= marker <= 0xD7:
                        continue
                    seg = f.read(2)
                    if len(seg) < 2:
                        break
                    seg_len = struct.unpack(">H", seg)[0]
                    if marker in (0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF):
                        sof = f.read(5)
                        if len(sof) == 5:
                            h, w = struct.unpack(">HH", sof[1:5])
                            return (w, h)
                        break
                    if seg_len < 2:
                        break
                    f.seek(seg_len - 2, 1)
    except OSError:
        return None
    size = run(["identify", "-format", "%w %h", path]).split()
    return (int(size[0]), int(size[1])) if len(size) == 2 and size[0].isdigit() and size[1].isdigit() else None


def cropped(path, crop):
    """the part of a screenshot a featured picture shows (editorial.json gives it as fractions); kept beside it"""
    if not path or not crop:
        return path
    dst = path[:-4] + "-" + hashlib.sha1(json.dumps(crop).encode()).hexdigest()[:8] + ".jpg"
    if not os.path.exists(dst):
        dims = image_size(path)
        if not dims:
            return path
        w, h = dims
        x, y, cw, ch = (round(crop[0] * w), round(crop[1] * h), round(crop[2] * w), round(crop[3] * h))
        part = scratch(dst)
        subprocess.run(["magick", path, "-crop", f"{cw}x{ch}+{x}+{y}", "+repage", "-quality", "88", part], capture_output=True, timeout=60)
        if os.path.exists(part):
            os.replace(part, dst)
    return dst if os.path.exists(dst) else path


def tone(path):
    """the picture's tone, worked out once per picture and kept"""
    if not path:
        return ""
    store = os.path.join(CACHE, "tones.json")
    try:
        known = json.load(open(store))
    except (OSError, ValueError):
        known = {}
    if path in known:
        return known[path]
    known[path] = measure_tone(path)
    try:
        tmp = scratch(store + ".tmp")
        json.dump(known, open(tmp, "w")); os.replace(tmp, store)
    except OSError:
        pass
    return known[path]


def brightness(path):
    """how bright the top third of a picture is (0..1): the window's header thickens its glass over bright pictures"""
    if not path:
        return 0.5
    store = os.path.join(CACHE, "tones.json")
    try:
        known = json.load(open(store))
    except (OSError, ValueError):
        known = {}
    key = "bright:" + path
    if key not in known:
        v = run(["magick", path, "-gravity", "North", "-crop", "100%x33%+0+0", "+repage", "-colorspace", "Gray", "-format", "%[fx:mean]", "info:"])
        try:
            known[key] = round(float(v.strip()), 3)
        except ValueError:
            known[key] = 0.5
        try:
            tmp = scratch(store + ".tmp")
            json.dump(known, open(tmp, "w")); os.replace(tmp, store)
        except OSError:
            pass
    return known[key]


def aspect(path):
    dims = image_size(path) if path else None
    return round(dims[0] / dims[1], 4) if dims and dims[1] else 1.6


def cover(pkg, ed, cat):
    """an app's picture of its work, when the store has chosen one: the issue's crop (only the work, never toolbars)"""
    sp = next((x for x in ed.get("issue", []) if x.get("pkg") == pkg and x.get("crop")), None)
    if not sp:
        return ""
    urls = [x["url"] for x in cat.get(pkg, {}).get("shots", [])]
    url = next((u for u in urls if hashlib.sha1(u.encode()).hexdigest().startswith(sp.get("shot", "-"))), "")
    return cropped(shot(url, 2560), sp["crop"]) if url else ""


def issue_url(sp, cat):
    urls = [x["url"] for x in cat.get(sp["pkg"], {}).get("shots", [])]
    return next((u for u in urls if hashlib.sha1(u.encode()).hexdigest().startswith(sp.get("shot", "-"))), urls[0] if urls else "")


def issue(ed, cat, cached_only=False):
    """the front page as an issue: each spread with its picture cropped to the work, the picture's tone and brightness"""
    spreads = []
    getter = shot_cached if cached_only else shot
    for sp in ed.get("issue", []):
        sp = dict(sp)
        pkg = sp.get("pkg") or next((pk for _, pk in sp.get("say", []) if pk), "")
        if pkg:
            url = issue_url({"pkg": pkg, "shot": sp.get("shot", "-")}, cat)
            pic = cropped(getter(url, 2560), sp.get("crop")) if url else ""
            if not pic:
                cached = cached_app_shots(pkg, cat, limit=1)
                pic = cached[0]["path"] if cached else ""
            sp["picture"], sp["tone"], sp["bright"] = pic, tone(pic), brightness(pic)
            dims = image_size(pic) if pic else None
            sp["aspect"] = round(dims[0] / dims[1], 4) if dims and dims[1] else 1.6
            sp["px"] = dims[0] if dims else 0     # its width in pixels: a small picture is not stretched past ~1.2x
        spreads.append(sp)
    return spreads


def measure_tone(path):
    """a picture's own colour for the window to carry (a wash behind the page, the shade under words on it): of
    the picture's main colours, the one with the most colour in it that is neither near black nor near white"""
    if not path:
        return ""
    out_ = run(["magick", path, "-resize", "96x96", "-colors", "8", "-format", "%c", "histogram:info:-"], timeout=30)
    best, score = "", 0.0
    for line in out_.splitlines():
        m = re.search(r"(\d+):.*#([0-9A-Fa-f]{6})", line)
        if not m:
            continue
        n, hx = int(m.group(1)), m.group(2)
        r, g, b = (int(hx[i:i + 2], 16) / 255 for i in (0, 2, 4))
        hi, lo = max(r, g, b), min(r, g, b)
        light = (hi + lo) / 2
        sat = 0 if hi == lo else (hi - lo) / (1 - abs(2 * light - 1))
        if not 0.18 < light < 0.82:
            continue
        sc = n * (0.15 + sat) ** 2
        if sc > score:
            best, score = "#" + hx.lower(), sc
    return best


def editorial():
    return json.load(open(EDITORIAL))


PERMS = {}


def can_use(pkg):
    """what of the whole home folder, the network, the camera and the microphone the app's sandbox reaches, for its page to
    say ("Can use: your home folder, the network"). The person's own folders ("user-folders") have no words yet"""
    if not PERMS:
        try:
            PERMS.update(json.load(open(PERMISSIONS)))
        except (OSError, ValueError):
            pass
    p = dict(PERMS.get("default", {}), **PERMS.get("apps", {}).get(pkg, {}))
    return ((["your home folder"] if p.get("files") == "home" else []) + (["the network"] if p.get("network") else [])
            + [d for d in ("camera", "microphone") if d in p.get("devices", [])])


def icon_ready(src):
    """the converted icon if it is already there; never converts"""
    if not src:
        return ""
    dst = os.path.join(CACHE, "icons", os.path.basename(src).rsplit(".", 1)[0] + ".png")
    return dst if os.path.exists(dst) else ""


def unavailable_reason(pkg, avail, inst, resolved_src, arch=None, recipes=None, flathubs=None):
    """Plain reason an app cannot be installed right now: '' | 'offline' | 'arch' | 'unavailable'."""
    if resolved_src is not None or pkg in inst:
        return ""
    src_mod = load_sources()
    arch = arch or src_mod.current_arch()
    all_recipes = recipes if recipes is not None else src_mod.load_maker_recipes()
    if pkg in all_recipes and src_mod.maker_recipe_for(pkg, arch=arch, recipes=all_recipes) is None:
        _, why_err = src_mod.verify_recipe(all_recipes[pkg], arch=arch)
        if why_err == "arch":
            return "arch"
    fmap = flathubs if flathubs is not None else src_mod.flathub_by_pkg()
    if pkg in fmap and fmap[pkg].get("arches") and arch not in fmap[pkg]["arches"]:
        return "arch"
    if not avail:
        return "offline"
    if arch.startswith(("aarch64", "arm")):
        return "arch"
    return "unavailable"


KNOWN_CASE = {"vlc": "VLC", "gimp": "GIMP", "obs": "OBS", "kde": "KDE", "gtk": "GTK", "pdf": "PDF", "svg": "SVG", "3d": "3D", "gnome": "GNOME", "oss": "OSS", "mpv": "mpv", "btop": "btop", "ffmpeg": "FFmpeg"}

_DE_SUFFIX_RE = re.compile(r"\s+(?:on|for)\s+(?:GNOME|KDE(?:\s+Plasma)?|MATE|Xfce|elementary OS)\b", re.I)
_DE_PREFIX_RE = re.compile(r"^(?:KDE|GNOME|Enlightened|MATE|Xfce)\s+", re.I)
_FOREIGN_DE_PKGS = ("gnome-", "pantheon-", "eog", "eom")


def sanitize_summary(text):
    """Strips foreign desktop-environment branding from raw AppStream summaries."""
    s = str(text or "").strip()
    if not s:
        return ""
    s = _DE_SUFFIX_RE.sub("", s).strip()
    s = _DE_PREFIX_RE.sub("", s).strip()
    if s and s[0].islower():
        s = s[0].upper() + s[1:]
    return s


def disambiguate_names(apps):
    """Disambiguates colliding generic display names (e.g. multiple apps all titled 'Photos')."""
    counts = {}
    for a in apps:
        key = (a.get("name") or "").strip().lower()
        if key:
            counts[key] = counts.get(key, 0) + 1
    for a in apps:
        name = (a.get("name") or "").strip()
        if not name or counts.get(name.lower(), 0) <= 1:
            continue
        pkg = a.get("pkg") or ""
        tc = title_case_pkg(pkg)
        if name.lower() in tc.lower():
            a["name"] = tc
        else:
            a["name"] = f"{tc} {name}".strip()
    return apps

# Raw Linux plumbing, dev/Qt utilities, terminals, and generic DE duplicates superseded by Tacit's own native apps
# (Pinax, Viewer, Graphis, Activity, Settings, Apps, Help) — excluded from "Included with Tacit".
PLUMBING_PREFIXES = (
    "avahi", "bssh", "bvnc", "cmake", "qv4l2", "qvidcap", "v4l-utils",
    "linguist", "designer", "assistant", "qdbusviewer", "qt",
    "foot", "xterm", "uxterm", "lstopo", "hwloc", "htop", "btop", "nvtop", "xgps",
)
PLUMBING_EXACT = {"bssh", "bvnc", "qv4l2", "qvidcap", "xterm", "uxterm", "htop", "btop", "nvtop", "gpsd"}
REPLACED_DE_APPS = {
    "nautilus", "org.gnome.nautilus", "org.gnome.files", "dolphin", "org.kde.dolphin",
    "thunar", "thunar-bulk-rename", "nemo", "pcmanfm", "pcmanfm-qt", "caja", "yazi",
    "gnome-text-editor", "org.gnome.texteditor", "gedit", "org.gnome.gedit",
    "kate", "org.kde.kate", "kwrite", "org.kde.kwrite", "mousepad", "pluma", "xed", "nvim", "vim",
    "loupe", "org.gnome.loupe", "eog", "org.gnome.eog", "gwenview", "org.kde.gwenview",
    "feh", "imv", "imv-dir", "evince", "org.gnome.evince", "papers", "org.gnome.papers",
    "okular", "org.kde.okular", "zathura", "org.pwmt.zathura",
    "totem", "org.gnome.totem", "showtime", "org.gnome.showtime",
    "gnome-system-monitor", "org.gnome.systemmonitor", "plasma-systemmonitor", "org.kde.plasma-systemmonitor",
    "gnome-control-center", "org.gnome.settings", "systemsettings",
    "gnome-software", "org.gnome.software", "discover", "org.kde.discover", "yelp",
    "pavucontrol", "pavucontrol-qt", "blueman", "blueman-manager", "nm-connection-editor", "swappy",
}
PLUMBING_NAME_RE = re.compile(
    r"^(?:avahi\b|qt\s*(?:\d|linguist|designer|assistant|v4l2|qdbusviewer|qvidcap)|cmake\b|foot\b|u?xterm\b|lstopo\b|htop\b|btop\b|nvtop\b|xgps\b)",
    re.I,
)
PLUMBING_ONLY_CATS = {"System", "Settings", "ConsoleOnly", "HardwareSettings", "DesktopSettings", "Monitor", "TerminalEmulator", "Core"}


def title_case_pkg(pkg):
    """Readable display-name fallback when neither editorial nor AppStream supplies a title."""
    s = str(pkg or "").strip()
    if not s:
        return ""
    if any(ch.isupper() for ch in s):
        return s
    parts = [p for p in re.split(r"[-_]+", s) if p]
    return " ".join(KNOWN_CASE.get(p.lower(), p[:1].upper() + p[1:]) for p in parts)


def _desktop_search_dirs():
    """XDG priority search dirs for .desktop entries (including Tacit overrides before /usr/share)."""
    home = os.path.expanduser("~")
    data_home = os.environ.get("XDG_DATA_HOME") or os.path.join(home, ".local/share")
    data_dirs = [d for d in (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":") if d]
    overrides_dir = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../session/overrides/applications"))
    dirs = [os.path.join(data_home, "applications"), overrides_dir]
    dirs.extend(os.path.join(d, "applications") for d in data_dirs)
    return dirs


def read_desktop_entry(desktop_id):
    """Reads Terminal, NoDisplay, Hidden, and Categories from the highest-priority .desktop entry."""
    if not desktop_id:
        return {}
    fname = desktop_id if desktop_id.endswith(".desktop") else f"{desktop_id}.desktop"
    for d in _desktop_search_dirs():
        path = os.path.join(d, fname)
        if os.path.isfile(path):
            res = {}
            in_entry = False
            try:
                with open(path, encoding="utf-8", errors="replace") as f:
                    for raw in f:
                        line = raw.strip()
                        if not line or line.startswith("#"):
                            continue
                        if line.startswith("["):
                            in_entry = line == "[Desktop Entry]"
                            continue
                        if not in_entry or "=" not in line:
                            continue
                        k, v = line.split("=", 1)
                        k, v = k.strip(), v.strip()
                        if k in ("Terminal", "NoDisplay", "Hidden"):
                            res[k] = v.lower() == "true"
                        elif k == "Categories":
                            res["Categories"] = [x for x in v.split(";") if x]
            except OSError:
                return {}
            return res
    return {}


def is_plumbing_app(pkg, cat_entry=None, desktop_info=None):
    """Returns True for raw Linux plumbing/dev/Qt/terminal/system stubs and replaced generic DE duplicates."""
    cat_entry = cat_entry or {}
    pkg_l = str(pkg or "").strip().lower()
    desktop = str(cat_entry.get("desktop") or "").strip()
    desk_stem = re.sub(r"\.desktop$", "", desktop.lower())
    desk_tail = desk_stem.rsplit(".", 1)[-1] if desk_stem else ""
    for cand in (pkg_l, desk_stem, desk_tail):
        if cand and (cand in PLUMBING_EXACT or cand in REPLACED_DE_APPS or any(cand.startswith(p) for p in PLUMBING_PREFIXES)):
            return True
    name = str(cat_entry.get("name") or "").strip()
    if name and PLUMBING_NAME_RE.match(name):
        return True
    dinfo = desktop_info if desktop_info is not None else read_desktop_entry(desktop)
    if dinfo.get("Terminal") or dinfo.get("NoDisplay") or dinfo.get("Hidden"):
        return True
    cats = [c.strip() for c in (cat_entry.get("categories") or dinfo.get("Categories") or []) if c.strip()]
    if cats and set(cats).issubset(PLUMBING_ONLY_CATS):
        return True
    return False


def info(pkg, cat, ed, avail, inst, owned, f=None, icon=True, fetch_remote=False, arch=None, recipes=None, webapps=None, flathubs=None, webapps_inst=None, flathubs_inst=None):
    src_mod = load_sources()
    arch = arch or src_mod.current_arch()
    all_recipes = recipes if recipes is not None else src_mod.load_maker_recipes()
    wmap = webapps if webapps is not None else src_mod.THYRIS_WEBAPPS
    fmap = flathubs if flathubs is not None else src_mod.flathub_by_pkg()
    w_inst = webapps_inst if webapps_inst is not None else src_mod.installed_webapps()
    f_inst = flathubs_inst if flathubs_inst is not None else src_mod.flathub_installed()

    c = cat.get(pkg, {})
    e = ed["apps"].get(pkg, {})
    names = [pkg] + e.get("also", [])
    have = next((n for n in names if n in inst), "")
    f = f or {}

    resolved = src_mod.resolve_source(pkg, avail, arch=arch, recipes=all_recipes, webapps=wmap, flathubs=fmap)
    if have:
        if pkg in w_inst:
            effective = "thyris_webapp"
        elif pkg in f_inst:
            effective = "flathub"
        elif pkg in bundles():
            effective = bundle_source(pkg)
        elif pkg in owned:
            effective = "arch_bundle"
        else:
            effective = "system"
    else:
        effective = resolved or ""

    recipe = src_mod.maker_recipe_for(pkg, arch=arch, recipes=all_recipes) if effective == "maker_recipe" else None
    webapp = wmap.get(pkg) if effective == "thyris_webapp" else None
    fb = fmap.get(pkg) if effective == "flathub" else None
    meta = recipe or webapp or fb or {}
    media_meta = meta or wmap.get(pkg) or fmap.get(pkg) or {}

    if effective == "thyris_webapp":
        desktop = f"{src_mod.webapp_desktop_id(pkg)}.desktop"
    elif effective == "flathub" and fb:
        desktop = f"{fb['app_id']}.desktop"
    else:
        desktop = c.get("desktop", "") or bundle_desktop(pkg)

    if effective == "thyris_webapp":
        can = ["the network"]
    elif effective == "flathub":
        can = ["the network"]
    elif effective == "system":
        can = ["full system access"]
    else:
        can = can_use(pkg)

    avail_now = (resolved is not None) or bool(have)
    reason = "" if avail_now else unavailable_reason(pkg, avail, inst, resolved, arch=arch, recipes=all_recipes, flathubs=fmap)
    version = (have and bundle_version(pkg)) or (recipe["version"] if recipe else "") or f.get("version", "")
    lic_free = meta["free"] if "free" in meta and not c.get("license") and not f.get("licenses") else free_license(c.get("license") or f.get("licenses", ""))

    return {
        "pkg": pkg,
        "name": e.get("name") or c.get("name") or media_meta.get("name") or title_case_pkg(pkg),
        "line": e.get("line") or sanitize_summary(c.get("summary")) or media_meta.get("line", ""),
        "like": e.get("like") or media_meta.get("like", ""),
        "developer": c.get("developer") or media_meta.get("developer", ""),
        "icon": resolve_icon(pkg, cat, media_meta, convert=icon, fetch_remote=fetch_remote),
        "glyph": media_meta.get("glyph", ""),
        "desktop": desktop,
        "available": avail_now,
        "unavailableReason": reason,
        "installed": bool(have),
        "installedAs": have,
        "version": version,
        "download": f.get("download", 0) or meta.get("download", 0),
        "size": f.get("size", 0) or meta.get("size", 0),
        "free": lic_free,
        "removable": bool(have) and pkg in owned,
        "source": effective,
        "sourceLabel": src_mod.SOURCE_LABELS.get(effective, ""),
        "nativeX86Only": bool(media_meta.get("native_x86_only")),
        "can": can,
    }


def _build_home_page(ed, cat, apps, windows, cached_only=False):
    src_mod = load_sources()
    getter = shot_cached if cached_only else shot
    def first_shot(p):
        return next((s for s in (getter(x["url"]) for x in cat.get(p, {}).get("shots", [])[:2]) if s), "")
    feature = dict(ed["feature"], picture=cropped(first_shot(ed["feature"]["pkg"]), ed["feature"].get("crop")))
    feature["tone"] = tone(feature["picture"])
    picks = [{"pkg": p, "picture": cropped(first_shot(p), ed["apps"].get(p, {}).get("crop"))} for p in ed["picks"]]
    for pk in picks:
        pk["tone"] = tone(pk["picture"])
    return {
        "arch": src_mod.current_arch(),
        "feature": feature,
        "picks": picks,
        "issue": issue(ed, cat, cached_only=cached_only),
        "jobs": ed["jobs"],
        "apps": apps,
        "windows": windows,
        "installed": sorted(
            p for p in apps
            if apps[p]["installed"] and (apps[p]["removable"] or p in ed.get("apps", {}) or not is_plumbing_app(p, cat.get(p)))
        ),
        "restartNeeded": restart_needed(),
        "waiting": bundles_waiting(),
        "flathubEnabled": src_mod.flathub_opted_in(),
        "flatpakAvailable": src_mod.flatpak_available(),
    }


def home():
    src_mod = load_sources()
    cache_path = os.path.join(CACHE, "home.json")
    with ThreadPoolExecutor(3) as pool:
        f_avail = pool.submit(available)
        f_inst = pool.submit(installed)
        f_flat = pool.submit(src_mod.flathub_installed)
        ed, cat = editorial(), load_index()
        recipes = src_mod.load_maker_recipes()
        wmap, fmap = src_mod.THYRIS_WEBAPPS, src_mod.flathub_by_pkg()
        w_inst = src_mod.installed_webapps()
        bnd = bundles()
        avail = f_avail.result()
        inst = f_inst.result()
        f_inst_map = f_flat.result()
    owned = bnd | got() | set(w_inst) | set(f_inst_map)
    arch = src_mod.current_arch()

    other_cat = {
        p for p in (set(cat) & inst)
        if p in owned or p in ed.get("apps", {}) or not is_plumbing_app(p, cat.get(p))
    }
    pkgs = sorted(
        {p for j in ed["jobs"] for p in j["pkgs"]}
        | set(ed["picks"])
        | {ed["feature"]["pkg"]}
        | {sp["pkg"] for sp in ed.get("issue", []) if sp.get("pkg")}
        | {pk for sp in ed.get("issue", []) for _, pk in sp.get("say", []) if pk}
        | bnd
        | (got() & inst)
        | set(wmap)
        | set(recipes)
        | set(fmap)
        | other_cat
    )
    f = facts([p for p in pkgs if p in avail])
    apps = {
        p: info(p, cat, ed, avail, inst, owned, f.get(p), arch=arch, recipes=recipes,
                webapps=wmap, flathubs=fmap, webapps_inst=w_inst, flathubs_inst=f_inst_map)
        for p in pkgs
    }
    windows = None
    for path in (os.environ.get("STORE_WINDOWS_APPS", ""), os.path.expanduser("~/.local/state/tacit-setup/windows-apps.json")):
        if path and os.path.exists(path):
            try:
                windows = json.load(open(path))
            except (OSError, ValueError):
                continue
            break

    page = _build_home_page(ed, cat, apps, windows, cached_only=True)
    try:
        src_mod.write_json_atomic(cache_path, page)
    except OSError:
        pass
    out(page)

    # Background pass: fetch only missing screenshots + missing remote app icons, emitting line 2 only if new artwork arrived.
    wanted = [(x["url"], 1600) for p in [ed["feature"]["pkg"]] + list(ed["picks"]) for x in cat.get(p, {}).get("shots", [])[:1]]
    wanted += [(issue_url(sp, cat), 2560) for sp in ed.get("issue", []) if sp.get("pkg")]
    missing = [uw for uw in dict.fromkeys(wanted) if uw[0] and not shot_cached(*uw)]
    missing_icons = []
    if avail and not offline():
        for p in pkgs:
            if apps[p]["icon"]:
                continue
            mm = wmap.get(p) or fmap.get(p) or recipes.get(p) or {}
            if mm.get("icon_url") or flathub_id_for(p, cat.get(p), mm):
                missing_icons.append((p, mm))
    if missing or missing_icons:
        fetched_shots = []
        fetched_icons = []
        with ThreadPoolExecutor(6) as pool:
            f_shots = [pool.submit(shot, *uw) for uw in missing]
            f_icons = [(p, pool.submit(resolve_icon, p, cat, mm, True, True)) for p, mm in missing_icons]
            fetched_shots = [fut.result() for fut in f_shots]
            for p, fut in f_icons:
                ic = fut.result()
                if ic:
                    apps[p]["icon"] = ic
                    fetched_icons.append(ic)
        if any(fetched_shots) or fetched_icons:
            page2 = _build_home_page(ed, cat, apps, windows, cached_only=True)
            try:
                src_mod.write_json_atomic(cache_path, page2)
            except OSError:
                pass
            out(page2)


# words that carry no meaning in "what do you want to do?"
QUIET = set("i im i'm want wanna to a an the my me some for with and of on in do can how something app apps program programs "
            "software tool tools thing things like need get make let lets please".split())
# what people say -> the catalogue's own categories (freedesktop main and additional categories)
SAYS = {
    "game": ["Game"], "games": ["Game"], "play": ["Game"], "gaming": ["Game"],
    "music": ["Audio", "Music"], "listen": ["Audio", "Player"], "song": ["Audio"], "songs": ["Audio"], "podcast": ["Audio"],
    "video": ["Video"], "videos": ["Video"], "watch": ["Video", "Player"], "film": ["Video"], "films": ["Video"], "movie": ["Video"], "movies": ["Video"],
    "photo": ["Photography", "Graphics"], "photos": ["Photography", "Graphics"], "picture": ["Graphics"], "pictures": ["Graphics"],
    "draw": ["RasterGraphics", "VectorGraphics"], "paint": ["RasterGraphics"], "3d": ["3DGraphics"],
    "write": ["WordProcessor", "TextEditor"], "document": ["WordProcessor", "Office"], "documents": ["WordProcessor", "Office"],
    "word": ["WordProcessor", "Office"], "docs": ["WordProcessor", "Office"],
    "spreadsheet": ["Spreadsheet"], "excel": ["Spreadsheet", "Office"], "sheets": ["Spreadsheet", "Office"], "calc": ["Spreadsheet", "Office"],
    "slides": ["Presentation"], "powerpoint": ["Presentation", "Office"], "office": ["Office"],
    "code": ["Development", "IDE"], "coding": ["Development", "IDE"], "programming": ["Development", "IDE"],
    "chat": ["Chat", "InstantMessaging"], "call": ["Telephony", "VideoConference", "InstantMessaging"], "message": ["InstantMessaging"],
    "mail": ["Email"], "email": ["Email"], "browse": ["WebBrowser"], "web": ["WebBrowser"], "internet": ["WebBrowser"],
    "record": ["Recorder", "AudioVideo"], "stream": ["AudioVideo"], "learn": ["Education"], "study": ["Education"],
    "money": ["Finance"], "budget": ["Finance"], "science": ["Science"], "map": ["Maps"], "maps": ["Maps"],
}


def plain(t):
    return re.sub(r"[^a-z0-9 ]", "", t.lower())


def scores(q, cat, ed, avail, inst, recipes=None, webapps=None, flathubs=None):
    src_mod = load_sources()
    arch = src_mod.current_arch()
    all_recipes = recipes if recipes is not None else src_mod.load_maker_recipes()
    wmap = webapps if webapps is not None else src_mod.THYRIS_WEBAPPS
    fmap = flathubs if flathubs is not None else src_mod.flathub_by_pkg()

    words = [w for w in plain(q).split() if w not in QUIET] or plain(q).split()
    whole = " ".join(words)
    candidates = {}
    for pkg, c in cat.items():
        if pkg in avail or pkg in inst:
            if pkg != whole and is_plumbing_app(pkg, c):
                continue
            candidates[pkg] = c
    for pkg, raw in all_recipes.items():
        if pkg not in candidates and src_mod.maker_recipe_for(pkg, arch=arch, recipes=all_recipes) is not None:
            candidates[pkg] = {
                "name": raw.get("name", pkg), "summary": raw.get("line", ""),
                "keywords": raw.get("keywords", []), "categories": raw.get("categories", []),
            }
    for pkg, w in wmap.items():
        if pkg not in candidates or w.get("arch_conflict"):
            candidates[pkg] = {
                "name": w["name"], "summary": w.get("line", ""),
                "keywords": w.get("keywords", []), "categories": w.get("categories", []),
            }
    for pkg, fb in fmap.items():
        base_pkg = pkg[:-8] if pkg.endswith("-flathub") else ""
        if base_pkg and base_pkg in candidates and base_pkg not in wmap:
            continue
        if pkg not in candidates and (not fb.get("arches") or arch in fb["arches"]):
            candidates[pkg] = {
                "name": fb["name"], "summary": fb.get("line", ""),
                "keywords": fb.get("keywords", []), "categories": fb.get("categories", []),
            }

    scored = []
    for pkg, c in candidates.items():
        name, summ = plain(c.get("name", "")), plain(c.get("summary", ""))
        ed_app = ed.get("apps", {}).get(pkg, {})
        ed_like = plain(ed_app.get("like", "") or wmap.get(pkg, {}).get("like", "") or fmap.get(pkg, {}).get("like", ""))
        ed_line = plain(ed_app.get("line", ""))
        like_words = set(ed_like.split())
        name_words = set(name.split())
        keys = [plain(k) for k in c.get("keywords", [])]
        cats = set(c.get("categories", []))
        s = 0
        if whole and (name == whole or pkg == whole or plain(pkg) == whole):
            s += 12
        for w in words:
            stem = w[:-1] if len(w) > 3 and w.endswith("s") else w
            if name == w or name.startswith(w):
                s += 6
            elif w in name_words or stem in name_words:
                s += 5
            elif stem in name:
                s += 3
            if w in like_words or stem in like_words:
                s += 5
            if any(k == w or k == stem or stem in k for k in keys):
                s += 3
            if stem in summ or (ed_line and stem in ed_line):
                s += 2
            if cats & set(SAYS.get(w, [])):
                s += 3
        if s and (pkg in ed["apps"] or pkg in wmap):
            s += 2
        if s and any(pkg == pfx or pkg.startswith(pfx) for pfx in _FOREIGN_DE_PKGS):
            s = max(1, s - 3)
        if s:
            scored.append((-s, name, pkg))
    scored.sort()
    return [p for _, _, p in scored[:24]]


def search(words):
    q = " ".join(words).lower().strip()
    if not q:
        return out({"query": q, "apps": [], "done": True})
    ed, cat, avail, inst = editorial(), load_index(), available(), installed()
    owned = owned_apps()
    apps = disambiguate_names([info(p, cat, ed, avail, inst, owned) for p in scores(q, cat, ed, avail, inst)])
    out({"query": q, "apps": apps, "done": True})


def serve():
    """one backend for the whole time the window is open: a search is answered from memory, the package lists are read
    again only when pacman's databases change, and icons that are not converted yet arrive in a second answer"""
    import threading, queue
    src_mod = load_sources()
    state = {"ed": None, "ed_m": 0, "cat": None, "stamp": None, "avail": set(), "inst": set(), "owned": set()}
    def stamp():
        sync_dir = "/var/lib/pacman/sync"
        sync_dbs = [os.path.join(sync_dir, f) for f in os.listdir(sync_dir) if f.endswith(".db")] if os.path.isdir(sync_dir) else []
        paths = ["/var/lib/pacman/local", BUNDLES, GOT, src_mod.WEBAPPS_DIR, src_mod.FLATHUB_GOT, src_mod.RECIPES_FILE] + sync_dbs
        return [os.path.getmtime(p) for p in paths if os.path.exists(p)]
    def fresh():
        m = os.path.getmtime(EDITORIAL)
        if state["ed"] is None or m != state["ed_m"]:
            state["ed"], state["ed_m"] = editorial(), m
        if state["cat"] is None:
            state["cat"] = load_index()
        st = stamp()
        if st != state["stamp"]:
            state["stamp"], state["avail"], state["inst"] = st, available(), installed()
            state["owned"] = owned_apps()
    lock, latest, icons = threading.Lock(), {"q": None, "pkgs": []}, queue.Queue()
    def answer(q, pkgs):
        cat, ed = state["cat"], state["ed"]
        wmap, fmap = src_mod.THYRIS_WEBAPPS, src_mod.flathub_by_pkg()
        apps = []
        for p in pkgs:
            a = info(p, cat, ed, state["avail"], state["inst"], state["owned"], icon=False, webapps=wmap, flathubs=fmap)
            mm = wmap.get(p) or fmap.get(p) or {}
            if not a["icon"] and (cat.get(p, {}).get("icon") or mm.get("icon_url") or flathub_id_for(p, cat.get(p), mm)):
                icons.put(p)
            apps.append(a)
        disambiguate_names(apps)
        with lock:
            out({"query": q, "apps": apps, "done": True})
    def convert():
        wmap, fmap = src_mod.THYRIS_WEBAPPS, src_mod.flathub_by_pkg()
        while True:
            p = icons.get()
            mm = wmap.get(p) or fmap.get(p) or {}
            resolve_icon(p, state["cat"], mm, convert=True, fetch_remote=True)
            with lock:
                q, pkgs = latest["q"], latest["pkgs"]
            if p in pkgs and icons.empty():
                answer(q, pkgs)
    threading.Thread(target=convert, daemon=True).start()
    for line in sys.stdin:
        try:
            req = json.loads(line)
        except ValueError:
            continue
        if req.get("op") != "search":
            continue
        q = str(req.get("q", "")).lower().strip()
        if not q:
            out({"query": q, "apps": [], "done": True}); continue
        try:
            fresh()
            pkgs = scores(q, state["cat"], state["ed"], state["avail"], state["inst"])
            with lock:
                latest["q"], latest["pkgs"] = q, pkgs
            answer(q, pkgs)
        except Exception as e:      # a list being rewritten by an update: this search finds nothing, the next one tries again
            print(f"stored: search {q!r}: {e}", file=sys.stderr, flush=True)
            out({"query": q, "apps": [], "done": True})


def targets(pkg):
    """what installing `pkg` would download: [(name, MB, url)]"""
    res = []
    for line in run(["pacman", "-Sp", "--print-format", "%n %s %l", pkg], timeout=120).splitlines():
        parts = line.split()
        if len(parts) == 3 and parts[1].isdigit():
            res.append((parts[0], round(int(parts[1]) / 1e6), parts[2]))
    return res


def gone(urls):
    """the files the server no longer has. This computer's list of packages is only refreshed by a system update; once
    the server has moved on, the versions it names are deleted there (403/404) and installing them cannot work"""
    def status(u):
        try:
            req = urllib.request.Request(u, method="HEAD", headers={"User-Agent": "Tacit Apps"})
            with urllib.request.urlopen(req, timeout=8) as r:
                return r.status
        except urllib.error.HTTPError as e:
            return e.code
        except Exception:
            return 0        # no answer: not proof that it is gone (offline is said when installing)
    with ThreadPoolExecutor(8) as pool:
        return [u for u, code in zip(urls, pool.map(status, urls)) if code in (403, 404, 410)]


def pending(pkg=""):
    """what getting `pkg` together with the waiting updates would bring: the updates' count and size and the app's own, from
    this computer's package list, which Tacit's updater keeps fresh as root (no password; nothing is refreshed here)"""
    def sizes(args):
        out_ = []
        for line in run(["pacman", *args, "--print-format", "%n %s %l"], timeout=120).splitlines():
            parts = line.split()
            if len(parts) == 3 and parts[1].isdigit():
                out_.append((parts[0], int(parts[1]), parts[2].startswith("file://")))   # file:// = already downloaded
        return out_
    ups = sizes(["-Sup"])
    app = [x for x in sizes(["-Sp", pkg]) if x[0] not in {n for n, _, _ in ups}] if pkg else []
    mb = lambda xs: round(sum(sz for _, sz, _ in xs) / 1e6)
    return {"updates": len(ups), "updatesMB": mb(ups), "appMB": mb(app),
            "toDownloadMB": mb([x for x in ups + app if not x[2]])}


def recipe_install(pkg):
    """Installs `pkg` from a pinned SHA-256 maker recipe into a Tacit bundle."""
    log = os.path.join(os.path.expanduser("~"), ".cache/tacit-store/bundle.log")
    os.makedirs(os.path.dirname(log), exist_ok=True)
    proc = subprocess.Popen(BUNDLE + ["install-recipe", pkg], stdout=subprocess.PIPE, stderr=open(log, "w"), text=True, errors="replace")
    STOP["child"] = proc
    result = "failed"
    for line in proc.stdout:
        try:
            j = json.loads(line)
        except ValueError:
            continue
        st = j.get("step")
        if st == "get":
            out({"progress": 0.1, "phase": "Downloading verified package"})
        elif st == "fetch":
            out({"progress": 0.65, "phase": "Verified checksum"})
        elif st in ("unpack", "caches"):
            out({"progress": 0.85 if st == "unpack" else 0.95, "phase": "Installing"})
        elif st == "done":
            result = "ok"
        elif st == "refused":
            result = {"installed": "ok"}.get(j["why"], j["why"])
    proc.wait()
    STOP["child"] = None
    return "stopped" if STOP["asked"] and result not in ("ok", "stopped") else result


def plan(pkg, inst, ask=True, avail=None):
    """whether `pkg` can be got now, and if not why, in the window's words"""
    src_mod = load_sources()
    arch = src_mod.current_arch()
    av = avail if avail is not None else available()
    resolved = src_mod.resolve_source(pkg, av, arch=arch)
    if resolved == "maker_recipe":
        rec = src_mod.maker_recipe_for(pkg, arch=arch)
        return {"can": True, "count": 1, "download": rec.get("download", 0), "need": rec.get("size", 0), "source": "maker_recipe"}
    if resolved == "thyris_webapp":
        return {"can": True, "count": 1, "download": 0, "need": 0, "source": "thyris_webapp"}
    if resolved == "flathub":
        fb = src_mod.flathub_by_pkg()[pkg]
        if not src_mod.flatpak_available():
            return {"can": False, "why": "flathub_unavailable", "count": 0, "source": "flathub"}
        if not src_mod.flathub_opted_in():
            return {
                "can": False,
                "why": "flathub_optin",
                "count": 1,
                "source": "flathub",
                "sourceLabel": src_mod.SOURCE_LABELS["flathub"],
                "appId": fb["app_id"],
                "name": fb["name"],
            }
        return {"can": True, "count": 1, "download": 0, "need": 0, "source": "flathub", "sourceLabel": src_mod.SOURCE_LABELS["flathub"]}
    return bundle_plan(pkg) or system_plan(pkg, inst, ask)


def system_plan(pkg, inst, ask=True):
    """the same for an install through pacman"""
    t = targets(pkg)
    if not t:
        return {"can": False, "why": "unavailable", "count": 0}
    upgrades = [n for n, _, _ in t if n in inst and n != pkg]
    waiting = run(["pacman", "-Qu"]).strip() != ""
    if upgrades or waiting or gone([u for _, _, u in t]):
        # the app needs the waiting updates with it (or this computer's list is out of date): say what that brings
        return dict({"can": False, "why": "update", "count": len(t)}, **(pending(pkg) if ask else {}))
    f = facts([n for n, _, _ in t])
    need = sum(f.get(n, {}).get("size", 0) for n, _, _ in t)
    free = shutil.disk_usage("/").free // 1_000_000
    if need + 500 > free:
        return {"can": False, "why": "space", "count": len(t), "need": need, "freeMB": free}
    return {"can": True, "count": len(t), "download": sum(s for _, s, _ in t), "need": need}


def app(pkg, with_plan=True):
    src_mod = load_sources()
    ed, cat, avail, inst = editorial(), load_index(), available(), installed()
    owned = owned_apps()
    f = facts([pkg]) if pkg in avail else {}
    a = info(pkg, cat, ed, avail, inst, owned, f.get(pkg), fetch_remote=False)
    c = cat.get(pkg, {})
    meta = src_mod.maker_recipe_for(pkg) or src_mod.THYRIS_WEBAPPS.get(pkg) or src_mod.flathub_by_pkg().get(pkg) or {}

    def apply_shots(shots):
        a["shots"] = shots
        work = cover(pkg, ed, cat) or (cropped(shots[0]["path"], ed["apps"][pkg]["crop"]) if shots and ed["apps"].get(pkg, {}).get("crop") else "")
        a["hero"] = work or (shots[0]["path"] if shots else "")
        a["heroWork"] = bool(work)
        a["heroAspect"] = aspect(a["hero"]) if a["hero"] else 1.6
        a["tone"] = tone(a["hero"] or a["icon"])

    desc = c.get("description", [])[:2]
    if not desc and a.get("source") == "thyris_webapp":
        if meta.get("native_x86_only") and src_mod.current_arch().startswith(("aarch64", "arm")):
            desc = [f"{a['name']} does not publish a native Linux ARM desktop app yet. Adding it creates a standalone web app window with no browser clutter in your launcher."]
        else:
            desc = [f"Standalone web app — opens {a['name']} in its own clean window with no browser clutter, and adds it to your launcher. No desktop download required."]
    elif not desc and a.get("source") == "flathub":
        desc = [f"{meta.get('line', a.get('line', ''))} Installed from Flathub only when you turn on Flathub fallback."]
    elif not desc and meta.get("line"):
        desc = [meta["line"]]
    a["description"] = desc
    rel = c.get("release")
    # "what's new" only for the version this computer would get: the catalogue can lag the repos
    a["whatsNew"] = [n for n in rel["notes"] if len(n) > 24][:2] if rel and a["version"] and rel["version"] and a["version"].startswith(rel["version"]) else []
    a["homepage"] = c.get("homepage") or meta.get("homepage", "")

    # Fast line 1 from local cache so the detail page paints immediately with no blank loading stall.
    cached_shots = cached_app_shots(pkg, cat, meta, limit=4)
    apply_shots(cached_shots)
    out(a)

    # Fetch any missing icon or screenshots, plus the install plan, then emit the complete record.
    if not a["icon"]:
        a["icon"] = resolve_icon(pkg, cat, meta, convert=True, fetch_remote=True)
    full_shots = fetch_app_shots(pkg, cat, meta, limit=4)
    apply_shots(full_shots)
    if not with_plan:
        if full_shots != cached_shots:
            out(a)
        return      # a job's hero picture needs no plan, which parses the repo lists
    a["plan"] = (
        {"can": False, "why": "installed"}
        if a["installed"]
        else (plan(pkg, inst, avail=avail) if a["available"] else {"can": False, "why": a.get("unavailableReason") or "unavailable"})
    )
    out(a)


PKEXEC = ["pkexec", "--disable-internal-agent", "/usr/bin/env", "LC_ALL=C", "/usr/bin/stdbuf", "-oL", "/usr/bin/pacman"]


def why(code, lines):
    text = "\n".join(lines[-30:]).lower()
    if code == 126:      # pkexec: the password dialog was dismissed
        return "cancelled"
    if code == 127:      # pkexec: no authorisation (a wrong password, an account that may not, no agent)
        return "denied"
    if "unable to lock database" in text:
        return "busy"
    if "returned error: 403" in text or "returned error: 404" in text or "returned error: 410" in text:
        return "update"
    if "failed retrieving file" in text or "could not resolve" in text or "failed to download" in text:
        return "offline"
    if "not enough free disk space" in text:
        return "space"
    return "failed"


def install(pkg, everything=False, allow_flathub=False):
    signal.signal(signal.SIGTERM, on_term)
    try:
        install_(pkg, everything, allow_flathub=allow_flathub)
    except Stopped:
        out({"result": "stopped"})


def install_(pkg, everything=False, allow_flathub=False):
    """get one app in strict source priority order:
    1. Arch bundle / pacman  2. Pinned maker recipe  3. Thyris web app  4. Opt-in Flathub fallback."""
    src_mod = load_sources()
    inst = installed()
    if pkg in inst:
        return out({"result": "ok"})
    if not everything:
        av = available()
        fmap = src_mod.flathub_by_pkg()
        resolved = src_mod.resolve_source(pkg, av, flathubs=fmap)
        if resolved == "maker_recipe":
            return out({"result": recipe_install(pkg)})
        if resolved == "thyris_webapp":
            out({"progress": 0.45, "phase": "Creating app launcher"})
            icon_p = resolve_icon(pkg, load_index(), src_mod.THYRIS_WEBAPPS[pkg], convert=True, fetch_remote=True)
            res = src_mod.install_webapp(pkg, icon_path=icon_p or None)
            if res.get("result") == "ok":
                out({"progress": 1.0, "phase": "Ready"})
            return out(res)
        if resolved == "flathub":
            return out(src_mod.install_flathub(pkg, fmap[pkg], allow_flathub=allow_flathub, emit=out))
        r = bundle_install(pkg)
        # keys older than the packages' signatures: the updates bring the new ones, and the app comes in the same step
        if r == "keys":
            return out({"result": "update", "plan": dict({"can": False, "why": "update", "count": 1}, **pending(pkg))})
        if r != "system" and r != "unavailable":
            return out({"result": r})
    if everything:
        p = {"count": 40}
    else:
        p = system_plan(pkg, inst)
        if not p["can"]:
            return out({"result": p["why"], "plan": p})
    total, dl, done_inst, n = max(1, p["count"]), 0, 0, 0
    what = "updates " if everything else ""
    out({"progress": 0.02, "phase": "Waiting for your password"})
    args = ["-Syu", "--noconfirm", "--needed", pkg] if everything else ["-S", "--noconfirm", "--needed", pkg]
    proc = subprocess.Popen(PKEXEC + args, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
    STOP["child"] = proc
    lines, begun = [], False
    for line in proc.stdout:
        line = line.rstrip()
        lines.append(line)
        if not begun:
            # pacman's first line: the password was given and pacman runs as root from here, so Stop is withdrawn
            begun, STOP["firm"] = True, True
            out({"progress": 0.04, "phase": "Starting", "stop": False})
        m = re.match(r"Packages \((\d+)\)", line)
        if m:
            total = max(1, int(m.group(1)))
        if line.startswith(":: Synchronizing package databases"):
            out({"progress": 0.03, "phase": "Getting the latest list"})
        elif line.endswith("downloading...") or re.search(r"\sdownloading\b", line):
            dl += 1
            out({"progress": 0.05 + 0.6 * min(dl, total) / total, "phase": f"Downloading {what}{min(dl, total)} of {total}"})
        elif line.startswith(":: Processing package changes"):
            out({"progress": 0.7, "phase": "Installing"})
        else:
            m = re.match(r"\(\s*(\d+)/(\d+)\)\s+(installing|reinstalling|upgrading)\s", line)
            if m:
                done_inst, n = int(m.group(1)), int(m.group(2))
                out({"progress": 0.7 + 0.28 * done_inst / max(1, n), "phase": f"Installing {what}{done_inst} of {n}"})
    code = proc.wait()
    STOP["firm"] = True
    if code == 0:
        remember(pkg, True)
        if everything:
            mark_restart()
        return out({"result": "ok", "restart": True} if everything else {"result": "ok"})     # the system was upgraded under the session
    if STOP["asked"] and not begun:
        return out({"result": "stopped"})       # the password prompt was stopped
    out({"result": why(code, lines), "detail": lines[-1] if lines else ""})


def remove(pkg):
    src_mod = load_sources()
    if pkg in src_mod.installed_webapps():
        return out(src_mod.remove_webapp(pkg))
    if pkg in src_mod.flathub_installed():
        return out(src_mod.remove_flathub(pkg))
    owned = bundles() | got()
    if pkg not in owned:
        return out({"result": "not-removable"})
    if pkg in bundles():
        # the app's folder and its launcher go; what it saved stays, as on a Mac, should it come back. Not while it is open
        r = subprocess.run(BUNDLE + ["remove", pkg], capture_output=True, text=True, errors="replace")
        try:
            refused = json.loads(r.stdout.strip().splitlines()[-1]).get("why")
        except (ValueError, IndexError):
            refused = None
        return out({"result": "ok" if r.returncode == 0 else "running" if refused == "running" else "failed"})
    ed, inst = editorial(), installed()
    names = [pkg] + ed["apps"].get(pkg, {}).get("also", [])
    have = next((n for n in names if n in inst), None)
    if not have:
        return out({"result": "ok"})
    required = re.search(r"^Required By\s*:\s*(.+)$", run(["pacman", "-Qi", have]), re.M)
    if required and required.group(1).strip() != "None":
        return out({"result": "needed", "by": required.group(1).split()[:4]})
    proc = subprocess.run(PKEXEC + ["-Rs", "--noconfirm", have], capture_output=True, text=True, errors="replace")
    if proc.returncode == 0:
        remember(pkg, False)
    out({"result": "ok"} if proc.returncode == 0 else {"result": why(proc.returncode, (proc.stdout + proc.stderr).splitlines())})


def heroes(pkgs):
    """Fetch hero artwork for multiple packages in parallel, emitting one JSON line per app."""
    src_mod = load_sources()
    ed, cat = editorial(), load_index()
    wmap, fmap = src_mod.THYRIS_WEBAPPS, src_mod.flathub_by_pkg()
    def fetch_one(pkg):
        meta = src_mod.maker_recipe_for(pkg) or wmap.get(pkg) or fmap.get(pkg) or {}
        work = cover(pkg, ed, cat)
        if work:
            first = work
        else:
            shots = fetch_app_shots(pkg, cat, meta, limit=2)
            first = shots[0]["path"] if shots else ""
            if first and ed["apps"].get(pkg, {}).get("crop"):
                first = cropped(first, ed["apps"][pkg]["crop"])
        return {
            "pkg": pkg,
            "hero": first,
            "heroWork": bool(work),
            "heroAspect": aspect(first) if first else 1.6,
            "tone": tone(first) if first else "",
        }
    with ThreadPoolExecutor(6) as pool:
        for res in pool.map(fetch_one, pkgs):
            out(res)


if __name__ == "__main__":
    cmd, args = (sys.argv[1] if len(sys.argv) > 1 else ""), sys.argv[2:]
    commands = {
        "home": lambda: home(),
        "search": lambda: search(args),
        "serve": lambda: serve(),
        "app": lambda: app(args[0], "--hero" not in args[1:]),
        "heroes": lambda: heroes(args),
        "install": lambda: install(args[0], "--everything" in args[1:], "--allow-flathub" in args[1:]),
        "remove": lambda: remove(args[0]),
    }
    if cmd not in commands or (cmd in ("app", "heroes", "install", "remove") and not args):
        print(__doc__, file=sys.stderr)
        sys.exit(2)
    commands[cmd]()

#!/usr/bin/env python3
"""tacit-bundle: Tacit's app format. An app made from Arch's signed packages, kept in its own folder, run in a sandbox.

  tacit-bundle plan <pkg>              what an install would fetch, as JSON
  tacit-bundle install <pkg>           fetch, verify, unpack, add to the launcher (one JSON line per step)
  tacit-bundle update <app>            the same against today's packages; only what changed is fetched
  tacit-bundle remove <app>
  tacit-bundle run <app> [-- cmd...]   start it in its sandbox (the launcher entries call this)
  tacit-bundle list

A bundle holds only the packages the system does not already have at the same version. The sandbox lays the bundle
over the system's /usr (overlayfs inside bubblewrap), so the app sees one consistent set of packages and nothing
outside the bundle changes: no password, no partial upgrade of the system. Packages come from the mirrors in
/etc/pacman.conf and are checked against the database's SHA-256 and the packager's signature (pacman's own keyring).
The app's own files (settings, caches) live in a private home; it sees the user's folders its permissions allow.
"""
import concurrent.futures, contextlib, fcntl, glob, hashlib, importlib.util, json, os, re, shlex, shutil, signal, subprocess, sys, tarfile, time

HOME = os.path.expanduser("~")
ROOT = os.path.join(HOME, ".local/share/tacit/bundles")
DATA = os.path.join(HOME, ".local/share/tacit/app-data")
CACHE = os.path.join(HOME, ".cache/tacit-bundle")
RUN = os.path.join(CACHE, "run")
APPS_DIR = os.path.join(HOME, ".local/share/applications")
ICONS_DIR = os.path.join(HOME, ".local/share/icons")
KEYRING = "/etc/pacman.d/gnupg/pubring.gpg"
PERMS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../assets/store/permissions.json")
SELF = os.path.abspath(__file__)
ARCH = os.uname().machine
LOCAL_DB = "/var/lib/pacman/local"
SYSTEM_SYNC = "/var/lib/pacman/sync"
SYSTEM_PARTS = ("usr/lib/systemd/system/", "usr/lib/udev/rules.d/", "usr/share/polkit-1/rules.d/", "usr/lib/modules/",
                "usr/lib/sysusers.d/", "usr/src/")


def say(**kw):
    print(json.dumps(kw), flush=True)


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


def write_json(path, obj):
    """Writes JSON atomically via temp file + fsync + os.replace so crashes never leave half-written manifests."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = f"{path}.{os.getpid()}.tmp"
    try:
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(obj, f, indent=1)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, path)
    except BaseException:
        with contextlib.suppress(OSError):
            os.unlink(tmp)
        raise


def refresh_desktop_db():
    if shutil.which("update-desktop-database"):
        with contextlib.suppress(OSError, subprocess.TimeoutExpired):
            subprocess.run(["update-desktop-database", APPS_DIR], capture_output=True, timeout=30)


def read_json(path, default=None):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


class Refused(Exception):
    """an outcome in words for the store: unavailable, installed, system, offline, space, failed, stopped, running"""
    def __init__(self, why, detail=""):
        super().__init__(detail or why); self.why = why; self.detail = detail


# Stop: the store sends SIGTERM to an install the person gave up on. Everything before the swap only fills a folder of its
# own (cache files, the ".new" stage), so it ends there; from the swap to the finished manifest the install is carried
# through, as a stop half way would leave a folder without a manifest.
STOPPING = False
SWAPPING = False


def stop_on_term(sig, frame):
    global STOPPING
    STOPPING = True
    if SWAPPING:
        return
    try:
        subprocess.run(["pkill", "-TERM", "-P", str(os.getpid())], capture_output=True)      # curl, bsdtar, bwrap at work
    except OSError:
        pass
    raise Refused("stopped")


# ---- packages: the system's mirrors and its installed set ----

def repos():
    """[(name, [server urls])] in pacman.conf order"""
    out, cur = [], None
    def servers_from(path):
        try:
            return [l.split("=", 1)[1].strip() for l in open(path) if l.strip().startswith("Server")]
        except OSError:
            return []
    for line in open("/etc/pacman.conf"):
        line = line.split("#", 1)[0].strip()
        if not line:
            continue
        if line.startswith("[") and line.endswith("]"):
            name = line[1:-1]; cur = None if name == "options" else (name, [])
            if cur:
                out.append(cur)
        elif cur and "=" in line:
            k, v = (x.strip() for x in line.split("=", 1))
            if k == "Server":
                cur[1].append(v)
            elif k == "Include":
                cur[1].extend(servers_from(v))
    return [(n, [s.replace("$repo", n).replace("$arch", ARCH) for s in ss]) for n, ss in out]


def parse_desc(text):
    d, key = {}, None
    for line in text.splitlines():
        if line.startswith("%") and line.endswith("%"):
            key = line[1:-1]; d[key] = []
        elif line and key:
            d[key].append(line)
    return d


def refresh_sync(max_age=3600):
    """today's package lists, in our own cache (the system's own lists are never touched)"""
    os.makedirs(os.path.join(CACHE, "sync"), exist_ok=True)
    for name, servers in repos():
        dst = os.path.join(CACHE, "sync", name + ".db")
        if os.path.exists(dst) and time.time() - os.path.getmtime(dst) < max_age:
            continue
        for s in servers:
            # a slow line is fine, a stalled one or a mirror that does not answer is not: extra's list is several MB, and the
            # 60 s every try had cut it off on a line under about 1 Mbit/s. Started over each time, never resumed: the list on
            # the mirror changes between tries, and a resumed one would be half of each
            r = subprocess.run(["curl", "-fsSL", "--connect-timeout", "60", "--speed-limit", "1024", "--speed-time", "60",
                                "-o", dst + ".part", f"{s}/{name}.db"], capture_output=True)
            if r.returncode == 0:
                os.replace(dst + ".part", dst); break
            if r.returncode == 23:
                with contextlib.suppress(OSError):
                    os.unlink(dst + ".part")
        else:
            if not os.path.exists(dst) or not max_age:          # max_age 0: today's list or none
                raise Refused("offline", f"could not fetch the {name} package list")


def load_sync(where=None):
    pkgs, provides = {}, {}
    for name, servers in repos():
        path = os.path.join(where or os.path.join(CACHE, "sync"), name + ".db")
        if not os.path.exists(path):
            continue
        with tarfile.open(path) as t:
            for m in t:
                if not m.name.endswith("/desc"):
                    continue
                d = parse_desc(t.extractfile(m).read().decode("utf-8", "replace"))
                n = d["NAME"][0]
                if n in pkgs:            # the first repo wins, as in pacman
                    continue
                p = dict(name=n, version=d["VERSION"][0], depends=d.get("DEPENDS", []), provides=d.get("PROVIDES", []),
                         filename=d["FILENAME"][0], sha256=d.get("SHA256SUM", [""])[0], csize=int(d.get("CSIZE", ["0"])[0]),
                         isize=int(d.get("ISIZE", ["0"])[0]), repo=name, servers=servers)
                pkgs[n] = p
                for pr in p["provides"]:
                    pn, _, pv = pr.partition("=")
                    provides.setdefault(pn, []).append((n, pv or None))
    return pkgs, provides


def load_host():
    host, provides = {}, {}
    for desc in glob.glob(os.path.join(LOCAL_DB, "*/desc")):
        d = parse_desc(open(desc, encoding="utf-8", errors="replace").read())
        n = d["NAME"][0]
        host[n] = d["VERSION"][0]
        for pr in d.get("PROVIDES", []):
            pn, _, pv = pr.partition("=")
            provides.setdefault(pn, []).append((n, pv or None))
    return host, provides


def rpmvercmp(a, b):
    """pacman's own version comparison for one part (epoch, version or release), as alpm does it"""
    if a == b:
        return 0
    i = j = 0
    while i < len(a) and j < len(b):
        si, sj = i, j
        while i < len(a) and not (a[i].isascii() and a[i].isalnum()):
            i += 1
        while j < len(b) and not (b[j].isascii() and b[j].isalnum()):
            j += 1
        if i >= len(a) or j >= len(b):
            break
        if i - si != j - sj:
            return -1 if i - si < j - sj else 1
        si, sj = i, j
        num = a[i].isdigit()
        test = str.isdigit if num else str.isalpha
        while i < len(a) and a[i].isascii() and test(a[i]):
            i += 1
        while j < len(b) and b[j].isascii() and test(b[j]):
            j += 1
        x, y = a[si:i], b[sj:j]
        if not y:
            return 1 if num else -1
        if num:
            x, y = x.lstrip("0"), y.lstrip("0")
            if len(x) != len(y):
                return -1 if len(x) < len(y) else 1
        if x != y:
            return -1 if x < y else 1
    if i >= len(a) and j >= len(b):
        return 0
    return -1 if (i >= len(a) and not (j < len(b) and b[j].isalpha())) or (i < len(a) and a[i].isalpha()) else 1


def evr(v):
    epoch, _, rest = v.partition(":") if v.partition(":")[0].isdigit() and ":" in v else ("0", "", v)
    ver, _, rel = rest.rpartition("-") if "-" in rest else (rest, "", "")
    return epoch, ver, rel


def vercmp(a, b):
    if a == b:
        return 0
    (ea, va, ra), (eb, vb, rb) = evr(a), evr(b)
    return rpmvercmp(ea, eb) or rpmvercmp(va, vb) or (rpmvercmp(ra, rb) if ra and rb else 0)


DEP = re.compile(r"^([^<>=]+)(<=|>=|=|<|>)?(.*)$")
def satisfies(have, op, want):
    if not op:
        return True
    if have is None:
        return False
    if "-" not in want.split(":")[-1] and "-" in have:      # "foo>=1.2" ignores the package release
        have = have.rsplit("-", 1)[0]
    c = vercmp(have, want)
    return {"=": c == 0, ">=": c >= 0, "<=": c <= 0, ">": c > 0, "<": c < 0}[op]


def resolve(target):
    """the packages a bundle of `target` must carry: everything it needs that the system lacks or has at another
    version. Returns ({name: pkg}, [host packages relied on])."""
    pkgs, sprov = load_sync()
    host, hprov = load_host()
    if target not in pkgs:
        raise Refused("unavailable", f"{target} is not in the package lists")
    if target in host:
        raise Refused("installed", f"{target} is installed on this computer")
    bundle, used, queue = {}, set(), [target]
    while queue:
        dep = queue.pop()
        name, op, want = DEP.match(dep).groups()
        name = name.strip()
        if any((p["name"] == name and satisfies(p["version"], op, want)) or
               any(pr.partition("=")[0] == name and satisfies(pr.partition("=")[2] or p["version"], op, want) for pr in p["provides"])
               for p in bundle.values()):
            continue
        # the system has it, as new as today's lists or newer: share it
        cands = ([(name, host[name])] if name in host else []) + [(h, v or host[h]) for h, v in hprov.get(name, [])]
        hit = next((h for h, v in cands if satisfies(v, op, want) and (h not in pkgs or vercmp(host[h], pkgs[h]["version"]) >= 0)), None)
        if hit:
            used.add(hit); continue
        # otherwise the bundle carries it, at today's version
        opts = ([name] if name in pkgs and satisfies(pkgs[name]["version"], op, want) else []) + \
               [p for p, v in sprov.get(name, []) if satisfies(v or pkgs[p]["version"], op, want)]
        if not opts:
            raise Refused("unavailable", f"nothing provides {dep}")
        pick = next((o for o in opts if o in host), opts[0])        # the one the system already uses, if any
        bundle[pick] = pkgs[pick]
        queue.extend(pkgs[pick]["depends"])
    return bundle, sorted(used)


# ---- fetching and checking ----

def fetch(p):
    """download one package into the cache; check its SHA-256 and its packager's signature. Returns its path."""
    d = os.path.join(CACHE, "pkg"); os.makedirs(d, exist_ok=True)
    dst = os.path.join(d, p["filename"])
    def sha(path):
        h = hashlib.sha256()
        with open(path, "rb") as f:
            for b in iter(lambda: f.read(1 << 20), b""):
                h.update(b)
        return h.hexdigest()
    if os.path.exists(dst) and os.path.exists(dst + ".sig") and sha(dst) == p["sha256"]:
        return dst
    for s in p["servers"]:
        if STOPPING:
            raise Refused("stopped")
        url = f"{s}/{p['filename']}"
        # a slow line is fine, a stalled one is not; what came so far is kept, so the next mirror or the next try goes on from it
        get = ["curl", "-fsSL", "--speed-limit", "1024", "--speed-time", "60", "-o", dst + ".part", url]
        rc = subprocess.run(get[:2] + ["-C", "-"] + get[2:], capture_output=True).returncode
        if rc == 33:
            # the mirror cannot resume: the file again from its start, from this mirror. Going on to the next one ended the
            # loop with Tacit's single mirror, and the install said "No internet connection"
            os.unlink(dst + ".part")
            if STOPPING:
                raise Refused("stopped")
            rc = subprocess.run(get, capture_output=True).returncode
        if rc == 0:
            rc = subprocess.run(["curl", "-fsSL", "--max-time", "60", "-o", dst + ".sig", url + ".sig"], capture_output=True).returncode
        if rc == 0:
            break
    else:
        if rc == 23:
            with contextlib.suppress(OSError):
                os.unlink(dst + ".part")
        # curl's last word: 23 is a write error (the disk is full), 22 an HTTP error (a mirror that lacks the file)
        raise Refused({23: "space", 22: "failed"}.get(rc, "offline"), f"could not download {p['filename']} (curl {rc})")
    if not p["sha256"] or sha(dst + ".part") != p["sha256"]:
        for bad in (dst + ".part", dst + ".sig"):
            with contextlib.suppress(OSError):
                os.unlink(bad)
        raise Refused("failed", f"{p['filename']} does not match its checksum")
    if subprocess.run(["gpgv", "--keyring", KEYRING, dst + ".sig", dst + ".part"], capture_output=True).returncode != 0:
        # on a computer whose updates stopped, its keys predate the packagers who signed today's packages: every app failed
        for bad in (dst + ".part", dst + ".sig"):
            with contextlib.suppress(OSError):
                os.unlink(bad)
        raise Refused("keys", f"{p['filename']} is not signed by a known packager")
    os.replace(dst + ".part", dst)
    return dst


def members(path):
    return subprocess.run(["bsdtar", "-tf", path], capture_output=True, text=True, check=True).stdout.split("\n")


# ---- the sandbox ----

def perms_for(app, categories):
    """what the app may reach: the catalogue's entry for it, else the defaults"""
    try:
        cat = json.load(open(PERMS))
    except (OSError, ValueError):
        cat = {}
    p = dict(network=True, files="user-folders", devices=["gpu", "audio"], x11=True, talk=[])
    p.update(cat.get("default", {}))
    p.update(cat.get("apps", {}).get(app, {}))
    return p


def user_dirs():
    out = []
    for k in ("DESKTOP", "DOCUMENTS", "DOWNLOAD", "MUSIC", "PICTURES", "VIDEOS"):
        r = subprocess.run(["xdg-user-dir", k], capture_output=True, text=True)
        d = r.stdout.strip()
        if d and d != HOME and os.path.isdir(d):
            out.append(d)
    return out


def layers(root, writable_usr=None):
    """the system's /usr, /etc, /opt with the bundle laid over them"""
    a = []
    for d in ("usr", "etc", "opt"):
        b, h = os.path.join(root, d), "/" + d
        if d == "usr" and writable_usr:
            a += ["--overlay-src", h, "--overlay", b, writable_usr, h]
        elif os.path.isdir(b) and os.path.isdir(h):
            a += ["--overlay-src", h, "--overlay-src", b, "--ro-overlay", h]
        elif os.path.isdir(b):
            a += ["--ro-bind", b, h]
        elif os.path.isdir(h):
            a += ["--ro-bind", h, h]
    for l, t in (("/bin", "usr/bin"), ("/sbin", "usr/bin"), ("/lib", "usr/lib"), ("/lib64", "usr/lib")):
        if os.path.islink(l):
            a += ["--symlink", t, l]
    return a


def refresh_caches(root):
    """the caches pacman's hooks would rebuild, rebuilt for the system and the bundle together, into the bundle"""
    usr = os.path.join(root, "usr"); os.makedirs(usr, exist_ok=True)
    work = os.path.join(os.path.dirname(root), ".work-" + os.path.basename(os.path.dirname(root)))
    wipe(work); os.makedirs(work)
    cmds = []
    if glob.glob(os.path.join(usr, "share/glib-2.0/schemas/*.xml")):
        cmds.append("glib-compile-schemas /usr/share/glib-2.0/schemas")
    if os.path.isdir(os.path.join(usr, "lib/gio/modules")):
        cmds.append("gio-querymodules /usr/lib/gio/modules")
    if glob.glob(os.path.join(usr, "lib/gdk-pixbuf-2.0/2.10.0/loaders/*")):
        cmds.append("gdk-pixbuf-query-loaders --update-cache")
    if os.path.isdir(os.path.join(usr, "share/mime/packages")):
        cmds.append("update-mime-database /usr/share/mime")
    for theme in glob.glob(os.path.join(usr, "share/icons/*/index.theme")):
        cmds.append(f"gtk-update-icon-cache -q -t -f /usr/share/icons/{os.path.basename(os.path.dirname(theme))}")
    # the bundle's own packages' hooks: VLC ships an empty plugin list that its hook fills, and without it VLC found
    # none of its windows and fell back to a command line (2026-10-17)
    for hook in sorted(glob.glob(os.path.join(usr, "share/libalpm/hooks/*.hook"))):
        text = open(hook, errors="replace").read()
        m = re.search(r"^Exec\s*=\s*(.+)$", text, re.M)
        if m and "NeedsTargets" not in text and re.search(r"^When\s*=\s*PostTransaction", text, re.M):
            cmds.append(m.group(1).strip())
    if cmds:
        subprocess.run(["bwrap", *layers(root, writable_usr=work), "--proc", "/proc", "--dev", "/dev", "--tmpfs", "/tmp",
                        "--unshare-all", "--die-with-parent", "sh", "-c", " ; ".join(c + " >/dev/null 2>&1" for c in cmds)])
    wipe(work)


def wipe(path):
    """delete a folder, including the overlay's work folder, which the kernel leaves with no permissions"""
    if os.path.lexists(path):
        subprocess.run(["chmod", "-R", "u+rwX", path], capture_output=True)
        shutil.rmtree(path)


def host_stamp():
    return int(os.stat(LOCAL_DB).st_mtime)


def shared_versions(names):
    host = load_host()[0]
    return {n: host.get(n) for n in names}


def stale(man):
    """the folder's time moves with every package on the system; a bundle only needs remaking when a system package it relies on changed"""
    return man.get("host_versions") != shared_versions(man.get("shared", []))


def behind(man):
    """the system's own lists (Tacit's updates keep them fresh) have a newer version of a package the bundle carries: the
    app itself was updated, which stale() does not see"""
    pkgs = load_sync(SYSTEM_SYNC)[0]
    return any(n in pkgs and vercmp(pkgs[n]["version"], v) > 0 for n, v in man.get("versions", {}).items())


@contextlib.contextmanager
def locked(app):
    """one install, update, remove or refresh of an app at a time; a second one waits for the first"""
    os.makedirs(CACHE, exist_ok=True)
    with open(os.path.join(CACHE, app + ".lock"), "w") as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        yield


def shell_file():
    return os.environ.get("TACIT_SHELL") or os.path.join(HOME, ".config/quickshell/tacit")


def tell(*args):
    """the shell (AppScope.qml): an app being made ready before it starts, or one that stopped"""
    subprocess.Popen(["qs", "-p", shell_file(), "ipc", "call", "apps", *map(str, args)],
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)


def app_lock(app, how):
    """the app's lock, or None when `how` would wait (with LOCK_NB). Every running instance holds it shared, for as long as its
    sandbox lives (the descriptor goes through the exec into bwrap); an update holds it exclusive while it swaps the folder"""
    os.makedirs(RUN, exist_ok=True)
    fd = os.open(os.path.join(RUN, app + ".lock"), os.O_RDWR | os.O_CREAT, 0o600)
    try:
        fcntl.flock(fd, how)
    except OSError:
        os.close(fd); return None
    return fd


def waiting(app, man):
    """open, with an update its next start brings: run() brings a bundle in line with the system only when no copy of it is
    running, so one left open over Tacit's updates keeps the bundle it started on"""
    if man.get("source") == "maker_recipe":
        return False
    if man.get("host_stamp") == host_stamp():
        return False
    free = app_lock(app, fcntl.LOCK_EX | fcntl.LOCK_NB)
    if free is not None:
        os.close(free); return False
    return stale(man) or behind(man)


def run(app, cmd):
    base = os.path.join(ROOT, app)
    # nobody has it open: the lock is ours alone, so the bundle can be brought in line without changing the folder under a
    # running copy. Open already, or being updated by another start: wait for that, and start on the bundle there is.
    lock = app_lock(app, fcntl.LOCK_EX | fcntl.LOCK_NB)
    alone = lock is not None
    if not alone:
        lock = app_lock(app, fcntl.LOCK_SH)
    man_path = os.path.join(base, "manifest.json")
    man = read_json(man_path)
    if not isinstance(man, dict):
        sys.exit(f"tacit-bundle: {app} has a damaged manifest")
    tried = os.path.join(RUN, app + ".tried")
    # a refused update (offline, a captive network) is not tried again for ten minutes: each try waits on the network
    if alone and man.get("source") != "maker_recipe" and man.get("host_stamp") != host_stamp() and not (os.path.exists(tried) and time.time() - os.path.getmtime(tried) < 600):
        # the system changed since this bundle was made: bring the bundle in line before starting, and up to date with it
        # (Your apps says its apps update with Tacit's updates; an app's own update reached it only once a system package
        # it shares changed too)
        try:
            with locked(app):
                man = read_json(man_path) or man     # a launch ahead of us may have done it
                if man.get("host_stamp") != host_stamp():
                    old = stale(man)
                    own = not old and behind(man)
                    if old or own:
                        # this can be a download before anything shows: the notch says so ("Getting Discord ready"),
                        # where the start used to look like nothing at all (Discord 2026-11-04)
                        tell("preparing", app, 0)
                        try:
                            if own:
                                refresh_sync(max_age=0)         # ours may predate the system's, which named the update
                            install(man["package"], quiet=True, step=lambda **kw: kw.get("step") == "get" and kw["bytes"] > 0
                                    and tell("preparing", app, kw["bytes"]))
                        finally:
                            tell("ready", app)
                    else:
                        man["host_stamp"] = host_stamp()
                        write_json(man_path, man)
                    man = read_json(man_path) or man
        except Refused:
            open(tried, "w").close()                # offline: start what we have
        except Exception:
            pass                                    # a failed refresh: start what we have
    if alone:
        fcntl.flock(lock, fcntl.LOCK_SH)
    if lock is not None:
        os.set_inheritable(lock, True)
    root = os.path.join(base, "root")
    # the catalogue as this release ships it, not the copy the manifest took at install: a fix to an app's permissions
    # (VS Code's and LibreOffice's "home") reached an app got earlier only once a system package it shares changed
    perm = perms_for(app, [])
    uid = os.getuid(); rt = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{uid}"
    data = os.path.join(DATA, app); os.makedirs(data, exist_ok=True)
    # Align custom-CSD apps (e.g. Obsidian, VS Code) to Tacit's native compositor frame.
    try:
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import app_align
        app_align.align_bundle(app, data)
    except Exception:
        pass
    # one /tmp for every start of the app (until logout): a second start, as a sign-in's link opening the app, finds the
    # first one's socket there and hands it the link. With a /tmp of its own each time, Chromium and Electron apps started
    # a second copy on the same profile, which could not open its own databases, and the sign-in never arrived
    # (Discord 2026-11-03: a sign-in looped back to the start).
    tmp = os.path.join(rt, "tacit-bundle", f"{app}-tmp"); os.makedirs(tmp, mode=0o700, exist_ok=True)
    a = ["bwrap", "--die-with-parent", "--new-session", "--unshare-all", "--clearenv", *layers(root),
         "--ro-bind", "/sys", "/sys", "--proc", "/proc", "--dev", "/dev", "--bind", tmp, "/tmp", "--tmpfs", "/var/tmp",
         "--ro-bind-try", "/var/cache/fontconfig", "/var/cache/fontconfig", "--tmpfs", "/run", "--dir", rt, "--chmod", "0700", rt,
         "--bind", data, HOME]
    if "gpu" in perm["devices"]:
        a += ["--dev-bind-try", "/dev/dri", "/dev/dri"]
        # NVIDIA's own driver draws through these, not /dev/dri: without them Blender and other OpenGL apps did not start
        for v in sorted(glob.glob("/dev/nvidia*")):
            a += ["--dev-bind-try", v, v]
    if "camera" in perm["devices"]:
        for v in glob.glob("/dev/video*") + glob.glob("/dev/media*"):
            a += ["--dev-bind", v, v]
    if perm["network"]:
        a += ["--share-net", "--ro-bind-try", "/run/systemd/resolve", "/run/systemd/resolve"]
    # the look: Tacit's fonts, themes, cursor and text settings, read only
    for rel in (".config/gtk-3.0", ".config/gtk-4.0", ".config/fontconfig", ".config/kdeglobals", ".config/qt5ct", ".config/qt6ct",
                ".config/Kvantum", ".local/share/fonts", ".local/share/icons", ".local/share/themes", ".icons", ".themes"):
        a += ["--ro-bind-try", os.path.join(HOME, rel), os.path.join(HOME, rel)]
    if perm["files"] == "home":
        a += ["--bind", HOME, HOME]
    elif perm["files"] == "user-folders":
        for d in user_dirs():
            a += ["--bind", d, d]
    # and the person's USB drives and disks: a file opened from one did not exist inside the sandbox
    if perm["files"] in ("home", "user-folders"):
        a += ["--bind-try", f"/run/media/{os.environ.get('USER', '')}", f"/run/media/{os.environ.get('USER', '')}"]
    wl = os.environ.get("WAYLAND_DISPLAY", "wayland-1")
    a += ["--ro-bind", f"{rt}/{wl}", f"{rt}/{wl}"]
    if "audio" in perm["devices"] or "microphone" in perm["devices"]:
        a += ["--ro-bind-try", f"{rt}/pipewire-0", f"{rt}/pipewire-0", "--ro-bind-try", f"{rt}/pulse", f"{rt}/pulse"]
    env = dict(HOME=HOME, USER=os.environ.get("USER", ""), PATH="/usr/local/bin:/usr/bin", XDG_RUNTIME_DIR=rt, WAYLAND_DISPLAY=wl,
               GSETTINGS_BACKEND="keyfile", GTK_USE_PORTAL="1", ELECTRON_OZONE_PLATFORM_HINT="auto", TACIT_BUNDLE=app)
    for k in ("LANG", "LANGUAGE", "XDG_SESSION_TYPE", "XDG_CURRENT_DESKTOP", "QT_QPA_PLATFORM", "QT_QPA_PLATFORMTHEME",
              "QT_STYLE_OVERRIDE", "QT_WAYLAND_DECORATION", "QT_WAYLAND_DISABLE_WINDOWDECORATION", "GTK_CSD", "GTK_THEME", "XCURSOR_THEME", "XCURSOR_SIZE", "TZ", "GDK_BACKEND"):
        if k in os.environ:
            env[k] = os.environ[k]
    env.update({k: v for k, v in os.environ.items() if k.startswith("LC_")})
    # X11 is on unless an app is known to be Wayland only: VLC's window and Java's need it (2026-10-17), and apps that
    # can use Wayland still do, as Tacit's session asks Qt and GTK for it first. What it opens up is other X11 windows.
    if perm.get("x11") and os.environ.get("DISPLAY"):
        n = os.environ["DISPLAY"].lstrip(":").split(".")[0]
        a += ["--ro-bind-try", f"/tmp/.X11-unix/X{n}", f"/tmp/.X11-unix/X{n}"]
        env["DISPLAY"] = os.environ["DISPLAY"]
        if os.environ.get("XAUTHORITY"):
            a += ["--ro-bind-try", os.environ["XAUTHORITY"], os.environ["XAUTHORITY"]]; env["XAUTHORITY"] = os.environ["XAUTHORITY"]
    # the session bus, filtered: its own names, the portals, notifications; it lives as long as the sandbox does
    bus_in = os.environ.get("DBUS_SESSION_BUS_ADDRESS")
    if bus_in:
        pdir = os.path.join(rt, "tacit-bundle"); os.makedirs(pdir, exist_ok=True)
        bus = os.path.join(pdir, f"{app}-{os.getpid()}")
        r, w = os.pipe()
        # only well-formed bus names (two or more dotted parts): a launcher file named vlc.desktop gave "vlc", which the
        # proxy refused, and the app never started (2026-10-17)
        valid = [i for i in man.get("ids", []) if re.fullmatch(r"[A-Za-z_][\w-]*(\.[A-Za-z_][\w-]*)+", i)]
        names = [f"--own={n}" for i in valid for n in (i, i + ".*")] + ["--own=org.mpris.MediaPlayer2.*"]
        talk = [f"--talk={t}" for t in ["org.freedesktop.portal.*", "org.freedesktop.Notifications", "org.a11y.Bus",
                                        "org.freedesktop.FileManager1", *perm.get("talk", [])]]
        subprocess.Popen(["xdg-dbus-proxy", f"--fd={w}", bus_in, bus, "--filter", *names, *talk], pass_fds=(w,),
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        os.close(w)
        if not os.read(r, 1):
            sys.exit(f"tacit-bundle: the bus filter for {app} did not start")
        os.set_inheritable(r, True)
        a += ["--bind", bus, f"{rt}/bus", "--sync-fd", str(r)]
        env["DBUS_SESSION_BUS_ADDRESS"] = f"unix:path={rt}/bus"
    for k, v in env.items():
        a += ["--setenv", k, v]
    a += cmd or man["exec"]
    # at a terminal the app's errors are the person's to read there
    if sys.stderr.isatty():
        os.execvp("bwrap", a)
    # otherwise its last start's errors are kept (the last 64 KB, in ~/.cache/tacit-bundle/<app>.log) and the shell hears
    # when it stops: one that stopped with an error before it showed a window is said in the notch, with Try again. A
    # start that failed was silent and left nothing to send (Discord 2026-11-04: "Discord isn't opening")
    os.makedirs(CACHE, exist_ok=True)
    os.environ.update(TACIT_APP=app, TACIT_APP_LOG=os.path.join(CACHE, f"{app}.log"), TACIT_APP_SHELL=shell_file())
    os.execvp("bash", ["bash", "-c", 't=$SECONDS; "$@" 2> >(tail -c 65536 > "$TACIT_APP_LOG"); c=$?; '
                       'qs -p "$TACIT_APP_SHELL" ipc call apps exited "$TACIT_APP" "$c" "$((SECONDS - t))" >/dev/null 2>&1; exit "$c"',
                       "tacit-app", *a])


# ---- install, remove ----

def plan(target):
    refresh_sync()
    bundle, used = resolve(target)
    cached = lambda p: os.path.exists(os.path.join(CACHE, "pkg", p["filename"]))
    return dict(package=target, packages=sorted(bundle), shared=len(used),
                download=sum(p["csize"] for p in bundle.values() if not cached(p)), size=sum(p["isize"] for p in bundle.values()))


def desktop_files(root, target_files):
    return [os.path.join(root, f) for f in target_files if f.startswith("usr/share/applications/") and f.endswith(".desktop")]


def integrate(app, root, target_files, made):
    """the app's launcher entries and icons in the user's own folders, starting it through its sandbox.
    Every file written is appended to `made` as it is written, so a caller can undo a failed run."""
    ids, execs = [], []
    os.makedirs(APPS_DIR, exist_ok=True)
    for src in desktop_files(root, target_files):
        name = os.path.basename(src); dst = os.path.join(APPS_DIR, name)
        if os.path.exists(dst) and "X-Tacit-Bundle=" not in open(dst, errors="replace").read():
            continue                                       # the user's own file: leave it
        out, icon, exec_ = [], None, None
        for line in open(src, encoding="utf-8", errors="replace").read().splitlines():
            if line.startswith(("TryExec=", "DBusActivatable=")):
                continue
            if line.startswith("Exec="):
                orig = line[5:]
                exec_ = exec_ or [t for t in shlex.split(orig) if not re.search(r"%[fFuUdDnNickvm]", t)]
                line = f"Exec={shlex.quote(SELF)} run {app} -- {orig}"
            if line.startswith("Icon="):
                icon = line[5:]
            out.append(line)
            if line.strip() == "[Desktop Entry]":
                out.append(f"X-Tacit-Bundle={app}")
        open(dst, "w").write("\n".join(out) + "\n"); made.append(dst)
        ids.append(name[:-8])
        if exec_:
            # the app's own start, not one of its extra entries (VLC's "Open Blu-ray" came first and VLC started on
            # "bluray://")
            execs.append((("NoDisplay=true" in out), name[:-8] != app, exec_))
        if icon and not icon.startswith("/"):
            for f in glob.glob(os.path.join(root, "usr/share/icons/hicolor/*/apps", icon + ".*")) + \
                     glob.glob(os.path.join(root, "usr/share/pixmaps", icon + ".*")):
                rel = os.path.relpath(f, os.path.join(root, "usr/share/icons")) if "/icons/" in f else os.path.join("hicolor/128x128/apps", os.path.basename(f))
                d = os.path.join(ICONS_DIR, rel); os.makedirs(os.path.dirname(d), exist_ok=True)
                shutil.copy2(f, d); made.append(d)
    refresh_desktop_db()
    return ids, [e for *_, e in sorted(execs, key=lambda e: e[:2])]


def install(target, quiet=False, step=None):
    global SWAPPING
    step = step or ((lambda **kw: None) if quiet else say)
    step(step="lists")
    refresh_sync(max_age=600 if not quiet else 3600)
    bundle, used = resolve(target)
    base = os.path.join(ROOT, target); old = os.path.join(base, "manifest.json")
    prev = read_json(old) if os.path.exists(old) else None
    want = {n: p["version"] for n, p in bundle.items()}
    if prev and prev.get("versions") == want:
        # the catalogue's permissions as they are now: kept from the first install, a change to them reached nobody
        prev["host_stamp"] = host_stamp(); prev["shared"] = used; prev["host_versions"] = shared_versions(used)
        prev["permissions"] = perms_for(target, [])
        write_json(old, prev)
        refresh_caches(os.path.join(base, "root"))
        step(step="done", app=target, changed=False); return prev
    size = sum(p["isize"] for p in bundle.values())
    os.makedirs(ROOT, exist_ok=True)
    if shutil.disk_usage(ROOT).free < size * 1.3 + (1 << 28):
        raise Refused("space", f"needs {size >> 20} MB")
    # fetch and check everything before touching anything. What is in so far is said every second, in bytes: counted by
    # the package, one big file (Blender's) held the bar still for minutes, and it looked stuck
    wanted = [p for p in bundle.values() if not os.path.exists(os.path.join(CACHE, "pkg", p["filename"]))]
    total = sum(p["csize"] for p in wanted)
    step(step="get", bytes=total)
    def arrived():
        n = 0
        for p in wanted:
            f = os.path.join(CACHE, "pkg", p["filename"])
            with contextlib.suppress(OSError):
                n += os.path.getsize(f if os.path.exists(f) else f + ".part")
        return min(n, total)
    files, done = {}, 0
    with concurrent.futures.ThreadPoolExecutor(4) as ex:
        futs = {ex.submit(fetch, p): n for n, p in bundle.items()}
        left = set(futs)
        while left:
            ended, left = concurrent.futures.wait(left, timeout=1, return_when=concurrent.futures.FIRST_COMPLETED)
            for f in ended:
                files[futs[f]] = f.result(); done += 1
            step(step="fetch", done=done, total=len(bundle), bytes=arrived(), of=total)
    lists = {n: members(f) for n, f in files.items()}
    tfiles = [m for m in lists[target] if m and not m.startswith(".")]
    sys_parts = sorted({sp for m in tfiles for sp in SYSTEM_PARTS if m.startswith(sp)})
    if sys_parts:
        raise Refused("system", "needs parts of the system: " + ", ".join(sys_parts))
    # unpack into a fresh folder, then swap it in; whatever goes wrong, the half-made folders do not stay
    stage = base + ".new"; wipe(stage)
    root = os.path.join(stage, "root"); os.makedirs(root)
    skipped = []
    try:
        for n, f in files.items():
            step(step="unpack", package=n)
            tops = {m.split("/", 1)[0] for m in lists[n] if m and not m.startswith(".")}
            skipped += [f"{n}:{t}" for t in tops - {"usr", "etc", "opt"}]
            r = subprocess.run(["bsdtar", "-xpf", f, "-C", root, "--exclude", ".PKGINFO", "--exclude", ".BUILDINFO", "--exclude", ".MTREE",
                                "--exclude", ".INSTALL", "--exclude", ".CHANGELOG", *[x for t in tops - {"usr", "etc", "opt"} for x in ("--exclude", t)]],
                               capture_output=True, text=True, errors="replace")
            if r.returncode:
                raise Refused("space" if shutil.disk_usage(ROOT).free < 1 << 26 else "failed", r.stderr.strip()[-300:])
        step(step="caches")
        refresh_caches(root)
    except BaseException:
        wipe(stage); raise                          # a half-unpacked folder can be hundreds of MB
    # the old bundle waits in '<app>.old' until the new one is integrated, so a failure here can put it back. A stop from
    # here to the finished manifest is carried through (stop_on_term)
    SWAPPING = True
    aside = base + ".old"; wipe(aside)
    if os.path.isdir(base):
        if os.path.exists(old) and prev is not None:
            os.replace(base, aside)
        else:
            wipe(base)                              # left by an install that died after the swap: no manifest
    os.replace(stage, base)
    root = os.path.join(base, "root")
    made = []
    try:
        # a first manifest at once: if this dies before the last one is written, Remove still finds the app, and an install
        # sees it is not complete (no versions)
        write_json(os.path.join(base, "manifest.json"),
                   dict(package=target, source="arch_bundle", version=bundle[target]["version"], versions={}, made=[], size=size))
        ids, execs = integrate(target, root, tfiles, made)
        first = next((m for m in tfiles if m.startswith("usr/bin/") and not m.endswith("/")), None)
        man = dict(package=target, source="arch_bundle", version=bundle[target]["version"], versions=want, shared=used, made=made, ids=ids,
                   exec=execs[0] if execs else (["/" + first] if first else []), skipped=skipped, host_stamp=host_stamp(), host_versions=shared_versions(used),
                   size=size, installed=int(time.time()), permissions=perms_for(target, []))
        write_json(os.path.join(base, "manifest.json"), man)
    except BaseException:
        kept = set(prev.get("made", [])) if prev and os.path.isdir(aside) else set()
        for f in made:
            if f not in kept:                       # a launcher the old bundle had is rewritten in place and stays
                with contextlib.suppress(OSError):
                    os.unlink(f)
        wipe(base)
        if os.path.isdir(aside):
            os.replace(aside, base)
        refresh_desktop_db()
        SWAPPING = False
        raise
    if os.path.isdir(aside):
        for f in (prev.get("made", []) if prev else []):
            if f not in made:
                with contextlib.suppress(OSError):
                    os.unlink(f)
        wipe(aside)
        refresh_desktop_db()
    SWAPPING = False
    # older versions of this bundle's packages; other apps' files may be in use by an install running now
    names = {p["filename"].rsplit("-", 3)[0] for p in bundle.values()}
    keep = {p["filename"] + e for p in bundle.values() for e in ("", ".sig")}
    for f in glob.glob(os.path.join(CACHE, "pkg", "*")):
        b = os.path.basename(f)
        if b in keep or b.endswith(".part") or b.rsplit("-", 3)[0] not in names:
            continue
        with contextlib.suppress(OSError):
            os.unlink(f)
    step(step="done", app=target, changed=True, packages=len(bundle), size=size)
    return man


def _walk_rel(root):
    files = []
    for dirpath, _, filenames in os.walk(root):
        for fn in filenames:
            files.append(os.path.relpath(os.path.join(dirpath, fn), root))
    return sorted(files)


def _dir_size(path):
    total = 0
    for dirpath, _, filenames in os.walk(path):
        for fn in filenames:
            with contextlib.suppress(OSError):
                total += os.path.getsize(os.path.join(dirpath, fn))
    return total


def install_recipe(target, recipe, quiet=False, step=None):
    """Installs a pinned, SHA-256 verified maker package (.deb / .tar.* / .AppImage) into a sandboxed Tacit bundle."""
    global SWAPPING
    src_mod = load_sources()
    if not isinstance(target, str) or not src_mod.SAFE_ID_RE.match(target):
        raise Refused("failed", "invalid app id")
    step = step or ((lambda **kw: None) if quiet else say)
    verified, err = src_mod.verify_recipe(recipe, arch=ARCH)
    if not verified:
        raise Refused("arch" if err == "arch" else "failed", err)
    base = os.path.join(ROOT, target)
    if not src_mod._is_within(base, ROOT):
        raise Refused("failed", "unsafe bundle path")
    old = os.path.join(base, "manifest.json")
    prev = read_json(old) if os.path.exists(old) else None
    if prev and prev.get("source") == "maker_recipe" and prev.get("version") == verified["version"] and prev.get("sha256") == verified["sha256"]:
        step(step="done", app=target, changed=False)
        return prev
    os.makedirs(ROOT, exist_ok=True)
    if shutil.disk_usage(ROOT).free < (1 << 28):
        raise Refused("space", "not enough free disk space")
    step(step="get", bytes=0)
    archive_name = f"{target}-{verified['version']}.{verified['kind']}"
    archive_dst = os.path.join(CACHE, "maker", archive_name)
    archive_path, fetch_err = src_mod.fetch_verified_file(verified["url"], verified["sha256"], archive_dst)
    if fetch_err:
        raise Refused(fetch_err, f"could not verify {archive_name}")
    step(step="fetch", done=1, total=1, bytes=os.path.getsize(archive_path), of=os.path.getsize(archive_path))
    stage = base + ".new"; wipe(stage)
    root = os.path.join(stage, "root"); os.makedirs(root)
    try:
        step(step="unpack", package=target)
        ok, detail = src_mod.unpack_maker_archive(verified["kind"], archive_path, root)
        if not ok:
            raise Refused("space" if shutil.disk_usage(ROOT).free < 1 << 26 else "failed", detail)
        tfiles = _walk_rel(root)
        sys_parts = sorted({sp for m in tfiles for sp in SYSTEM_PARTS if m.startswith(sp)})
        if sys_parts:
            raise Refused("system", "needs parts of the system: " + ", ".join(sys_parts))
        step(step="caches")
        refresh_caches(root)
        size = _dir_size(root)
    except BaseException:
        wipe(stage); raise
    SWAPPING = True
    aside = base + ".old"; wipe(aside)
    if os.path.isdir(base):
        if os.path.exists(old) and prev is not None:
            os.replace(base, aside)
        else:
            wipe(base)
    os.replace(stage, base)
    root = os.path.join(base, "root")
    made = []
    try:
        write_json(os.path.join(base, "manifest.json"),
                   dict(package=target, source="maker_recipe", version=verified["version"], versions={}, made=[], size=size))
        ids, execs = integrate(target, root, tfiles, made)
        if not ids and verified.get("exec"):
            os.makedirs(APPS_DIR, exist_ok=True)
            dst = os.path.join(APPS_DIR, f"{target}.desktop")
            if not src_mod._is_within(dst, APPS_DIR):
                raise Refused("failed", "unsafe desktop entry path")
            exec_cmd = verified["exec"] if isinstance(verified["exec"], list) else shlex.split(str(verified["exec"]))
            try:
                d_name = src_mod._safe_desktop_value(verified.get("name", target), "name")
                d_line = src_mod._safe_desktop_value(verified.get("line", ""), "comment")
                d_icon = src_mod._safe_desktop_value(verified.get("icon", "application-x-executable"), "icon")
                d_exec = src_mod._safe_desktop_value(shlex.join(exec_cmd), "exec")
                d_cats = ";".join(src_mod._safe_desktop_value(c, "category") for c in verified.get("categories", ["Utility"])) + ";"
            except ValueError as e:
                raise Refused("failed", str(e))
            body = "\n".join([
                "[Desktop Entry]",
                "Type=Application",
                f"X-Tacit-Bundle={target}",
                f"Name={d_name}",
                f"Comment={d_line}",
                f"Exec={shlex.quote(SELF)} run {target} -- {d_exec}",
                f"Icon={d_icon}",
                f"Categories={d_cats}",
                "Terminal=false",
                "",
            ])
            with open(dst, "w", encoding="utf-8") as df:
                df.write(body)
            made.append(dst)
            ids = [target]
            execs = [exec_cmd]
            refresh_desktop_db()
        first = next((m for m in tfiles if m.startswith("usr/bin/") and not m.endswith("/")), None)
        man = dict(package=target, source="maker_recipe", version=verified["version"], sha256=verified["sha256"],
                   versions={target: verified["version"]}, shared=[], made=made, ids=ids,
                   exec=execs[0] if execs else (["/" + first] if first else []), skipped=[],
                   host_stamp=host_stamp() if os.path.exists(LOCAL_DB) else 0, host_versions={},
                   size=size, installed=int(time.time()), permissions=perms_for(target, []))
        write_json(os.path.join(base, "manifest.json"), man)
    except BaseException:
        kept = set(prev.get("made", [])) if prev and os.path.isdir(aside) else set()
        for f in made:
            if f not in kept:
                with contextlib.suppress(OSError):
                    os.unlink(f)
        wipe(base)
        if os.path.isdir(aside):
            os.replace(aside, base)
        refresh_desktop_db()
        SWAPPING = False
        raise
    if os.path.isdir(aside):
        for f in (prev.get("made", []) if prev else []):
            if f not in made:
                with contextlib.suppress(OSError):
                    os.unlink(f)
        wipe(aside)
        refresh_desktop_db()
    SWAPPING = False
    step(step="done", app=target, changed=True, packages=1, size=size)
    return man


def remove(app, keep_data=True, quiet=False):
    base = os.path.join(ROOT, app); mp = os.path.join(base, "manifest.json")
    if not os.path.exists(mp):
        raise Refused("unavailable", f"{app} is not a Tacit bundle")
    # not while it is open: its sandbox has this folder laid over /usr, and wiping it takes the libraries and plugins a
    # running app has still to load from under it. Held until this process ends, so no start begins on half a folder
    if app_lock(app, fcntl.LOCK_EX | fcntl.LOCK_NB) is None:
        raise Refused("running", f"{app} is open")
    man = read_json(mp) or {}
    for f in man.get("made", []):
        try:
            os.unlink(f)
        except OSError:
            pass
    wipe(base)
    if not keep_data:
        wipe(os.path.join(DATA, app))
    refresh_desktop_db()
    if not quiet:
        say(step="removed", app=app)


def main():
    a = sys.argv[1:]
    try:
        if not a:
            print(__doc__); return
        if a[0] == "plan":
            say(**plan(a[1]))
        elif a[0] in ("install", "update"):
            signal.signal(signal.SIGTERM, stop_on_term)
            with locked(a[1]):
                install(a[1])
        elif a[0] == "install-recipe":
            signal.signal(signal.SIGTERM, stop_on_term)
            src_mod = load_sources()
            rec = src_mod.maker_recipe_for(a[1], arch=ARCH)
            if not rec:
                raise Refused("unavailable", f"{a[1]} has no verified maker recipe for {ARCH}")
            with locked(a[1]):
                install_recipe(a[1], rec)
        elif a[0] == "remove":
            with locked(a[1]):
                remove(a[1], keep_data="--data" not in a)
        elif a[0] == "list":
            for m in sorted(glob.glob(os.path.join(ROOT, "*/manifest.json"))):
                j = read_json(m)
                if not isinstance(j, dict) or not j.get("package"):
                    continue
                say(app=j["package"], version=j.get("version", ""), size=j.get("size", 0), packages=len(j.get("versions", {})),
                    source=j.get("source", "arch_bundle"), waiting=waiting(j["package"], j))
        elif a[0] == "run":
            run(a[1], a[a.index("--") + 1:] if "--" in a else [])
        else:
            print(__doc__); sys.exit(2)
    except Refused as e:
        say(step="refused", why=e.why, detail=e.detail); sys.exit(1)


if __name__ == "__main__":
    main()

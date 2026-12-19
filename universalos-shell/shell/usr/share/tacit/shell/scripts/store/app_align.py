#!/usr/bin/env python3
"""app_align.py: Align third-party apps (Tacit bundles, Flatpaks, and CLI installs) with Tacit's
design language: native compositor frame (no duplicate Windows/CSD buttons), Matugen dark GTK/Qt
theme, Tacit Sans font, Tacit cursor, Wayland Ozone, and Pinax file chooser portal.

Idempotent and conservative: never overwrites a setting the user has explicitly configured.
"""
import json, os, shutil, subprocess, sys

HOME = os.path.expanduser("~")
BUNDLE_DATA = os.path.join(HOME, ".local/share/tacit/app-data")
FLATPAK_VAR = os.path.join(HOME, ".var/app")
FLATPAK_STAMP = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.join(HOME, ".cache"), "tacit-flatpak-align.v1")

# Global Flatpak user overrides so every Flatpak app (Store or CLI `flatpak install`) inherits
# Tacit's Matugen gtk.css, gtk-decoration-layout=:, Tacit Sans, Quiet icons, Tacit cursor,
# Wayland Ozone, Pinax portal, and no duplicate Qt Wayland CSD bars.
FLATPAK_OVERRIDES = [
    "--filesystem=xdg-config/gtk-3.0:ro",
    "--filesystem=xdg-config/gtk-4.0:ro",
    "--filesystem=xdg-config/fontconfig:ro",
    "--filesystem=xdg-config/qt5ct:ro",
    "--filesystem=xdg-config/qt6ct:ro",
    "--filesystem=xdg-config/Kvantum:ro",
    "--filesystem=xdg-data/themes:ro",
    "--filesystem=xdg-data/icons:ro",
    "--filesystem=xdg-data/fonts:ro",
    "--env=GTK_THEME=adw-gtk3-dark",
    "--env=GTK_USE_PORTAL=1",
    "--env=ELECTRON_OZONE_PLATFORM_HINT=auto",
    "--env=QT_WAYLAND_DISABLE_WINDOWDECORATION=1",
    "--env=XCURSOR_THEME=Tacit",
    "--env=XCURSOR_SIZE=32",
]

# Custom-CSD apps whose built-in HTML/Electron titlebars ignore gtk-decoration-layout=: and
# QT_WAYLAND_DISABLE_WINDOWDECORATION=1. Each rule maps:
#   bundle_names, flatpak_ids, cli_bins, config_rel (under $HOME/.config or Flatpak config/),
#   json_key, default_value.
CUSTOM_CSD_RULES = [
    {
        "bundles": ("obsidian",),
        "flatpaks": ("md.obsidian.Obsidian",),
        "bins": ("obsidian",),
        "rel": "obsidian/obsidian.json",
        "key": "frame",
        "value": "native",
    },
    {
        "bundles": ("code",),
        "flatpaks": ("com.visualstudio.code",),
        "bins": ("code", "code-oss"),
        "rel": "Code - OSS/User/settings.json",
        "flatpak_rel": "Code/User/settings.json",
        "extra_cli_rels": ("Code/User/settings.json",),
        "key": "window.titleBarStyle",
        "value": "native",
    },
    {
        "bundles": ("vscodium",),
        "flatpaks": ("com.vscodium.codium",),
        "bins": ("codium", "vscodium"),
        "rel": "VSCodium/User/settings.json",
        "key": "window.titleBarStyle",
        "value": "native",
    },
]


def _seed_json_key(path, key, value):
    """Set key=value in a JSON object file only if key is absent. Returns True if written."""
    try:
        if os.path.exists(path):
            with open(path, encoding="utf-8") as f:
                cfg = json.load(f)
            if not isinstance(cfg, dict) or key in cfg:
                return False
        else:
            cfg = {}
        cfg[key] = value
        os.makedirs(os.path.dirname(path), exist_ok=True)
        tmp = path + ".tacit.tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(cfg, f, indent=2)
            f.write("\n")
        os.replace(tmp, path)
        return True
    except (OSError, ValueError):
        return False


def ensure_flatpak_overrides(force=False):
    """Apply Tacit's global Flatpak user overrides once (or when forced)."""
    if not shutil.which("flatpak"):
        return False
    override_file = os.path.join(HOME, ".local/share/flatpak/overrides/global")
    if not force and os.path.exists(FLATPAK_STAMP) and os.path.exists(override_file):
        return False
    try:
        res = subprocess.run(
            ["flatpak", "override", "--user", *FLATPAK_OVERRIDES],
            capture_output=True, text=True, timeout=15,
        )
        if res.returncode == 0:
            os.makedirs(os.path.dirname(FLATPAK_STAMP), exist_ok=True)
            with open(FLATPAK_STAMP, "w", encoding="utf-8") as f:
                f.write("ok\n")
            return True
    except (OSError, subprocess.TimeoutExpired):
        pass
    return False


def align_bundle(app, data_dir=None):
    """Align a Tacit bundle's app-data config before launch."""
    base = data_dir or os.path.join(BUNDLE_DATA, app)
    changed = False
    for r in CUSTOM_CSD_RULES:
        if app in r["bundles"]:
            changed |= _seed_json_key(os.path.join(base, ".config", r["rel"]), r["key"], r["value"])
    return changed


def align_flatpak(app_id):
    """Align a specific Flatpak app's config directory."""
    changed = False
    for r in CUSTOM_CSD_RULES:
        if app_id in r["flatpaks"]:
            rel = r.get("flatpak_rel", r["rel"])
            changed |= _seed_json_key(os.path.join(FLATPAK_VAR, app_id, "config", rel), r["key"], r["value"])
    return changed


def align_all(force_flatpak=False):
    """Align global Flatpak overrides plus all installed bundles, Flatpaks, and CLI apps."""
    changed = ensure_flatpak_overrides(force=force_flatpak)

    # 1. Installed Tacit bundles
    if os.path.isdir(BUNDLE_DATA):
        for app in os.listdir(BUNDLE_DATA):
            changed |= align_bundle(app, os.path.join(BUNDLE_DATA, app))

    # 2. Installed Flatpak apps (from Store or CLI `flatpak install`)
    installed_fp = set()
    if os.path.isdir(FLATPAK_VAR):
        installed_fp.update(os.listdir(FLATPAK_VAR))
    fp_exports = os.path.join(HOME, ".local/share/flatpak/exports/share/applications")
    if os.path.isdir(fp_exports):
        for name in os.listdir(fp_exports):
            if name.endswith(".desktop"):
                installed_fp.add(name[:-8])
    for aid in installed_fp:
        changed |= align_flatpak(aid)

    # 3. CLI / pacman / AUR installed apps (only touch when binary or config dir is present)
    cfg_root = os.environ.get("XDG_CONFIG_HOME") or os.path.join(HOME, ".config")
    for r in CUSTOM_CSD_RULES:
        has_bin = any(shutil.which(b) for b in r["bins"])
        rels = (r["rel"],) + tuple(r.get("extra_cli_rels", ()))
        for rel in rels:
            top_dir = os.path.join(cfg_root, rel.split("/", 1)[0])
            if has_bin or os.path.isdir(top_dir):
                changed |= _seed_json_key(os.path.join(cfg_root, rel), r["key"], r["value"])
    return changed


if __name__ == "__main__":
    args = sys.argv[1:]
    if "--flatpak" in args:
        ensure_flatpak_overrides(force="--force" in args)
    else:
        align_all(force_flatpak="--force" in args)

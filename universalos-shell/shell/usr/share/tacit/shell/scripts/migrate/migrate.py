#!/usr/bin/env python3
"""Tacit move-in helper: import everyday folders, bookmarks, and passwords from a Windows/Mac drive or USB stick.

Safety guarantees:
- Always supports --dry-run preview before copying a single byte.
- Never silently overwrites existing files (skip by default, or rename cleanly with --conflict rename).
- Never follows symlinks and rejects any symlink or path-traversal escape outside --source / --dest.
- Imported password exports are written with 0600 permissions inside a 0700 directory and never logged.
"""

from __future__ import annotations

import argparse
import csv
import html.parser
import json
import os
import pwd
import shutil
import stat
import sys
import tempfile
from pathlib import Path
from typing import Any
from urllib.parse import urlparse

DEFAULT_FOLDERS = ("Documents", "Pictures", "Music", "Downloads", "Desktop")
SYSTEM_PROFILE_NAMES = {
    "all users",
    "default",
    "default user",
    "defaultuser0",
    "public",
    "shared",
}


class BookmarkParser(html.parser.HTMLParser):
    """Parse standard Netscape HTML bookmarks exported by Chrome, Edge, Firefox, or Safari."""

    def __init__(self) -> None:
        super().__init__()
        self._folder_stack: list[str] = []
        self._in_h3 = False
        self._in_a = False
        self._h3_buf: list[str] = []
        self._a_buf: list[str] = []
        self._a_href = ""
        self._a_add_date = ""
        self.items: list[dict[str, Any]] = []

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        t = tag.lower()
        attr_map = {k.lower(): (v or "") for k, v in attrs}
        if t == "h3":
            self._in_h3 = True
            self._h3_buf = []
        elif t == "a":
            self._in_a = True
            self._a_buf = []
            self._a_href = attr_map.get("href", "").strip()
            self._a_add_date = attr_map.get("add_date", "").strip()

    def handle_endtag(self, tag: str) -> None:
        t = tag.lower()
        if t == "h3" and self._in_h3:
            self._in_h3 = False
            name = "".join(self._h3_buf).strip()
            if name:
                self._folder_stack.append(name)
        elif t == "dl":
            if self._folder_stack:
                self._folder_stack.pop()
        elif t == "a" and self._in_a:
            self._in_a = False
            title = "".join(self._a_buf).strip()
            url = self._a_href
            parsed = urlparse(url)
            if parsed.scheme in ("http", "https") and parsed.netloc:
                self.items.append(
                    {
                        "title": title or parsed.netloc,
                        "url": url,
                        "folder": "/".join(self._folder_stack),
                        "added": self._a_add_date,
                    }
                )

    def handle_data(self, data: str) -> None:
        if self._in_h3:
            self._h3_buf.append(data)
        elif self._in_a:
            self._a_buf.append(data)


def is_within(path: Path, root: Path) -> bool:
    try:
        path.resolve(strict=False).relative_to(root.resolve(strict=False))
        return True
    except ValueError:
        return False


def has_symlink_component(path: Path, stop_at: Path) -> bool:
    """Return True if path or any parent up to (and including) stop_at is a symlink."""
    cur = path
    stop_resolved = stop_at.resolve(strict=False)
    while True:
        if os.path.islink(cur):
            return True
        if cur == stop_at or cur.resolve(strict=False) == stop_resolved:
            return os.path.islink(stop_at)
        parent = cur.parent
        if parent == cur:
            return False
        cur = parent


def resolve_profile_root(source: Path, folders: list[str]) -> Path:
    """If source directly contains any requested user folder, use it; otherwise check <source>/Users/<profile>."""
    if any((source / f).is_dir() and not os.path.islink(source / f) for f in folders):
        return source
    users_dir = source / "Users"
    if users_dir.is_dir() and not os.path.islink(users_dir):
        candidates = []
        for entry in sorted(users_dir.iterdir()):
            if os.path.islink(entry) or not entry.is_dir():
                continue
            if entry.name.lower() in SYSTEM_PROFILE_NAMES:
                continue
            if any((entry / f).is_dir() and not os.path.islink(entry / f) for f in folders):
                candidates.append(entry)
        if len(candidates) == 1:
            return candidates[0]
    return source


def unique_rename_path(target: Path) -> Path:
    stem = target.stem
    suffix = target.suffix
    parent = target.parent
    idx = 1
    while True:
        cand = parent / f"{stem} (imported {idx}){suffix}"
        if not cand.exists() and not os.path.islink(cand):
            return cand
        idx += 1


def copy_file_no_overwrite(src: Path, dst: Path) -> None:
    """Atomically copy src to dst without ever overwriting an existing destination file.

    Keeps safe 0644 permissions (so FAT32/exFAT/NTFS 0777/0444 bits never carry over) and
    preserves timestamps on a best-effort basis so cross-filesystem metadata quirks never abort.
    """
    dst.parent.mkdir(parents=True, exist_ok=True)
    fd_out = os.open(dst, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o644)
    try:
        with os.fdopen(fd_out, "wb") as out_f, open(src, "rb") as in_f:
            shutil.copyfileobj(in_f, out_f, length=256 * 1024)
    except Exception:
        try:
            os.unlink(dst)
        except OSError:
            pass
        raise
    try:
        st = src.stat(follow_symlinks=False)
        os.utime(dst, ns=(st.st_atime_ns, st.st_mtime_ns))
    except OSError:
        pass


def atomic_write_json(path: Path, data: Any, *, mode: int = 0o644, dir_mode: int = 0o755) -> None:
    if os.path.islink(path) or os.path.islink(path.parent):
        raise ValueError(f"Refusing to write through a symbolic link: {path}")
    path.parent.mkdir(parents=True, exist_ok=True)
    os.chmod(path.parent, dir_mode)
    fd, tmp_name = tempfile.mkstemp(prefix=f".{path.name}.", suffix=".tmp", dir=str(path.parent))
    try:
        os.chmod(tmp_name, mode)
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            json.dump(data, fh, indent=2)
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


def import_bookmarks(bookmarks_path: Path, thyris_dir: Path, dry_run: bool) -> dict[str, Any]:
    if os.path.islink(bookmarks_path):
        raise ValueError("Bookmarks file cannot be a symbolic link")
    raw = bookmarks_path.read_text(encoding="utf-8", errors="replace")
    parser = BookmarkParser()
    parser.feed(raw)
    out_file = thyris_dir / "bookmarks-imported.json"
    existing: list[dict[str, Any]] = []
    if out_file.is_file() and not os.path.islink(out_file):
        try:
            loaded = json.loads(out_file.read_text(encoding="utf-8"))
            if isinstance(loaded, list):
                existing = loaded
        except (OSError, json.JSONDecodeError):
            existing = []
    seen_urls = {str(item.get("url", "")) for item in existing if isinstance(item, dict)}
    added = 0
    skipped = 0
    merged = list(existing)
    for item in parser.items:
        if item["url"] in seen_urls:
            skipped += 1
            continue
        seen_urls.add(item["url"])
        merged.append(item)
        added += 1
    if not dry_run and added > 0:
        atomic_write_json(out_file, merged, mode=0o600, dir_mode=0o700)
    return {"imported": added, "skipped": skipped, "target": str(out_file)}


def import_passwords(csv_path: Path, thyris_dir: Path, dry_run: bool) -> dict[str, Any]:
    if os.path.islink(csv_path):
        raise ValueError("Passwords CSV file cannot be a symbolic link")
    out_file = thyris_dir / "passwords-imported.json"
    existing: list[dict[str, Any]] = []
    if out_file.is_file() and not os.path.islink(out_file):
        try:
            loaded = json.loads(out_file.read_text(encoding="utf-8"))
            if isinstance(loaded, list):
                existing = loaded
        except (OSError, json.JSONDecodeError):
            existing = []
    seen = {
        (str(item.get("url", "")), str(item.get("username", "")))
        for item in existing
        if isinstance(item, dict)
    }
    added = 0
    skipped = 0
    merged = list(existing)
    with open(csv_path, "r", encoding="utf-8-sig", newline="") as fh:
        reader = csv.DictReader(fh)
        for row in reader:
            if not isinstance(row, dict):
                continue
            norm = {(k or "").strip().lower(): (v or "").strip() for k, v in row.items()}
            url = norm.get("url") or norm.get("origin") or norm.get("website") or ""
            username = norm.get("username") or norm.get("user") or norm.get("email") or ""
            password = norm.get("password") or ""
            name = norm.get("name") or norm.get("title") or ""
            if not url or not password:
                continue
            key = (url, username)
            if key in seen:
                skipped += 1
                continue
            seen.add(key)
            merged.append({"name": name, "url": url, "username": username, "password": password})
            added += 1
    if not dry_run and added > 0:
        atomic_write_json(out_file, merged, mode=0o600, dir_mode=0o700)
    return {"imported": added, "skipped": skipped, "target": str(out_file)}


def format_summary(result: dict[str, Any]) -> str:
    dry = result["dry_run"]
    copied = result["copied"]
    skipped = result["skipped"]
    renamed = result["renamed"]
    rejected = result["rejected_symlinks"]
    parts: list[str] = []
    if dry:
        parts.append(f"Ready to copy {copied} {'file' if copied == 1 else 'files'}")
    else:
        parts.append(f"Copied {copied} {'file' if copied == 1 else 'files'}")
    if renamed > 0:
        parts.append(f"{renamed} renamed to keep existing files")
    if skipped > 0:
        parts.append(f"skipped {skipped} already there")
    if rejected > 0:
        parts.append(f"ignored {rejected} unsafe {'link' if rejected == 1 else 'links'}")
    bm = result.get("bookmarks")
    if bm and bm.get("imported", 0) > 0:
        n = bm["imported"]
        parts.append(f"{'ready for ' if dry else 'imported '}{n} {'bookmark' if n == 1 else 'bookmarks'}")
    pw = result.get("passwords")
    if pw and pw.get("imported", 0) > 0:
        n = pw["imported"]
        parts.append(f"{'ready for ' if dry else 'imported '}{n} saved {'password' if n == 1 else 'passwords'}")
    return " · ".join(parts)


def run_migration(
    source_root: Path,
    dest_root: Path,
    folders: list[str],
    conflict: str,
    dry_run: bool,
    bookmarks_file: Path | None = None,
    passwords_file: Path | None = None,
    thyris_dir: Path | None = None,
) -> dict[str, Any]:
    if os.path.islink(source_root):
        raise ValueError("Source folder cannot be a symbolic link")
    if not source_root.is_dir():
        raise ValueError(f"Source folder not found: {source_root}")
    if os.path.islink(dest_root):
        raise ValueError("Destination folder cannot be a symbolic link")

    src_real = source_root.resolve(strict=True)
    dst_real = dest_root.resolve(strict=False)
    if is_within(dst_real, src_real) or is_within(src_real, dst_real):
        raise ValueError("Source and destination folders cannot overlap")

    clean_folders: list[str] = []
    for name in folders:
        name = name.strip()
        if not name or "/" in name or "\\" in name or name in (".", ".."):
            raise ValueError(f"Invalid folder name: {name!r}")
        clean_folders.append(name)

    profile_root = resolve_profile_root(src_real, clean_folders)
    if not is_within(profile_root, src_real):
        raise ValueError("Resolved profile escaped source root")

    copied = 0
    skipped = 0
    renamed = 0
    bytes_total = 0
    rejected_symlinks = 0
    warnings: list[str] = []
    folder_counts: dict[str, int] = {}

    for folder in clean_folders:
        src_folder = profile_root / folder
        if os.path.islink(src_folder):
            rejected_symlinks += 1
            warnings.append(f"Skipped symbolic link folder: {folder}")
            continue
        if not src_folder.is_dir():
            continue
        if not is_within(src_folder, src_real):
            rejected_symlinks += 1
            warnings.append(f"Skipped folder outside source root: {folder}")
            continue

        dst_folder = dst_real / folder
        if os.path.islink(dst_folder):
            rejected_symlinks += 1
            warnings.append(f"Refused destination symbolic link: {folder}")
            continue

        count_in_folder = 0
        for dirpath, dirnames, filenames in os.walk(src_folder, topdown=True, followlinks=False):
            cur_dir = Path(dirpath)
            if os.path.islink(cur_dir) or not is_within(cur_dir, src_real):
                rejected_symlinks += 1
                dirnames[:] = []
                continue

            # Prune symlinked subdirectories before descending
            safe_dirs: list[str] = []
            for d in sorted(dirnames):
                child = cur_dir / d
                if os.path.islink(child) or not is_within(child, src_real):
                    rejected_symlinks += 1
                    warnings.append(f"Skipped unsafe link: {child.relative_to(profile_root)}")
                else:
                    safe_dirs.append(d)
            dirnames[:] = safe_dirs

            rel_dir = cur_dir.relative_to(src_folder)
            if ".." in rel_dir.parts:
                rejected_symlinks += 1
                continue

            for fname in sorted(filenames):
                src_file = cur_dir / fname
                if os.path.islink(src_file) or not is_within(src_file, src_real):
                    rejected_symlinks += 1
                    warnings.append(f"Skipped unsafe link: {src_file.relative_to(profile_root)}")
                    continue
                try:
                    st = src_file.stat(follow_symlinks=False)
                except OSError:
                    continue
                if not stat.S_ISREG(st.st_mode):
                    continue
                size = st.st_size

                rel_file = src_file.relative_to(src_folder)
                if ".." in rel_file.parts:
                    rejected_symlinks += 1
                    continue

                dst_file = dst_folder / rel_file
                if not is_within(dst_file, dst_real) or has_symlink_component(dst_file, dst_real):
                    rejected_symlinks += 1
                    warnings.append(f"Refused unsafe destination path: {folder}/{rel_file}")
                    continue

                if dst_file.exists():
                    if conflict == "rename":
                        dst_file = unique_rename_path(dst_file)
                        renamed += 1
                    else:
                        skipped += 1
                        continue

                if not dry_run:
                    copy_file_no_overwrite(src_file, dst_file)
                copied += 1
                count_in_folder += 1
                bytes_total += size

        folder_counts[folder] = count_in_folder

    resolved_thyris = thyris_dir or (dst_real / ".config" / "thyris")
    bookmarks_res = import_bookmarks(bookmarks_file, resolved_thyris, dry_run) if bookmarks_file else None
    passwords_res = import_passwords(passwords_file, resolved_thyris, dry_run) if passwords_file else None

    result: dict[str, Any] = {
        "ok": True,
        "dry_run": dry_run,
        "source": str(profile_root),
        "dest": str(dst_real),
        "conflict": conflict,
        "copied": copied,
        "skipped": skipped,
        "renamed": renamed,
        "bytes": bytes_total,
        "rejected_symlinks": rejected_symlinks,
        "folders": folder_counts,
        "bookmarks": bookmarks_res,
        "passwords": passwords_res,
        "warnings": warnings,
    }
    result["summary"] = format_summary(result)
    return result


def default_drive_scan_roots() -> list[Path]:
    user = os.environ.get("USER", "").strip()
    if not user:
        try:
            user = pwd.getpwuid(os.getuid()).pw_name
        except KeyError:
            user = ""
    roots: list[Path] = []
    if user and "/" not in user and "\\" not in user and user not in (".", ".."):
        roots.append(Path("/run/media") / user)
        roots.append(Path("/media") / user)
    roots.append(Path("/mnt"))
    return roots


def list_drives(
    scan_roots: list[Path] | None = None,
    folders: list[str] | tuple[str, ...] = DEFAULT_FOLDERS,
) -> dict[str, Any]:
    """List mounted/available removable drives safely without following symlinks."""
    roots = scan_roots if scan_roots is not None else default_drive_scan_roots()
    clean_folders = [f.strip() for f in folders if f.strip() and "/" not in f and "\\" not in f and f not in (".", "..")]
    drives: list[dict[str, Any]] = []
    seen_real: set[str] = set()

    for base in roots:
        if os.path.islink(base) or not base.is_dir():
            continue
        try:
            base_real = base.resolve(strict=True)
            entries = sorted(base.iterdir(), key=lambda p: p.name.lower())
        except OSError:
            continue

        for entry in entries:
            if entry.name.startswith("."):
                continue
            if os.path.islink(entry) or not entry.is_dir():
                continue
            try:
                entry_real = entry.resolve(strict=True)
            except OSError:
                continue
            if not is_within(entry_real, base_real):
                continue
            key = str(entry_real)
            if key in seen_real:
                continue

            # Skip unreadable or empty placeholder mount points (e.g. unmounted /mnt/* dirs)
            try:
                has_any = any(True for _ in os.scandir(entry_real))
            except OSError:
                continue
            if not has_any:
                continue

            profile_root = resolve_profile_root(entry_real, clean_folders)
            if not is_within(profile_root, entry_real):
                profile_root = entry_real
            detected = [
                f
                for f in clean_folders
                if (profile_root / f).is_dir() and not os.path.islink(profile_root / f)
            ]
            seen_real.add(key)
            drives.append(
                {
                    "name": entry.name,
                    "path": str(entry),
                    "profile_root": str(profile_root),
                    "folders": detected,
                }
            )

    return {"ok": True, "drives": drives}


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Move files, bookmarks, and passwords into Tacit.")
    parser.add_argument("--list-drives", action="store_true", help="List detected removable drives as JSON")
    parser.add_argument(
        "--scan-roots",
        default="",
        help="Optional comma-separated mount roots to scan with --list-drives",
    )
    parser.add_argument("--source", default="", help="Mounted Windows/Mac drive, user folder, or USB stick")
    parser.add_argument("--dest", default=os.path.expanduser("~"), help="Destination home folder (default: ~)")
    parser.add_argument(
        "--folders",
        default=",".join(DEFAULT_FOLDERS),
        help="Comma-separated list of user folders to copy",
    )
    parser.add_argument(
        "--conflict",
        choices=("skip", "rename"),
        default="skip",
        help="What to do if a file already exists (default: skip; never overwrites)",
    )
    parser.add_argument("--bookmarks", default="", help="Optional Netscape HTML bookmarks file to import for Thyris")
    parser.add_argument("--passwords", default="", help="Optional browser CSV passwords file to import for Thyris")
    parser.add_argument("--thyris-dir", default="", help="Override Thyris config directory for imports")
    parser.add_argument("--dry-run", action="store_true", help="Preview what will be copied without changing anything")
    parser.add_argument("--json", action="store_true", help="Print structured JSON output")
    args = parser.parse_args(argv)

    if args.list_drives:
        custom_roots = (
            [Path(r.strip()).expanduser() for r in args.scan_roots.split(",") if r.strip()]
            if args.scan_roots.strip()
            else None
        )
        res = list_drives(
            scan_roots=custom_roots,
            folders=[f for f in args.folders.split(",") if f.strip()],
        )
        print(json.dumps(res))
        return 0

    if not args.source.strip():
        parser.error("--source is required unless --list-drives is set")

    try:
        res = run_migration(
            source_root=Path(args.source).expanduser(),
            dest_root=Path(args.dest).expanduser(),
            folders=[f for f in args.folders.split(",") if f.strip()],
            conflict=args.conflict,
            dry_run=args.dry_run,
            bookmarks_file=Path(args.bookmarks).expanduser() if args.bookmarks else None,
            passwords_file=Path(args.passwords).expanduser() if args.passwords else None,
            thyris_dir=Path(args.thyris_dir).expanduser() if args.thyris_dir else None,
        )
    except Exception as exc:
        err = {"ok": False, "error": str(exc)}
        if args.json:
            print(json.dumps(err))
        else:
            print(f"Could not move files: {exc}", file=sys.stderr)
        return 1

    if args.json:
        print(json.dumps(res))
    else:
        print(res["summary"])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

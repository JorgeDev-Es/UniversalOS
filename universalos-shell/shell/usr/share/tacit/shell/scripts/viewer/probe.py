#!/usr/bin/env python3
"""Viewer helper: facts a Qt item cannot read, as one JSON line.

  probe.py facts <path>        image: EXIF; video/audio: ffprobe tags + a poster or cover jpg
  probe.py peaks <path> [n]    n loudness peaks (0..1) for the audio waveform ticks
  probe.py pages <path> [max]  pdftoppm pages as png, for files PDFium refuses

Results are cached under ~/.cache/tacit-viewer, keyed by path + mtime + size.
"""
import array, glob, hashlib, json, os, re, shutil, subprocess, sys, tarfile, zipfile

CACHE = os.path.expanduser("~/.cache/tacit-viewer")


def key(path):
    st = os.stat(path)
    return hashlib.sha1(f"{path}\0{st.st_mtime_ns}\0{st.st_size}".encode()).hexdigest()[:20]


def run(cmd, **kw):
    # a byte that is not UTF-8 (exiv2 prints a camera's Latin-1 Copyright "\xa9 2020" as it is) is replaced: strict
    # decoding raised, and the picture lost its size, date and camera with it
    text = kw.pop("text", True)
    return subprocess.run(cmd, capture_output=True, text=text, errors="replace" if text else None,
                          timeout=kw.pop("timeout", 60), **kw)


def _svg_dims(path):
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            head = f.read(8192)
        m = re.search(r"<svg\b([^>]*)>", head, re.I | re.S)
        if m:
            attrs = m.group(1)
            mw = re.search(r'\bwidth\s*=\s*["\']\s*([0-9.]+)\s*(?:px)?\s*["\']', attrs, re.I)
            mh = re.search(r'\bheight\s*=\s*["\']\s*([0-9.]+)\s*(?:px)?\s*["\']', attrs, re.I)
            if mw and mh:
                w, h = int(round(float(mw.group(1)))), int(round(float(mh.group(1))))
                if w > 0 and h > 0:
                    return w, h
            mv = re.search(r'\bviewBox\s*=\s*["\']([^"\']+)["\']', attrs, re.I)
            if mv:
                nums = [float(x) for x in re.findall(r"[-+]?[0-9]*\.?[0-9]+", mv.group(1))]
                if len(nums) >= 4 and nums[2] > 0 and nums[3] > 0:
                    return int(round(nums[2])), int(round(nums[3]))
    except OSError:
        pass
    return 0, 0


def _fallback_image_dims(path):
    try:
        from PIL import Image
        with Image.open(path) as im:
            w, h = im.size
            try:
                orient = im.getexif().get(274, 1)
                if orient in (5, 6, 7, 8):
                    w, h = h, w
            except Exception:
                pass
            if w > 0 and h > 0:
                return int(w), int(h)
    except Exception:
        pass
    if shutil.which("identify"):
        try:
            r = run(["identify", "-ping", "-format", "%w %h", f"{path}[0]"], timeout=10)
            nums = [int(n) for n in re.findall(r"\d+", r.stdout)]
            if len(nums) >= 2 and nums[0] > 0 and nums[1] > 0:
                return nums[0], nums[1]
        except Exception:
            pass
    return 0, 0


def facts(path):
    out = {}
    ext = path.rsplit(".", 1)[-1].lower()
    if ext == "svg":
        w, h = _svg_dims(path)
        if w <= 0 or h <= 0:
            w, h = _fallback_image_dims(path)
        if w > 0 and h > 0:
            out["w"], out["h"] = w, h
        return out
    exif_exts = ("jpg", "jpeg", "tif", "tiff", "webp", "png", "avif", "heic", "heif")
    if ext in exif_exts or ext in ("gif", "bmp", "ico"):
        ex = {}
        if ext in exif_exts or ext in ("gif", "bmp"):
            r = run(["exiv2", "-q", "-Pkt", path])
            # the summary line has the pixel size even where there is no EXIF block
            summ = run(["exiv2", "-q", path]).stdout
            for line in summ.splitlines():
                if line.startswith("Image size"):
                    nums = [int(n) for n in re.findall(r"\d+", line)]
                    if len(nums) >= 2:
                        out["w"], out["h"] = nums[0], nums[1]
            for line in r.stdout.splitlines():
                k, _, v = line.partition(" ")
                ex[k] = v.strip()
        if ext in exif_exts:
            out["exif"] = {
                "taken": ex.get("Exif.Photo.DateTimeOriginal", ""),
                "make": ex.get("Exif.Image.Make", ""),
                "model": ex.get("Exif.Image.Model", ""),
                "lens": ex.get("Exif.Photo.LensModel", ""),
                "focal": ex.get("Exif.Photo.FocalLength", ""),
                "fnumber": ex.get("Exif.Photo.FNumber", ""),
                "exposure": ex.get("Exif.Photo.ExposureTime", ""),
                "iso": ex.get("Exif.Photo.ISOSpeedRatings", ""),
            }
        # orientation 5-8 is a quarter turn: the picture is shown with width and height swapped
        # (read from the same listing: exiv2 spells 5-8 as "left, top", "right, top", "right, bottom", "left, bottom")
        o = ex.get("Exif.Image.Orientation", "")
        if o.split(",")[0] in ("left", "right") and "w" in out:
            out["w"], out["h"] = out["h"], out["w"]
        if "w" not in out or out["w"] <= 0 or out.get("h", 0) <= 0:
            w, h = _fallback_image_dims(path)
            if w > 0 and h > 0:
                out["w"], out["h"] = w, h
        return out
    r = run(["ffprobe", "-v", "error", "-print_format", "json", "-show_format", "-show_streams", path])
    try:
        j = json.loads(r.stdout)
    except ValueError:
        return out
    fmt = j.get("format", {})
    tags = {k.lower(): v for k, v in fmt.get("tags", {}).items()}
    streams = j.get("streams", [])
    vs = next((s for s in streams if s.get("codec_type") == "video" and s.get("disposition", {}).get("attached_pic") != 1), None)
    cover = next((s for s in streams if s.get("disposition", {}).get("attached_pic") == 1), None)
    au = next((s for s in streams if s.get("codec_type") == "audio"), None)
    dur = float(fmt.get("duration") or 0)
    out.update(duration=dur, bitrate=int(fmt.get("bit_rate") or 0), tags=tags,
               codec=(vs or au or {}).get("codec_name", ""),
               acodec=(au or {}).get("codec_name", ""),
               rate=int((au or {}).get("sample_rate") or 0),
               channels=int((au or {}).get("channels") or 0))
    if vs:
        num, _, den = vs.get("avg_frame_rate", "0/1").partition("/")
        out.update(w=vs.get("width", 0), h=vs.get("height", 0), fps=round(float(num) / float(den or 1), 2) if float(den or 1) else 0)
        rot = 0
        for sd in vs.get("side_data_list", []) or []:
            rot = abs(int(sd.get("rotation", 0)))
        if rot in (90, 270):
            out["w"], out["h"] = out["h"], out["w"]
    os.makedirs(f"{CACHE}/thumbs", exist_ok=True)
    jpg = f"{CACHE}/thumbs/{key(path)}.jpg"
    if not os.path.exists(jpg):
        # rendered beside the final name and renamed on success, so a cut-off ffmpeg never leaves a truncated jpg
        tmp = f"{jpg}.{os.getpid()}.part.jpg"
        try:
            r = None
            if vs:
                r = run(["ffmpeg", "-v", "error", "-y", "-ss", f"{min(1.0, dur / 10):.2f}", "-i", path,
                         "-frames:v", "1", "-vf", "scale=720:-2", "-q:v", "4", tmp])
            elif cover:
                r = run(["ffmpeg", "-v", "error", "-y", "-i", path, "-map", f"0:{cover['index']}", "-frames:v", "1",
                         "-vf", "scale=720:720:force_original_aspect_ratio=decrease", "-q:v", "3", tmp])
            if r and r.returncode == 0 and os.path.exists(tmp):
                os.replace(tmp, jpg)
        finally:
            if os.path.exists(tmp):
                os.remove(tmp)
    if os.path.exists(jpg):
        out["thumb"] = jpg
    return out


def peaks(path, n):
    os.makedirs(f"{CACHE}/peaks", exist_ok=True)
    cache = f"{CACHE}/peaks/{key(path)}-{n}.json"
    try:
        with open(cache) as f:
            return json.load(f)
    except (OSError, ValueError):
        pass    # none yet, or one cut short: made again
    r = run(["ffmpeg", "-v", "error", "-i", path, "-vn", "-ac", "1", "-ar", "4000", "-f", "s16le", "-"], text=False, timeout=300)
    a = array.array("h")
    a.frombytes(r.stdout[: len(r.stdout) // 2 * 2])
    if not len(a):
        return {"peaks": []}
    step = max(1, len(a) // n)
    pk = [max(map(abs, a[i * step:(i + 1) * step] or [0])) / 32768 for i in range(n)]
    top = max(pk) or 1
    res = {"peaks": [round(p / top, 3) for p in pk]}
    with open(cache + ".tmp", "w") as f:
        json.dump(res, f)
    os.replace(cache + ".tmp", cache)
    return res


def pages(path, limit):
    # the page limit is part of the name: pages made for a smaller limit are not served as all of them
    d = f"{CACHE}/pages/{key(path)}-{limit}"
    if not os.path.isdir(d):
        # rendered into a temp folder and renamed on success, so a timeout or a closed viewer never leaves a partial set
        tmp = f"{d}.{os.getpid()}.part"
        # a killed probe leaves its folder behind; remove those whose process is gone
        for f in glob.glob(f"{d}.*.part"):
            pid = f.rsplit(".", 2)[-2]
            if pid.isdigit() and not os.path.exists(f"/proc/{pid}"):
                shutil.rmtree(f, ignore_errors=True)
        os.makedirs(tmp, exist_ok=True)
        try:
            r = run(["pdftoppm", "-r", "110", "-png", "-l", str(limit), path, f"{tmp}/p"], timeout=240)
            # a bad page after good ones is the file's own end; a killed pdftoppm (a signal) is not
            if r.returncode >= 0 and any(f.endswith(".png") for f in os.listdir(tmp)):
                try:
                    os.rename(tmp, d)
                except OSError:
                    pass  # another probe finished the same folder first; use that one
        finally:
            shutil.rmtree(tmp, ignore_errors=True)
    if not os.path.isdir(d):
        return {"pages": []}
    return {"pages": sorted(os.path.join(d, f) for f in os.listdir(d) if f.endswith(".png"))}


_SINGLE_STREAM_EXTS = (".gz", ".bz2", ".bz", ".xz", ".zst", ".lz4", ".lz", ".lzma")
_BSDTAR_LINE = re.compile(
    r"^(?P<mode>[d\-lbcps][rwxstST\-]{9}[+@.]?)\s+\d+\s+\S+\s+\S+\s+"
    r"(?:(?P<size>\d+)|\d+,\s*\d+)\s+\S+\s+\S+\s+\S+\s+(?P<name>.+)$"
)


def _clean_archive_name(raw):
    nm = re.sub(r"^(?:\./)+", "", raw.strip()).rstrip("/")
    if not nm or nm == "." or nm == "__MACOSX" or nm.startswith("__MACOSX/"):
        return ""
    return nm


def _strip_stream_ext(name):
    low = name.lower()
    for ext in _SINGLE_STREAM_EXTS:
        if low.endswith(ext) and len(name) > len(ext):
            return name[: -len(ext)]
    return name


def _single_stream_size(path):
    low = path.lower()
    env = {**os.environ, "LC_ALL": "C"}
    try:
        if low.endswith(".zst") and shutil.which("zstd"):
            r = run(["zstd", "-lv", "--", path], env=env, stdin=subprocess.DEVNULL, timeout=15)
            if r.returncode == 0:
                m = re.search(r"Decompressed Size:.*?\((\d+)\s+B\)", r.stdout)
                if m:
                    return int(m.group(1)), True
        elif low.endswith(".xz") and shutil.which("xz"):
            r = run(["xz", "--robot", "-l", "--", path], env=env, stdin=subprocess.DEVNULL, timeout=15)
            if r.returncode == 0:
                for line in r.stdout.splitlines():
                    parts = line.split("\t")
                    if parts and parts[0] == "totals" and len(parts) >= 5 and parts[4].isdigit():
                        return int(parts[4]), True
        elif low.endswith(".gz") and shutil.which("gzip"):
            r = run(["gzip", "-l", "--", path], env=env, stdin=subprocess.DEVNULL, timeout=15)
            if r.returncode == 0:
                lines = [l.strip() for l in r.stdout.splitlines() if l.strip()]
                if len(lines) >= 2:
                    parts = lines[-1].split()
                    if len(parts) >= 2 and parts[1].isdigit():
                        return int(parts[1]), True
    except Exception:
        pass
    return 0, False


def _archive_bsdtar(path, limit):
    if not shutil.which("bsdtar"):
        return None
    r = run(["bsdtar", "-tvf", path], env={**os.environ, "LC_ALL": "C"}, stdin=subprocess.DEVNULL, timeout=30)
    if r.returncode != 0:
        return None
    entries = []
    total_files = 0
    total_size = 0
    matched_any = False
    for line in r.stdout.splitlines():
        m = _BSDTAR_LINE.match(line)
        if not m:
            continue
        matched_any = True
        mode = m.group("mode")
        raw_name = m.group("name")
        if mode.startswith("l") and " -> " in raw_name:
            raw_name = raw_name.split(" -> ", 1)[0]
        elif " link to " in raw_name:
            raw_name = raw_name.split(" link to ", 1)[0]
        is_dir = mode.startswith("d") or raw_name.endswith("/")
        nm = _clean_archive_name(raw_name)
        if not nm:
            continue
        sz = int(m.group("size") or 0) if not is_dir else 0
        if not is_dir:
            total_files += 1
            total_size += sz
        if len(entries) < limit:
            entries.append({"name": nm + ("/" if is_dir else ""), "size": sz, "isDir": is_dir})
    if not matched_any and r.stdout.strip():
        return None
    return {"entries": entries, "totalFiles": total_files, "totalSize": total_size}


def _archive_7z(path, limit):
    if not shutil.which("7z"):
        return None
    r = run(
        ["7z", "l", "-slt", "-ba", "-bd", "-bsp0", "-p-", "--", path],
        env={**os.environ, "LC_ALL": "C"},
        stdin=subprocess.DEVNULL,
        timeout=30,
    )
    if r.returncode != 0:
        msg = (r.stdout + "\n" + r.stderr).lower()
        if "encrypted" in msg or "wrong password" in msg:
            return {"error": "Archive is password-protected", "entries": [], "totalFiles": 0, "totalSize": 0}
        return None
    blocks = []
    cur = {}
    for line in r.stdout.splitlines():
        if not line.strip():
            if cur:
                blocks.append(cur)
                cur = {}
            continue
        if " = " in line:
            k, v = line.split(" = ", 1)
            cur[k.strip()] = v.strip()
        elif line.endswith(" ="):
            cur[line[:-2].strip()] = ""
    if cur:
        blocks.append(cur)
    if not blocks:
        return None
    entries = []
    total_files = 0
    total_size = 0
    base_fallback = _strip_stream_ext(os.path.basename(path))
    is_single_stream = len(blocks) == 1 and path.lower().endswith(_SINGLE_STREAM_EXTS)
    for b in blocks:
        raw_name = b.get("Path", "")
        if not raw_name and is_single_stream:
            raw_name = base_fallback
        nm = _clean_archive_name(raw_name)
        if not nm:
            continue
        attrs = b.get("Attributes", "")
        mode = b.get("Mode", "")
        is_dir = b.get("Folder") == "+" or attrs.startswith("D") or mode.startswith("d")
        sz_raw = b.get("Size", "")
        sz_known = sz_raw.isdigit()
        sz = int(sz_raw) if (not is_dir and sz_known) else 0
        if not is_dir and is_single_stream and not sz_known:
            sz, sz_known = _single_stream_size(path)
        if not is_dir:
            total_files += 1
            total_size += sz
        if len(entries) < limit:
            entry = {"name": nm + ("/" if is_dir else ""), "size": sz, "isDir": is_dir}
            if not is_dir and not sz_known:
                entry["sizeUnknown"] = True
            entries.append(entry)
    return {"entries": entries, "totalFiles": total_files, "totalSize": total_size}


def archive(path, limit=12):
    os.makedirs(f"{CACHE}/archives", exist_ok=True)
    cache = f"{CACHE}/archives/{key(path)}-{limit}.json"
    try:
        with open(cache) as f:
            return json.load(f)
    except (OSError, ValueError):
        pass
    res = None
    low = path.lower()
    if zipfile.is_zipfile(path):
        try:
            entries = []
            total_files = 0
            total_size = 0
            with zipfile.ZipFile(path, "r") as zf:
                for info in zf.infolist():
                    nm = _clean_archive_name(info.filename)
                    if not nm:
                        continue
                    is_dir = info.is_dir()
                    if not is_dir:
                        total_files += 1
                        total_size += max(0, info.file_size)
                    if len(entries) < limit:
                        entries.append({"name": nm + ("/" if is_dir else ""), "size": 0 if is_dir else max(0, info.file_size), "isDir": is_dir})
            res = {"entries": entries, "totalFiles": total_files, "totalSize": total_size}
        except (zipfile.BadZipFile, OSError, RuntimeError):
            res = None
    elif low.endswith((".tar", ".tar.gz", ".tgz", ".tar.bz2", ".tbz", ".tbz2", ".tar.xz", ".txz")):
        try:
            entries = []
            total_files = 0
            total_size = 0
            with tarfile.open(path, "r:*") as tf:
                for m in tf.getmembers():
                    nm = _clean_archive_name(m.name)
                    if not nm:
                        continue
                    is_dir = m.isdir()
                    if not is_dir:
                        total_files += 1
                        total_size += max(0, m.size)
                    if len(entries) < limit:
                        entries.append({"name": nm + ("/" if is_dir else ""), "size": 0 if is_dir else max(0, m.size), "isDir": is_dir})
            res = {"entries": entries, "totalFiles": total_files, "totalSize": total_size}
        except (tarfile.TarError, OSError):
            res = None
    if res is None:
        res = _archive_bsdtar(path, limit)
    if res is None:
        res = _archive_7z(path, limit)
    if res is None and low.endswith(_SINGLE_STREAM_EXTS):
        inner = _strip_stream_ext(os.path.basename(path))
        if inner:
            sz, known = _single_stream_size(path)
            entry = {"name": inner, "size": sz, "isDir": False}
            if not known:
                entry["sizeUnknown"] = True
            res = {"entries": [entry], "totalFiles": 1, "totalSize": sz}
    if res is None:
        return {"error": "Unsupported archive format", "entries": [], "totalFiles": 0, "totalSize": 0}
    if "error" in res:
        return res
    with open(cache + ".tmp", "w") as f:
        json.dump(res, f)
    os.replace(cache + ".tmp", cache)
    return res


if __name__ == "__main__":
    mode, path = sys.argv[1], sys.argv[2]
    try:
        if mode == "facts":
            res = facts(path)
        elif mode == "peaks":
            res = peaks(path, int(sys.argv[3]) if len(sys.argv) > 3 else 120)
        elif mode == "archive":
            res = archive(path, int(sys.argv[3]) if len(sys.argv) > 3 else 12)
        else:
            res = pages(path, int(sys.argv[3]) if len(sys.argv) > 3 else 60)
    except Exception as e:  # a probe failing leaves the viewer with what Qt knows
        res = {"error": str(e)}
    res["path"] = path
    print(json.dumps(res))

#!/usr/bin/env python3
"""Sandboxed universal file preview decoder for Tacit OS (tacit-peek).

Executed inside bubblewrap with zero network, zero $HOME access, and bounded
tmpfs/CPU/memory limits:
  python3 -I /in/worker.py <target_path> <out_png_path> [page_index]

Always emits exactly one valid JSON object on stdout and never raw tracebacks.
"""
from __future__ import annotations

import csv
import io
import json
import os
import re
import resource
import shutil
import stat
import subprocess
import sys
import tarfile
import warnings
import xml.etree.ElementTree as ET
import zipfile
from typing import Any

MAX_AS_BYTES = 256 * 1024 * 1024
MEDIA_CHILD_AS_BYTES = 1024 * 1024 * 1024
MAX_CPU_SECONDS = 10
MAX_IMAGE_PIXELS = 67_108_864
MAX_IMAGE_SIDE = 16384
PREVIEW_MAX_SIDE = 1600
MAX_TEXT_BYTES = 65_536
MAX_PDF_TEXT_BYTES = 4096
MAX_CSV_BYTES = 262_144
MAX_TABLE_ROWS = 50
MAX_TABLE_COLS = 20
MAX_XLSX_UNCOMPRESSED = 16 * 1024 * 1024
MAX_ARCHIVE_ENTRIES = 500
MAX_ARCHIVE_NAME_BYTES = 256
MAX_CELL_BYTES = 256
MAX_TAR_SCAN_ENTRIES = 10_000

_IMAGE_EXTS = {
    ".png", ".jpg", ".jpeg", ".webp", ".gif", ".bmp", ".tif", ".tiff",
    ".ico", ".avif", ".heic", ".heif",
}
_VIDEO_EXTS = {
    ".mp4", ".m4v", ".mkv", ".webm", ".mov", ".avi", ".wmv", ".flv", ".ogv", ".3gp",
}
_AUDIO_EXTS = {
    ".mp3", ".wav", ".ogg", ".opus", ".flac", ".m4a", ".aac", ".wma", ".aiff", ".aif",
}
_TAR_EXTS = (
    ".tar", ".tar.gz", ".tgz", ".tar.bz2", ".tbz", ".tbz2", ".tar.xz", ".txz",
)
_TEXT_MIMES = {
    ".md": "text/markdown",
    ".markdown": "text/markdown",
    ".json": "application/json",
    ".jsonl": "application/x-ndjson",
    ".yaml": "text/yaml",
    ".yml": "text/yaml",
    ".toml": "application/toml",
    ".xml": "application/xml",
    ".html": "text/html",
    ".htm": "text/html",
    ".css": "text/css",
    ".js": "text/javascript",
    ".mjs": "text/javascript",
    ".ts": "text/typescript",
    ".tsx": "text/typescript",
    ".py": "text/x-python",
    ".rs": "text/x-rust",
    ".qml": "text/x-qml",
    ".sh": "text/x-shellscript",
    ".c": "text/x-c",
    ".h": "text/x-c",
    ".cpp": "text/x-c++",
    ".hpp": "text/x-c++",
    ".go": "text/x-go",
    ".java": "text/x-java",
    ".sql": "application/sql",
    ".eml": "message/rfc822",
    ".log": "text/plain",
    ".txt": "text/plain",
}
_EXT_MIMES = {
    ".pdf": "application/pdf",
    ".png": "image/png",
    ".jpg": "image/jpeg",
    ".jpeg": "image/jpeg",
    ".webp": "image/webp",
    ".gif": "image/gif",
    ".bmp": "image/bmp",
    ".tif": "image/tiff",
    ".tiff": "image/tiff",
    ".ico": "image/x-icon",
    ".avif": "image/avif",
    ".heic": "image/heic",
    ".csv": "text/csv",
    ".tsv": "text/tab-separated-values",
    ".xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
    ".docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    ".pptx": "application/vnd.openxmlformats-officedocument.presentationml.presentation",
    ".zip": "application/zip",
    ".tar": "application/x-tar",
    ".gz": "application/gzip",
    ".bz2": "application/x-bzip2",
    ".xz": "application/x-xz",
    ".mp4": "video/mp4",
    ".m4v": "video/mp4",
    ".mkv": "video/x-matroska",
    ".webm": "video/webm",
    ".mov": "video/quicktime",
    ".avi": "video/x-msvideo",
    ".mp3": "audio/mpeg",
    ".wav": "audio/wav",
    ".ogg": "audio/ogg",
    ".opus": "audio/opus",
    ".flac": "audio/flac",
    ".m4a": "audio/mp4",
    ".aac": "audio/aac",
}


class PeekError(Exception):
    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code
        self.message = message


def _emit(payload: dict[str, Any]) -> None:
    sys.stdout.write(json.dumps(payload, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def _fail(code: str, message: str) -> dict[str, Any]:
    return {"ok": False, "code": code, "message": message}


def _ok(
    kind: str,
    size_bytes: int,
    mime: str,
    *,
    pages: int = 1,
    page: int = 0,
    preview_png: str | None = None,
    text_head: str | None = None,
    table: dict[str, Any] | None = None,
    entries: list[dict[str, Any]] | None = None,
    dims: list[int] | None = None,
    duration_ms: int | None = None,
    encrypted: bool = False,
    extra_facts: dict[str, Any] | None = None,
) -> dict[str, Any]:
    facts: dict[str, Any] = {
        "size_bytes": int(size_bytes),
        "dims": dims,
        "duration_ms": duration_ms,
        "mime": mime,
        "encrypted": bool(encrypted),
    }
    if extra_facts:
        facts.update(extra_facts)
    return {
        "ok": True,
        "kind": kind,
        "pages": int(pages),
        "page": int(page),
        "preview_png": preview_png,
        "text_head": text_head,
        "table": table,
        "entries": entries,
        "facts": facts,
    }


def _clamp_rlimit(limit_val: int, hard_val: int) -> int:
    if hard_val == resource.RLIM_INFINITY:
        return limit_val
    return min(limit_val, hard_val)


def _apply_rlimits(*, allow_media_child_as: bool) -> None:
    try:
        _, cur_cpu_hard = resource.getrlimit(resource.RLIMIT_CPU)
        cpu = _clamp_rlimit(MAX_CPU_SECONDS, cur_cpu_hard)
        resource.setrlimit(resource.RLIMIT_CPU, (cpu, cpu))
    except (OSError, ValueError):
        pass

    try:
        _, cur_as_hard = resource.getrlimit(resource.RLIMIT_AS)
        soft = _clamp_rlimit(MAX_AS_BYTES, cur_as_hard)
        if allow_media_child_as:
            hard = _clamp_rlimit(MEDIA_CHILD_AS_BYTES, cur_as_hard)
            resource.setrlimit(resource.RLIMIT_AS, (soft, max(soft, hard)))
        else:
            resource.setrlimit(resource.RLIMIT_AS, (soft, soft))
    except (OSError, ValueError):
        pass


def _media_child_preexec() -> None:
    try:
        _, cur_cpu_hard = resource.getrlimit(resource.RLIMIT_CPU)
        cpu = _clamp_rlimit(6, cur_cpu_hard)
        resource.setrlimit(resource.RLIMIT_CPU, (cpu, cpu))
    except (OSError, ValueError):
        pass
    try:
        _, cur_as_hard = resource.getrlimit(resource.RLIMIT_AS)
        lim = _clamp_rlimit(MEDIA_CHILD_AS_BYTES, cur_as_hard)
        resource.setrlimit(resource.RLIMIT_AS, (lim, lim))
    except (OSError, ValueError):
        pass


def _sub_env() -> dict[str, str]:
    return {
        "PATH": "/usr/bin:/bin",
        "XDG_CACHE_HOME": "/tmp",
        "TMPDIR": "/tmp",
        "LC_ALL": "C.UTF-8",
    }


def _find_bin(name: str) -> str | None:
    for candidate in (f"/usr/bin/{name}", f"/bin/{name}"):
        if os.path.isfile(candidate) and os.access(candidate, os.X_OK):
            return candidate
    return shutil.which(name)


def _truncate_utf8(text: str, max_bytes: int) -> str:
    encoded = text.encode("utf-8", errors="replace")
    if len(encoded) <= max_bytes:
        return text
    return encoded[:max_bytes].decode("utf-8", errors="ignore")


def _safe_archive_display_name(raw_name: str) -> str:
    cleaned = "".join("?" if ord(ch) < 32 else ch for ch in raw_name)
    return _truncate_utf8(cleaned, MAX_ARCHIVE_NAME_BYTES)


def _atomic_tmp_path(out_png_path: str, suffix: str = ".png") -> str:
    abs_out = os.path.abspath(out_png_path)
    out_dir = os.path.dirname(abs_out)
    if out_dir:
        os.makedirs(out_dir, exist_ok=True)
    base = os.path.basename(abs_out)
    return os.path.join(out_dir, f".{base}.{os.getpid()}.tmp{suffix}")


def _atomic_save_pil(im: Any, out_png_path: str) -> None:
    tmp = _atomic_tmp_path(out_png_path)
    try:
        im.save(tmp, format="PNG")
        os.replace(tmp, out_png_path)
    finally:
        if os.path.exists(tmp):
            try:
                os.unlink(tmp)
            except OSError:
                pass


def _is_unsafe_archive_path(name: str) -> bool:
    if not name:
        return False
    if "\x00" in name:
        return True
    if name.startswith("/") or name.startswith("\\"):
        return True
    if re.match(r"^[A-Za-z]:", name):
        return True
    parts = name.replace("\\", "/").split("/")
    return ".." in parts


def _read_head(path: str, limit: int = 4096) -> bytes:
    with open(path, "rb") as f:
        return f.read(limit)


def _hint_ext(target_path: str) -> tuple[str, str]:
    hint = os.environ.get("PRAXIS_TARGET_NAME") or os.path.basename(target_path)
    low = hint.lower()
    for t_ext in _TAR_EXTS:
        if low.endswith(t_ext):
            return low, t_ext
    _, ext = os.path.splitext(low)
    return low, ext


def _is_image_magic(head: bytes) -> bool:
    if head.startswith(b"\x89PNG\r\n\x1a\n"):
        return True
    if head.startswith(b"\xff\xd8\xff"):
        return True
    if head.startswith((b"GIF87a", b"GIF89a")):
        return True
    if len(head) >= 12 and head[:4] == b"RIFF" and head[8:12] == b"WEBP":
        return True
    if head.startswith((b"II*\x00", b"MM\x00*")):
        return True
    if head.startswith(b"BM") and len(head) >= 14:
        return True
    if head.startswith(b"\x00\x00\x01\x00"):
        return True
    if len(head) >= 12 and head[4:8] == b"ftyp":
        brand = head[8:12]
        if brand in (b"avif", b"avis", b"heic", b"heix", b"hevc", b"mif1", b"msf1"):
            return True
    return False


def _is_media_magic(head: bytes) -> bool:
    if len(head) >= 12 and head[4:8] == b"ftyp":
        brand = head[8:12]
        if brand not in (b"avif", b"avis", b"heic", b"heix", b"hevc", b"mif1", b"msf1"):
            return True
    if head.startswith(b"\x1a\x45\xdf\xa3"):
        return True
    if len(head) >= 12 and head[:4] == b"RIFF" and head[8:12] in (b"AVI ", b"WAVE"):
        return True
    if head.startswith((b"OggS", b"fLaC", b"ID3", b"FLV\x01")):
        return True
    if len(head) >= 12 and head[:4] == b"FORM" and head[8:12] in (b"AIFF", b"AIFC"):
        return True
    if len(head) >= 2 and head[0] == 0xFF and (head[1] & 0xE0) == 0xE0:
        return True
    return False


def _is_zip_magic(head: bytes) -> bool:
    return head.startswith((b"PK\x03\x04", b"PK\x05\x06", b"PK\x07\x08"))


def _is_tar_or_compressed_magic(head: bytes) -> bool:
    if len(head) >= 262 and head[257:262] == b"ustar":
        return True
    if head.startswith((b"\x1f\x8b", b"BZh", b"\xfd7zXZ\x00")):
        return True
    return False


def _looks_like_delimited_text(sample_text: str) -> str | None:
    lines = [ln for ln in sample_text.splitlines() if ln.strip()][:12]
    if len(lines) < 2:
        return None
    first = lines[0].lstrip()
    non_table_prefixes = (
        "{", "[", "<", "#", "//", "/*", "---", "import ", "from ", "def ",
        "class ", "function ", "const ", "let ", "var ", "pub ", "fn ",
        "From:", "Subject:", "Date:", "To:",
    )
    if first.startswith(non_table_prefixes):
        return None

    for delim in ("\t", ","):
        if delim not in lines[0]:
            continue
        try:
            parsed = [row for row in csv.reader(lines, delimiter=delim) if any(c.strip() for c in row)]
        except csv.Error:
            continue
        if len(parsed) < 2:
            continue
        widths = [len(r) for r in parsed]
        col_count = widths[0]
        if col_count < 2 or col_count > 50:
            continue
        if not all(w == col_count for w in widths):
            continue
        header = parsed[0]
        if any(len(h) > 64 for h in header):
            continue
        if delim == "," and col_count == 2:
            if any("." in h.strip() for h in header):
                continue
            if any(len(c) > 80 for r in parsed[1:] for c in r):
                continue
        return delim
    return None


def _classify(target_path: str, head: bytes, ext: str) -> str:
    if b"%PDF-" in head[:1024]:
        return "pdf"
    if _is_image_magic(head):
        return "image"
    if _is_zip_magic(head):
        if ext == ".xlsx":
            return "xlsx"
        if ext == ".docx":
            return "docx"
        if ext == ".pptx":
            return "pptx"
        try:
            with zipfile.ZipFile(target_path, "r") as zf:
                names = set(zf.namelist()[:200])
                if "xl/workbook.xml" in names or any(
                    n.startswith("xl/worksheets/sheet") and n.endswith(".xml") for n in names
                ):
                    return "xlsx"
                if "word/document.xml" in names:
                    return "docx"
                if "ppt/presentation.xml" in names or any(
                    n.startswith("ppt/slides/slide") and n.endswith(".xml") for n in names
                ):
                    return "pptx"
        except (zipfile.BadZipFile, OSError):
            pass
        return "zip"
    if _is_tar_or_compressed_magic(head) or ext in _TAR_EXTS:
        try:
            with tarfile.open(target_path, "r:*") as tf:
                tf.next()
            return "tar"
        except (tarfile.TarError, OSError):
            pass
    if _is_media_magic(head) or ext in _VIDEO_EXTS or ext in _AUDIO_EXTS:
        return "media"
    if ext in _IMAGE_EXTS:
        return "image"
    if ext == ".pdf":
        # Magic did not match %PDF-; inspect whether binary or corrupt text
        if b"\x00" in head:
            return "binary"
        return "text"
    if ext == ".csv":
        return "csv"
    if ext == ".tsv":
        return "tsv"
    if b"\x00" in head:
        return "binary"
    if ext == "" or ext not in _TEXT_MIMES:
        delim = _looks_like_delimited_text(head.decode("utf-8", errors="replace"))
        if delim == "\t":
            return "tsv"
        if delim == ",":
            return "csv"
    return "text"


def _handle_pdf_pymupdf(
    target_path: str, out_png_path: str, page_index: int, size_bytes: int
) -> dict[str, Any] | None:
    try:
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            try:
                import pymupdf as fitz  # type: ignore
            except ImportError:
                import fitz  # type: ignore
    except ImportError:
        return None

    doc = None
    try:
        doc = fitz.open(target_path)
        if getattr(doc, "is_encrypted", False) or getattr(doc, "needs_pass", False):
            raise PeekError("encrypted", "This PDF is password-protected.")
        pages = int(doc.page_count)
        if pages <= 0:
            raise PeekError("corrupt", "This PDF has no readable pages.")
        page = max(0, min(page_index, pages - 1))
        pg = doc.load_page(page)
        rect = pg.rect
        zoom = 144.0 / 72.0
        max_side = max(rect.width * zoom, rect.height * zoom, 1.0)
        if max_side > PREVIEW_MAX_SIDE:
            zoom = zoom * (PREVIEW_MAX_SIDE / max_side)
        pix = pg.get_pixmap(matrix=fitz.Matrix(zoom, zoom), alpha=False)
        tmp = _atomic_tmp_path(out_png_path)
        try:
            pix.save(tmp, output="png")
            os.replace(tmp, out_png_path)
        finally:
            if os.path.exists(tmp):
                try:
                    os.unlink(tmp)
                except OSError:
                    pass
        raw_text = (pg.get_text("text") or "").strip()
        text_head = _truncate_utf8(raw_text, MAX_PDF_TEXT_BYTES) if raw_text else None
        return _ok(
            "pdf",
            size_bytes,
            "application/pdf",
            pages=pages,
            page=page,
            preview_png=out_png_path,
            text_head=text_head,
            dims=[int(pix.width), int(pix.height)],
            encrypted=False,
        )
    except PeekError:
        raise
    except MemoryError as exc:
        raise PeekError("oom", "This PDF needs too much memory to preview.") from exc
    except Exception as exc:
        msg = str(exc).lower()
        if "password" in msg or "encrypt" in msg:
            raise PeekError("encrypted", "This PDF is password-protected.") from exc
        raise PeekError("corrupt", "This PDF could not be opened.") from exc
    finally:
        if doc is not None:
            try:
                doc.close()
            except Exception:
                pass


def _handle_pdf_poppler(
    target_path: str, out_png_path: str, page_index: int, size_bytes: int
) -> dict[str, Any]:
    pdfinfo = _find_bin("pdfinfo")
    pdftoppm = _find_bin("pdftoppm")
    pdftotext = _find_bin("pdftotext")
    if not pdfinfo or not pdftoppm:
        raise PeekError("unsupported", "PDF preview tools are not available.")

    env = _sub_env()
    info = subprocess.run(
        [pdfinfo, target_path],
        capture_output=True,
        text=True,
        errors="replace",
        timeout=4,
        env=env,
    )
    combined_low = (info.stderr + "\n" + info.stdout).lower()
    if info.returncode != 0:
        if "incorrect password" in combined_low or "password" in combined_low or "encrypted" in combined_low:
            raise PeekError("encrypted", "This PDF is password-protected.")
        raise PeekError("corrupt", "This PDF could not be opened.")

    if re.search(r"^Encrypted:\s*yes\b", info.stdout, re.MULTILINE | re.IGNORECASE):
        raise PeekError("encrypted", "This PDF is password-protected.")

    m_pages = re.search(r"^Pages:\s*(\d+)", info.stdout, re.MULTILINE)
    pages = int(m_pages.group(1)) if m_pages else 0
    if pages <= 0:
        raise PeekError("corrupt", "This PDF has no readable pages.")

    page = max(0, min(page_index, pages - 1))
    poppler_page = str(page + 1)

    tmp_prefix = _atomic_tmp_path(out_png_path, suffix=".ppm")
    rendered_png = tmp_prefix + ".png"
    try:
        rend = subprocess.run(
            [
                pdftoppm, "-png", "-r", "144",
                "-f", poppler_page, "-l", poppler_page,
                "-singlefile", target_path, tmp_prefix,
            ],
            capture_output=True,
            text=True,
            errors="replace",
            timeout=6,
            env=env,
        )
        if rend.returncode != 0 or not os.path.isfile(rendered_png):
            err_low = (rend.stderr + "\n" + rend.stdout).lower()
            if "password" in err_low or "encrypt" in err_low:
                raise PeekError("encrypted", "This PDF is password-protected.")
            raise PeekError("corrupt", "This PDF page could not be rendered.")

        from PIL import Image

        Image.MAX_IMAGE_PIXELS = MAX_IMAGE_PIXELS
        with Image.open(rendered_png) as im:
            if max(im.width, im.height) > PREVIEW_MAX_SIDE:
                im.thumbnail((PREVIEW_MAX_SIDE, PREVIEW_MAX_SIDE), Image.Resampling.LANCZOS)
                dims = [int(im.width), int(im.height)]
                _atomic_save_pil(im, out_png_path)
            else:
                dims = [int(im.width), int(im.height)]
                os.replace(rendered_png, out_png_path)
    finally:
        if os.path.exists(rendered_png):
            try:
                os.unlink(rendered_png)
            except OSError:
                pass

    text_head: str | None = None
    if pdftotext:
        try:
            txt = subprocess.run(
                [
                    pdftotext, "-f", poppler_page, "-l", poppler_page,
                    "-enc", "UTF-8", target_path, "-",
                ],
                capture_output=True,
                text=True,
                errors="replace",
                timeout=3,
                env=env,
            )
            if txt.returncode == 0:
                cleaned = txt.stdout.replace("\x0c", "").strip()
                if cleaned:
                    text_head = _truncate_utf8(cleaned, MAX_PDF_TEXT_BYTES)
        except (subprocess.TimeoutExpired, OSError):
            pass

    return _ok(
        "pdf",
        size_bytes,
        "application/pdf",
        pages=pages,
        page=page,
        preview_png=out_png_path,
        text_head=text_head,
        dims=dims,
        encrypted=False,
    )


def _handle_pdf(target_path: str, out_png_path: str, page_index: int, size_bytes: int) -> dict[str, Any]:
    res = _handle_pdf_pymupdf(target_path, out_png_path, page_index, size_bytes)
    if res is not None:
        return res
    return _handle_pdf_poppler(target_path, out_png_path, page_index, size_bytes)


def _handle_image(target_path: str, out_png_path: str, size_bytes: int, ext: str) -> dict[str, Any]:
    from PIL import Image, ImageOps

    Image.MAX_IMAGE_PIXELS = MAX_IMAGE_PIXELS
    try:
        with Image.open(target_path) as raw_im:
            if raw_im.width > MAX_IMAGE_SIDE or raw_im.height > MAX_IMAGE_SIDE:
                raise PeekError("too_large", "This image is too large to preview safely.")
            if raw_im.width * raw_im.height > MAX_IMAGE_PIXELS:
                raise PeekError("too_large", "This image is too large to preview safely.")
            mime = Image.MIME.get(raw_im.format or "", _EXT_MIMES.get(ext, "image/png"))
            im = ImageOps.exif_transpose(raw_im)
            if im.width > MAX_IMAGE_SIDE or im.height > MAX_IMAGE_SIDE:
                raise PeekError("too_large", "This image is too large to preview safely.")
            orig_dims = [int(im.width), int(im.height)]
            if max(im.width, im.height) > PREVIEW_MAX_SIDE:
                im.thumbnail((PREVIEW_MAX_SIDE, PREVIEW_MAX_SIDE), Image.Resampling.LANCZOS)
            if im.mode not in ("RGB", "RGBA", "L", "LA"):
                if "transparency" in im.info or im.mode in ("P", "PA"):
                    im = im.convert("RGBA")
                else:
                    im = im.convert("RGB")
            _atomic_save_pil(im, out_png_path)
            return _ok(
                "image",
                size_bytes,
                mime,
                pages=1,
                page=0,
                preview_png=out_png_path,
                dims=orig_dims,
            )
    except PeekError:
        raise
    except Image.DecompressionBombError as exc:
        raise PeekError("too_large", "This image is too large to preview safely.") from exc
    except MemoryError as exc:
        raise PeekError("oom", "This image needs too much memory to preview.") from exc
    except Exception as exc:
        raise PeekError("corrupt", "This image could not be opened.") from exc


def _handle_csv(target_path: str, size_bytes: int, delimiter: str) -> dict[str, Any]:
    with open(target_path, "rb") as f:
        raw = f.read(MAX_CSV_BYTES)
    if b"\x00" in raw:
        return _ok("binary", size_bytes, "application/octet-stream", pages=0)

    text = raw.decode("utf-8", errors="replace").lstrip("\ufeff")
    reader = csv.reader(io.StringIO(text), delimiter=delimiter)
    columns: list[str] = []
    rows: list[list[str]] = []
    for row in reader:
        if not any(cell.strip() for cell in row):
            continue
        trimmed = [_truncate_utf8(cell, MAX_CELL_BYTES) for cell in row[:MAX_TABLE_COLS]]
        if not columns:
            columns = trimmed
        else:
            rows.append(trimmed)
            if len(rows) >= MAX_TABLE_ROWS:
                break

    mime = "text/tab-separated-values" if delimiter == "\t" else "text/csv"
    return _ok(
        "table",
        size_bytes,
        mime,
        pages=1,
        page=0,
        table={"columns": columns, "rows": rows},
    )


def _read_zip_member_bounded(
    zf: zipfile.ZipFile,
    info: zipfile.ZipInfo,
    limit: int,
    label: str = "spreadsheet",
) -> bytes:
    if info.flag_bits & 0x1:
        raise PeekError("encrypted", f"This {label} is password-protected.")
    if info.file_size > limit:
        raise PeekError("too_large", f"This {label} is too large to preview safely.")
    if info.compress_size > 0 and info.file_size > 1_048_576 and (info.file_size / info.compress_size) > 200:
        raise PeekError("too_large", f"This {label} is too large to preview safely.")

    chunks: list[bytes] = []
    total = 0
    with zf.open(info, "r") as stream:
        while True:
            buf = stream.read(65_536)
            if not buf:
                break
            total += len(buf)
            if total > limit:
                raise PeekError("too_large", f"This {label} is too large to preview safely.")
            chunks.append(buf)
    return b"".join(chunks)


def _col_ref_to_idx(ref: str) -> int | None:
    m = re.match(r"^([A-Za-z]+)", ref)
    if not m:
        return None
    idx = 0
    for ch in m.group(1).upper():
        idx = idx * 26 + (ord(ch) - ord("A") + 1)
    return idx - 1


def _local_tag(tag: str) -> str:
    if "}" in tag:
        return tag.rsplit("}", 1)[1]
    return tag


def _xml_attr_local(elem: ET.Element, name: str) -> str:
    for k, v in elem.attrib.items():
        if _local_tag(k) == name:
            return v
    return ""


def _docx_paragraph_text(p_elem: ET.Element) -> str:
    parts: list[str] = []
    for node in p_elem.iter():
        tag = _local_tag(node.tag)
        if tag == "t" and node.text:
            parts.append(node.text)
        elif tag == "tab":
            parts.append(" ")
        elif tag in ("br", "cr"):
            parts.append("\n")
    raw = "".join(parts)
    lines = [re.sub(r"[ \t]+", " ", ln).strip() for ln in raw.splitlines()]
    return "\n".join(ln for ln in lines if ln)


def _handle_docx(target_path: str, size_bytes: int) -> dict[str, Any]:
    mime = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
    try:
        with zipfile.ZipFile(target_path, "r") as zf:
            infos = zf.infolist()
            total_uncomp = 0
            by_name: dict[str, zipfile.ZipInfo] = {}
            for info in infos:
                if info.flag_bits & 0x1:
                    raise PeekError("encrypted", "This document is password-protected.")
                total_uncomp += max(0, int(info.file_size))
                if total_uncomp > MAX_XLSX_UNCOMPRESSED:
                    raise PeekError("too_large", "This document is too large to preview safely.")
                by_name[info.filename] = info

            doc_info = by_name.get("word/document.xml")
            if doc_info is None:
                raise PeekError("corrupt", "This document has no readable content.")

            doc_bytes = _read_zip_member_bounded(zf, doc_info, MAX_XLSX_UNCOMPRESSED, label="document")
            root = ET.fromstring(doc_bytes)
            body = None
            for child in root:
                if _local_tag(child.tag) == "body":
                    body = child
                    break
            if body is None:
                body = root

            blocks: list[tuple[str, str]] = []
            para_count = 0
            acc_bytes = 0
            byte_cap = MAX_TEXT_BYTES + 2048

            for child in body:
                if acc_bytes >= byte_cap:
                    break
                tag = _local_tag(child.tag)
                if tag == "p":
                    txt = _docx_paragraph_text(child)
                    if not txt:
                        continue
                    para_count += 1
                    style_val = ""
                    is_list = False
                    for sub in child:
                        if _local_tag(sub.tag) == "pPr":
                            for pprop in sub:
                                ptag = _local_tag(pprop.tag)
                                if ptag == "pStyle":
                                    style_val = _xml_attr_local(pprop, "val").strip().lower()
                                elif ptag == "numPr":
                                    is_list = True
                            break
                    if style_val in ("heading1", "heading 1", "title"):
                        line = f"# {txt}"
                        btype = "heading"
                    elif style_val in ("heading2", "heading 2", "subtitle"):
                        line = f"## {txt}"
                        btype = "heading"
                    elif style_val in ("heading3", "heading 3", "heading4", "heading 4"):
                        line = f"### {txt}"
                        btype = "heading"
                    elif is_list:
                        line = f"- {txt}"
                        btype = "list"
                    else:
                        line = txt
                        btype = "para"
                    blocks.append((btype, line))
                    acc_bytes += len(line.encode("utf-8", errors="replace")) + 2
                elif tag == "tbl":
                    table_rows: list[list[str]] = []
                    for tr in child:
                        if _local_tag(tr.tag) != "tr":
                            continue
                        cells: list[str] = []
                        for tc in tr:
                            if _local_tag(tc.tag) != "tc":
                                continue
                            c_parts = [
                                _docx_paragraph_text(p)
                                for p in tc
                                if _local_tag(p.tag) == "p"
                            ]
                            c_txt = (
                                " ".join(p for p in c_parts if p)
                                .replace("\n", " ")
                                .replace("|", "/")
                                .strip()
                            )
                            cells.append(_truncate_utf8(c_txt, MAX_CELL_BYTES))
                        if any(cells):
                            para_count += 1
                            table_rows.append(cells)
                    if table_rows:
                        col_count = max(len(r) for r in table_rows)
                        gfm_lines: list[str] = []
                        for r_idx, r_cells in enumerate(table_rows):
                            padded = r_cells + [""] * (col_count - len(r_cells))
                            gfm_lines.append("| " + " | ".join(padded) + " |")
                            if r_idx == 0:
                                gfm_lines.append("| " + " | ".join(["---"] * col_count) + " |")
                        tbl_block = "\n".join(gfm_lines)
                        blocks.append(("table", tbl_block))
                        acc_bytes += len(tbl_block.encode("utf-8", errors="replace")) + 2

            rendered_parts: list[str] = []
            prev_type: str | None = None
            for btype, text_val in blocks:
                if not rendered_parts:
                    rendered_parts.append(text_val)
                elif btype == prev_type and btype in ("list", "table"):
                    rendered_parts.append("\n" + text_val)
                else:
                    rendered_parts.append("\n\n" + text_val)
                prev_type = btype

            text_head = _truncate_utf8("".join(rendered_parts).strip(), MAX_TEXT_BYTES)
            return _ok(
                "markdown",
                size_bytes,
                mime,
                pages=1,
                page=0,
                text_head=text_head,
                extra_facts={"paragraph_count": para_count},
            )
    except PeekError:
        raise
    except (zipfile.BadZipFile, ET.ParseError, OSError) as exc:
        raise PeekError("corrupt", "This document could not be opened.") from exc


def _pptx_txbody_lines(tx_elem: ET.Element) -> list[str]:
    lines: list[str] = []
    for p in tx_elem:
        if _local_tag(p.tag) != "p":
            continue
        parts: list[str] = []
        for node in p.iter():
            tag = _local_tag(node.tag)
            if tag == "t" and node.text:
                parts.append(node.text)
            elif tag == "tab":
                parts.append(" ")
            elif tag == "br":
                parts.append("\n")
        txt = re.sub(r"[ \t]+", " ", "".join(parts)).strip()
        if txt:
            lines.append(txt)
    return lines


def _pptx_collect_shapes(
    container: ET.Element,
    titles: list[str],
    subtitles: list[str],
    bullets: list[str],
) -> None:
    for child in container:
        tag = _local_tag(child.tag)
        if tag == "grpSp":
            _pptx_collect_shapes(child, titles, subtitles, bullets)
        elif tag == "sp":
            ph_type = ""
            tx_body = None
            for sub in child:
                stag = _local_tag(sub.tag)
                if stag == "nvSpPr":
                    for n in sub.iter():
                        if _local_tag(n.tag) == "ph":
                            ph_type = _xml_attr_local(n, "type").strip().lower()
                            break
                elif stag == "txBody":
                    tx_body = sub
            if tx_body is None or ph_type in ("sldnum", "ftr", "dt"):
                continue
            lines = _pptx_txbody_lines(tx_body)
            if not lines:
                continue
            if ph_type in ("title", "ctrtitle"):
                titles.extend(lines)
            elif ph_type == "subtitle":
                subtitles.extend(lines)
            else:
                bullets.extend(lines)
        elif tag == "graphicFrame":
            for tbl in child.iter():
                if _local_tag(tbl.tag) != "tbl":
                    continue
                table_rows: list[list[str]] = []
                for tr in tbl:
                    if _local_tag(tr.tag) != "tr":
                        continue
                    cells: list[str] = []
                    for tc in tr:
                        if _local_tag(tc.tag) != "tc":
                            continue
                        cell_lines: list[str] = []
                        for sub in tc:
                            if _local_tag(sub.tag) == "txBody":
                                cell_lines.extend(_pptx_txbody_lines(sub))
                        c_txt = (
                            " ".join(cell_lines)
                            .replace("\n", " ")
                            .replace("|", "/")
                            .strip()
                        )
                        cells.append(_truncate_utf8(c_txt, MAX_CELL_BYTES))
                    if any(cells):
                        table_rows.append(cells)
                if table_rows:
                    col_count = max(len(r) for r in table_rows)
                    gfm_lines: list[str] = []
                    for r_idx, r_cells in enumerate(table_rows):
                        padded = r_cells + [""] * (col_count - len(r_cells))
                        gfm_lines.append("| " + " | ".join(padded) + " |")
                        if r_idx == 0:
                            gfm_lines.append("| " + " | ".join(["---"] * col_count) + " |")
                    bullets.append("\n".join(gfm_lines))


def _handle_pptx(target_path: str, size_bytes: int) -> dict[str, Any]:
    mime = "application/vnd.openxmlformats-officedocument.presentationml.presentation"
    try:
        with zipfile.ZipFile(target_path, "r") as zf:
            infos = zf.infolist()
            total_uncomp = 0
            slide_entries: list[tuple[int, zipfile.ZipInfo]] = []
            for info in infos:
                if info.flag_bits & 0x1:
                    raise PeekError("encrypted", "This presentation is password-protected.")
                total_uncomp += max(0, int(info.file_size))
                if total_uncomp > MAX_XLSX_UNCOMPRESSED:
                    raise PeekError("too_large", "This presentation is too large to preview safely.")
                m = re.match(r"^ppt/slides/slide(\d+)\.xml$", info.filename)
                if m:
                    slide_entries.append((int(m.group(1)), info))

            if not slide_entries:
                raise PeekError("corrupt", "This presentation has no readable slides.")

            slide_entries.sort(key=lambda item: item[0])
            sections: list[str] = []
            acc_bytes = 0
            byte_cap = MAX_TEXT_BYTES + 2048

            for idx, (_num, s_info) in enumerate(slide_entries[:200], start=1):
                if acc_bytes >= byte_cap:
                    break
                s_bytes = _read_zip_member_bounded(zf, s_info, MAX_XLSX_UNCOMPRESSED, label="presentation")
                root = ET.fromstring(s_bytes)
                sp_tree = None
                for elem in root.iter():
                    if _local_tag(elem.tag) == "spTree":
                        sp_tree = elem
                        break
                titles: list[str] = []
                subtitles: list[str] = []
                bullets: list[str] = []
                if sp_tree is not None:
                    _pptx_collect_shapes(sp_tree, titles, subtitles, bullets)

                if not titles and bullets:
                    titles.append(bullets.pop(0))

                header_title = " — ".join(t.replace("\n", " ").strip() for t in titles if t.strip())
                slide_lines: list[str] = [
                    f"## Slide {idx}: {header_title}" if header_title else f"## Slide {idx}"
                ]
                for sub_line in subtitles:
                    cleaned = sub_line.strip()
                    if cleaned:
                        slide_lines.append(cleaned)
                for b_line in bullets:
                    cleaned = b_line.strip()
                    if not cleaned:
                        continue
                    if cleaned.startswith("| "):
                        slide_lines.append("")
                        slide_lines.append(cleaned)
                        slide_lines.append("")
                    elif cleaned.startswith(("- ", "• ", "* ")) or " | " in cleaned:
                        slide_lines.append(cleaned)
                    else:
                        slide_lines.append(f"- {cleaned}")

                block = "\n".join(slide_lines)
                sections.append(block)
                acc_bytes += len(block.encode("utf-8", errors="replace")) + 2

            text_head = _truncate_utf8("\n\n".join(sections).strip(), MAX_TEXT_BYTES)
            return _ok(
                "markdown",
                size_bytes,
                mime,
                pages=len(slide_entries),
                page=0,
                text_head=text_head,
                extra_facts={"slide_count": len(slide_entries)},
            )
    except PeekError:
        raise
    except (zipfile.BadZipFile, ET.ParseError, OSError) as exc:
        raise PeekError("corrupt", "This presentation could not be opened.") from exc


def _handle_xlsx(target_path: str, size_bytes: int) -> dict[str, Any]:
    mime = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
    try:
        with zipfile.ZipFile(target_path, "r") as zf:
            infos = zf.infolist()
            total_uncomp = 0
            by_name: dict[str, zipfile.ZipInfo] = {}
            for info in infos:
                if info.flag_bits & 0x1:
                    raise PeekError("encrypted", "This spreadsheet is password-protected.")
                total_uncomp += max(0, int(info.file_size))
                if total_uncomp > MAX_XLSX_UNCOMPRESSED:
                    raise PeekError("too_large", "This spreadsheet is too large to preview safely.")
                by_name[info.filename] = info

            shared_strings: list[str] = []
            ss_info = by_name.get("xl/sharedStrings.xml")
            if ss_info is not None:
                ss_bytes = _read_zip_member_bounded(zf, ss_info, MAX_XLSX_UNCOMPRESSED)
                for _, elem in ET.iterparse(io.BytesIO(ss_bytes), events=("end",)):
                    if _local_tag(elem.tag) == "si":
                        parts: list[str] = []
                        for child in elem.iter():
                            if _local_tag(child.tag) == "t" and child.text:
                                parts.append(child.text)
                        shared_strings.append(_truncate_utf8("".join(parts), MAX_CELL_BYTES))
                        elem.clear()
                        if len(shared_strings) >= 100_000:
                            break

            sheet_name = "xl/worksheets/sheet1.xml"
            if sheet_name not in by_name:
                candidates = sorted(
                    n for n in by_name
                    if n.startswith("xl/worksheets/sheet") and n.endswith(".xml")
                )
                if not candidates:
                    raise PeekError("corrupt", "This spreadsheet has no readable sheet.")
                sheet_name = candidates[0]

            sheet_bytes = _read_zip_member_bounded(zf, by_name[sheet_name], MAX_XLSX_UNCOMPRESSED)
            parsed_rows: list[list[str]] = []
            max_cols = 0

            for _, elem in ET.iterparse(io.BytesIO(sheet_bytes), events=("end",)):
                if _local_tag(elem.tag) == "row":
                    row_cells: dict[int, str] = {}
                    next_col = 0
                    for child in elem:
                        if _local_tag(child.tag) != "c":
                            continue
                        ref = child.attrib.get("r", "")
                        col_idx = _col_ref_to_idx(ref)
                        if col_idx is None:
                            col_idx = next_col
                        next_col = col_idx + 1
                        if col_idx >= MAX_TABLE_COLS:
                            continue

                        cell_type = child.attrib.get("t", "")
                        val = ""
                        if cell_type == "inlineStr":
                            t_parts = [
                                t.text for t in child.iter()
                                if _local_tag(t.tag) == "t" and t.text
                            ]
                            val = "".join(t_parts)
                        else:
                            v_elem = None
                            f_elem = None
                            for sub in child:
                                stag = _local_tag(sub.tag)
                                if stag == "v" and v_elem is None:
                                    v_elem = sub
                                elif stag == "f" and f_elem is None:
                                    f_elem = sub
                            raw_v = v_elem.text if (v_elem is not None and v_elem.text is not None) else ""
                            raw_f = f_elem.text if (f_elem is not None and f_elem.text is not None) else ""
                            if cell_type == "s":
                                try:
                                    s_idx = int(raw_v)
                                    val = shared_strings[s_idx] if 0 <= s_idx < len(shared_strings) else ""
                                except ValueError:
                                    val = ""
                            elif cell_type == "b":
                                val = "TRUE" if raw_v == "1" else "FALSE"
                            else:
                                val = raw_v
                            if not val.strip() and raw_f.strip():
                                f_clean = raw_f.strip()
                                val = f_clean if f_clean.startswith("=") else f"={f_clean}"
                        row_cells[col_idx] = _truncate_utf8(val, MAX_CELL_BYTES)

                    if row_cells:
                        width = min(MAX_TABLE_COLS, max(row_cells.keys()) + 1)
                        max_cols = max(max_cols, width)
                        parsed_rows.append([row_cells.get(i, "") for i in range(width)])
                    elem.clear()
                    if len(parsed_rows) >= MAX_TABLE_ROWS + 1:
                        break

            if not parsed_rows:
                return _ok("table", size_bytes, mime, table={"columns": [], "rows": []})

            col_count = min(MAX_TABLE_COLS, max(max_cols, len(parsed_rows[0])))
            columns = (parsed_rows[0] + [""] * col_count)[:col_count]
            rows = [(r + [""] * col_count)[:col_count] for r in parsed_rows[1:MAX_TABLE_ROWS + 1]]
            return _ok("table", size_bytes, mime, table={"columns": columns, "rows": rows})
    except PeekError:
        raise
    except (zipfile.BadZipFile, ET.ParseError, OSError) as exc:
        raise PeekError("corrupt", "This spreadsheet could not be opened.") from exc


def _handle_zip(target_path: str, size_bytes: int) -> dict[str, Any]:
    try:
        entries: list[dict[str, Any]] = []
        total_entries = 0
        total_uncompressed = 0
        unsafe_count = 0
        any_encrypted = False

        with zipfile.ZipFile(target_path, "r") as zf:
            for info in zf.infolist():
                total_entries += 1
                sz = max(0, int(info.file_size))
                total_uncompressed += sz
                if info.flag_bits & 0x1:
                    any_encrypted = True
                unsafe = _is_unsafe_archive_path(info.filename)
                if unsafe:
                    unsafe_count += 1
                if len(entries) < MAX_ARCHIVE_ENTRIES:
                    entries.append({
                        "name": _safe_archive_display_name(info.filename),
                        "size": sz,
                        "unsafe_path": unsafe,
                    })

        return _ok(
            "archive",
            size_bytes,
            "application/zip",
            pages=1,
            page=0,
            entries=entries,
            encrypted=any_encrypted,
            extra_facts={
                "total_entries": total_entries,
                "total_uncompressed_bytes": total_uncompressed,
                "unsafe_path_count": unsafe_count,
            },
        )
    except (zipfile.BadZipFile, OSError, RuntimeError) as exc:
        raise PeekError("corrupt", "This archive could not be read.") from exc


def _handle_tar(target_path: str, size_bytes: int, ext: str) -> dict[str, Any]:
    try:
        entries: list[dict[str, Any]] = []
        total_entries = 0
        total_uncompressed = 0
        unsafe_count = 0

        with tarfile.open(target_path, "r:*") as tf:
            while total_entries < MAX_TAR_SCAN_ENTRIES:
                member = tf.next()
                if member is None:
                    break
                total_entries += 1
                sz = max(0, int(member.size)) if member.isfile() else 0
                total_uncompressed += sz
                unsafe = _is_unsafe_archive_path(member.name)
                if not unsafe and (member.issym() or member.islnk()):
                    unsafe = _is_unsafe_archive_path(member.linkname)
                if unsafe:
                    unsafe_count += 1
                if len(entries) < MAX_ARCHIVE_ENTRIES:
                    entries.append({
                        "name": _safe_archive_display_name(member.name),
                        "size": sz,
                        "unsafe_path": unsafe,
                    })

        mime = _EXT_MIMES.get(ext, "application/x-tar")
        return _ok(
            "archive",
            size_bytes,
            mime,
            pages=1,
            page=0,
            entries=entries,
            extra_facts={
                "total_entries": total_entries,
                "total_uncompressed_bytes": total_uncompressed,
                "unsafe_path_count": unsafe_count,
            },
        )
    except (tarfile.TarError, OSError) as exc:
        raise PeekError("corrupt", "This archive could not be read.") from exc


def _handle_media(target_path: str, out_png_path: str, size_bytes: int, ext: str) -> dict[str, Any]:
    ffprobe = _find_bin("ffprobe")
    if not ffprobe:
        raise PeekError("unsupported", "Media preview tools are not available.")

    env = _sub_env()
    probe = subprocess.run(
        [
            ffprobe, "-v", "quiet",
            "-print_format", "json",
            "-show_format", "-show_streams",
            target_path,
        ],
        capture_output=True,
        text=True,
        errors="replace",
        timeout=4,
        env=env,
        preexec_fn=_media_child_preexec,
    )
    if probe.returncode != 0 or not probe.stdout.strip():
        raise PeekError("corrupt", "This media file could not be inspected.")

    try:
        data = json.loads(probe.stdout)
    except json.JSONDecodeError as exc:
        raise PeekError("corrupt", "This media file could not be inspected.") from exc

    fmt = data.get("format") or {}
    streams = data.get("streams") or []
    vs = next(
        (s for s in streams if s.get("codec_type") == "video" and (s.get("disposition") or {}).get("attached_pic") != 1),
        None,
    )
    aus = next((s for s in streams if s.get("codec_type") == "audio"), None)
    if vs is None and aus is None:
        raise PeekError("unsupported", "No playable audio or video stream was found.")

    kind = "video" if vs is not None else "audio"
    duration_ms: int | None = None
    try:
        dur_raw = fmt.get("duration") or (vs or aus or {}).get("duration")
        if dur_raw is not None:
            dur_val = float(dur_raw)
            if dur_val >= 0:
                duration_ms = int(round(dur_val * 1000.0))
    except (ValueError, TypeError):
        duration_ms = None

    dims: list[int] | None = None
    if vs is not None:
        w = int(vs.get("width") or 0)
        h = int(vs.get("height") or 0)
        rot = 0
        for sd in vs.get("side_data_list") or []:
            try:
                rot = abs(int(sd.get("rotation", 0)))
            except (ValueError, TypeError):
                pass
        if rot in (90, 270):
            w, h = h, w
        if w > 0 and h > 0:
            dims = [w, h]

    preview_png: str | None = None
    if kind == "video":
        ffmpeg = _find_bin("ffmpeg")
        if ffmpeg:
            tmp_png = _atomic_tmp_path(out_png_path)
            try:
                res = subprocess.run(
                    [
                        ffmpeg, "-v", "error", "-y",
                        "-threads", "1",
                        "-ss", "0", "-i", target_path,
                        "-threads", "1",
                        "-frames:v", "1",
                        "-vf", "scale=min(960\\,iw):-2",
                        "-f", "image2", "-vcodec", "png",
                        tmp_png,
                    ],
                    capture_output=True,
                    text=True,
                    errors="replace",
                    timeout=5,
                    env=env,
                    preexec_fn=_media_child_preexec,
                )
                if res.returncode == 0 and os.path.isfile(tmp_png) and os.path.getsize(tmp_png) > 0:
                    os.replace(tmp_png, out_png_path)
                    preview_png = out_png_path
            except (subprocess.TimeoutExpired, OSError):
                pass
            finally:
                if os.path.exists(tmp_png):
                    try:
                        os.unlink(tmp_png)
                    except OSError:
                        pass

    default_mime = "video/mp4" if kind == "video" else "audio/mpeg"
    mime = _EXT_MIMES.get(ext, default_mime)
    extra: dict[str, Any] = {}
    if vs and vs.get("codec_name"):
        extra["vcodec"] = str(vs["codec_name"])
    if aus and aus.get("codec_name"):
        extra["acodec"] = str(aus["codec_name"])

    return _ok(
        kind,
        size_bytes,
        mime,
        pages=1,
        page=0,
        preview_png=preview_png,
        dims=dims,
        duration_ms=duration_ms,
        extra_facts=extra or None,
    )


def _handle_text_or_binary(target_path: str, size_bytes: int, ext: str) -> dict[str, Any]:
    with open(target_path, "rb") as f:
        chunk = f.read(MAX_TEXT_BYTES)

    if b"\x00" in chunk:
        mime = "application/x-executable" if chunk.startswith(b"\x7fELF") else _EXT_MIMES.get(ext, "application/octet-stream")
        return _ok("binary", size_bytes, mime, pages=0, page=0)

    if chunk:
        bad_ctrl = sum(1 for b in chunk if b < 32 and b not in (9, 10, 12, 13, 27))
        if bad_ctrl / len(chunk) > 0.30:
            mime = _EXT_MIMES.get(ext, "application/octet-stream")
            return _ok("binary", size_bytes, mime, pages=0, page=0)

    text_head = chunk.decode("utf-8", errors="replace")
    mime = _TEXT_MIMES.get(ext, "text/plain")
    return _ok("text", size_bytes, mime, pages=1, page=0, text_head=text_head)


def main(argv: list[str]) -> int:
    if len(argv) < 3:
        _emit(_fail("unsupported", "Preview requires an input file and output path."))
        return 0

    target_path = argv[1]
    out_png_path = argv[2]
    page_index = 0
    if len(argv) >= 4:
        try:
            page_index = max(0, int(argv[3]))
        except ValueError:
            page_index = 0

    try:
        st = os.stat(target_path)
    except OSError:
        _emit(_fail("unsupported", "This file could not be read."))
        return 0

    if not stat.S_ISREG(st.st_mode):
        _emit(_fail("unsupported", "Only regular files can be previewed."))
        return 0

    size_bytes = int(st.st_size)

    try:
        head = _read_head(target_path, 4096)
        _, ext = _hint_ext(target_path)
        kind = _classify(target_path, head, ext)
        _apply_rlimits(allow_media_child_as=(kind == "media"))

        if kind == "pdf":
            result = _handle_pdf(target_path, out_png_path, page_index, size_bytes)
        elif kind == "image":
            result = _handle_image(target_path, out_png_path, size_bytes, ext)
        elif kind == "xlsx":
            result = _handle_xlsx(target_path, size_bytes)
        elif kind == "docx":
            result = _handle_docx(target_path, size_bytes)
        elif kind == "pptx":
            result = _handle_pptx(target_path, size_bytes)
        elif kind == "csv":
            result = _handle_csv(target_path, size_bytes, ",")
        elif kind == "tsv":
            result = _handle_csv(target_path, size_bytes, "\t")
        elif kind == "zip":
            result = _handle_zip(target_path, size_bytes)
        elif kind == "tar":
            result = _handle_tar(target_path, size_bytes, ext)
        elif kind == "media":
            result = _handle_media(target_path, out_png_path, size_bytes, ext)
        elif kind == "binary":
            result = _handle_text_or_binary(target_path, size_bytes, ext)
        else:
            result = _handle_text_or_binary(target_path, size_bytes, ext)

        _emit(result)
        return 0
    except PeekError as exc:
        _emit(_fail(exc.code, exc.message))
        return 0
    except subprocess.TimeoutExpired:
        _emit(_fail("timeout", "Preview took too long to prepare."))
        return 0
    except MemoryError:
        _emit(_fail("oom", "This file needs too much memory to preview."))
        return 0
    except Exception:
        _emit(_fail("corrupt", "This file could not be previewed."))
        return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))

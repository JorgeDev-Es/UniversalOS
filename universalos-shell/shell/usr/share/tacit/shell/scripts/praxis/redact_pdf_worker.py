#!/usr/bin/env python3
"""Sandboxed byte-level PDF redaction worker for Tacit OS (INV-12).

Executed strictly inside bubblewrap (`bwrap --unshare-all --cap-drop ALL`) with
zero network and zero `$HOME` access:
  python3 -I /in/worker.py /in/source.pdf /in/spec.json /out/redacted.pdf

Uses `pymupdf` (never deprecated `fitz`) to physically excise matching text
glyphs/operators, raster image pixels (via in-sandbox Tesseract TSV bounding-box
detection on image-bearing pages), annotations, widgets, embedded files, TOC,
Info dictionary, XMP metadata, and incremental-update revision history.

Always emits exactly one JSON object on stdout and never logs redacted tokens.
"""
from __future__ import annotations

import json
import math
import os
import re
import resource
import signal
import subprocess
import sys
import unicodedata
from typing import Any

# Allow isolated `-I` invocations to import pymupdf from read-only `/in/sitepkgs`.
for _site_candidate in ("/in/sitepkgs", os.environ.get("PYTHONPATH", "")):
    if _site_candidate:
        for _entry in _site_candidate.split(os.pathsep):
            if _entry and os.path.isdir(_entry) and _entry not in sys.path:
                sys.path.insert(0, _entry)

import pymupdf  # noqa: E402

MAX_CPU_SECONDS = 45
MAX_WALL_SECONDS = 35
MAX_PAGES = 200
MAX_REGEX_PATTERNS = 32
MAX_REGEX_LEN = 256
MAX_REGEX_REPEAT = 64
MAX_WIDE_VAR_QUANTS = 4
MAX_TOTAL_VAR_QUANTS = 8
MAX_PIXMAP_PIXELS = 16_000_000
MAX_OCR_IMAGE_DPI = 250
FULL_PAGE_OCR_DPI = 150
TEXT_PAD_PT = 1.5
OCR_PAD_PT = 4.5
TESSERACT_BIN = "/usr/bin/tesseract"

_FORMAT_CHARS_EXPLICIT = frozenset(
    {
        "\u00ad",  # SOFT HYPHEN
        "\u061c",  # ARABIC LETTER MARK
        "\u180e",  # MONGOLIAN VOWEL SEPARATOR
        "\u200b",  # ZERO WIDTH SPACE
        "\u200c",  # ZERO WIDTH NON-JOINER
        "\u200d",  # ZERO WIDTH JOINER
        "\u200e",  # LEFT-TO-RIGHT MARK
        "\u200f",  # RIGHT-TO-LEFT MARK
        "\u2060",  # WORD JOINER
        "\ufeff",  # BOM / ZERO WIDTH NO-BREAK SPACE
    }
)


def _emit(payload: dict[str, Any], exit_code: int = 0) -> None:
    sys.stdout.write(json.dumps(payload, separators=(",", ":")) + "\n")
    sys.stdout.flush()
    raise SystemExit(exit_code)


def _is_format_char(ch: str) -> bool:
    return ch in _FORMAT_CHARS_EXPLICIT or unicodedata.category(ch) == "Cf"


def _strip_format_chars(s: str) -> str:
    nfkc = unicodedata.normalize("NFKC", s)
    return "".join(ch for ch in nfkc if not _is_format_char(ch))


def _norm(s: str) -> str:
    return re.sub(r"\s+", " ", _strip_format_chars(s)).strip().casefold()


def _norm_compact(s: str) -> str:
    # Strip Unicode Cf format chars & whitespace, normalize dashes, and collapse repeated `-`.
    n = _strip_format_chars(s).casefold()
    n = re.sub(r"[\u2010\u2011\u2012\u2013\u2014\u2015\u2212]+", "-", n)
    n = re.sub(r"\s+", "", n)
    return re.sub(r"-+", "-", n)


def _clamp_rect(
    rect: pymupdf.Rect,
    bounds: pymupdf.Rect,
    pad: float,
    *,
    allow_offpage: bool = True,
) -> pymupdf.Rect | None:
    if rect.is_empty or rect.is_infinite:
        return None
    norm = pymupdf.Rect(rect)
    norm.normalize()
    if norm.is_empty or norm.width <= 0.1 or norm.height <= 0.1:
        return None
    if allow_offpage:
        r = pymupdf.Rect(
            norm.x0 - pad,
            norm.y0 - pad,
            norm.x1 + pad,
            norm.y1 + pad,
        )
    else:
        r = pymupdf.Rect(
            max(bounds.x0, norm.x0 - pad),
            max(bounds.y0, norm.y0 - pad),
            min(bounds.x1, norm.x1 + pad),
            min(bounds.y1, norm.y1 + pad),
        )
    if (
        r.is_empty
        or r.is_infinite
        or not all(math.isfinite(c) for c in (r.x0, r.y0, r.x1, r.y1))
        or r.width <= 0.1
        or r.height <= 0.1
    ):
        return None
    return r


def _merge_rects(rects: list[pymupdf.Rect]) -> list[pymupdf.Rect]:
    if not rects:
        return []
    merged: list[pymupdf.Rect] = []
    for r in rects:
        if r.is_empty or r.width <= 0.1 or r.height <= 0.1:
            continue
        placed = False
        for idx, existing in enumerate(merged):
            if existing.intersects(r):
                merged[idx] = existing | r
                placed = True
                break
        if not placed:
            merged.append(pymupdf.Rect(r))
    return merged


def _validate_safe_regex(pat: str) -> None:
    """Reject ReDoS / catastrophic backtracking patterns before handing to Python `re`."""
    if len(pat) > MAX_REGEX_LEN:
        raise ValueError("Regex pattern exceeds maximum allowed length.")
    if re.search(r"\.\*[^?]*\.\*|\.\+[^?]*\.\+", pat):
        raise ValueError("Adjacent unbounded wildcard quantifiers are rejected.")

    # Track per-group flags: [has_variable_quantifier, has_alternation]
    stack: list[list[bool]] = [[False, False]]
    in_char_class = False
    i = 0
    n = len(pat)
    last_atom_was_quantified = False
    last_closed_group_flags: list[bool] | None = None
    wide_var_quants = 0
    total_var_quants = 0

    while i < n:
        ch = pat[i]
        if ch == "\\":
            if i + 1 < n and pat[i + 1].isdigit() and not in_char_class:
                raise ValueError("Backreferences are not permitted.")
            last_atom_was_quantified = False
            last_closed_group_flags = None
            i += 2
            continue
        if in_char_class:
            if ch == "]":
                in_char_class = False
            i += 1
            continue
        if ch == "[":
            in_char_class = True
            last_atom_was_quantified = False
            last_closed_group_flags = None
            i += 1
            if i < n and pat[i] == "^":
                i += 1
            if i < n and pat[i] == "]":
                i += 1
            continue
        if ch == "(":
            if i + 1 < n and pat[i + 1] == "?":
                # Allow non-capturing (?:...) and simple flags (?i) ONLY; reject lookarounds/backrefs/conditionals.
                if pat[i + 1 : i + 3] in ("?=", "?!", "?<", "?>", "?(", "?*"):
                    raise ValueError("Lookarounds and advanced regex assertions are not permitted.")
                if pat[i + 1 : i + 4] == "?P=":
                    raise ValueError("Named backreferences are not permitted.")
            stack.append([False, False])
            if len(stack) > 16:
                raise ValueError("Regex group nesting exceeds maximum depth.")
            last_atom_was_quantified = False
            last_closed_group_flags = None
            i += 1
            continue
        if ch == ")":
            if len(stack) > 1:
                closed = stack.pop()
                if closed[0]:
                    stack[-1][0] = True
                if closed[1]:
                    stack[-1][1] = True
                last_closed_group_flags = closed
            last_atom_was_quantified = False
            i += 1
            continue
        if ch == "|":
            stack[-1][1] = True
            last_atom_was_quantified = False
            last_closed_group_flags = None
            i += 1
            continue

        # Quantifiers: *, +, ?, {m}, {m,}, {m,n}
        is_repeating_quant = False
        is_variable_quant = False
        is_wide_var_quant = False
        if ch in ("*", "+", "?"):
            is_variable_quant = True
            is_repeating_quant = ch in ("*", "+")
            is_wide_var_quant = ch in ("*", "+")
            i += 1
            if i < n and pat[i] in ("?", "+"):
                i += 1
        elif ch == "{":
            m_brace = re.match(r"\{(\d+)(?:,(\d*))?\}", pat[i:])
            if m_brace:
                lo = int(m_brace.group(1))
                hi_str = m_brace.group(2)
                if lo > MAX_REGEX_REPEAT:
                    raise ValueError("Regex repetition bound exceeds limit.")
                if hi_str is None:
                    # Exact `{m}`
                    is_repeating_quant = lo > 1
                elif hi_str == "":
                    # Unbounded `{m,}`
                    is_repeating_quant = True
                    is_variable_quant = True
                    is_wide_var_quant = True
                else:
                    hi = int(hi_str)
                    if hi > MAX_REGEX_REPEAT or hi < lo:
                        raise ValueError("Regex repetition bound invalid or exceeds limit.")
                    is_repeating_quant = hi > 1
                    is_variable_quant = hi != lo
                    is_wide_var_quant = (hi - lo) >= 2
                i += m_brace.end()
                if i < n and pat[i] in ("?", "+"):
                    i += 1
            else:
                last_atom_was_quantified = False
                last_closed_group_flags = None
                i += 1
                continue
        else:
            last_atom_was_quantified = False
            last_closed_group_flags = None
            i += 1
            continue

        if last_atom_was_quantified:
            raise ValueError("Nested quantifiers are rejected.")
        if is_repeating_quant and last_closed_group_flags is not None:
            if last_closed_group_flags[0] or last_closed_group_flags[1]:
                raise ValueError("Nested quantifier over variable/alternating group rejected.")
        if is_variable_quant:
            total_var_quants += 1
            if total_var_quants > MAX_TOTAL_VAR_QUANTS:
                raise ValueError("Too many variable quantifiers in regex pattern.")
            if is_wide_var_quant:
                wide_var_quants += 1
                if wide_var_quants > MAX_WIDE_VAR_QUANTS:
                    raise ValueError("Too many unbounded or wide-span quantifiers in regex pattern.")
            stack[-1][0] = True
        last_atom_was_quantified = True
        last_closed_group_flags = None


def _compile_regexes(patterns: list[str]) -> list[re.Pattern[str]]:
    if len(patterns) > MAX_REGEX_PATTERNS:
        raise ValueError("Too many regex patterns.")
    compiled: list[re.Pattern[str]] = []
    for pat in patterns:
        if not isinstance(pat, str) or not pat:
            continue
        _validate_safe_regex(pat)
        compiled.append(re.compile(pat, re.IGNORECASE | re.UNICODE))
    return compiled


def _text_matches_any(
    candidate: str,
    norm_literals: list[str],
    compact_literals: list[str],
    compiled_regexes: list[re.Pattern[str]],
) -> bool:
    if not candidate:
        return False
    n = _norm(candidate)
    if not n:
        return False
    for lit in norm_literals:
        if lit and lit in n:
            return True
    nc = _norm_compact(candidate)
    for clit in compact_literals:
        if clit and len(clit) >= 3 and clit in nc:
            return True
    stripped = _strip_format_chars(candidate)
    for rx in compiled_regexes:
        if rx.search(stripped) or rx.search(n):
            return True
    return False


def _find_line_char_rects(
    page: pymupdf.Page,
    norm_literals: list[str],
    compact_literals: list[str],
    compiled_regexes: list[re.Pattern[str]],
) -> list[pymupdf.Rect]:
    """Scan rawdict character-level lines for NFKC/Cf-stripped literals & regex patterns."""
    hits: list[pymupdf.Rect] = []
    try:
        raw = page.get_text(
            "rawdict",
            flags=pymupdf.TEXT_DEHYPHENATE,
            clip=pymupdf.INFINITE_RECT(),
        )
    except Exception:
        return hits

    for block in raw.get("blocks", []):
        if block.get("type") != 0:
            continue
        for line in block.get("lines", []):
            chars: list[tuple[str, tuple[float, float, float, float]]] = []
            for span in line.get("spans", []):
                for ch in span.get("chars", []):
                    c = ch.get("c", "")
                    bbox = ch.get("bbox")
                    if c and bbox:
                        chars.append((c, tuple(bbox)))
            if not chars:
                continue

            # Build Cf-stripped NFKC string with exact char-index backmap.
            norm_chars: list[str] = []
            char_idx_map: list[int] = []
            for orig_idx, (c, _) in enumerate(chars):
                n_piece = unicodedata.normalize("NFKC", c)
                for nc in n_piece:
                    if _is_format_char(nc):
                        continue
                    norm_chars.append(nc)
                    char_idx_map.append(orig_idx)
            line_text = "".join(norm_chars)
            line_lower = line_text.casefold()

            def _union_orig_range(min_orig: int, max_orig: int) -> None:
                rect = pymupdf.Rect()
                for oi in range(min_orig, max_orig + 1):
                    r = pymupdf.Rect(chars[oi][1])
                    if not r.is_empty:
                        rect |= r
                clamped = _clamp_rect(rect, page.rect, TEXT_PAD_PT)
                if clamped is not None:
                    hits.append(clamped)

            def _add_span(start: int, end: int) -> None:
                if start < 0 or end <= start or start >= len(char_idx_map):
                    return
                end = min(end, len(char_idx_map))
                orig_indices = [char_idx_map[pos] for pos in range(start, end)]
                if orig_indices:
                    _union_orig_range(min(orig_indices), max(orig_indices))

            for lit in norm_literals:
                if not lit:
                    continue
                start = 0
                while True:
                    pos = line_lower.find(lit, start)
                    if pos < 0:
                        break
                    _add_span(pos, pos + len(lit))
                    start = pos + 1

            # Compact match (Cf-stripped, whitespace-stripped, repeated-dash collapsed).
            compact_chars: list[str] = []
            compact_map: list[int] = []
            for pos, nc in enumerate(norm_chars):
                if nc.isspace() or _is_format_char(nc):
                    continue
                c_low = nc.casefold()
                if c_low in "\u2010\u2011\u2012\u2013\u2014\u2015\u2212":
                    c_low = "-"
                if c_low == "-" and compact_chars and compact_chars[-1] == "-":
                    continue
                compact_chars.append(c_low)
                compact_map.append(char_idx_map[pos])
            compact_line = "".join(compact_chars)
            for clit in compact_literals:
                if not clit or len(clit) < 3:
                    continue
                start = 0
                while True:
                    pos = compact_line.find(clit, start)
                    if pos < 0:
                        break
                    end_p = min(pos + len(clit), len(compact_map))
                    orig_indices = [compact_map[p] for p in range(pos, end_p)]
                    if orig_indices:
                        _union_orig_range(min(orig_indices), max(orig_indices))
                    start = pos + 1

            for rx in compiled_regexes:
                for m in rx.finditer(line_text):
                    if m.end() > m.start():
                        _add_span(m.start(), m.end())

    return hits


def _find_text_rects(
    page: pymupdf.Page,
    literals: list[str],
    norm_literals: list[str],
    compact_literals: list[str],
    compiled_regexes: list[re.Pattern[str]],
) -> list[pymupdf.Rect]:
    hits: list[pymupdf.Rect] = []
    for tok in literals:
        if not tok:
            continue
        variants = {tok, unicodedata.normalize("NFKC", tok)}
        for variant in variants:
            for flags in (
                pymupdf.TEXT_DEHYPHENATE | pymupdf.TEXT_INHIBIT_SPACES,
                pymupdf.TEXT_DEHYPHENATE,
            ):
                try:
                    found = page.search_for(
                        variant,
                        flags=flags,
                        clip=pymupdf.INFINITE_RECT(),
                    )
                except Exception:
                    found = []
                for r in found:
                    clamped = _clamp_rect(pymupdf.Rect(r), page.rect, TEXT_PAD_PT, allow_offpage=True)
                    if clamped is not None:
                        hits.append(clamped)

    hits.extend(_find_line_char_rects(page, norm_literals, compact_literals, compiled_regexes))
    return hits


def _run_tesseract_tsv(png_bytes: bytes, psm: int) -> list[dict[str, Any]]:
    if not os.path.exists(TESSERACT_BIN):
        return []
    try:
        proc = subprocess.run(
            [TESSERACT_BIN, "stdin", "stdout", "--psm", str(psm), "tsv"],
            input=png_bytes,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            timeout=15,
            check=False,
        )
    except Exception:
        return []
    if proc.returncode != 0 or not proc.stdout:
        return []

    rows: list[dict[str, Any]] = []
    lines = proc.stdout.decode("utf-8", errors="replace").splitlines()
    for line in lines[1:]:
        parts = line.split("\t")
        if len(parts) < 12:
            continue
        try:
            level = int(parts[0])
            if level != 5:
                continue
            text = parts[11].strip()
            if not text:
                continue
            rows.append(
                {
                    "line_key": (int(parts[2]), int(parts[3]), int(parts[4])),
                    "left": int(parts[6]),
                    "top": int(parts[7]),
                    "width": int(parts[8]),
                    "height": int(parts[9]),
                    "text": text,
                }
            )
        except ValueError:
            continue
    return rows


def _ocr_pixmap_find_rects(
    pix: pymupdf.Pixmap,
    target_pdf_rect: pymupdf.Rect,
    page_bounds: pymupdf.Rect,
    norm_literals: list[str],
    compact_literals: list[str],
    compiled_regexes: list[re.Pattern[str]],
    psm_modes: tuple[int, ...],
) -> list[pymupdf.Rect]:
    if pix.width <= 0 or pix.height <= 0:
        return []
    png_bytes = pix.tobytes("png")
    scale_x = target_pdf_rect.width / float(pix.width)
    scale_y = target_pdf_rect.height / float(pix.height)

    def _px_to_pdf(x0: int, y0: int, x1: int, y1: int) -> pymupdf.Rect | None:
        r = pymupdf.Rect(
            target_pdf_rect.x0 + x0 * scale_x,
            target_pdf_rect.y0 + y0 * scale_y,
            target_pdf_rect.x0 + x1 * scale_x,
            target_pdf_rect.y0 + y1 * scale_y,
        )
        return _clamp_rect(r, page_bounds, OCR_PAD_PT, allow_offpage=False)

    found_rects: list[pymupdf.Rect] = []
    for psm in psm_modes:
        words = _run_tesseract_tsv(png_bytes, psm)
        if not words:
            continue

        # 1. Single-word checks
        for w in words:
            if _text_matches_any(w["text"], norm_literals, compact_literals, compiled_regexes):
                r = _px_to_pdf(
                    w["left"],
                    w["top"],
                    w["left"] + w["width"],
                    w["top"] + w["height"],
                )
                if r is not None:
                    found_rects.append(r)

        # 2. Line-grouped sliding windows (catches multi-word & hyphen-split OCR tokens)
        by_line: dict[tuple[int, int, int], list[dict[str, Any]]] = {}
        for w in words:
            by_line.setdefault(w["line_key"], []).append(w)

        for line_words in by_line.values():
            line_words.sort(key=lambda item: item["left"])
            n_words = len(line_words)
            if n_words == 0:
                continue
            full_line_text = " ".join(w["text"] for w in line_words)
            if not _text_matches_any(
                full_line_text, norm_literals, compact_literals, compiled_regexes
            ):
                continue

            matched_window = False
            covered: set[int] = set()
            for span_len in range(1, min(n_words, 10) + 1):
                for i in range(0, n_words - span_len + 1):
                    idxs = range(i, i + span_len)
                    if any(k in covered for k in idxs):
                        continue
                    seg = " ".join(w["text"] for w in line_words[i : i + span_len])
                    if _text_matches_any(seg, norm_literals, compact_literals, compiled_regexes):
                        x0 = min(w["left"] for w in line_words[i : i + span_len])
                        y0 = min(w["top"] for w in line_words[i : i + span_len])
                        x1 = max(w["left"] + w["width"] for w in line_words[i : i + span_len])
                        y1 = max(w["top"] + w["height"] for w in line_words[i : i + span_len])
                        r = _px_to_pdf(x0, y0, x1, y1)
                        if r is not None:
                            found_rects.append(r)
                            matched_window = True
                            covered.update(idxs)
            if not matched_window:
                x0 = min(w["left"] for w in line_words)
                y0 = min(w["top"] for w in line_words)
                x1 = max(w["left"] + w["width"] for w in line_words)
                y1 = max(w["top"] + w["height"] for w in line_words)
                r = _px_to_pdf(x0, y0, x1, y1)
                if r is not None:
                    found_rects.append(r)

    return found_rects


def _safe_dpi(rect: pymupdf.Rect, desired_dpi: int) -> int:
    w_in = max(rect.width / 72.0, 0.1)
    h_in = max(rect.height / 72.0, 0.1)
    dpi = float(desired_dpi)
    if w_in * dpi * h_in * dpi > MAX_PIXMAP_PIXELS:
        scale = (MAX_PIXMAP_PIXELS / (w_in * h_in)) ** 0.5
        dpi = max(72.0, min(dpi, scale))
    return max(72, int(dpi))


def _find_raster_ocr_rects(
    page: pymupdf.Page,
    norm_literals: list[str],
    compact_literals: list[str],
    compiled_regexes: list[re.Pattern[str]],
) -> list[pymupdf.Rect]:
    if not norm_literals and not compiled_regexes:
        return []
    images = page.get_images(full=True)
    has_inline_img = False
    if not images:
        try:
            raw_stream = page.read_contents()
            has_inline_img = (b"\nBI\n" in raw_stream) or (b" BI " in raw_stream) or (b"\nBI " in raw_stream)
        except Exception:
            has_inline_img = False
    if not images and not has_inline_img:
        return []

    hits: list[pymupdf.Rect] = []
    seen_rects: list[pymupdf.Rect] = []
    for img_info in images:
        xref = img_info[0]
        try:
            rects = page.get_image_rects(xref)
        except Exception:
            rects = []
        for img_rect in rects:
            clipped = img_rect & page.rect
            if clipped.is_empty or clipped.width < 4.0 or clipped.height < 4.0:
                continue
            if any(abs(clipped.x0 - s.x0) < 1 and abs(clipped.y0 - s.y0) < 1 and abs(clipped.x1 - s.x1) < 1 and abs(clipped.y1 - s.y1) < 1 for s in seen_rects):
                continue
            seen_rects.append(clipped)
            # Upscale narrow/small embedded clips so Tesseract recognizes small fonts cleanly.
            target_dpi = MAX_OCR_IMAGE_DPI
            if clipped.width < 180.0:
                target_dpi = 300
            dpi = _safe_dpi(clipped, target_dpi)
            try:
                pix = page.get_pixmap(clip=clipped, dpi=dpi, alpha=False)
            except Exception:
                continue
            hits.extend(
                _ocr_pixmap_find_rects(
                    pix,
                    clipped,
                    page.rect,
                    norm_literals,
                    compact_literals,
                    compiled_regexes,
                    psm_modes=(6, 11),
                )
            )

    # Full-page OCR at Gate-C resolution (150 DPI, psm 3) to guarantee parity with Gate C.
    full_dpi = _safe_dpi(page.rect, FULL_PAGE_OCR_DPI)
    try:
        full_pix = page.get_pixmap(dpi=full_dpi, alpha=False)
        hits.extend(
            _ocr_pixmap_find_rects(
                full_pix,
                page.rect,
                page.rect,
                norm_literals,
                compact_literals,
                compiled_regexes,
                psm_modes=(3, 6),
            )
        )
    except Exception:
        pass

    return hits


def _strip_all_hidden_metadata_and_objects(doc: pymupdf.Document) -> None:
    # 1. Strip Info dictionary and XMP metadata.
    try:
        doc.set_metadata({})
    except Exception:
        pass
    try:
        doc.del_xml_metadata()
    except Exception:
        pass
    try:
        doc.set_toc([])
    except Exception:
        pass

    # 2. Remove all embedded files.
    try:
        for name in list(doc.embfile_names()):
            try:
                doc.embfile_del(name)
            except Exception:
                pass
    except Exception:
        pass

    # 3. Remove annotations, widgets, and links on every page (post-redaction!).
    for page in doc:
        try:
            for annot in list(page.annots() or []):
                try:
                    page.delete_annot(annot)
                except Exception:
                    pass
        except Exception:
            pass
        try:
            for widget in list(page.widgets() or []):
                try:
                    page.delete_widget(widget)
                except Exception:
                    pass
        except Exception:
            pass
        try:
            for link in list(page.get_links() or []):
                try:
                    page.delete_link(link)
                except Exception:
                    pass
        except Exception:
            pass
        # Strip per-page /Metadata, /PieceInfo, /AA, /Annots
        try:
            pxref = page.xref
            if pxref > 0:
                for key in ("Metadata", "PieceInfo", "AA", "Annots", "StructParents"):
                    try:
                        doc.xref_set_key(pxref, key, "null")
                    except Exception:
                        pass
        except Exception:
            pass

    # 4. Strip trailer /Info and catalog hidden trees (/AcroForm, /Metadata, /StructTreeRoot, /Names, /Outlines, etc.)
    try:
        doc.xref_set_key(-1, "Info", "null")
    except Exception:
        pass
    try:
        catalog = doc.pdf_catalog()
        if catalog > 0:
            for key in (
                "Metadata",
                "AcroForm",
                "StructTreeRoot",
                "MarkInfo",
                "PieceInfo",
                "OpenAction",
                "AA",
                "Names",
                "Outlines",
                "OCProperties",
                "JavaScript",
            ):
                try:
                    doc.xref_set_key(catalog, key, "null")
                except Exception:
                    pass
    except Exception:
        pass

    # 5. Strip any stray /Metadata keys attached to arbitrary xrefs (XObjects, fonts, etc.).
    try:
        xref_len = doc.xref_length()
        for xref in range(1, xref_len):
            try:
                kind, _val = doc.xref_get_key(xref, "Metadata")
                if kind != "null":
                    doc.xref_set_key(xref, "Metadata", "null")
            except Exception:
                pass
    except Exception:
        pass


def main() -> None:
    try:
        resource.setrlimit(resource.RLIMIT_CPU, (MAX_CPU_SECONDS, MAX_CPU_SECONDS))
    except Exception:
        pass

    def _on_alarm(_signum: int, _frame: Any) -> None:
        _emit({"ok": False, "code": "timeout", "message": "Redaction worker timed out."}, 124)

    try:
        signal.signal(signal.SIGALRM, _on_alarm)
        signal.alarm(MAX_WALL_SECONDS)
    except Exception:
        pass

    if len(sys.argv) != 4:
        _emit({"ok": False, "code": "bad_request", "message": "Invalid worker arguments."}, 2)

    src_path, spec_path, out_path = sys.argv[1], sys.argv[2], sys.argv[3]

    try:
        with open(spec_path, "r", encoding="utf-8") as fh:
            spec = json.load(fh)
    except Exception:
        _emit({"ok": False, "code": "bad_request", "message": "Could not read redaction spec."}, 2)

    literals = [t for t in spec.get("literal_tokens", []) if isinstance(t, str) and t.strip()]
    regex_patterns = [p for p in spec.get("regex_patterns", []) if isinstance(p, str) and p]
    explicit_boxes = spec.get("explicit_boxes", []) or []

    try:
        compiled_regexes = _compile_regexes(regex_patterns)
    except (re.error, ValueError):
        _emit({"ok": False, "code": "bad_request", "message": "Invalid or unsafe regex pattern."}, 2)

    norm_literals = [n for n in (_norm(t) for t in literals) if n]
    compact_literals = [c for c in (_norm_compact(t) for t in literals) if c]

    try:
        doc = pymupdf.open(src_path)
    except Exception:
        _emit({"ok": False, "code": "invalid_pdf", "message": "Could not open source PDF."}, 1)

    if doc.is_encrypted or doc.needs_pass:
        doc.close()
        _emit(
            {
                "ok": False,
                "code": "opaque_stream_unverified",
                "message": "Encrypted PDF cannot be verified for redaction.",
            },
            1,
        )

    page_count = len(doc)
    if page_count > MAX_PAGES:
        doc.close()
        _emit(
            {
                "ok": False,
                "code": "page_limit_exceeded",
                "message": f"PDF exceeds maximum supported page limit ({MAX_PAGES}).",
            },
            1,
        )

    explicit_by_page: dict[int, list[pymupdf.Rect]] = {}
    for box in explicit_boxes:
        if not isinstance(box, dict):
            continue
        try:
            pg_idx = int(box["page"])
            r = pymupdf.Rect(
                float(box["x0"]),
                float(box["y0"]),
                float(box["x1"]),
                float(box["y1"]),
            )
            explicit_by_page.setdefault(pg_idx, []).append(r)
        except Exception:
            continue

    total_regions = 0
    text_regions = 0
    ocr_regions = 0
    explicit_regions = 0
    pages_with_images: list[int] = []

    try:
        for page_idx in range(page_count):
            page = doc[page_idx]
            if page.get_images(full=True):
                pages_with_images.append(page_idx)

            t_rects = _find_text_rects(
                page, literals, norm_literals, compact_literals, compiled_regexes
            )
            o_rects = _find_raster_ocr_rects(
                page, norm_literals, compact_literals, compiled_regexes
            )
            e_rects: list[pymupdf.Rect] = []
            for raw_box in explicit_by_page.get(page_idx, []):
                clamped = _clamp_rect(raw_box, page.rect, 0.0)
                if clamped is not None:
                    e_rects.append(clamped)

            text_regions += len(t_rects)
            ocr_regions += len(o_rects)
            explicit_regions += len(e_rects)

            all_rects = _merge_rects(t_rects + o_rects + e_rects)
            total_regions += len(all_rects)

            for rect in all_rects:
                page.add_redact_annot(rect, fill=(0, 0, 0))
            if all_rects:
                page.apply_redactions(
                    images=pymupdf.PDF_REDACT_IMAGE_PIXELS,
                    graphics=pymupdf.PDF_REDACT_LINE_ART_REMOVE_IF_TOUCHED,
                    text=pymupdf.PDF_REDACT_TEXT_REMOVE,
                )

        _strip_all_hidden_metadata_and_objects(doc)
        doc.save(
            out_path,
            garbage=4,
            deflate=True,
            clean=True,
            linear=False,
            incremental=False,
        )
        doc.close()
    except Exception:
        try:
            doc.close()
        except Exception:
            pass
        _emit({"ok": False, "code": "redaction_failed", "message": "Redaction worker failed."}, 1)

    _emit(
        {
            "ok": True,
            "pages": page_count,
            "redacted_regions_count": total_regions,
            "text_regions_count": text_regions,
            "ocr_regions_count": ocr_regions,
            "explicit_regions_count": explicit_regions,
            "pages_with_images": pages_with_images,
        },
        0,
    )


if __name__ == "__main__":
    main()

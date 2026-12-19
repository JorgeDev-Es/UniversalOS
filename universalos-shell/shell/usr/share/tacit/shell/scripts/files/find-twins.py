#!/usr/bin/env python3
"""Single-process duplicate-file detector for Pinax (FilesWindow.qml twinProc).

Replaces the 8-process find|sort|awk|python|sort|awk|while-cmp pipeline with one
fast os.scandir() pass:
  1. Group non-empty regular files in <dir> by st_size (zero opens for unique sizes).
  2. For same-size groups, hash head 64 KiB + tail 64 KiB (MD5, exact same 16-hex key).
  3. Within each matching hash group, pick the oldest mtime (tie-break shortest name) as
     original, verify byte-for-byte equality in chunks (zero cmp forks), and emit
     `orig\\tcopy\\n` on stdout.
"""
import hashlib
import os
import sys

CHUNK = 65536


def _head_tail_hash(path, size):
    try:
        with open(path, "rb") as f:
            head = f.read(CHUNK)
            if size <= CHUNK:
                return hashlib.md5(head).hexdigest()[:16], head
            h = hashlib.md5(head)
            if size > CHUNK:
                f.seek(max(0, size - CHUNK))
                tail = f.read(CHUNK)
                h.update(tail)
                if size <= CHUNK * 2:
                    return h.hexdigest()[:16], (head, tail)
            return h.hexdigest()[:16], None
    except OSError:
        return None, None


def _files_equal(p1, p2):
    try:
        with open(p1, "rb") as f1, open(p2, "rb") as f2:
            while True:
                b1 = f1.read(CHUNK)
                b2 = f2.read(CHUNK)
                if b1 != b2:
                    return False
                if not b1:
                    return True
    except OSError:
        return False


def main():
    if len(sys.argv) < 2:
        return
    folder = sys.argv[1]
    by_size = {}
    try:
        with os.scandir(folder) as it:
            for e in it:
                try:
                    if not e.is_file(follow_symlinks=False):
                        continue
                    st = e.stat(follow_symlinks=False)
                except OSError:
                    continue
                if st.st_size <= 0:
                    continue
                lst = by_size.get(st.st_size)
                entry = (st.st_mtime, e.name, e.path)
                if lst is None:
                    by_size[st.st_size] = [entry]
                else:
                    lst.append(entry)
    except OSError:
        return

    out = []
    for size, entries in by_size.items():
        if len(entries) < 2:
            continue
        by_hash = {}
        for mtime, name, path in entries:
            sig, inline = _head_tail_hash(path, size)
            if sig is None:
                continue
            grp = by_hash.get(sig)
            item = (mtime, len(name), name, path, inline)
            if grp is None:
                by_hash[sig] = [item]
            else:
                grp.append(item)
        for grp in by_hash.values():
            if len(grp) < 2:
                continue
            grp.sort(key=lambda x: (x[0], x[1], x[2]))
            _, _, orig_name, orig_path, orig_inline = grp[0]
            for _, _, copy_name, copy_path, copy_inline in grp[1:]:
                if orig_inline is not None and copy_inline is not None:
                    same = (orig_inline == copy_inline)
                else:
                    same = _files_equal(orig_path, copy_path)
                if same:
                    out.append(f"{orig_name}\t{copy_name}\n")

    if out:
        sys.stdout.write("".join(out))


if __name__ == "__main__":
    main()

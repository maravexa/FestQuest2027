#!/usr/bin/env python3
"""List / audit the contents of a Godot .pck, so an export can be verified by CONTENT.

Why this exists: an `exclude_filter` mistake is silent. Godot's --export-release says nothing when a
filter strips a file something still depends on, and nothing when a filter fails to match and the
build ships weight you meant to drop. `tools/verify_scripts_parse.tscn` cannot see it either — the
code parses fine. This reads the pack's own file table and answers what is actually in the box.

Usage:
    tools/pck_contents.py <pack.pck>                    # weight by top-level directory
    tools/pck_contents.py <pack.pck> --sources          # weight attributed back to source asset trees
    tools/pck_contents.py <pack.pck> --grep PATTERN     # list matching paths
    tools/pck_contents.py <pack.pck> --require GLOB...  # fail unless each glob matches something
    tools/pck_contents.py <pack.pck> --forbid GLOB...   # fail if any glob matches anything

--require / --forbid exit non-zero on violation, so they drop straight into a build script. Globs are
fnmatch patterns over the res:// path, e.g. 'res://ff27/assets/*.png'.

Pack format: Godot 4 writes 'GDPC' + version fields + a file table of
(path_len, path, offset, size, md5[16], flags). Format 2 is Godot 4.0-4.2, format 3 adds a directory
offset field. Embedded packs (embed_pck=true) live at the tail of the executable behind a footer
holding the pack size and a trailing 'GDPC' magic, which this handles too.
"""

import fnmatch
import glob as _glob
import os
import re
import struct
import sys
from collections import defaultdict

MAGIC = b"GDPC"


def _read_pack_table(data, base):
    """Parse the file table of a pack whose 'GDPC' magic starts at `base`. Returns [(path, size)]."""
    pos = base + 4
    (fmt_version, _vmaj, _vmin, _vpatch) = struct.unpack_from("<IIII", data, pos)
    pos += 16

    if fmt_version >= 2:
        (flags,) = struct.unpack_from("<I", data, pos)
        pos += 4
        if flags & 1:
            raise SystemExit("pack directory is encrypted — cannot list contents")
        pos += 8  # file_base u64
        if fmt_version >= 4:
            # Godot 4.4+ moved the file index to the END of the pack (streaming-friendly), and
            # points at it with a u64 here. Everything after is reserved.
            (dir_offset,) = struct.unpack_from("<Q", data, pos)
            pos = base + dir_offset
        else:
            pos += 16 * 4  # reserved
    else:
        pos += 16 * 4

    (file_count,) = struct.unpack_from("<I", data, pos)
    pos += 4

    entries = []
    for _ in range(file_count):
        (path_len,) = struct.unpack_from("<I", data, pos)
        pos += 4
        raw = data[pos:pos + path_len]
        pos += path_len
        path = raw.rstrip(b"\0").decode("utf-8", "replace")
        (_offset, size) = struct.unpack_from("<QQ", data, pos)
        pos += 16
        pos += 16  # md5
        if fmt_version >= 2:
            pos += 4  # flags
        entries.append((path, size))
    return entries


def read_pck(path):
    """Return [(res:// path, size)] for a standalone .pck or a pck embedded in an executable."""
    with open(path, "rb") as fh:
        data = fh.read()

    if data[:4] == MAGIC:
        return _read_pack_table(data, 0)

    # Embedded pack: the executable ends with [pack][pack_size:u64]['GDPC'].
    if data[-4:] == MAGIC:
        (pack_size,) = struct.unpack_from("<Q", data, len(data) - 12)
        base = len(data) - 12 - pack_size
        if data[base:base + 4] == MAGIC:
            return _read_pack_table(data, base)

    raise SystemExit(f"{path}: not a Godot pack (no GDPC magic found)")


def _norm(pattern):
    """Pack paths are stored WITHOUT the res:// prefix; accept patterns written either way."""
    return pattern[len("res://"):] if pattern.startswith("res://") else pattern


def attribute_imported(entries, project_root="."):
    """Map .godot/imported/* pack entries back to the SOURCE tree that produced them.

    An exported pack names imported artifacts by hash, so a plain listing attributes almost all the
    weight to one opaque `.godot/imported` bucket. The project's own .import files carry the
    source_file -> dest_files mapping, so reading them locally turns that bucket back into "which
    asset tree is this build actually made of" — the ledger an exclude_filter is judged by.
    """
    dest_to_src = {}
    for imp in _glob.glob(os.path.join(project_root, "**", "*.import"), recursive=True):
        if os.sep + ".godot" + os.sep in imp:
            continue
        try:
            txt = open(imp, encoding="utf-8", errors="ignore").read()
        except OSError:
            continue
        m = re.search(r'source_file="res://([^"]+)"', txt)
        if not m:
            continue
        for dest in set(re.findall(r"res://\.godot/imported/([^\"]+)", txt)):
            dest_to_src[dest] = m.group(1)

    by_src = defaultdict(lambda: [0, 0])
    unmapped = [0, 0]
    for path, size in entries:
        if not path.startswith(".godot/imported/"):
            continue
        src = dest_to_src.get(path[len(".godot/imported/"):])
        if src is None:
            unmapped[0] += size
            unmapped[1] += 1
            continue
        parts = src.split("/")
        key = "/".join(parts[:3]) if len(parts) >= 3 else src
        by_src[key][0] += size
        by_src[key][1] += 1
    return by_src, unmapped


def human(n):
    for unit in ("B", "KB", "MB", "GB"):
        if n < 1024 or unit == "GB":
            return f"{n:,.1f} {unit}" if unit != "B" else f"{n:,} B"
        n /= 1024.0


def main(argv):
    if len(argv) < 2:
        raise SystemExit(__doc__)
    pack = argv[1]
    args = argv[2:]
    entries = read_pck(pack)
    total = sum(s for _, s in entries)

    def globs_after(flag):
        if flag not in args:
            return []
        i = args.index(flag) + 1
        out = []
        while i < len(args) and not args[i].startswith("--"):
            out.append(args[i])
            i += 1
        return out

    if "--grep" in args:
        pattern = args[args.index("--grep") + 1]
        hits = [(p, s) for p, s in entries if _norm(pattern) in p]
        for p, s in sorted(hits, key=lambda x: -x[1]):
            print(f"{human(s):>12}  {p}")
        print(f"--- {len(hits)} paths, {human(sum(s for _, s in hits))}")
        return 0

    failed = False
    for g in globs_after("--require"):
        hits = [p for p, _ in entries if fnmatch.fnmatch(p, _norm(g))]
        if hits:
            print(f"  ok       present ({len(hits):5d})  {g}")
        else:
            print(f"  MISSING  nothing matches      {g}")
            failed = True
    for g in globs_after("--forbid"):
        hits = [p for p, _ in entries if fnmatch.fnmatch(p, _norm(g))]
        if hits:
            print(f"  PRESENT  {len(hits)} files ({human(sum(s for p, s in entries if fnmatch.fnmatch(p, _norm(g))))}) still shipped  {g}")
            for p in hits[:3]:
                print(f"             e.g. {p}")
            failed = True
        else:
            print(f"  stripped none match         {g}")

    if globs_after("--require") or globs_after("--forbid"):
        print("---")
        print(f"pack: {pack}  {len(entries):,} files  {human(total)}")
        print("RESULT: FAIL" if failed else "RESULT: PASS")
        return 1 if failed else 0

    if "--sources" in args:
        by_src, unmapped = attribute_imported(entries)
        print(f"pack: {pack}\n{len(entries):,} files, {human(total)}")
        print("imported-asset weight attributed to its source tree:\n")
        for key, (size, count) in sorted(by_src.items(), key=lambda x: -x[1][0])[:25]:
            print(f"{human(size):>12}  {count:5d} files  {key}")
        if unmapped[1]:
            print(f"{human(unmapped[0]):>12}  {unmapped[1]:5d} files  (unmapped)")
        return 0

    # Default: weight by top-level directory.
    by_dir = defaultdict(lambda: [0, 0])
    for p, s in entries:
        parts = p.replace("res://", "").split("/")
        key = "/".join(parts[:2]) if len(parts) > 1 else parts[0]
        by_dir[key][0] += s
        by_dir[key][1] += 1
    print(f"pack: {pack}\n{len(entries):,} files, {human(total)}\n")
    for key, (size, count) in sorted(by_dir.items(), key=lambda x: -x[1][0])[:30]:
        print(f"{human(size):>12}  {count:6d} files  {key}")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv))
    except BrokenPipeError:
        # Piping into `head` closes stdout early; that is not a failure of the audit.
        os.dup2(os.open(os.devnull, os.O_WRONLY), sys.stdout.fileno())
        sys.exit(0)

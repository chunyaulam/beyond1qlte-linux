#!/usr/bin/env python3
"""Generate and verify isolated stub DTS nodes for Samsung SM8150 DTBO overlays.

Samsung ABL always runs libufdt (ufdt_overlay_do_fixups) on the base DTB
appended to Image before booting the kernel. Any missing label causes ABL to
abort into Download Mode, and any symbol resolving to a real mainline node
lets Samsung's downstream overlay corrupt that mainline node.

This script isolates ALL DTBO overlay fixup symbols under /dtbo_stubs/ via
/__symbols__ overrides (and stub nodes for missing/colliding labels).
"""
import argparse
import struct
import sys

FDT_MAGIC = b"\xd0\x0d\xfe\xed"
DTBO_MAGIC = 0xD7B7AB1E
MARKER = "/* ===== Samsung DTBO overlay stubs ===== */"


def fdt_props(d: bytes) -> dict:
    if d[:4] != FDT_MAGIC:
        sys.exit("ERROR: blob is not a valid FDT")
    _, _, off_struct, off_strings, _, _, _, _, _, size_struct = struct.unpack(">10I", d[:40])
    p, end = off_struct, off_struct + size_struct
    stack = []
    props = {}
    while p < end - 4:
        tok = struct.unpack_from(">I", d, p)[0]
        p += 4
        if tok == 1:  # FDT_BEGIN_NODE
            e = d.index(b"\x00", p)
            stack.append(d[p:e].decode(errors="replace"))
            p = (e + 4) & ~3
        elif tok == 2:  # FDT_END_NODE
            if stack:
                stack.pop()
        elif tok == 3:  # FDT_PROP
            ln, noff = struct.unpack_from(">II", d, p)
            p += 8
            e = d.index(b"\x00", off_strings + noff)
            name = d[off_strings + noff : e].decode(errors="replace")
            path = "/" + "/".join(x for x in stack if x)
            props.setdefault(path, {})[name] = d[p : p + ln]
            p = (p + ln + 3) & ~3
        elif tok == 4:  # FDT_NOP
            pass
        elif tok == 9:  # FDT_END
            break
    return props


def overlays_of(dtbo: bytes) -> list:
    magic, _, _, entry_size, entry_count, entries_offset, _, _ = struct.unpack(">8I", dtbo[:32])
    if magic != DTBO_MAGIC:
        sys.exit(f"ERROR: invalid DTBO magic 0x{magic:08x} (expected 0x{DTBO_MAGIC:08x})")
    out = []
    for i in range(entry_count):
        off = entries_offset + i * entry_size
        sz, offset, _, _ = struct.unpack(">4I", dtbo[off : off + 16])
        blob = dtbo[offset : offset + sz]
        if blob[:4] == FDT_MAGIC:
            out.append(blob)
    return out


def strip_marker(dts_path: str) -> None:
    with open(dts_path, "r", encoding="utf-8") as f:
        content = f.read()
    if MARKER in content:
        content = content.split(MARKER)[0].rstrip() + "\n"
        with open(dts_path, "w", encoding="utf-8") as f:
            f.write(content)
        print(f"Stripped old DTBO stub block from {dts_path}", file=sys.stderr)
    else:
        print(f"No old DTBO stub block in {dts_path}", file=sys.stderr)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--strip", help="Strip existing stub marker block from DTS file and exit")
    ap.add_argument("--dtbo", help="Path to dtbo/recovery_dtbo.img")
    ap.add_argument("--base", help="Path to compiled base DTB (must include /__symbols__)")
    ap.add_argument("--dts", help="Idempotently write missing + colliding stub nodes into this DTS file")
    ap.add_argument("--check", action="store_true", help="Exit non-zero if any fixup symbol is missing or colliding")
    args = ap.parse_args()

    if args.strip:
        strip_marker(args.strip)
        if not (args.dtbo and args.base):
            return

    if not (args.dtbo and args.base):
        ap.error("--dtbo and --base are required unless using --strip alone")

    need = set()
    with open(args.dtbo, "rb") as f:
        overlays = overlays_of(f.read())
    for ov in overlays:
        for name in fdt_props(ov).get("/__fixups__", {}):
            if not name.startswith("__"):
                need.add(name)

    with open(args.base, "rb") as f:
        base_props = fdt_props(f.read())
    raw_syms = base_props.get("/__symbols__", {})
    if not raw_syms:
        sys.exit('ERROR: base DTB has no /__symbols__ (compile with DTC_FLAGS="-@")')

    have = {
        name: val.rstrip(b"\x00").decode(errors="replace")
        for name, val in raw_syms.items()
    }

    missing = sorted(lbl for lbl in need if lbl not in have)
    colliding = sorted(
        lbl for lbl in need if lbl in have and not have[lbl].startswith("/dtbo_stubs/")
    )

    print(
        f"DTBO check: {len(overlays)} overlays, {len(need)} required symbols, "
        f"{len(have)} base symbols, {len(missing)} missing, {len(colliding)} colliding",
        file=sys.stderr,
    )

    if args.check:
        ok = True
        if missing:
            print("Missing symbols:", ", ".join(missing), file=sys.stderr)
            ok = False
        if colliding:
            print(
                "Colliding symbols (resolved to real mainline nodes):",
                ", ".join(f"{k}->{have[k]}" for k in colliding),
                file=sys.stderr,
            )
            ok = False
        if not ok:
            sys.exit(1)
        print(
            f"OK: all {len(need)} DTBO overlay fixup symbols isolated under /dtbo_stubs/",
            file=sys.stderr,
        )
        return

    if not missing and not colliding:
        print("OK: all DTBO symbols already isolated", file=sys.stderr)
        return

    lines = [
        "",
        MARKER,
        "/*",
        " * Auto-generated empty stub nodes & /__symbols__ overrides for Samsung DTBO",
        " * overlay fixups. Generated by scripts/gen_dtbo_stubs.py - do not edit manually.",
        " */",
        "/ {",
    ]
    if colliding:
        lines.append("\t__symbols__ {")
        for lbl in colliding:
            lines.append(f'\t\t{lbl} = "/dtbo_stubs/stub-{lbl}";')
        lines.append("\t};")
        lines.append("")
    lines.extend([
        "\tdtbo_stubs {",
        '\t\tcompatible = "samsung,beyond1qlte-dtbo-stubs";',
    ])
    for lbl in missing:
        lines.append(f"\t\t{lbl}: stub-{lbl} {{ }};")
    for lbl in colliding:
        lines.append(f"\t\tstub_{lbl}: stub-{lbl} {{ }};")
    lines.extend(["\t};", "};", ""])
    block = "\n".join(lines)

    if args.dts:
        with open(args.dts, "r", encoding="utf-8") as f:
            content = f.read()
        if MARKER in content:
            content = content.split(MARKER)[0].rstrip() + "\n"
        with open(args.dts, "w", encoding="utf-8") as f:
            f.write(content + block)
        print(
            f"Wrote {len(missing)} missing + {len(colliding)} colliding stub nodes to {args.dts}",
            file=sys.stderr,
        )
    else:
        print(block)


if __name__ == "__main__":
    main()

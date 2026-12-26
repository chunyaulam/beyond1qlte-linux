#!/usr/bin/env python3
"""Minimal dependency-free Android Boot Image v1 packer (matching stock SM-G9730 header)."""
import argparse
import hashlib
import struct
import tarfile

BOOT_MAGIC = b"ANDROID!"
BOOT_NAME_SIZE = 16
BOOT_ARGS_SIZE = 512
BOOT_EXTRA_ARGS_SIZE = 1024
BOOT_HEADER_V1_SIZE = 1648


def pad_size(n: int, page_size: int) -> int:
    return ((n + page_size - 1) // page_size) * page_size


def encode_os_version(version_str: str, patch_str: str) -> int:
    parts = [int(x) for x in version_str.split(".")]
    while len(parts) < 3:
        parts.append(0)
    a, b, c = parts[0] & 0x7F, parts[1] & 0x7F, parts[2] & 0x7F
    os_ver = (a << 14) | (b << 7) | c
    py, pm = [int(x) for x in patch_str.split("-")[:2]]
    os_patch = (((py - 2000) & 0x7F) << 4) | (pm & 0x0F)
    return (os_ver << 11) | os_patch


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--kernel", required=True)
    p.add_argument("--ramdisk", default=None)
    p.add_argument("--cmdline", default="")
    p.add_argument("--board", default="")
    p.add_argument("--base", type=lambda x: int(x, 0), default=0)
    p.add_argument("--kernel_offset", type=lambda x: int(x, 0), default=0x00008000)
    p.add_argument("--ramdisk_offset", type=lambda x: int(x, 0), default=0x00000000)
    p.add_argument("--second_offset", type=lambda x: int(x, 0), default=0x00000000)
    p.add_argument("--tags_offset", type=lambda x: int(x, 0), default=0x01e00000)
    p.add_argument("--pagesize", type=int, default=4096)
    p.add_argument("--header_version", type=int, default=1)
    p.add_argument("--os_version", default="12.0.0")
    p.add_argument("--os_patch_level", default="2023-02")
    p.add_argument(
        "--samsung-trailer-from",
        default=None,
        help="Path to stock boot.img or .tar containing boot.img to copy SEANDROIDENFORCE+SignerVer02+AVB0+AVBf trailer",
    )
    p.add_argument("-o", "--output", required=True)
    args = p.parse_args()

    assert args.header_version == 1, "Only header_version 1 supported"

    kernel = open(args.kernel, "rb").read()
    ramdisk = open(args.ramdisk, "rb").read() if args.ramdisk else b""
    second = b""
    recovery_dtbo = b""

    kernel_addr = args.base + args.kernel_offset
    ramdisk_addr = args.base + args.ramdisk_offset if ramdisk else 0
    second_addr = args.base + args.second_offset if second else 0
    tags_addr = args.base + args.tags_offset
    os_version = encode_os_version(args.os_version, args.os_patch_level)

    h = hashlib.sha1()
    for blob in (kernel, ramdisk, second, recovery_dtbo):
        h.update(blob)
        h.update(struct.pack("<I", len(blob)))
    img_id = h.digest() + b"\x00" * 12  # 32 bytes (8 x uint32)

    stock = None
    if args.samsung_trailer_from:
        if args.samsung_trailer_from.endswith(".tar"):
            with tarfile.open(args.samsung_trailer_from, "r") as tf:
                member = tf.extractfile("boot.img")
                assert member is not None, f"boot.img not found in {args.samsung_trailer_from}"
                stock = member.read()
        else:
            with open(args.samsung_trailer_from, "rb") as sf:
                stock = sf.read()

    board_str = args.board
    if not board_str and stock is not None:
        board_b = stock[48:64]
    else:
        board_b = board_str.encode("ascii")[: BOOT_NAME_SIZE - 1].ljust(BOOT_NAME_SIZE, b"\x00")
    cmd_full = args.cmdline.encode("ascii")
    cmd_main = cmd_full[: BOOT_ARGS_SIZE - 1].ljust(BOOT_ARGS_SIZE, b"\x00")
    cmd_extra = cmd_full[BOOT_ARGS_SIZE - 1 : BOOT_ARGS_SIZE - 1 + BOOT_EXTRA_ARGS_SIZE - 1].ljust(
        BOOT_EXTRA_ARGS_SIZE, b"\x00"
    )

    header = bytearray()
    header += BOOT_MAGIC
    header += struct.pack(
        "<10I",
        len(kernel),
        kernel_addr,
        len(ramdisk),
        ramdisk_addr,
        len(second),
        second_addr,
        tags_addr,
        args.pagesize,
        args.header_version,
        os_version,
    )
    header += board_b
    header += cmd_main
    header += img_id
    header += cmd_extra
    header += struct.pack("<IQI", 0, 0, BOOT_HEADER_V1_SIZE)
    assert len(header) == BOOT_HEADER_V1_SIZE, f"Header size mismatch: {len(header)}"

    out = bytearray()
    out += header.ljust(args.pagesize, b"\x00")
    for blob in (kernel, ramdisk):
        if blob:
            out += blob
            out += b"\x00" * (pad_size(len(blob), args.pagesize) - len(blob))

    assert len(out) % args.pagesize == 0, f"Output not page-aligned: {len(out)}"

    if stock is not None:
        se_off = stock.rfind(b"SEANDROIDENFORCE")
        assert se_off != -1, "SEANDROIDENFORCE not found in stock image"
        assert stock[se_off + 16 : se_off + 27] == b"SignerVer02", "SignerVer02 missing after SEANDROIDENFORCE"
        signer_blob = stock[se_off : se_off + 0x210]

        ftr = stock[-64:]
        magic, vmaj, vmin, _, s_vb_off, s_vb_sz = struct.unpack_from(">4sIIQQQ", ftr, 0)
        assert magic == b"AVBf", f"Unexpected AVB footer magic: {magic!r}"
        avb0_blob = stock[s_vb_off : s_vb_off + s_vb_sz]
        assert avb0_blob[:4] == b"AVB0", f"Unexpected AVB0 magic: {avb0_blob[:4]!r}"

        part_size = len(stock)

        out += signer_blob
        orig_sz = len(out)

        pad_len = pad_size(len(out), args.pagesize) - len(out)
        out += b"\x00" * pad_len
        vbmeta_off = len(out)

        out += avb0_blob
        assert len(out) <= part_size - 64, (
            f"Image with Samsung trailer ({len(out)}) exceeds partition limit ({part_size - 64})"
        )
        out += b"\x00" * (part_size - 64 - len(out))
        out += struct.pack(">4sIIQQQ28s", b"AVBf", vmaj, vmin, orig_sz, vbmeta_off, len(avb0_blob), b"\x00" * 28)
        assert len(out) == part_size, f"Final image size mismatch: {len(out)} != {part_size}"

    with open(args.output, "wb") as f:
        f.write(out)


if __name__ == "__main__":
    main()

#!/usr/bin/env bash
set -euo pipefail

UBOOT_DIR="/src/u-boot"
OUT_DIR="/src/u-boot-out"
WORK_DIR="/workspace"
BUILD_DIR="${WORK_DIR}/build"
JOBS="${JOBS:-$(nproc)}"

mkdir -p "$OUT_DIR" "$BUILD_DIR"

echo "=== [1/4] Preparing U-Boot DTS with Samsung DTBO stubs ==="
if ! command -v xxd >/dev/null 2>&1; then
    cat > /usr/local/bin/xxd <<'PYXXD'
#!/usr/bin/env python3
import sys, re
args = sys.argv[1:]
use_i = "-i" in args
files = [a for a in args if not a.startswith("-")]
if files:
    name = re.sub(r"[^0-9a-zA-Z_]", "_", files[0])
    data = open(files[0], "rb").read()
else:
    name = "stdin"
    data = sys.stdin.buffer.read()
if use_i:
    if files:
        print(f"unsigned char {name}[] = {{")
    for i in range(0, len(data), 12):
        chunk = ", ".join(f"0x{b:02x}" for b in data[i:i+12])
        print(f"  {chunk}" + ("," if i + 12 < len(data) else ""))
    if files:
        print(f"}};\nunsigned int {name}_len = {len(data)};")
else:
    sys.stdout.buffer.write(data)
PYXXD
    chmod 755 /usr/local/bin/xxd
fi
cp "$WORK_DIR/dts/u-boot-beyond1qlte.dts" "$UBOOT_DIR/dts/upstream/src/arm64/qcom/sm8150-samsung-beyond1qlte.dts"
cp "$WORK_DIR/configs/beyond1qlte.config" "$UBOOT_DIR/board/qualcomm/beyond1qlte.config"
cp "$WORK_DIR/configs/beyond1qlte.env" "$UBOOT_DIR/board/qualcomm/beyond1qlte.env"
sed -i 's|CONFIG_ENV_DEFAULT_ENV_TEXT_FILE=.*|CONFIG_ENV_DEFAULT_ENV_TEXT_FILE="board/qualcomm/beyond1qlte.env"|' "$UBOOT_DIR/board/qualcomm/beyond1qlte.config"

# Pass 1: compile U-Boot DTB with /__symbols__ using cpp + dtc
echo "--> Pass 1: compiling U-Boot DTB (DTC_FLAGS=-@)..."
python3 "$WORK_DIR/scripts/gen_dtbo_stubs.py" --strip "$UBOOT_DIR/dts/upstream/src/arm64/qcom/sm8150-samsung-beyond1qlte.dts"
gcc -E -nostdinc -undef -D__DTS__ -x assembler-with-cpp \
    -I"$UBOOT_DIR/dts/upstream/include" \
    -I"$UBOOT_DIR/dts/upstream/src/arm64/qcom" \
    -I"$UBOOT_DIR/include" \
    "$UBOOT_DIR/dts/upstream/src/arm64/qcom/sm8150-samsung-beyond1qlte.dts" \
    -o /tmp/uboot-pass1.dts
dtc -@ -I dts -O dtb -Wno-unique_unit_address -Wno-unit_address_vs_reg -Wno-alias_paths \
    /tmp/uboot-pass1.dts -o /tmp/uboot-pass1.dtb

echo "--> Generating Samsung DTBO overlay stubs for U-Boot DTB..."
python3 "$WORK_DIR/scripts/gen_dtbo_stubs.py" \
    --dtbo "$WORK_DIR/recon/stock-dtbs/recovery_dtbo.img" \
    --base /tmp/uboot-pass1.dtb \
    --dts "$UBOOT_DIR/dts/upstream/src/arm64/qcom/sm8150-samsung-beyond1qlte.dts"

echo "--> Pass 2: compiling final U-Boot DTB (DTC_FLAGS=-@)..."
gcc -E -nostdinc -undef -D__DTS__ -x assembler-with-cpp \
    -I"$UBOOT_DIR/dts/upstream/include" \
    -I"$UBOOT_DIR/dts/upstream/src/arm64/qcom" \
    -I"$UBOOT_DIR/include" \
    "$UBOOT_DIR/dts/upstream/src/arm64/qcom/sm8150-samsung-beyond1qlte.dts" \
    -o /tmp/uboot-final.dts
dtc -@ -I dts -O dtb -Wno-unique_unit_address -Wno-unit_address_vs_reg -Wno-alias_paths \
    /tmp/uboot-final.dts -o "$BUILD_DIR/u-boot-beyond1qlte.dtb"

echo "--> Verifying zero missing DTBO fixup symbols..."
python3 "$WORK_DIR/scripts/gen_dtbo_stubs.py" \
    --dtbo "$WORK_DIR/recon/stock-dtbs/recovery_dtbo.img" \
    --base "$BUILD_DIR/u-boot-beyond1qlte.dtb" \
    --check

echo "=== [2/4] Configuring U-Boot (qcom_defconfig + beyond1qlte.config) ==="
make -C "$UBOOT_DIR" O="$OUT_DIR" qcom_defconfig beyond1qlte.config

echo "=== [3/4] Compiling U-Boot ($JOBS threads) ==="
make -C "$UBOOT_DIR" O="$OUT_DIR" EXT_DTB="$BUILD_DIR/u-boot-beyond1qlte.dtb" -j"$JOBS"

echo "=== [4/4] Packing Samsung UNCOMPRESSED_IMG boot-uboot.img & Odin .tar ==="
python3 - <<'PYEOF'
import struct
img = bytearray(open("/src/u-boot-out/u-boot-nodtb.bin", "rb").read())
dtb = open("/workspace/build/u-boot-beyond1qlte.dtb", "rb").read()
assert len(img) >= 0x40 and img[0x38:0x3C] == b"ARM\x64", f"Bad ARM64 magic in u-boot-nodtb.bin: {img[0x38:0x3C]!r}"
code0, code1, text_off = struct.unpack_from("<IIQ", img, 0)
print(f"u-boot-nodtb.bin raw header: code0=0x{code0:08x} code1=0x{code1:08x} text_off=0x{text_off:x} len={len(img)}")
assert (code0 >> 26) == 0b000101, f"Expected code0 to be ARM64 branch, got 0x{code0:08x}"
if text_off != 0:
    print(f"Patching text_offset 0x{text_off:x} -> 0")
    struct.pack_into("<Q", img, 8, 0)
pad = (8 - ((20 + len(img)) % 8)) % 8
if pad:
    img += b"\x00" * pad
hdr = b"UNCOMPRESSED_IMG" + struct.pack("<I", len(img))
open("/workspace/build/uboot-uncompressed-dtb", "wb").write(hdr + bytes(img) + dtb)
print(f"uboot-uncompressed-dtb: img_len={len(img)} (pad={pad}), dtb_len={len(dtb)}")
PYEOF

python3 "$WORK_DIR/scripts/mkbootimg_v1.py" \
    --kernel "$BUILD_DIR/uboot-uncompressed-dtb" \
    --cmdline "console=null ignore_loglevel loglevel=8" \
    --base 0x00000000 \
    --kernel_offset 0x00008000 \
    --ramdisk_offset 0x00000000 \
    --tags_offset 0x01e00000 \
    --pagesize 4096 \
    --header_version 1 \
    --os_version 12.0.0 \
    --os_patch_level 2023-02 \
    --samsung-trailer-from "$WORK_DIR/firmware/stock-restore.tar" \
    -o "$BUILD_DIR/boot-uboot.img"

cp "$BUILD_DIR/boot-uboot.img" /tmp/boot.img
tar -cf "$BUILD_DIR/mainline-boot-uboot.tar" -C /tmp boot.img
rm -f /tmp/boot.img /tmp/uboot-pass1.dts /tmp/uboot-pass1.dtb /tmp/uboot-final.dts

ls -lh "$BUILD_DIR/u-boot-beyond1qlte.dtb" "$BUILD_DIR/boot-uboot.img" "$BUILD_DIR/mainline-boot-uboot.tar"
echo "=== U-BOOT BUILD COMPLETE ==="

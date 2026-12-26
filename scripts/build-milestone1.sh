#!/usr/bin/env bash
set -euo pipefail

LINUX_DIR="/src/linux"
OUT_DIR="/src/out"
CCACHE_DIR="/src/ccache"
DB_DIR="/src/dropbear-bin"
WORK_DIR="/workspace"
BUILD_DIR="${WORK_DIR}/build"
ROOTFS_DIR="/tmp/initramfs-root"
JOBS="${JOBS:-$(nproc)}"

mkdir -p "$OUT_DIR" "$CCACHE_DIR" "$DB_DIR" "$BUILD_DIR"

echo "=== [1/4] Preparing static Dropbear SSH (cached in $DB_DIR) ==="
if [ ! -x "$DB_DIR/dropbear" ]; then
    DROPBEAR_VER="2024.86"
    DB_SRC="/src/dropbear-${DROPBEAR_VER}"
    if [ ! -d "$DB_SRC" ]; then
        if curl -fsSL --retry 2 --max-time 60 \
            -o "/src/dropbear-${DROPBEAR_VER}.tar.bz2" \
            "https://matt.ucc.asn.au/dropbear/releases/dropbear-${DROPBEAR_VER}.tar.bz2"; then
            tar -xjf "/src/dropbear-${DROPBEAR_VER}.tar.bz2" -C /src
        elif curl -fsSL --retry 2 --max-time 60 \
            -o "/src/dropbear-${DROPBEAR_VER}.tar.bz2" \
            "https://github.com/mkj/dropbear/releases/download/DROPBEAR_${DROPBEAR_VER}/dropbear-${DROPBEAR_VER}.tar.bz2"; then
            tar -xjf "/src/dropbear-${DROPBEAR_VER}.tar.bz2" -C /src
        else
            echo "WARNING: Could not download dropbear; continuing with telnetd fallback."
        fi
    fi
    if [ -d "$DB_SRC" ]; then
        (
            cd "$DB_SRC"
            ./configure --disable-zlib --disable-pam --disable-lastlog \
                --disable-utmp --disable-utmpx --disable-wtmp --disable-wtmpx \
                --enable-static >/tmp/dropbear-cfg.log 2>&1
            make -j"$JOBS" PROGRAMS="dropbear dropbearkey" STATIC=1 >/tmp/dropbear-build.log 2>&1
            cp dropbear dropbearkey "$DB_DIR/"
            strip "$DB_DIR/dropbear" "$DB_DIR/dropbearkey" || true
            "$DB_DIR/dropbearkey" -t ed25519 -f "$DB_DIR/dropbear_ed25519_host_key" >/dev/null 2>&1
        ) || echo "WARNING: Dropbear build failed; continuing with telnetd fallback."
    fi
fi
[ -x "$DB_DIR/dropbear" ] && echo "Dropbear ready: $(ls -lh "$DB_DIR/dropbear")" || echo "Dropbear not bundled (telnetd active)."

echo "=== [2/4] Assembling minimal initramfs.cpio ==="
rm -rf "$ROOTFS_DIR"
mkdir -p "$ROOTFS_DIR"/{bin,sbin,usr/bin,usr/sbin,etc/dropbear,root/.ssh,dev,proc,sys,run,tmp,var/lib/misc}

cp /usr/bin/busybox "$ROOTFS_DIR/bin/busybox"
chmod 755 "$ROOTFS_DIR/bin/busybox"
for applet in $("$ROOTFS_DIR/bin/busybox" --list); do
    [ "$applet" = "busybox" ] && continue
    ln -sf /bin/busybox "$ROOTFS_DIR/bin/$applet"
done
ln -sf /bin/busybox "$ROOTFS_DIR/sbin/init" 2>/dev/null || true
if [ ! -f "$ROOTFS_DIR/bin/busybox" ] || [ -L "$ROOTFS_DIR/bin/busybox" ] || [ ! -x "$ROOTFS_DIR/bin/busybox" ]; then
    echo "ERROR: /bin/busybox is not a regular executable!" >&2
    exit 1
fi

if [ -x "$DB_DIR/dropbear" ]; then
    cp "$DB_DIR/dropbear" "$ROOTFS_DIR/usr/sbin/dropbear"
    chmod 755 "$ROOTFS_DIR/usr/sbin/dropbear"
    if [ -f "$DB_DIR/dropbear_ed25519_host_key" ]; then
        cp "$DB_DIR/dropbear_ed25519_host_key" "$ROOTFS_DIR/etc/dropbear/dropbear_ed25519_host_key"
        chmod 600 "$ROOTFS_DIR/etc/dropbear/dropbear_ed25519_host_key"
    fi
fi

cp "$WORK_DIR/initramfs/init" "$ROOTFS_DIR/init"
chmod 755 "$ROOTFS_DIR/init"
echo "--> Compiling static muic_usb helper..."
gcc -O2 -static -Wall -o "$ROOTFS_DIR/usr/sbin/muic_usb" "$WORK_DIR/initramfs/muic_usb.c"
chmod 755 "$ROOTFS_DIR/usr/sbin/muic_usb"
cp "$WORK_DIR/initramfs/udhcpd.conf" "$ROOTFS_DIR/etc/udhcpd.conf"
cp "$WORK_DIR/initramfs/authorized_keys" "$ROOTFS_DIR/root/.ssh/authorized_keys"
chmod 700 "$ROOTFS_DIR/root" "$ROOTFS_DIR/root/.ssh"
chmod 600 "$ROOTFS_DIR/root/.ssh/authorized_keys"

# Bundle optional early-boot firmware (e.g. Adreno 640 a630_sqe.fw / a640_gmu.bin / a640_zap.*)
# extracted from the user's own device (never committed to git).
if [ -d "$BUILD_DIR/initramfs-fw/lib/firmware" ]; then
    echo "--> Bundling early-boot firmware from build/initramfs-fw/lib/firmware..."
    mkdir -p "$ROOTFS_DIR/lib/firmware"
    cp -a "$BUILD_DIR/initramfs-fw/lib/firmware/." "$ROOTFS_DIR/lib/firmware/"
fi

cat > "$ROOTFS_DIR/etc/passwd" <<'EOF'
root::0:0:root:/root:/bin/sh
EOF
cat > "$ROOTFS_DIR/etc/group" <<'EOF'
root:x:0:
EOF
cat > "$ROOTFS_DIR/etc/shells" <<'EOF'
/bin/sh
/bin/ash
EOF
cat > "$ROOTFS_DIR/etc/hostname" <<'EOF'
s10-beyond1qlte
EOF

(
    cd "$ROOTFS_DIR"
    find . | cpio -H newc -o --quiet > "$BUILD_DIR/initramfs.cpio"
)
echo "initramfs.cpio built: $(ls -lh "$BUILD_DIR/initramfs.cpio")"

echo "=== [3/4] Installing DTS & compiling Mainline Linux v6.18 ==="
for PATCH_FILE in "$WORK_DIR"/patches/*.patch; do
    [ -f "$PATCH_FILE" ] || continue
    if ! git -C "$LINUX_DIR" apply --reverse --check "$PATCH_FILE" >/dev/null 2>&1; then
        echo "--> Applying $(basename "$PATCH_FILE")..."
        git -C "$LINUX_DIR" apply "$PATCH_FILE"
    else
        echo "--> $(basename "$PATCH_FILE") already applied."
    fi
done
python3 "$WORK_DIR/scripts/gen_dtbo_stubs.py" --strip "$WORK_DIR/dts/sm8150-samsung-beyond1qlte.dts"
cp "$WORK_DIR/dts/sm8150-samsung-beyond1qlte.dts" "$LINUX_DIR/arch/arm64/boot/dts/qcom/sm8150-samsung-beyond1qlte.dts"
DTS_MAKE="$LINUX_DIR/arch/arm64/boot/dts/qcom/Makefile"
if ! grep -q "sm8150-samsung-beyond1qlte.dtb" "$DTS_MAKE"; then
    sed -i '/sm8150-mtp.dtb/a dtb-$(CONFIG_ARCH_QCOM)\t+= sm8150-samsung-beyond1qlte.dtb' "$DTS_MAKE"
fi

if [ ! -f "$OUT_DIR/.config" ]; then
    make -C "$LINUX_DIR" O="$OUT_DIR" defconfig
fi

"$LINUX_DIR/scripts/config" --file "$OUT_DIR/.config" \
    --set-str CONFIG_LOCALVERSION "-beyond1qlte" \
    --enable CONFIG_BLK_DEV_INITRD \
    --set-str CONFIG_INITRAMFS_SOURCE "$BUILD_DIR/initramfs.cpio" \
    --enable CONFIG_INITRAMFS_COMPRESSION_GZIP \
    --enable CONFIG_SYSFB \
    --enable CONFIG_SYSFB_SIMPLEFB \
    --enable CONFIG_DRM \
    --enable CONFIG_DRM_SIMPLEDRM \
    --enable CONFIG_DRM_FBDEV_EMULATION \
    --enable CONFIG_FB \
    --enable CONFIG_FB_SIMPLE \
    --enable CONFIG_FRAMEBUFFER_CONSOLE \
    --enable CONFIG_FONTS \
    --enable CONFIG_FONT_TER16x32 \
    --disable CONFIG_LOGO \
    --disable CONFIG_LOGO_LINUX_CLUT224 \
    --enable CONFIG_USB \
    --enable CONFIG_USB_DWC3 \
    --enable CONFIG_USB_DWC3_GADGET \
    --enable CONFIG_USB_DWC3_DUAL_ROLE \
    --enable CONFIG_USB_DWC3_QCOM \
    --enable CONFIG_PHY_QCOM_USB_SNPS_FEMTO_V2 \
    --enable CONFIG_PHY_QCOM_SNPS_FEMTO_V2 \
    --enable CONFIG_PHY_QCOM_QUSB2 \
    --enable CONFIG_PHY_QCOM_QMP \
    --enable CONFIG_PHY_QCOM_QMP_USB \
    --enable CONFIG_USB_GADGET \
    --enable CONFIG_USB_CONFIGFS \
    --enable CONFIG_USB_CONFIGFS_NCM \
    --enable CONFIG_USB_F_NCM \
    --enable CONFIG_USB_CONFIGFS_ACM \
    --enable CONFIG_USB_F_ACM \
    --enable CONFIG_USB_U_SERIAL \
    --enable CONFIG_USB_CONFIGFS_ECM \
    --enable CONFIG_USB_CONFIGFS_RNDIS \
    --enable CONFIG_USB_F_ECM \
    --enable CONFIG_USB_F_RNDIS \
    --enable CONFIG_USB_U_ETHER \
    --enable CONFIG_CONFIGFS_FS \
    --enable CONFIG_DEVTMPFS \
    --enable CONFIG_DEVTMPFS_MOUNT \
    --enable CONFIG_PSTORE \
    --enable CONFIG_PSTORE_RAM \
    --enable CONFIG_PSTORE_CONSOLE \
    --enable CONFIG_PSTORE_PMSG \
    --enable CONFIG_PSTORE_FTRACE \
    --disable CONFIG_PSTORE_COMPRESS \
    --enable CONFIG_QCOM_WDT \
    --enable CONFIG_POWER_RESET_QCOM_PON \
    --enable CONFIG_INPUT_EVDEV \
    --enable CONFIG_ARM_QCOM_CPUFREQ_HW \
    --enable CONFIG_CPU_FREQ_GOV_SCHEDUTIL \
    --enable CONFIG_SOFTLOCKUP_DETECTOR \
    --enable CONFIG_DETECT_HUNG_TASK \
    --set-val CONFIG_DEFAULT_HUNG_TASK_TIMEOUT 30 \
    --enable CONFIG_MMC \
    --enable CONFIG_MMC_BLOCK \
    --enable CONFIG_MMC_SDHCI \
    --enable CONFIG_MMC_SDHCI_PLTFM \
    --enable CONFIG_MMC_SDHCI_MSM \
    --enable CONFIG_EXT4_FS \
    --enable CONFIG_EXT4_FS_POSIX_ACL \
    --enable CONFIG_EXT4_FS_SECURITY \
    --enable CONFIG_VFAT_FS \
    --enable CONFIG_EXFAT_FS \
    --enable CONFIG_FUSE_FS \
    --enable CONFIG_TMPFS_POSIX_ACL \
    --enable CONFIG_TMPFS_XATTR \
    --enable CONFIG_BLK_DEV_LOOP \
    --enable CONFIG_OVERLAY_FS \
    --enable CONFIG_NAMESPACES \
    --enable CONFIG_UTS_NS \
    --enable CONFIG_IPC_NS \
    --enable CONFIG_USER_NS \
    --enable CONFIG_PID_NS \
    --enable CONFIG_NET_NS \
    --enable CONFIG_CGROUPS \
    --enable CONFIG_CGROUP_SCHED \
    --enable CONFIG_CFS_BANDWIDTH \
    --enable CONFIG_CGROUP_PIDS \
    --enable CONFIG_CGROUP_DEVICE \
    --enable CONFIG_CGROUP_FREEZER \
    --enable CONFIG_CGROUP_CPUACCT \
    --enable CONFIG_CGROUP_BPF \
    --enable CONFIG_CPUSETS \
    --enable CONFIG_MEMCG \
    --enable CONFIG_BLK_CGROUP \
    --enable CONFIG_NET_CLS_CGROUP \
    --enable CONFIG_NET_CLS_ACT \
    --enable CONFIG_VETH \
    --enable CONFIG_IPV6 \
    --enable CONFIG_LLC \
    --enable CONFIG_STP \
    --enable CONFIG_BRIDGE \
    --enable CONFIG_BRIDGE_NETFILTER \
    --enable CONFIG_NET_UDP_TUNNEL \
    --enable CONFIG_CRYPTO_LIB_CHACHA \
    --enable CONFIG_CRYPTO_LIB_POLY1305 \
    --enable CONFIG_CRYPTO_LIB_CURVE25519 \
    --enable CONFIG_NF_CONNTRACK \
    --enable CONFIG_NF_NAT \
    --enable CONFIG_NF_TABLES \
    --enable CONFIG_NF_TABLES_INET \
    --enable CONFIG_NF_TABLES_IPV4 \
    --enable CONFIG_NF_TABLES_IPV6 \
    --enable CONFIG_NFT_COMPAT \
    --enable CONFIG_NFT_NAT \
    --enable CONFIG_NFT_MASQ \
    --enable CONFIG_NFT_CT \
    --enable CONFIG_IP_NF_IPTABLES \
    --enable CONFIG_IP_NF_FILTER \
    --enable CONFIG_IP_NF_NAT \
    --enable CONFIG_IP_NF_TARGET_MASQUERADE \
    --enable CONFIG_IP6_NF_IPTABLES \
    --enable CONFIG_IP6_NF_FILTER \
    --enable CONFIG_IP6_NF_NAT \
    --enable CONFIG_NETFILTER_XT_MATCH_ADDRTYPE \
    --enable CONFIG_NETFILTER_XT_MATCH_CONNTRACK \
    --enable CONFIG_NETFILTER_XT_MATCH_COMMENT \
    --enable CONFIG_NETFILTER_XT_MATCH_MULTIPORT \
    --enable CONFIG_NETFILTER_XT_MATCH_STATISTIC \
    --enable CONFIG_NETFILTER_XT_TARGET_MASQUERADE \
    --enable CONFIG_IP_VS \
    --enable CONFIG_WIREGUARD \
    --enable CONFIG_TUN \
    --enable CONFIG_ZRAM \
    --enable CONFIG_ZRAM_BACKEND_LZ4 \
    --enable CONFIG_ZRAM_DEF_COMP_LZ4 \
    --enable CONFIG_LRU_GEN \
    --enable CONFIG_LRU_GEN_ENABLED \
    --enable CONFIG_PSI \
    --enable CONFIG_PREEMPT_LAZY \
    --enable CONFIG_CRYPTO_USER_API_HASH \
    --enable CONFIG_CRYPTO_USER_API_SKCIPHER \
    --enable CONFIG_PCIE_QCOM \
    --enable CONFIG_PHY_QCOM_QMP_PCIE \
    --enable CONFIG_SCSI_UFS_QCOM \
    --enable CONFIG_PHY_QCOM_QMP_UFS \
    --enable CONFIG_KEYBOARD_GPIO \
    --enable CONFIG_INPUT_UINPUT \
    --module CONFIG_BT_RFCOMM \
    --enable CONFIG_BT_RFCOMM_TTY \
    --enable CONFIG_RFKILL \
    --module CONFIG_CFG80211 \
    --module CONFIG_BRCMUTIL \
    --module CONFIG_BRCMFMAC \
    --enable CONFIG_BRCMFMAC_PCIE \
    --enable CONFIG_PINCTRL_SM8150 \
    --enable CONFIG_QCOM_RPMH \
    --enable CONFIG_REGULATOR_QCOM_RPMH \
    --enable CONFIG_QCOM_CLK_RPMH \
    --enable CONFIG_QCOM_COMMAND_DB \
    --enable CONFIG_QCOM_SMEM \
    --enable CONFIG_QCOM_GENI_SE \
    --enable CONFIG_I2C_QCOM_GENI \
    --enable CONFIG_QCOM_GPI_DMA \
    --enable CONFIG_I2C_CHARDEV \
    --enable CONFIG_I2C_GPIO \
    --enable CONFIG_REGULATOR_S2DOS05 \
    --enable CONFIG_DRM_DISPLAY_HELPER \
    --enable CONFIG_DRM_DISPLAY_DP_AUX_BUS \
    --enable CONFIG_QCOM_OCMEM \
    --enable CONFIG_QCOM_LLCC \
    --enable CONFIG_BACKLIGHT_CLASS_DEVICE \
    --enable CONFIG_DRM_MSM \
    --enable CONFIG_DRM_PANEL_SAMSUNG_S6E3HA9 \
    --enable CONFIG_TOUCHSCREEN_S6SY761 \
    --enable CONFIG_QCOM_GPI_DMA \
    --enable CONFIG_SERIAL_DEV_BUS \
    --enable CONFIG_SERIAL_DEV_CTRL_TTYPORT \
    --enable CONFIG_MFD_MAX77705 \
    --enable CONFIG_CHARGER_MAX77705 \
    --enable CONFIG_BATTERY_MAX77705 \
    --enable CONFIG_QCOM_SPMI_ADC5 \
    --enable CONFIG_QCOM_SPMI_TEMP_ALARM \
    --enable CONFIG_QCOM_TSENS \
    --enable CONFIG_THERMAL_HWMON \
    --enable CONFIG_IIO \
    --module CONFIG_SND_SOC_CS35L41_I2C \
    --module CONFIG_SND_SOC_WCD934X \
    --module CONFIG_SND_SOC_SDM845 \
    --module CONFIG_QCOM_APR \
    --module CONFIG_SLIM_QCOM_NGD_CTRL \
    --module CONFIG_LEDS_S2MPB02 \
    --enable CONFIG_ARM64_VA_BITS_48 \
    --disable CONFIG_ARM64_VA_BITS_52 \
    --enable CONFIG_ARM64_PA_BITS_48 \
    --disable CONFIG_ARM64_PA_BITS_52 \
    --disable CONFIG_RANDOMIZE_BASE \
    --enable CONFIG_PANIC_ON_OOPS \
    --set-val CONFIG_PANIC_TIMEOUT 10 \
    --enable CONFIG_DEBUG_FS \
    --enable CONFIG_PRINTK_TIME \
    --disable CONFIG_EFI \
    --disable CONFIG_EFI_STUB

# Linux scripts/config ignores lowercase 'x' in CONFIG_FONT_TER16x32, so set it explicitly
if grep -q '^# CONFIG_FONT_TER16x32 is not set$' "$OUT_DIR/.config"; then
    sed -i 's/^# CONFIG_FONT_TER16x32 is not set$/CONFIG_FONT_TER16x32=y/' "$OUT_DIR/.config"
elif ! grep -q '^CONFIG_FONT_TER16x32=y$' "$OUT_DIR/.config"; then
    echo 'CONFIG_FONT_TER16x32=y' >> "$OUT_DIR/.config"
fi

make -C "$LINUX_DIR" O="$OUT_DIR" olddefconfig

echo "--> Asserting critical SM8150 kernel configs..."
for _cfg in \
    'CONFIG_ARM64_VA_BITS=48' \
    'CONFIG_ARM64_PA_BITS=48' \
    '# CONFIG_RANDOMIZE_BASE is not set' \
    '# CONFIG_EFI is not set' \
    '# CONFIG_PSTORE_COMPRESS is not set' \
    'CONFIG_PANIC_TIMEOUT=10' \
    'CONFIG_QCOM_WDT=y' \
    'CONFIG_I2C_QCOM_GENI=y' \
    'CONFIG_I2C_CHARDEV=y' \
    'CONFIG_USB_CONFIGFS_NCM=y' \
    'CONFIG_USB_F_NCM=y' \
    'CONFIG_USB_CONFIGFS_ACM=y' \
    'CONFIG_USB_F_ACM=y' \
    'CONFIG_USB_U_SERIAL=y' \
    'CONFIG_USB_DWC3_QCOM=y' \
    'CONFIG_PHY_QCOM_USB_SNPS_FEMTO_V2=y' \
    'CONFIG_MMC_SDHCI_MSM=y' \
    'CONFIG_EXT4_FS=y' \
    'CONFIG_VFAT_FS=y' \
    'CONFIG_OVERLAY_FS=y' \
    'CONFIG_VETH=y' \
    'CONFIG_BRIDGE=y' \
    'CONFIG_BRIDGE_NETFILTER=y' \
    'CONFIG_NF_TABLES=y' \
    'CONFIG_IP_NF_IPTABLES=y' \
    'CONFIG_NF_NAT=y' \
    'CONFIG_NFT_NAT=y' \
    'CONFIG_NFT_MASQ=y' \
    'CONFIG_NETFILTER_XT_TARGET_MASQUERADE=y' \
    'CONFIG_ZRAM=y' \
    'CONFIG_LRU_GEN=y' \
    'CONFIG_PSI=y' \
    'CONFIG_WIREGUARD=y' \
    'CONFIG_FUSE_FS=y' \
    'CONFIG_POWER_RESET_QCOM_PON=y' \
    'CONFIG_PREEMPT_LAZY=y' \
    'CONFIG_MFD_MAX77705=y' \
    'CONFIG_CHARGER_MAX77705=y' \
    'CONFIG_BATTERY_MAX77705=y' \
    'CONFIG_QCOM_SPMI_ADC5=y' \
    'CONFIG_QCOM_SPMI_TEMP_ALARM=y' \
    'CONFIG_QCOM_TSENS=y' \
    'CONFIG_THERMAL_HWMON=y' \
    'CONFIG_I2C_GPIO=y' \
    'CONFIG_REGULATOR_S2DOS05=y' \
    'CONFIG_DRM_MSM=y' \
    'CONFIG_DRM_MSM_DP=y' \
    'CONFIG_PHY_QCOM_QMP_COMBO=y' \
    'CONFIG_TYPEC=y' \
    'CONFIG_TYPEC_DP_ALTMODE=y' \
    'CONFIG_INTERCONNECT_QCOM_OSM_L3=y' \
    'CONFIG_DRM_PANEL_SAMSUNG_S6E3HA9=y' \
    'CONFIG_TOUCHSCREEN_S6SY761=y' \
    'CONFIG_INPUT_UINPUT=y' \
    'CONFIG_BT_RFCOMM=m' \
    'CONFIG_BT_RFCOMM_TTY=y' \
    'CONFIG_FONT_TER16x32=y'; do
    grep -qx "$_cfg" "$OUT_DIR/.config" || {
        echo "ERROR: expected config line missing: $_cfg" >&2
        grep -E "CONFIG_(ARM64_VA_BITS|ARM64_PA_BITS|RANDOMIZE_BASE|EFI|PSTORE_COMPRESS|PANIC_TIMEOUT|QCOM_WDT)" "$OUT_DIR/.config" >&2 || true
        exit 1
    }
done

echo "--> Pass 1: compiling DTB with /__symbols__ (DTC_FLAGS=-@)..."
make -C "$LINUX_DIR" O="$OUT_DIR" DTC_FLAGS="-@" -j"$JOBS" qcom/sm8150-samsung-beyond1qlte.dtb

echo "--> Generating Samsung DTBO overlay stub nodes..."
python3 "$WORK_DIR/scripts/gen_dtbo_stubs.py" \
    --dtbo "$WORK_DIR/recon/stock-dtbs/recovery_dtbo.img" \
    --base "$OUT_DIR/arch/arm64/boot/dts/qcom/sm8150-samsung-beyond1qlte.dtb" \
    --dts "$WORK_DIR/dts/sm8150-samsung-beyond1qlte.dts"
cp "$WORK_DIR/dts/sm8150-samsung-beyond1qlte.dts" "$LINUX_DIR/arch/arm64/boot/dts/qcom/sm8150-samsung-beyond1qlte.dts"

echo "--> Pass 2: compiling Image, Image.gz, modules, and DTB ($JOBS threads, ccache enabled, DTC_FLAGS=-@)..."
export CCACHE_DIR="$CCACHE_DIR"
make -C "$LINUX_DIR" O="$OUT_DIR" CC="ccache gcc" DTC_FLAGS="-@" -j"$JOBS" Image.gz Image modules qcom/sm8150-samsung-beyond1qlte.dtb
rm -rf "$BUILD_DIR/modules-stage"
mkdir -p "$BUILD_DIR/modules-stage"
make -C "$LINUX_DIR" O="$OUT_DIR" INSTALL_MOD_PATH="$BUILD_DIR/modules-stage" INSTALL_MOD_STRIP=1 modules_install
cp "$OUT_DIR/arch/arm64/boot/Image" "$BUILD_DIR/Image"
cp "$OUT_DIR/arch/arm64/boot/dts/qcom/sm8150-samsung-beyond1qlte.dtb" "$BUILD_DIR/sm8150-samsung-beyond1qlte.dtb"

echo "--> Verifying zero missing DTBO fixup symbols..."
python3 "$WORK_DIR/scripts/gen_dtbo_stubs.py" \
    --dtbo "$WORK_DIR/recon/stock-dtbs/recovery_dtbo.img" \
    --base "$OUT_DIR/arch/arm64/boot/dts/qcom/sm8150-samsung-beyond1qlte.dtb" \
    --check

echo "=== [4/4] Packing boot.img and Odin .tar ==="
cat "$OUT_DIR/arch/arm64/boot/Image.gz" \
    "$OUT_DIR/arch/arm64/boot/dts/qcom/sm8150-samsung-beyond1qlte.dtb" \
    > "$BUILD_DIR/Image.gz-dtb"

python3 "$WORK_DIR/scripts/mkbootimg_v1.py" \
    --kernel "$BUILD_DIR/Image.gz-dtb" \
    --cmdline "console=null ignore_loglevel clk_ignore_unused pd_ignore_unused arm-smmu.disable_bypass=0 loglevel=8" \
    --base 0x00000000 \
    --kernel_offset 0x00008000 \
    --ramdisk_offset 0x00000000 \
    --tags_offset 0x01e00000 \
    --pagesize 4096 \
    --header_version 1 \
    --os_version 12.0.0 \
    --os_patch_level 2023-02 \
    --samsung-trailer-from "$WORK_DIR/firmware/stock-restore.tar" \
    -o "$BUILD_DIR/boot.img"

tar -cf "$BUILD_DIR/mainline-boot.tar" -C "$BUILD_DIR" boot.img

# Samsung UNCOMPRESSED_IMG header image (matches ABL expectations)
python3 - <<'PYEOF'
import struct
img = bytearray(open("/src/out/arch/arm64/boot/Image", "rb").read())
dtb = open("/src/out/arch/arm64/boot/dts/qcom/sm8150-samsung-beyond1qlte.dtb", "rb").read()
assert img[0x38:0x3C] == b"ARM\x64", f"Bad ARM64 Image magic: {img[0x38:0x3C]!r}"
code1 = struct.unpack_from("<I", img, 4)[0]
assert (code1 >> 26) == 0b000101, f"Expected code1 to be ARM64 b instruction, got 0x{code1:08x}"
imm26 = code1 & 0x03FFFFFF
moved = (code1 & 0xFC000000) | ((imm26 + 1) & 0x03FFFFFF)
struct.pack_into("<I", img, 0, moved)
struct.pack_into("<I", img, 4, 0)
text_off = struct.unpack_from("<Q", img, 8)[0]
assert text_off == 0, f"Expected text_offset == 0, got 0x{text_off:x}"
pad = (8 - ((20 + len(img)) % 8)) % 8
if pad:
    img += b"\x00" * pad
assert (20 + len(img)) % 8 == 0, "DTB offset not 8-byte aligned"
hdr = b"UNCOMPRESSED_IMG" + struct.pack("<I", len(img))
open("/workspace/build/Image-uncompressed-dtb", "wb").write(hdr + bytes(img) + dtb)
print(f"Image-uncompressed-dtb: img_len={len(img)} (pad={pad}), dtb_len={len(dtb)}, code0=0x{moved:08x}, code1=0")
PYEOF

python3 "$WORK_DIR/scripts/mkbootimg_v1.py" \
    --kernel "$BUILD_DIR/Image-uncompressed-dtb" \
    --cmdline "console=null ignore_loglevel clk_ignore_unused pd_ignore_unused arm-smmu.disable_bypass=0 loglevel=8" \
    --base 0x00000000 \
    --kernel_offset 0x00008000 \
    --ramdisk_offset 0x00000000 \
    --tags_offset 0x01e00000 \
    --pagesize 4096 \
    --header_version 1 \
    --os_version 12.0.0 \
    --os_patch_level 2023-02 \
    --samsung-trailer-from "$WORK_DIR/firmware/stock-restore.tar" \
    -o "$BUILD_DIR/boot-uncompressed.img"

cp "$BUILD_DIR/boot-uncompressed.img" /tmp/boot.img
tar -cf "$BUILD_DIR/mainline-boot-uncompressed.tar" -C /tmp boot.img
rm -f /tmp/boot.img

echo "=== VERIFYING PACKAGED IMAGES ==="
ls -lh "$BUILD_DIR/Image.gz-dtb" "$BUILD_DIR/boot.img" "$BUILD_DIR/mainline-boot.tar" "$BUILD_DIR/boot-uncompressed.img" "$BUILD_DIR/mainline-boot-uncompressed.tar"
echo "--- tar contents ---"
tar -tvf "$BUILD_DIR/mainline-boot.tar"
echo "--- unpack_bootimg boot.img ---"
unpack_bootimg --boot_img "$BUILD_DIR/boot.img" --out /tmp/verify-boot >/tmp/verify-hdr.txt
cat /tmp/verify-hdr.txt
echo "--- key built-in configs ---"
grep -E "^CONFIG_(LOCALVERSION|INITRAMFS_SOURCE|SYSFB_SIMPLEFB|DRM_SIMPLEDRM|FB_SIMPLE|FRAMEBUFFER_CONSOLE|USB_DWC3_QCOM|PHY_QCOM_USB_SNPS_FEMTO_V2|PHY_QCOM_QMP_USB|USB_CONFIGFS_ECM|PSTORE_RAM|QCOM_WDT)=" "$OUT_DIR/.config"
echo "--- check CONFIG_EFI_STUB disabled ---"
grep -E "CONFIG_EFI_STUB" "$OUT_DIR/.config" || true
echo "--- verify boot-uncompressed.img & boot.img headers and Samsung trailer ---"
python3 - <<'PYEOF'
import os, struct
for name, expect_uncomp in [("boot-uncompressed.img", True), ("boot.img", False)]:
    path = os.path.join("/workspace/build", name)
    data = open(path, "rb").read()
    assert len(data) == 67108864, f"{name} size {len(data)} != 67108864"
    k = data[4096:4096+32]
    print(f"{name}: size={len(data)} kernel[:28]={k[:28]!r}")
    if expect_uncomp:
        assert k[:16] == b"UNCOMPRESSED_IMG", f"{name} missing UNCOMPRESSED_IMG"
        assert k[20:22] != b"MZ", f"{name} still has MZ EFI stub prefix!"
        inner_sz = struct.unpack_from("<I", k, 16)[0]
        arm_hdr = data[4096+20 : 4096+20+64]
        code0, code1, text_off = struct.unpack_from("<IIQ", arm_hdr, 0)
        assert (code0 >> 26) == 0b000101, f"{name} code0=0x{code0:08x} is not ARM64 b instruction"
        assert code1 == 0, f"{name} code1=0x{code1:08x} != 0"
        assert text_off == 0, f"{name} text_offset=0x{text_off:x} != 0"
        assert (20 + inner_sz) % 8 == 0, f"{name} DTB offset not 8-byte aligned: 20+{inner_sz}"
        dtb_off = 4096 + 20 + inner_sz
        assert data[dtb_off:dtb_off+4] == b"\xd0\x0d\xfe\xed", f"{name} missing FDT magic at 0x{dtb_off:x}"
        print(f"  UNCOMPRESSED_IMG inner_sz={inner_sz}, code0=0x{code0:08x}, code1=0, text_off=0, DTB@0x{dtb_off:x} OK (8B aligned)")
    se_off = data.rfind(b"SEANDROIDENFORCE")
    assert se_off != -1, f"{name} missing SEANDROIDENFORCE"
    assert data[se_off+16:se_off+27] == b"SignerVer02", f"{name} missing SignerVer02"
    magic, vmaj, vmin, orig_sz, vb_off, vb_sz = struct.unpack_from(">4sIIQQQ", data, len(data) - 64)
    assert magic == b"AVBf", f"{name} missing AVBf footer"
    assert data[vb_off:vb_off+4] == b"AVB0", f"{name} missing AVB0 at 0x{vb_off:x}"
    print(f"  SEANDROIDENFORCE@0x{se_off:x} SignerVer02 OK, AVB0@0x{vb_off:x} sz=0x{vb_sz:x}, AVBf orig_sz=0x{orig_sz:x} ver={vmaj}.{vmin}")
PYEOF
echo "=== BUILD COMPLETE ==="

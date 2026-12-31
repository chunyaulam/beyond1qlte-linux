#!/usr/bin/env bash
set -euo pipefail

ROOTFS_DIR="/tmp/debian-trixie-arm64"
IMG_OUT="/workspace/build/debian-trixie-rootfs.ext4"
IMG_SIZE_MB=3072
PUBKEY_FILE="/workspace/initramfs/authorized_keys"
MUIC_SRC="/workspace/initramfs/muic_usb.c"

echo "=== [1/4] Bootstrapping Debian 13 (trixie) arm64 ==="
rm -rf "$ROOTFS_DIR"
mkdir -p "$ROOTFS_DIR"

INCLUDE_PKGS="systemd,systemd-sysv,systemd-resolved,openssh-server,sudo,iproute2,iputils-ping,ca-certificates,curl,wget,e2fsprogs,dosfstools,parted,htop,nano,less,locales,tzdata,dbus,kmod,udev,net-tools,nftables,iptables,procps"

debootstrap --arch=arm64 --variant=minbase --include="$INCLUDE_PKGS" \
    trixie "$ROOTFS_DIR" http://deb.debian.org/debian

echo "=== [2/4] Configuring hostname, apt, fstab, SSH, watchdog, zram, USB NCM+ACM ==="
echo "s10-beyond1qlte" > "$ROOTFS_DIR/etc/hostname"
cat > "$ROOTFS_DIR/etc/hosts" <<'EOF'
127.0.0.1	localhost
127.0.1.1	s10-beyond1qlte
::1		localhost ip6-localhost ip6-loopback
EOF

cat > "$ROOTFS_DIR/etc/apt/sources.list" <<'EOF'
deb http://deb.debian.org/debian trixie main contrib non-free-firmware
deb http://deb.debian.org/debian trixie-updates main contrib non-free-firmware
deb http://security.debian.org/debian-security trixie-security main contrib non-free-firmware
EOF

cat > "$ROOTFS_DIR/etc/fstab" <<'EOF'
LABEL=rootfs	/	ext4	defaults,noatime,errors=remount-ro	0	1
LABEL=BOOT	/boot	vfat	defaults,nofail				0	2
EOF

# SSH authorized_keys + permit root key login
mkdir -p "$ROOTFS_DIR/root/.ssh"
cp "$PUBKEY_FILE" "$ROOTFS_DIR/root/.ssh/authorized_keys"
chmod 700 "$ROOTFS_DIR/root" "$ROOTFS_DIR/root/.ssh"
chmod 600 "$ROOTFS_DIR/root/.ssh/authorized_keys"

mkdir -p "$ROOTFS_DIR/etc/ssh/sshd_config.d"
cat > "$ROOTFS_DIR/etc/ssh/sshd_config.d/99-s10.conf" <<'EOF'
PermitRootLogin prohibit-password
PasswordAuthentication yes
PubkeyAuthentication yes
EOF

# Set root password to "s10linux" as serial fallback (change after login!)
chroot "$ROOTFS_DIR" sh -c 'echo "root:s10linux" | chpasswd'

# Generate SSH host keys inside rootfs (idempotent)
chroot "$ROOTFS_DIR" ssh-keygen -A

# Compile static muic_usb helper inside Debian
gcc -O2 -static -Wall -Wextra -o "$ROOTFS_DIR/usr/local/sbin/muic_usb" "$MUIC_SRC"
chmod 755 "$ROOTFS_DIR/usr/local/sbin/muic_usb"

# Hardware watchdog handoff to systemd
mkdir -p "$ROOTFS_DIR/etc/systemd/system.conf.d"
cat > "$ROOTFS_DIR/etc/systemd/system.conf.d/10-watchdog.conf" <<'EOF'
[Manager]
RuntimeWatchdogSec=15s
RebootWatchdogSec=2min
EOF

# USB ConfigFS NCM + ACM gadget setup script & systemd service
cat > "$ROOTFS_DIR/usr/local/sbin/s10-usb-gadget.sh" <<'EOF'
#!/bin/sh
set -eu

# Route MAX77705 MUIC D+/D- to AP (skip if kernel max77705-usbc driver is bound)
if [ ! -e /sys/bus/i2c/devices/3-0025/driver ] && [ -x /usr/local/sbin/muic_usb ]; then
    /usr/local/sbin/muic_usb || true
fi

mount -t configfs configfs /sys/kernel/config 2>/dev/null || true

G=/sys/kernel/config/usb_gadget/g1
if [ ! -d "$G" ]; then
    mkdir -p "$G"
    echo 0x1d6b > "$G/idVendor"
    echo 0x0104 > "$G/idProduct"
    echo 0x0100 > "$G/bcdDevice"
    echo 0x0200 > "$G/bcdUSB"
    echo 0xEF > "$G/bDeviceClass"
    echo 0x02 > "$G/bDeviceSubClass"
    echo 0x01 > "$G/bDeviceProtocol"

    mkdir -p "$G/strings/0x409"
    echo "SM-G9730" > "$G/strings/0x409/serialnumber"
    echo "Samsung" > "$G/strings/0x409/manufacturer"
    echo "S10 Debian 13" > "$G/strings/0x409/product"

    mkdir -p "$G/configs/c.1/strings/0x409"
    echo "NCM+ACM" > "$G/configs/c.1/strings/0x409/configuration"
    echo 250 > "$G/configs/c.1/MaxPower"

    mkdir -p "$G/functions/ncm.usb0"
    echo "02:10:10:00:00:01" > "$G/functions/ncm.usb0/dev_addr"
    echo "02:10:10:00:00:02" > "$G/functions/ncm.usb0/host_addr"
    ln -sf "$G/functions/ncm.usb0" "$G/configs/c.1/"

    mkdir -p "$G/functions/acm.GS0"
    ln -sf "$G/functions/acm.GS0" "$G/configs/c.1/"
fi

UDC=""
for _ in $(seq 1 20); do
    UDC=$(ls /sys/class/udc 2>/dev/null | head -n1 || true)
    [ -n "$UDC" ] && break
    sleep 0.5
done

if [ -n "$UDC" ]; then
    CUR=$(cat "$G/UDC" 2>/dev/null || true)
    if [ "$CUR" != "$UDC" ]; then
        echo "$UDC" > "$G/UDC"
    fi
fi

# Wait briefly for usb0
for _ in $(seq 1 10); do
    ip link show usb0 >/dev/null 2>&1 && break
    sleep 0.5
done
EOF
chmod 755 "$ROOTFS_DIR/usr/local/sbin/s10-usb-gadget.sh"

cat > "$ROOTFS_DIR/etc/systemd/system/s10-usb-gadget.service" <<'EOF'
[Unit]
Description=S10 MAX77705 MUIC + USB ConfigFS NCM/ACM Gadget
DefaultDependencies=no
After=systemd-modules-load.service local-fs.target
Before=network-pre.target systemd-networkd.service serial-getty@ttyGS0.service
Wants=network-pre.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/s10-usb-gadget.sh

[Install]
WantedBy=multi-user.target
EOF

# systemd-networkd config for usb0 with built-in DHCP server
mkdir -p "$ROOTFS_DIR/etc/systemd/network"
cat > "$ROOTFS_DIR/etc/systemd/network/10-usb0.network" <<'EOF'
[Match]
Name=usb0

[Network]
Address=172.16.42.1/24
DHCPServer=yes
IPv4Forwarding=yes

[DHCPServer]
PoolOffset=1
PoolSize=9
EmitDNS=no
EmitRouter=no
EOF

# First-boot auto-expand rootfs to fill full 127 GB MicroSD partition
cat > "$ROOTFS_DIR/usr/local/sbin/s10-resize-rootfs.sh" <<'EOF'
#!/bin/sh
set -eu
MARKER=/var/lib/s10-rootfs-resized
[ -e "$MARKER" ] && exit 0
ROOT_DEV=$(findmnt -n -o SOURCE / || true)
if [ -n "$ROOT_DEV" ] && [ -b "$ROOT_DEV" ]; then
    resize2fs "$ROOT_DEV" || true
    touch "$MARKER"
fi
EOF
chmod 755 "$ROOTFS_DIR/usr/local/sbin/s10-resize-rootfs.sh"

cat > "$ROOTFS_DIR/etc/systemd/system/s10-resize-rootfs.service" <<'EOF'
[Unit]
Description=Expand S10 Debian rootfs to full MicroSD partition (first boot)
After=local-fs.target
ConditionPathExists=!/var/lib/s10-rootfs-resized

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/s10-resize-rootfs.sh

[Install]
WantedBy=multi-user.target
EOF

# 2 GiB LZ4 zram compressed swap (reduces MicroSD wear for 24/7 Docker!)
cat > "$ROOTFS_DIR/usr/local/sbin/s10-zram.sh" <<'EOF'
#!/bin/sh
set -eu
[ -e /sys/block/zram0 ] || exit 0
if grep -q '^/dev/zram0 ' /proc/swaps 2>/dev/null; then
    exit 0
fi
echo lz4 > /sys/block/zram0/comp_algorithm 2>/dev/null || true
echo 2147483648 > /sys/block/zram0/disksize
mkswap /dev/zram0 >/dev/null
swapon -p 100 /dev/zram0
sysctl -q -w vm.swappiness=100 vm.page-cluster=0 vm.vfs_cache_pressure=80 || true
EOF
chmod 755 "$ROOTFS_DIR/usr/local/sbin/s10-zram.sh"

cat > "$ROOTFS_DIR/etc/systemd/system/s10-zram.service" <<'EOF'
[Unit]
Description=Configure 2 GiB LZ4 zram swap
After=local-fs.target
Before=swap.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/s10-zram.sh

[Install]
WantedBy=multi-user.target
EOF

# Enable systemd services
chroot "$ROOTFS_DIR" systemctl enable \
    s10-usb-gadget.service \
    s10-resize-rootfs.service \
    s10-zram.service \
    systemd-networkd.service \
    systemd-resolved.service \
    ssh.service \
    serial-getty@ttyGS0.service

# Avoid DNS symlink conflict with systemd-resolved
rm -f "$ROOTFS_DIR/etc/resolv.conf"
ln -sf /run/systemd/resolve/stub-resolv.conf "$ROOTFS_DIR/etc/resolv.conf"

# Sysctl tuning for Docker + networking
mkdir -p "$ROOTFS_DIR/etc/sysctl.d"
cat > "$ROOTFS_DIR/etc/sysctl.d/99-s10.conf" <<'EOF'
net.ipv4.ip_forward = 1
vm.page-cluster = 0
vm.vfs_cache_pressure = 80
EOF

# Clean apt caches to keep image small
chroot "$ROOTFS_DIR" apt-get clean
rm -rf "$ROOTFS_DIR/var/lib/apt/lists/"*

# Helpful README in /root
cat > "$ROOTFS_DIR/root/README-S10.txt" <<'EOF'
Samsung Galaxy S10 (SM-G9730 / beyond1qlte) — Debian 13 (trixie) Mainline Linux
- Root password (serial fallback): s10linux  (please change via `passwd`!)
- USB NCM Ethernet: 172.16.42.1/24 (host gets 172.16.42.2 via DHCP)
- USB CDC ACM Serial: /dev/ttyGS0
- Docker quick install (once internet sharing is active):
    apt update && apt install -y docker.io docker-compose-v2
EOF

echo "=== [3/4] Creating ${IMG_SIZE_MB} MiB ext4 rootfs image (LABEL=rootfs) ==="
rm -f "$IMG_OUT"
truncate -s "${IMG_SIZE_MB}M" "$IMG_OUT"
mkfs.ext4 -F -L rootfs -d "$ROOTFS_DIR" -O ^metadata_csum_seed "$IMG_OUT"

echo "=== [4/4] Verifying ext4 image ==="
e2fsck -f -y "$IMG_OUT" || true
ls -lh "$IMG_OUT"
rm -rf "$ROOTFS_DIR"
echo "=== DEBIAN 13 ROOTFS IMAGE READY ==="

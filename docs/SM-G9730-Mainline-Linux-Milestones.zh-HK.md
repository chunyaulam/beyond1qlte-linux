# Samsung Galaxy S10 (`SM-G9730`) — U-Boot + 完整 Mainline Linux 移植路線圖

> **目標**：喺 `SM-G9730`（`beyond1qlte` / Qualcomm Snapdragon 855 `SM8150`）建立「**原廠 BL → 二級 Bootloader（U-Boot）→ MicroSD 卡 → 原生 Mainline Linux**」嘅開機鏈，實現免次次刷 Odin/Thor、可插卡切換系統嘅完整 ARM64 Linux 主機。

---

## 專案總覽

### 硬件與現況摘要

| 項目 | 內容 |
| --- | --- |
| **型號 / 代號** | `SM-G9730`（港版 Snapdragon 855） / `beyond1qlte` |
| **SoC / GPU** | Qualcomm `SM8150`（Kryo 485：Cortex-A76 + A55）/ Adreno 640 |
| **現時官方韌體** | Android 12（One UI 4.1）`G9730ZHU8HXE1`（Bootloader U8） |
| **Bootloader 狀態** | ✅ 已解鎖（可載入自訂 `boot.img` / `recovery.img`） |
| **刷機限制** | ❌ 無 Fastboot → 初期需經 **Download Mode + `thor`（Ubuntu VM）** 刷入 |
| **擴充優勢** | ✅ 具備 **MicroSD 卡槽**（非常適合擺放 Linux Kernel、DTB 及完整 RootFS） |
| **目標發行版** | Debian ARM64 / Arch Linux ARM / postmarketOS |

### 目標開機鏈（鏈式引導）

```text
[1] Samsung / Qualcomm 原廠 Bootloader (PBL → XBL → ABL)
       ↓  （原廠寫死，絕唔修改；已解鎖 BL 放行自訂 boot.img）
[2] U-Boot 二級 Bootloader (qcom_defconfig + qcom-phone.config)
       ↓  （偽裝成 Android boot.img 載入；提供開機選單 + 標準 UEFI 環境）
[3] MicroSD 卡（FAT32 boot 分區 + ext4 rootfs 分區）
       ↓  （讀取 extlinux.conf / UEFI bootloader；之後改 Kernel 只需插卡複製貼上）
[4] 原生 Mainline Linux (6.x / 7.x) + systemd / OpenRC
```

---

## 安全守則 & 救機保險

- **嚴禁觸碰 `BL` 分區**：所有實驗只刷 `BOOT`（或 `RECOVERY`），只要 `BL` 完整，寫錯任何程式碼都可以入 Download Mode 救返。
- **長期保留救機包**：確保 Ubuntu VM 內嘅 `~/restore-pkg/stock-restore.tar`（原廠 `boot.img` + `recovery.img` + `vbmeta.img`）同 `sudo thor` 隨時可用。
- **留意 `vbmeta` 驗證**：刷入自訂 `boot.img` / `recovery.img` 時，確保對應嘅 `vbmeta` 驗證唔會阻攔啟動。
- **留意高通 Watchdog**：TrustZone 預設設有約 30 秒硬件看門狗，早期 Kernel / Bootloader 停住冇重設就會跳入 `TZBSP_ERR_FATAL_NON_SECURE_WDT`（長按 **音量減 + 電源 3 秒** 可退出 RDX 畫面）。
- **除錯鐵律（禁止盲猜）**：
  - 喺 Mainline Linux 能夠穩定開機、唔再自動重啟之前，只要任何一次啟動失敗或進入重啟循環，**嚴禁盲目猜測原因反覆改碼重試**。
  - 必須即時經按鍵進入 Download Mode（保持 warm reset、唔好斷電以保留 DRAM），只刷 `~/stock-boot-only/stock-boot.tar` 落 `BOOT`（Thor 用 `end` + `disconnect` 唔自動重啟，避免 `flash_recovery` 洗走 `RECOVERY` 內嘅 Magisk v31.1），再長按 **音量加 + Bixby + 電源鍵** 入 Rooted Android，透過 ADB（`/debug_ramdisk/su`）抽出真實日誌（`/sys/fs/pstore/*`、`/proc/reset_reason`、`/proc/reset_summary`、`/proc/last_kmsg`），睇清證據先至做下一步修改。
  - 等 Mainline 首次成功穩定開機並打通 USB 後，保留一隻極簡可開機嘅 `boot-DIAG.img` 作為 10 秒救援讀 `pstore` 工具，日後就唔需要每次都入 Android。
- **進度原則**：嚴格跟住「**先跑起最小 Linux → 再套入 U-Boot → 再補齊外設驅動**」嘅順序，因為 Linux 同 U-Boot 共用同一份 Device Tree（`.dtb`）。

---

## Milestone 0：前置準備 & 真機硬件偵察（Hardware Recon）

> **目的**：攞齊 `SM-G9730` 最準確嘅底層硬件參數，冇呢批資料就冇辦法寫啱 `.dts` 同打包啱 `boot.img`。

### 任務清單
- [x] 完成 **Magisk Root**：將 `Magisk-v31.1.apk` 裝入手機，修補 `stock-restore.tar`（`recovery.img` + `vbmeta.img`），透過 `thor` 刷入並確認取得 `su` 權限（`/debug_ramdisk/su`，`31.1:MAGISKSU`）。
- [x] 透過 ADB（Root）匯出真機底層資料，統一保存於本機 `recon/` 目錄：
  - [x] 原廠 Device Tree：`/sys/firmware/fdt` → `recon/fdt.dtb`（並用 `s10-linux-dev` `dtc -I dtb -O dts` 反編譯成 `recon/fdt.dts`）
  - [x] 記憶體與 MMIO 映射：`/proc/iomem`、`recon/meminfo.txt`
  - [x] 開機參數與日誌：`/proc/cmdline` → `recon/cmdline.txt`、`dmesg` → `recon/dmesg.txt`
  - [x] 分區表（GPT）：`sgdisk` / `ls -l /dev/block/by-name` → `recon/partitions.txt`
- [x] 解包原廠 `boot.img`（用 `unpack_bootimg`），記錄精確嘅 Android Boot Image Header 參數（保存於 `recon/boot-header.txt`）：
  - [x] Header 版本（v1，`header size: 1648`）
  - [x] `kernel_addr: 0x00008000`、`ramdisk_addr: 0x00000000`（`ramdisk_size: 0`）、`tags_addr: 0x01e00000`、`pagesize: 4096`
  - [x] `os_version: 12.0.0` / `os_patch_level: 2023-02`
- [x] 確認並記錄關鍵外設晶片與地址（完整摘要見 `recon/hardware-summary.md`）：
  - [x] 螢幕 **Framebuffer** 物理地址（`0x9c400000`，大小 `0x2000000` / 32 MiB，`cont_splash_region`）與 DRM 解像度（`1440x3040@60`、`1080x2280@60`、`720x1520@60`）
  - [x] 記憶體保留區（`reserved-memory`）清單與 `ramoops`（`0xc1300000`，1 MiB），避免主線 Kernel 覆寫 TrustZone / Modem 保護區
  - [x] 面板型號（`S6E3HA9_AMB611WE01_WQHD`）、觸控 IC（`sec_ts`，`i2c-11` / `0x48`，IRQ `tlmm` GPIO 87）、Wi-Fi 晶片（PCIe Broadcom `14e4:4475` / BCM4375）、PMIC 與電量計（`pm8150`/`pm8150l` + `max77705` `i2c-0` / `0x66` + `s2dos05` `i2c-1` / `0x60`）、MicroSD（`sdhci@8804000`，CD `tlmm` GPIO 96）
- [ ] 由 [Samsung Open Source](https://opensource.samsung.com/) 下載 `SM-G9730`（`G9730ZHU8HXE1`）官方內核源碼，作 DTS / 面板 init / GPIO 對照用。

### 驗收標準（Exit Criteria）
- [x] 已取得 Root 權限，並且 `recon/` 入面齊全 `fdt.dtb`、反編譯嘅 `fdt.dts`、`iomem.txt`、`cmdline.txt`、`dmesg.txt` 同原廠 `boot.img` header 參數紀錄。

---

## Milestone 1：最小 Mainline Linux 核心啟動（螢幕出字 + USB SSH）

> **目的**：喺真機跑起第一粒原生 Mainline Linux 6.x/7.x 核心，打通 **「睇到 log（螢幕）」+「連到入去（USB SSH）」** 呢兩個最關鍵嘅 Debug 通道。

### 任務清單
- [x] 準備編譯環境（改用 Mac Apple Container `s10-linux-dev:latest` + volume `s10-linux-src:/src`）。
- [x] 拉取 Mainline Linux `v6.18` 源碼，參考上游 `sm8150.dtsi` 及 `beyond2q-linux`。
- [x] 建立最小板級設備樹 `sm8150-samsung-beyond1qlte.dts`：
  - [x] `memory` 節點與關鍵 `reserved-memory`（照抄真機反編譯 DTS，確保唔踩 TrustZone）
  - [x] `chosen` 節點同開機參數（`console=null`、`arm-smmu.disable_bypass=0`）
  - [ ] **`simple-framebuffer`**（Milestone 1 暫移除以避免撞 ABL `cont_splash`；待後續補 S6E3HA9 面板驅動）
  - [x] **USB DWC3** 節點，設定為 Device / Peripheral 模式（啟用 USB ConfigFS **NCM + ACM**）
- [x] 編譯最小 Kernel `Image` + `.dtb`（套用 `patches/0001-beyond1qlte-sm8150-bringup.patch`，啟用 `CONFIG_USB_CONFIGFS_NCM`、`CONFIG_USB_CONFIGFS_ACM`、`CONFIG_PSTORE_RAM`、`CONFIG_QCOM_WDT`、`CONFIG_I2C_QCOM_GENI`、`CONFIG_I2C_CHARDEV`）。
- [x] 製作極簡 **initramfs**（靜態 BusyBox + Dropbear SSH + telnetd + `ttyGS0` 串口 shell，自動起 `usb0` `172.16.42.1/24` + DHCP）。
- [x] 按 Milestone 0 記錄嘅原廠參數，用 `scripts/mkbootimg_v1.py` 打包成 64 MiB `UNCOMPRESSED_IMG` + Samsung trailer `boot-uncompressed.img`，經 `thor` 刷入 `BOOT` 分區。
- [x] 透過 Rooted Android `pstore` / `ramoops` 排錯完成（修復 `gpiolib` XPU violation 及 `bin/busybox` 自指 symlink `-ELOOP` bug）。

### 首次成功啟動紀錄（2026-12-25）✅
- **核心版本**：`Linux (none) 6.18.0-beyond1qlte-dirty #11 SMP PREEMPT Fri Dec 25 17:21:21 UTC 2026 aarch64 GNU/Linux`
- **CPU / RAM**：`8` 核全數上線，`7273 MiB` 可用（`7194 MiB` free），**`0` Oops / `0` SError / `0` Kernel panic**。
- **開機速度**：`0.87s` 內完成 `/init`、建立 `usb0`、`udhcpd`、Dropbear SSH（:22）及 telnetd（:23）。
- **USB Gadget（`1d6b:0104` / `S10 Mainline Linux`）**：
  - macOS USB NCM 網卡（`en15`）取得 DHCP `172.16.42.2`，成功 `ssh -i ~/.ssh/id_ed25519_ant root@172.16.42.1`。
  - macOS USB CDC ACM 串口：`/dev/cu.usbmodemSM_G97303`。
- **完整開機日誌備份**：`recon/mainline-first-boot-dmesg.txt`。
- **已修正與備份（2026-12-25）**：
  1. ✅ 已修復 `initramfs/muic_usb.c`（`realpath(linkpath, resolved)` 改用 `realpath(linkpath, NULL)` + `free()`，消除 `_FORTIFY_SOURCE` `__realpath_chk` buffer overflow），並於真機實測通過（`HW_REV=0x1a FW_REV=0x1a` → `write ctrl1=0x09` → `verify ctrl1=0x09`，`EXIT=0`）。
  2. ✅ 已將乾淨版本備份為 `build/boot-DIAG.img` / `build/mainline-boot-DIAG.tar`（Ubuntu VM 亦已存檔於 `~/boot-DIAG/mainline-boot-DIAG.tar`），作為日後救援讀 `pstore` 專用。
  3. ℹ️ 10 條 `arm-smmu` `Unhandled context fault`（`cb=2` / `iova=0x9c60xxxx`，ABL 殘留 `cont_splash` DMA，屬螢幕未啟用驅動前嘅無害現象；保留 `qcom,skip-init` 以保護 TZ/Venus 映射，待 Milestone 4 顯示驅動時一併處理）。

### 驗收標準（Exit Criteria）
- [x] S10 螢幕成功顯示 Mainline Linux 開機文字（已於 Milestone 4 以原生 **`S6E3HA9` + `S2DOS05` + `MSM DPU 5.0`** 實現 `1440×3040@60` 清晰 Debian 登入文字！）
- [x] 插 USB 線到 Mac 後，Mac 識別到 USB 網卡並成功 `ssh root@172.16.42.1` 進入原生 Linux Shell（`uname -r` 顯示主線 `6.18.0-beyond1qlte-dirty`）。

---

## Milestone 2：MicroSD 卡儲存 & 完整 Linux 發行版

> **目的**：脫離臨時 initramfs，將真正完整嘅 Linux 發行版裝落 MicroSD 卡並成功開機。

### 任務清單
- [x] 喺 `sm8150-samsung-beyond1qlte.dts` 補齊 **MicroSD 卡槽（`&sdhc_2` / `sdhci@8804000`）** 供電（`vreg_l9c_2p9` / `vreg_l6c_2p9`）、`sdc2` pinctrl、CD GPIO 96。
- [x] 內建成套 **Docker / ZRAM / WireGuard / FUSE / `PREEMPT_LAZY` / `POWER_RESET_QCOM_PON` / `ARM_QCOM_CPUFREQ_HW` / `SOFTLOCKUP` / `HUNG_TASK`** 等 Kconfig（全部 `=y`）。
- [x] 喺 SSH 環境驗證 `dmesg` 正確識別 MicroSD 卡（**`UHS-I SDR104`**、`ADMA 64-bit`）並通過 32 MiB 隨機檔 `sha256sum` 讀寫校驗（`SHA256_OK`）。
- [ ] （選配）確認內部 **UFS** 節點（`ufshc`）可唯讀偵測分區表，暫唔覆寫 Android 原廠分區。
- [x] 分割 128 GB MicroSD 卡（GPT）：
  - [x] `mmcblk0p1`：EFI（209.7 MB，macOS `diskutil` 自動建立）
  - [x] `mmcblk0p2`（`FAT32`，999 MB，label：`BOOT`）：已放入 `Image`、`sm8150-samsung-beyond1qlte.dtb`、`initramfs.cpio`（為 Milestone 3 U-Boot 鋪路）
  - [x] `mmcblk0p3`（`ext4`，117 GiB usable，label：`rootfs`）：**Debian 13 (trixie) ARM64**（首次開機已自動 `resize2fs` 擴充完成）
- [x] 升級 `initramfs/init` 腳本，開機自動掛載 `LABEL=rootfs` 並 `switch_root` 交棒畀 `systemd`（搵唔到卡自動退回 rescue BusyBox SSH）。
- [x] 確認基本系統服務運作：0 failed units、SSH（`openssh-server`）、`systemd-networkd` DHCP（`172.16.42.1/24`）、`serial-getty@ttyGS0`、2 GiB LZ4 `zram0`（pri=100）、`RuntimeWatchdogSec=15s`、8 核 CPU 上線。

### 首次 Debian 13 啟動紀錄（2026-12-25）✅
- **系統**：`Debian GNU/Linux 13 (trixie) 13.8` / `Linux s10-beyond1qlte 6.18.0-beyond1qlte-dirty #13 SMP PREEMPT aarch64`
- **PID 1**：`systemd`（`0` failed units、`0` Oops / SError / Kernel panic）
- **儲存**：`/`（`/dev/mmcblk0p3` `117G`、`265M` used、`112G` avail）；`/boot`（`/dev/mmcblk0p2` `952M` FAT32）
- **記憶體 / Swap**：`7271 MiB` RAM（`7018 MiB` available）+ `2047 MiB` `zram0`（`[lz4]`）
- **USB Gadget**：`S10 Debian 13`（`1d6b:0104`），SSH：`ssh -i ~/.ssh/id_ed25519_ant root@172.16.42.1`，串口：`/dev/cu.usbmodemSM_G97303`，序列備用密碼：`s10linux`（建議登入後修改）
- **Docker 實測驗證（2026-12-25）✅**：已安裝 `docker.io 26.1.5+dfsg1` + `docker-cli` + `containerd 1.7.24` + `runc 1.1.15`（`overlay2`、`cgroup=systemd (v2)`、`CPUs=8`），成功 pull 並執行 `docker run --rm hello-world`（`arm64v8`）打印 `Hello from Docker!`；`systemctl --failed` 為 `0`，`/` 用量 `679M / 117G`（`111G` avail）。
- **Docker 前置**：`cgroup v2`（`cpuset cpu io memory hugetlb pids`）、`lru_gen=0x0003`、`OVERLAY_FS`/`VETH`/`BRIDGE`/`NF_TABLES`/`NFT_NAT`/`NFT_MASQ`/`WIREGUARD` 全部 `=y` 內建。

### 驗收標準（Exit Criteria）
- [x] 手機穩定從 MicroSD 卡啟動至完整 Linux 發行版（Debian 13 `systemd`），可經 USB SSH 登入（共享上網後即可 `apt update && apt install docker.io docker-compose-v2`）。

---

## Milestone 3：移植二級 Bootloader — U-Boot（開機選單 + UEFI + 告別次次刷 Thor）

> **目的**：實現類似 UniXNU 嘅「自訂二級 Bootloader」層。一旦完成，之後測試任何新 Kernel、DTB 或發行版只需拔 MicroSD 卡插 Mac 複製檔案，**唔再需要次次入 Download Mode 刷 `thor`**。

### 任務清單
- [x] 取得 [U-Boot](https://docs.u-boot.org/en/latest/board/qualcomm/phones.html) 源碼（`af98660d`，原生支援 `clock-sm8150.c` / `pinctrl-sm8150.c` / `qcom_defconfig` / `msm_sdhci`）。
- [x] 建立 `dts/u-boot-beyond1qlte.dts`（2026-12-25 已修正 `simple-framebuffer` 為原廠 ABL 真實解像度 **`1440×3040`**、`stride = <(1440 * 4)>`、`CONFIG_VIDEO_FONT_16X32=y`，重疊花字徹底解決！並設 `extlinux.conf` `PROMPT 0` + `TIMEOUT 10`；`gpio-keys` Vol Up/Bixby、`pon_pwrkey`/`pon_resin`、`&sdhc_2`、`gpio-reserved-ranges = <0 1 11 1 23 1>` 及 154 個 Samsung DTBO fixup 隔離 stub，`0 missing, 0 colliding`）。
- [x] 建立 `configs/beyond1qlte.config`（`CONFIG_LINUX_KERNEL_IMAGE_HEADER=y`、`CONFIG_PANIC_HANG=y`、`CONFIG_CMD_BOOTMENU=y`、`CONFIG_CMD_SYSBOOT=y`、`CONFIG_VIDEO_SIMPLE=y`、`CONFIG_BUTTON_REMAP_PHONE_KEYS=y`）及 `configs/beyond1qlte.env`。
- [x] 用 `scripts/build-uboot.sh` 編譯出 `u-boot-nodtb.bin`（`text_offset` 修正為 `0`）+ `u-boot-beyond1qlte.dtb`，打包成 64 MiB `build/mainline-boot-uboot.tar` 並經 `thor` 刷入 `BOOT` 分區。
- [x] 喺 MicroSD `/boot/extlinux/extlinux.conf` 設定 `debian13`（預設）及 `rescue`（`s10.rescue=1`）兩個選項，加入 `s10.bootloader=uboot` 標記。
- [x] 驗證鏈式引導：U-Boot 成功由 MicroSD `mmc 0:2` 讀取 `/extlinux/extlinux.conf` 並引導 Mainline `6.18` → Debian 13 `systemd` + Docker。

### 首次 U-Boot 鏈式引導紀錄（2026-12-25）✅
- **開機鏈**：`Samsung ABL` → **`U-Boot (af98660d)`** → **`MicroSD mmc 0:2 (/extlinux/extlinux.conf)`** → **`Mainline Linux 6.18`** → **`Debian 13 (systemd + Docker)`**
- **`/proc/cmdline`（乾淨無 Samsung 雜質）**：`console=null ignore_loglevel clk_ignore_unused pd_ignore_unused arm-smmu.disable_bypass=0 loglevel=8 s10.bootloader=uboot`
- **額外收益**：U-Boot 自動將 `Image` 2 MiB 對齊並清零 `x1-x3`，**`Kernel image misaligned at boot` 同 `WARNING: x1-x3 nonzero` 全部消失**！
- **系統狀態**：`systemctl --failed` = `0`，`docker` = `active`（`Docker 26.1.5+dfsg1 | overlay2 | CPUs=8`）。
- **以後升級 Kernel / DTB / cmdline**：直接 `scp` 覆寫 `/boot/Image`、`/boot/sm8150-samsung-beyond1qlte.dtb` 或編輯 `/boot/extlinux/extlinux.conf` 再 `reboot`，**徹底告別次次入 Download Mode 刷 `thor`**！

### 驗收標準（Exit Criteria）
- [x] **U-Boot** 成功鏈式引導 MicroSD 卡上嘅 Debian 13（`/proc/cmdline` 確認 `s10.bootloader=uboot`）；替換 Kernel/DTB 只需修改 MicroSD `/boot` 檔案，徹底告別次次刷 `thor`。

---

## Milestone 4：核心外設驅動（由 Linux 主機升級為完整掌上 Linux）

> **目的**：按實用度逐項補齊驅動，將部 S10 從「USB 連線 Linux 主機」逐步進化為「獨立掌上 Linux 裝置」。

### 建議優先順序

1. **實體按鍵**
   - [x] 喺 DTS 設定 `gpio-keys`（`vol-up` `pm8150l_gpios 12` `KEY_VOLUMEUP`、`key-wink` Bixby `pm8150l_gpios 8` `KEY_FN`）及 `&pon_pwrkey`（Power）、`&pon_resin`（`KEY_VOLUMEDOWN`）
   - [x] 驗證 `evtest` 收到完整按下/放開事件（2026-12-25：`event0` `KEY_POWER` `116`、`event1` `KEY_VOLUMEDOWN` `114`、`event2` `KEY_VOLUMEUP` `115` 及 `KEY_FN` Bixby `464` 全部 `1 → 0` 通過）
2. **觸控螢幕**
   - [x] 依據 Milestone 0 偵察結果配置三星 **`S6SY761`**（`i2c17` `0xc80000` / `0x48`，IRQ `tlmm` GPIO 87，`4096×4096`，`s2dos05-ldo2/ldo3` 供電，套用 [0005-beyond1qlte-touch-bt.patch](../patches/0005-beyond1qlte-touch-bt.patch) 重試／defer 修正）
   - [x] 實測多點觸控（2026-12-25：`/dev/input/event2` 實測 ~120 Hz 超順滑滑動；**Kernel `#24`** 修正 `y771` byte 7 bit 5 (`0x20`) 旗標位 — `S6SY761_MASK_LEFT_EVENTS` 由 `0x3f` 改為 `0x1f`（見 [0005-beyond1qlte-touch-bt.patch](../patches/0005-beyond1qlte-touch-bt.patch)），Phosh 實測 `170/170` 次 PRESS/RELEASE `ABS_MT_TRACKING_ID` 100% 配對；**Kernel `#25`** `&i2c17` 升返原廠 `400 kHz`！）
3. **Wi-Fi & 藍牙**
   - [x] 從內部 UFS `/dev/sda26`（嚴格唯讀掛載後即卸載）提取 `BCM4375` 韌體（`bcmdhd_sta.bin_b1`、`nvram.txt_1rh_es43_b1`、`bcmdhd_clm.blob`）至 `/lib/firmware/brcm/brcmfmac4375-pcie.{bin,txt,clm_blob}`
   - [x] 喺 DTS 啟用 `pcie0`（`perst-gpios = <&tlmm 35 GPIO_ACTIVE_LOW>`、`max-link-speed = <1>`）、`wlan_en`（`tlmm 65`）及套用 `patches/0002-beyond1qlte-bcm4375-pcie.patch`（`chip 0x4375 uses legacy INTx`）
   - [x] 驗證 `wlp1s0` 啟動成功並掃描到 2.4 GHz / 5 GHz 熱點（2026-12-25：`Firmware: BCM4375/5 wl0: ... version 18.41.117`，已安裝 `wpasupplicant`/`iw`/`evtest`/`rfkill` 及建立 `20-wlp1s0.network` DHCP）
   - [x] 填入屋企 Wi-Fi SSID / 密碼，驗證成功連線並取得 IP（2026-12-25：`<HOME_WIFI_SSID>` 5 GHz `5220 MHz`，`192.168.2.24/24`，`tx 864.7 MBit/s`，`ping 1.1.1.1` `0% loss` / `7.8 ms`，DNS 正常；可脫離 USB 直接 SSH）
   - [x] 藍牙 **`BCM4375B1`** ✅（2026-12-25 Kernel `#34` + [0005-beyond1qlte-touch-bt.patch](../patches/0005-beyond1qlte-touch-bt.patch) + [0007-beyond1qlte-geni-uart-fifo.patch](../patches/0007-beyond1qlte-geni-uart-fifo.patch)：根本原因為 SM8150 `qupv3_id_2` `uart13`（`0xc8c000` / `ttyHS1`）預設 `GENI_SE_DMA` 卡死 `M_GENI_CMD_ACTIVE`，改為 **`GENI_SE_FIFO` + `UART_PARAM_RFR_OPEN`** 後即刻雙向暢通！DT 加入 **`max-speed = <3000000>`**（`gcc_qupv3_wrap2_s3_clk` = `96 MHz`），`BCM.hcd` 載入縮短至 **2.66–3.7 秒**，實測 **`SteelSeries Arctis Nova 5`** A2DP YouTube 且永久綁定（`Bonded: yes`），**耳機實體播放／暫停掣實測正常**（`CONFIG_INPUT_UINPUT=y`）！另確認「隔一陣有電音」元兇為背景 `gnome-control-center` 持續 `INQUIRY` 掃描及 `wlp1s0` Wi-Fi 省電模式；已寫入 `s10-bt-init` 持久化 `power_save off`，關掉 Settings 後 **YouTube 藍牙聲音順滑無電音**！Kernel `#34` 同時模組化 **`CONFIG_BT_RFCOMM=m` + `CONFIG_BT_RFCOMM_TTY=y`**（`RFCOMM ver 1.11`）；並透過 `s10-bt-init.service` 開機自動帶起 `hci0 @ 3Mbaud`。Phosh 亦已安裝 **`gnome-control-center 1:48.4`**（`--no-install-recommends`，保留 `systemd-networkd`）。）
4. **原生顯示面板 & Adreno 640 GPU 加速**
   - [x] 移植 **`S6E3HA9` (`AMB611WE01`)** AMOLED 面板驅動、**`S2DOS05`** PMIC（`i2c-gpio` `gpio153/154`）及啟用高通 **`DPU 5.0` (`msm` DRM) + `DSI0` 雙 DSC 1.1**（套用 [0004-beyond1qlte-s6e3ha9-s2dos05.patch](../patches/0004-beyond1qlte-s6e3ha9-s2dos05.patch)）
   - [x] 實測原生 **`1440×3040@60`** 成功顯示清晰 **Debian 登入文字**（2026-12-25：Kernel `#16`，`card0-DSI-1` `connected`，`fbcon` `90×95`，`panel_power` 就緒）
   - [x] 實測熄屏／喚醒（2026-12-25：`fb0/blank=4` 全黑 OLED 熄屏、總功耗僅 **`206 mA` / ~0.9 W**；`fb0/blank=0` 乾淨喚醒回 Debian 登入文字）
   - [x] 短按電源鍵開／關螢幕（`s10-powerkey-screen.service`，短按 `< 2s` 切換，長按 `5s` 仍由 `systemd-logind` 安全關機）＋ `consoleblank=30`（30 秒自動熄屏）
   - [x] 背光亮度調整（2026-12-25：**Kernel `#30`** 從三星官方 `S6E3HA9_AMB611WE01` 源碼改用 **`0xB1`（AID）+ `0xF7 0x03`**（`0x0014`–`0x0B74`，HS 模式，`20 ms` throttle），註冊 `/sys/class/backlight/s6e3ha9-backlight`（`0..100`）；並修復主線 `dsi_host.c` `xfer_prepare`/`xfer_restore` 未等 `CMD_MDP` idle 及重複 `link_clk_set_rate()` 導致四條 DSI lane `HS_FIFO_UNDERFLOW`（`0x88881010`）。Phosh 滑桿實測 **平滑漸變、完全無閃爍／無花屏條**，詳見 [0004-beyond1qlte-s6e3ha9-s2dos05.patch](../patches/0004-beyond1qlte-s6e3ha9-s2dos05.patch)）
     - *延遲優化（Kernel `#34`）*：`s6e3ha9` 改為閒置時 **即時觸發（`0` delay）**、連續拖動以 **`16 ms`（60 Hz）** 合併，`dsi_wait4cmd_mdp_idle()` 輪詢縮短至 `30–60 µs`，保留 HS 模式與 idle 等待防閃爍；用戶確認**有進步、完全無閃爍**，但仍略微唔跟手（暫時保留，遲啲再優化）。
     - *待查備註（捲動彩色橫線）*：觸控捲動並觸發畫面更新時（任何 app 皆然，但穩定播片不會），時鐘下方 `y ≈ 128–160 px`（約 1 條 DSC slice 高度）會閃現一條彩色噪點橫線。已逐項排除 `FD_MESA_DEBUG=noubwc`（UBWC）、`fix_core_clk_rate=460MHz`、`WLR_RENDERER=pixman`（GPU/`freedreno`）、`DSI EoT`（`#35`）；另外實測 `S6E3HA9` **必須保留 `MIPI_DSI_CLOCK_NON_CONTINUOUS`**（移除會黑屏，已於 `#36` 驗證並還原 `#34`）。下一次可由 DPU Command Mode **`TE` / `tear_check`（`start_pos` / `sync_threshold`）或 `0x44` tear scanline** 方向查起。
   - [x] 啟用 **Adreno 640** GPU 加速（2026-12-25：Kernel `#18+` 內置 `a630_sqe.fw`、`a640_gmu.bin`、`a640_zap.*` 載入 GMU `v2.0.261`；已安裝 Mesa `25.0.7` + `kmscube` 並目視確認彩色 3D 立方體流暢旋轉，**`OpenGL ES 3.2 / vendor: freedreno / renderer: FD640`** 零錯誤！已同時驗證 `mesa-vulkan-drivers` / **`Turnip Adreno 640` Vulkan `1.3.305`**，`vulkaninfo` 通過。）
   - [x] 安裝並實測 **Phosh `0.46.0`** Wayland 手機桌面（2026-12-25：`phoc` + `phosh` + `squeekboard` + `gnome-console` + `Xwayland` + **`firefox-esr 153.9.0esr`** + `alsa-utils`（`libavcodec61`、`libx264`、`libx265`、`mesa-va-drivers`），無裝 `phosh-core` 保留 `systemd-networkd` Wi-Fi，`s10-gui {on|off|enable|disable|status}` 可隨時切換返純 CLI `tty1`；預設開機仍為純 CLI）
5. **電源、電池與散熱**
   - [x] 適配 **`MAX77705`** PMIC（`MD15 PASS2`，`PMICID1=0x15 REV=0x2`）、充電器（`0x66`/`0x69`）與電量計（`0x36`），對齊 `SM-G9730` `3400 mAh` / `13.09 Wh` / `4.35 V`（套用 [0003-beyond1qlte-max77705-power.patch](../patches/0003-beyond1qlte-max77705-power.patch)）
   - [x] 啟用 **`PM8150L` `spmi-adc5` `bat_therm`（`0x52` / `ADC5_GPIO1_100K_PU`）** 讀取真實電池溫度並寫回電量計（實測 `26.9 °C`，`thermal_zone24: max77705-battery`）
   - [x] 實測 **`charge_control_end_threshold` 充電上限生效**（`99% >= 80%` 即時切至 `cnfg_00=0x04` 保留 `BUCK` 供電、停止充電 `charge_enabled=0`，`chg_status=Not charging`）
   - [x] 驗證 **`TSENS` + `PM8150` / `PM8150L` 溫度監測**（共 27 個 `thermal_zone`：`cpu0..7`、`gpu`、`wlan`、`mem`、`modem`、`pm8150`、`pm8150l`、`max77705-battery`）及 `cpufreq` 降頻散熱裝置（`cooling_device0..2`）
   - [x] 建立並啟用 `s10-charge-limit.service` 開機自動套用充電上限（`75%–80%`，已於 `#16` 重啟實測自動生效）
   - [x] （選配）修復 `qcom-cpufreq-hw` `Failed to find icc paths` deferred probe（2026-12-25：Kernel `#25` 將 `CONFIG_INTERCONNECT_QCOM_OSM_L3` 改為 `=y` 內建並同步入 [build-milestone1.sh](../scripts/build-milestone1.sh)，開機零 warning，`policy0/4/7` `schedutil` 立即生效；並移除舊 `icc-osm-l3.ko`）
6. **進階外設（選配）**
   - [x] **USB-C DisplayPort Alt Mode + USB 3.2/2.1 雙角色 Host ✅**（2026-12-31 Kernel `#40`/`#41` + [0009-beyond1qlte-max77705-usbc-dp.patch](../patches/0009-beyond1qlte-max77705-usbc-dp.patch)：新增 `MAX77705` 輪詢 Type-C / PD / VDM / DP Alt Mode 及 OTG VBUS 驅動（`drivers/usb/typec/max77705_usbc.c`），接駁 `gpio-sbu-mux`（TLMM `66`/`67`）、`usb_1_qmpphy`、`usb_1_dwc3`（`dr_mode = "otg"`）、`mdss_dp` 及 `muic_usb` 防護。透過 `phy_set_bus_width()` / `phy_get_bus_width()` 自動切換 **2-lane（Pin D Hub）/ 4-lane（Pin C/E 直插線）**；實測 `HBR2 5.4 Gbps × 2` Link Training 成功、讀取完整 `256-byte` EDID（`28E850`，支援最高 `4096×2160`），同時枚舉 **USB 3.2（`5000 Mbps`）+ USB 2.1（`480 Mbps`）Hub**。Kernel `#41` 進一步補上 `msm_dp` 切換模式 **D3/D0** 電源循環、熱插拔 `drm_edid_connector_update()` 同步及 `dp_debug.c` NULL-deref 崩潰修正。）
   - [x] **音頻 — 雙喇叭 (`CS35L41`) ✅**（2026-12-25 Kernel `#32` + [0006-beyond1qlte-audio.patch](../patches/0006-beyond1qlte-audio.patch)：已提取 `adsp.*` 至 `/lib/firmware/qcom/sm8150/`、`cs35l40-{bot,rcv}-dsp1-spk-prot.*` 至 `/lib/firmware/cirrus/`；啟用 `remoteproc_adsp`（`running`）、`qcom_pd_mapper`（自動服務 `msm/adsp/audio_pd`）、`APR v2`（`q6core`/`q6afe`/`q6asm`/`q6adm`）、`i2c1` 雙 `CS35L41`（`0x40` Right / `0x41` Left，`1000 nH`/`15 uF`/`4100 mA`）及 **`SECONDARY_TDM_RX_0` (`0x9010`, `gpio126..129`, `sec_mi2s`, `SEC_TDM_IBIT` 6.144 MHz, `DSP_A`, `NB_NF`, `sync-src=1`, `data-delay=1`)**。已建立 ALSA UCM2 profile（`/usr/share/alsa/ucm2/Qualcomm/sdm845/beyond1qlte/`）、`/etc/wireplumber/wireplumber.conf.d/50-s10-audio.conf`（`S16LE`、`48000 Hz`、`soft-mixer`、`suspend-timeout=0`）及開機服務 `s10-audio-init.service`；實測 `speaker-test -D pipewire` 同 **Phosh Firefox ESR YouTube 播片雙喇叭全部成功出聲**！）
     - [x] **音頻 — 3.5mm 有線耳機 (`WCD9341`) + 熱插拔修復 ✅**（2026-12-26：`SLIMbus` + `WCD9341` `tavil` 自動偵測插拔與實測阻抗 **`HPH_L = 36 Ω / HPH_R = 34 Ω`、`stereo plug type detected`**！修復三個 Linux `v6.18` `wcd934x.c` 問題（已存入 [0006-beyond1qlte-audio.patch](../patches/0006-beyond1qlte-audio.patch)）：① 補上 `wcd_dt_parse_micbias_info(&wcd->common)`（消除 `Unsupported micbias voltage (0 mV)`）；② `wcd934x_init_dmic()` 改傳 `comp->dev->parent` 予 `wcd_dt_parse_mbhc_data()`（消除 `missing qcom,mbhc-buttons-vthreshold-microvolt`）；③ 為 `wcd934x_mbhc_request_micbias()` 加入獨立 `mbhc_mclk_lock` + `mbhc_mclk_users` 引用計數（消除 `ln_bb_clk2 already disabled / unprepared` 同熱插拔 **`MBHC Over Current` OCP 電流聲振盪死循環**）！實測 `s10-audio-init` + UCM2 `HiFi.conf` 零錯誤、熱插拔 **0 WARN / 0 OCP / 0 電流聲**，PipeWire 自動切換 `Built-in Audio Headphones` ↔ `Stereo Speakers`！）
     - [x] **音頻 — 內置麥克風 (`DMIC0` / `DMIC2`) ✅**（2026-12-26：實測 `DMIC0` / `DMIC2` 可錄得真實環境音（`48 kHz mono`，`47,769` samples / 1s，`avg=10, max=93`）；已加入 `s10-audio-init` 與 UCM2 `HiFi.conf` `SectionDevice."Mic"`（`MultiMedia3` / `hw:0,2`），PipeWire 原生顯示內置麥克風！*待試：用戶實聽錄音音質，以及 3.5mm 耳機麥克風 `AMIC2`（`micbias2 = 2.7 V` 已修復）*。）
     - [x] **後置閃光燈／電筒 (`S2MPB02` `led-controller@59` on `i2c-gpio`) ✅**（2026-12-26：確認 SM-G9730 原廠使用 Samsung **`s2mpb02@59`**（`i2c-gpio` TLMM `169/170`、`gpio171` 閃光／`gpio174` 電筒），而非 Qualcomm `pm8150l_flash`！已從原廠 `stock-boot.img` 反組譯 `s2mpb02_led_en()` 並於實機 I2C 驗證暫存器：`0x12 FLED_CTRL1`（`[7:6]`：`0x00` 關 / `0xC0` 電筒）、`0x14 FLED_CUR1`（`[3:0]` 電流 `0..15`，預設上限 `9`）、`0x15 FLED_TIME1`（`[3:0]` 超時 `0x0F`），純 I2C 控制無需額外拉高 `gpio174`。已新增原生驅動 **`leds-s2mpb02.ko`**（[0008-beyond1qlte-s2mpb02-led.patch](../patches/0008-beyond1qlte-s2mpb02-led.patch)）並移除舊 `pm8150l_flash` / `qcom-flash` 模組；`/sys/class/leds/white:torch`（`max_brightness=9`、`root:feedbackd`）開機自動載入，實測 sysfs 亮滅與 **Phosh 頂欄快捷設定電筒掣** 均正常運作！）

### 驗收標準（Exit Criteria）
- [x] 可脫離 USB 線獨立操作，觸控、Wi-Fi、電量顯示與 GPU 加速 Wayland 桌面（Phosh `0.46.0`）穩定可用（2026-12-25 Kernel `#24` 實測通過）。

---

## Milestone 5：整理倉庫與後續維護

- [x] 將 `sm8150-samsung-beyond1qlte.dts`、kernel `defconfig`（[configs/beyond1qlte_defconfig](../configs/beyond1qlte_defconfig)）/ patches（`0001`–`0009`）、U-Boot config/env、打包腳本（`mkbootimg` + `thor` 流程）整理成獨立 Git 倉庫（[`.gitignore`](../.gitignore) 嚴格排除 `firmware/`、`build/`、原始 binary dump 與個人 SSH key）。
- [x] 記錄每次里程碑嘅驗證日誌、已知問題與 firmware SHA-256 來源清單（見 [FIRMWARE.md](../FIRMWARE.md) 及 [README.md](../README.md)）。
- [ ] （選配）整理成標準 `pmaports` 裝置包或向 [postmarketOS](https://wiki.postmarketos.org/) / U-Boot / Linux 上游提交參考。

### 待試與暫緩項目清單（記錄備查）

- [ ] **內置麥克風實聽測試**（`DMIC0` / `DMIC2` 已有正常原始錄音波形；待實際錄音播放確認音質）
- [ ] **3.5mm 耳機麥克風測試**（`AMIC2`；`micbias2 = 2.7 V` 已於 [0006](../patches/0006-beyond1qlte-audio.patch) 修復，待實插耳機麥克風驗證）
- [ ] **捲動彩色橫線（暫緩）**：觸控捲動並更新畫面時，`y ≈ 128–160 px` 偶現彩色噪點橫線（穩定播片不會）。已排除 UBWC、`core_clk`、GPU/`pixman`、`DSI EoT`；`S6E3HA9` 必須保留 `MIPI_DSI_CLOCK_NON_CONTINUOUS`。下次可查 DPU Command Mode `TE` / `tear_check` 或 `0x44` tear scanline。
- [ ] **背光滑桿輕微延遲（暫緩）**：Kernel `#34` 已改善且完全無閃爍，拖動仍略微唔跟手。
- [ ] **下次完整重編 `Image` 時會自動納入**：[0004](../patches/0004-beyond1qlte-s6e3ha9-s2dos05.patch) 已啟用 DSI EoT（移除 `MIPI_DSI_MODE_NO_EOT_PACKET`）及 [0008](../patches/0008-beyond1qlte-s2mpb02-led.patch) 的 `CONFIG_LEDS_S2MPB02=m`（目前實機以 out-of-tree `.ko` 運行）。
- [ ] **不可行（不投入）**：前後相機（主線 `sm8150.dtsi` 無 `camss`、4 鏡頭 + OIS + 雙光圈 + 閉源 `cam-res-mgr`）、超聲波指紋、VoLTE。

---

## Debug 手段與預期限制

### 常用 Debug 工具

| 工具 / 方法 | 用途 |
| --- | --- |
| **`simple-framebuffer` (`tty0`)** | 早期 Kernel 同 U-Boot 冇串口時，直接喺手機螢幕印文字 / panic 訊息 |
| **USB Gadget 網卡 / 串口（NCM/ACM/ECM/RNDIS）** | 早期最穩定嘅雙向控制與 log 收集通道 |
| **`ramoops` / `pstore`** | 保存上一次崩潰嘅 Kernel log，重啟後讀返分析 |
| **U-Boot `CONFIG_PANIC_HANG`** | 阻止崩潰即刻重啟，留住畫面影相睇錯 |
| **RDX 畫面退出** | 見到 `TZBSP_ERR_FATAL_NON_SECURE_WDT` 時，長按 **音量減 + 電源 3 秒** |
| **終極救機** | 任何時候可長按進入 Download Mode，用 Ubuntu VM `~/restore-pkg/stock-restore.tar` 還原 |

### Mainline Linux 現實預期表

| 硬件功能 | 預期可行性 | 備註 |
| --- | --- | --- |
| CPU（8 核）、RAM、MicroSD、USB 網路 | 🟢 **高** | 核心基礎，Milestone 1–2 可達 |
| U-Boot 選單 + UEFI 雙系統 | 🟢 **高** | 參考高通 `qcom-phone.config` 同 `starqltechn` |
| 螢幕顯示、觸控（`sec_ts`）、Adreno 640 GPU | 🟡 **中** | 需移植/對齊 DTS 同面板參數；Linux 有 `freedreno` 開源驅動 |
| Wi-Fi / 藍牙 / 充電 / 溫度監測 | 🟡 **中** | 視乎原廠韌體提取與三星客製 PMIC 適配進度 |
| 相機（ISP）、超聲波指紋、通話（VoLTE） | 🔴 **極低 / 無望** | 牽涉大量閉源專有協定，一般唔建議投入 |

---

## 參考資源

- [U-Boot 官方高通手機移植指南](https://docs.u-boot.org/en/latest/board/qualcomm/phones.html)
- [U-Boot 官方高通通用板級文件](https://docs.u-boot.org/en/latest/board/qualcomm/board.html)
- [Linux Mainline `sm8150.dtsi`](https://github.com/torvalds/linux/blob/master/arch/arm64/boot/dts/qcom/sm8150.dtsi)
- [`beyond2q-linux`（同系 Samsung S10+ `SM-G9750` / SM8150 Mainline 6.18 參考倉庫）](https://github.com/firear/beyond2q-linux)
- [postmarketOS Wiki](https://wiki.postmarketos.org/)
- [Samsung Open Source（下載 `SM-G9730` 官方內核源碼）](https://opensource.samsung.com/)

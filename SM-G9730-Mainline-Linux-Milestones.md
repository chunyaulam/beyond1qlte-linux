# Samsung Galaxy S10 (`SM-G9730`) — U-Boot + Mainline Linux Roadmap

> **Goal:** Establish a chain-loaded boot flow on the **`SM-G9730`** (`beyond1qlte` / Qualcomm Snapdragon 855 `SM8150` v2): **Stock BL → U-Boot → MicroSD → Mainline Linux `v6.18` (Debian 13)**, enabling an independent ARM64 Linux device without reflashing via Odin/Thor on every kernel change.
>
> 繁體中文（廣東話）版本：[docs/SM-G9730-Mainline-Linux-Milestones.zh-HK.md](docs/SM-G9730-Mainline-Linux-Milestones.zh-HK.md)

---

## Project Overview

### Hardware & Current Status

| Field | Details |
| --- | --- |
| **Model / Codename** | `SM-G9730` (HK/CH Snapdragon 855) / `beyond1qlte` |
| **SoC / GPU** | Qualcomm `SM8150` v2 (Kryo 485: Cortex-A76 + A55) / Adreno 640 |
| **Stock Firmware Baseline** | Android 12 (One UI 4.1) `G9730ZHU8HXE1` (Bootloader U8) |
| **Bootloader Status** | Unlocked (loads custom `boot.img` / `recovery.img`) |
| **Flashing Constraint** | No Fastboot → initial flashes use **Download Mode + `thor`** |
| **Expansion Advantage** | **MicroSD slot** (hosts Linux kernel, DTB, initramfs, and rootfs) |
| **Live OS** | **Debian 13 (`trixie`) ARM64** + **Phosh `0.46.0`** (opt-in via `s10-gui`) |

### Boot Chain

```text
[1] Samsung / Qualcomm Stock Bootloader (PBL → XBL → ABL)
       ↓  (Unmodified; unlocked BL boots custom boot.img)
[2] U-Boot Secondary Bootloader (af98660d, qcom_defconfig + beyond1qlte.config)
       ↓  (Packed as Android boot.img; 1440×3040 simplefb menu + extlinux)
[3] MicroSD Card (FAT32 BOOT partition + ext4 rootfs partition)
       ↓  (Reads /extlinux/extlinux.conf; update kernel/DTB by replacing files in /boot)
[4] Mainline Linux v6.18 + systemd + Docker / Phosh
```

---

## Safety Rules & Recovery

- **Never touch the `BL` partition:** Only flash `BOOT` (or `RECOVERY`). As long as `BL` is intact, the device can always recover via Download Mode.
- **Keep stock restore package intact:** Retain `~/restore-pkg/stock-restore.tar` on the Ubuntu VM (`user@192.168.65.3`) and `sudo thor`.
- **Internal UFS (`/dev/sda*`):** Strictly read-only (`mount -o ro`), unmount immediately after extracting firmware.
- **No blind guessing:** On early boot failures or watchdog resets (`TZBSP_ERR_FATAL_NON_SECURE_WDT`, exit RDX with **Vol Down + Power for 3s**), preserve DRAM and inspect `pstore`/`ramoops` logs before changing code.
- **Phosh shutdown rule:** Always run `s10-gui off` before `reboot`, and keep verified `.bak` copies of `/boot/Image` and `/boot/sm8150-samsung-beyond1qlte.dtb`.
- **Never commit proprietary vendor firmware:** See [FIRMWARE.md](FIRMWARE.md) and [`.gitignore`](.gitignore).

---

## Milestone 0: Prerequisites & Hardware Recon

- [x] Rooted stock Android with Magisk `v31.1` (Recovery Mode) via `thor`.
- [x] Dumped live hardware metadata to `recon/`:
  - [x] Stock Device Tree: `/sys/firmware/fdt` → `recon/fdt.dts`
  - [x] Memory/MMIO: `recon/iomem.txt`, `recon/meminfo.txt`
  - [x] Boot cmdline & logs: `recon/cmdline.txt`, `recon/dmesg.txt`
  - [x] GPT partition table: `recon/partitions.txt`
- [x] Unpacked stock `boot.img` header (`recon/boot-header.txt`): header v1 (`1648` bytes), `kernel_addr=0x00008000`, `tags_addr=0x01e00000`, `pagesize=4096`, `UNCOMPRESSED_IMG`.
- [x] Documented key peripherals and `reserved-memory` map in [recon/hardware-summary.md](recon/hardware-summary.md) (`cont_splash_region` `0x9c400000`, `ramoops` `0xc1300000`, panel `S6E3HA9_AMB611WE01_WQHD`, touch `S6SY761` `0x48`, Wi-Fi/BT `BCM4375`, PMICs `MAX77705` / `S2DOS05` / `S2MPB02`, `sdhci@8804000`).
- [ ] *(Optional)* Download Samsung Open Source `G9730ZHU8HXE1` kernel tarball for reference.

---

## Milestone 1: Minimal Mainline Linux Boot (USB SSH + Diagnostics)

- [x] Built cross-compilation environment using Apple Container (`s10-linux-dev:latest`, volume `s10-linux-src:/src`).
- [x] Cloned mainline Linux `v6.18` and created board DTS [dts/sm8150-samsung-beyond1qlte.dts](dts/sm8150-samsung-beyond1qlte.dts) with matching `memory`, `reserved-memory`, and DWC3 USB peripheral gadget (NCM + ACM).
- [x] Built minimal kernel + DTB with [patches/0001-beyond1qlte-sm8150-bringup.patch](patches/0001-beyond1qlte-sm8150-bringup.patch).
- [x] Built minimal BusyBox + Dropbear SSH + telnetd + `ttyGS0` initramfs (`172.16.42.1/24` + DHCP).
- [x] Fixed `initramfs/muic_usb.c` `_FORTIFY_SOURCE` `realpath()` overflow and verified live boot (`0.87s` init, `0` Oops/SError/panic). Log saved at `recon/mainline-first-boot-dmesg.txt`.
- [x] Exit criteria verified: USB SSH (`root@172.16.42.1`) and native `1440×3040@60` console text (brought up with `S6E3HA9` in Milestone 4).

---

## Milestone 2: MicroSD Storage & Debian 13 RootFS

- [x] Enabled `&sdhc_2` (`sdhci@8804000`, `UHS-I SDR104`, 64-bit ADMA, CD GPIO 96) and verified 32 MiB random SHA-256 read/write integrity.
- [x] Enabled built-in kernel options for Docker, ZRAM (`lz4`), WireGuard, FUSE, `PREEMPT_LAZY`, `POWER_RESET_QCOM_PON`, `ARM_QCOM_CPUFREQ_HW`, `SOFTLOCKUP`, and `HUNG_TASK`.
- [x] Partitioned 128 GB MicroSD (GPT): `p1` EFI (209.7 MB), `p2` FAT32 `BOOT` (999 MB), `p3` ext4 `rootfs` (117 GiB usable, Debian 13 `trixie` ARM64).
- [x] Upgraded `initramfs/init` to mount `LABEL=rootfs` and `switch_root` to `systemd` (falls back to rescue BusyBox SSH if missing).
- [x] Verified clean boot: `0` failed units, `7271 MiB` RAM + `2047 MiB` `zram0` (`lz4`), `openssh-server`, `systemd-networkd`, `RuntimeWatchdogSec=15s`, and Docker `26.1.5` (`hello-world` ARM64 passed).
- [ ] *(Optional)* Verify read-only internal UFS partition table probing from Debian.

---

## Milestone 3: U-Boot Secondary Bootloader

- [x] Built U-Boot (`af98660d`) with [dts/u-boot-beyond1qlte.dts](dts/u-boot-beyond1qlte.dts), [configs/beyond1qlte.config](configs/beyond1qlte.config), and [configs/beyond1qlte.env](configs/beyond1qlte.env) via [scripts/build-uboot.sh](scripts/build-uboot.sh).
- [x] Fixed garbled/overlapping menu text by setting `simple-framebuffer` to true ABL resolution **`1440×3040`**, `stride = <(1440 * 4)>`, and `CONFIG_VIDEO_FONT_16X32=y` (with `extlinux.conf` `PROMPT 0`, `TIMEOUT 10`).
- [x] Isolated all 154 Samsung DTBO fixup symbols under `/dtbo_stubs/` using [scripts/gen_dtbo_stubs.py](scripts/gen_dtbo_stubs.py) (`0 missing, 0 colliding`).
- [x] Verified chain-load: `ABL → U-Boot → MicroSD mmc 0:2 (/extlinux/extlinux.conf) → Mainline Linux 6.18 → Debian 13` (`s10.bootloader=uboot` in `/proc/cmdline`, 2 MiB aligned `Image`, no more `thor` flashing for kernel/DTB updates).

---

## Milestone 4: Core Peripherals

1. **Physical Keys** — Verified (`evtest`)
   - [x] `event0` `KEY_POWER` (`116`), `event1` `KEY_VOLUMEDOWN` (`114`), `event2` `KEY_VOLUMEUP` (`115`), `KEY_FN` Bixby (`464`).
2. **Touchscreen (`S6SY761`)** — Verified
   - [x] `i2c17` (`0xc80000` / `0x48`, `400 kHz`, IRQ `tlmm` GPIO 87, `s2dos05-ldo2/3`). Fixed `y771` flag mask (`0x3f → 0x1f`) in [patches/0005-beyond1qlte-touch-bt.patch](patches/0005-beyond1qlte-touch-bt.patch); `170/170` press/release tracking IDs paired cleanly in Phosh.
3. **Wi-Fi & Bluetooth (`BCM4375B1`)** — Verified
   - [x] Wi-Fi `wlp1s0`: `pcie0` (`max-link-speed = <1>`, `perst` GPIO 35, `wlan_en` GPIO 65) + [patches/0002-beyond1qlte-bcm4375-pcie.patch](patches/0002-beyond1qlte-bcm4375-pcie.patch) (legacy INTx). Verified 5 GHz (`5220 MHz`, `864.7 MBit/s`). Managed by `systemd-networkd` + `wpa_supplicant@wlp1s0` (no `network-manager`).
   - [x] Bluetooth `hci0` @ **`3,000,000 baud`**: Fixed `uart13` (`0xc8c000` / `ttyHS1`) by switching `qcom_geni_serial` to `GENI_SE_FIFO` + `UART_PARAM_RFR_OPEN` ([patches/0007-beyond1qlte-geni-uart-fifo.patch](patches/0007-beyond1qlte-geni-uart-fifo.patch)), `max-speed = <3000000>` (`96 MHz` clock), `BCM.hcd` load dropped from `24s → 2.66–3.7s`. Enabled `CONFIG_INPUT_UINPUT=y`, `CONFIG_BT_RFCOMM=m`, `CONFIG_BT_RFCOMM_TTY=y`. Auto-started via `s10-bt-init.service` (sets `iw dev wlp1s0 set power_save off` to prevent audio glitches). Verified bonded `SteelSeries Arctis Nova 5` A2DP YouTube playback & AVRCP play/pause buttons. Installed `gnome-control-center 1:48.4` (`--no-install-recommends`).
4. **Display (`S6E3HA9`), Backlight, GPU (`Adreno 640`) & Phosh** — Verified
   - [x] Native `1440×3040@60` via `S6E3HA9` (`AMB611WE01`) + `S2DOS05` PMIC (`i2c-gpio` `153/154`) + `MSM DPU 5.0` dual DSC 1.1 ([patches/0004-beyond1qlte-s6e3ha9-s2dos05.patch](patches/0004-beyond1qlte-s6e3ha9-s2dos05.patch)).
   - [x] Screen blank/wake (`206 mA` OLED off), `s10-powerkey-screen.service` short-press toggle, `consoleblank=30`.
   - [x] Flicker-free backlight using `0xB1` (AID) + `0xF7 0x03` + `dsi_host.c` `CMD_MDP` idle wait (fixes `HS_FIFO_UNDERFLOW` `0x88881010`). Kernel `#34` improved drag responsiveness (`0 ms` idle fire, `16 ms` coalescing, `30–60 µs` poll) with zero flicker.
   - [x] `Adreno 640` GPU (`GMU v2.0.261`, Mesa `25.0.7`, `OpenGL ES 3.2 / freedreno FD640`, `kmscube` verified, plus `mesa-vulkan-drivers` / `Turnip Adreno 640` Vulkan `1.3.305` verified via `vulkaninfo`).
   - [x] Phosh `0.46.0` + `phoc` + `squeekboard` + `gnome-console` + `Xwayland` + `firefox-esr` (toggle via `s10-gui {on|off|enable|disable|status}`; default boot stays pure CLI).
5. **Power, Battery & Thermal** — Verified
   - [x] `MAX77705` PMIC, charger, and fuel gauge calibrated for `SM-G9730` (`3400 mAh`, `13.09 Wh`, `4.35 V`) via [patches/0003-beyond1qlte-max77705-power.patch](patches/0003-beyond1qlte-max77705-power.patch).
   - [x] `PM8150L` `spmi-adc5` `bat_therm` (`26.9 °C`) + 27 thermal zones + `cpufreq` cooling devices.
   - [x] Auto charge limit (`s10-charge-limit.service`, `75%–80%`, `charge_control_end_threshold` verified).
   - [x] Built-in `CONFIG_INTERCONNECT_QCOM_OSM_L3=y` (eliminated `qcom-cpufreq-hw` deferred probe warning).
6. **Audio & Torch**
   - [x] **Dual Speakers (`CS35L41`)** — Verified ([patches/0006-beyond1qlte-audio.patch](patches/0006-beyond1qlte-audio.patch)): `remoteproc_adsp` + `qcom_pd_mapper` + `APR v2` + dual `CS35L41` (`0x40` R / `0x41` L) on `SECONDARY_TDM_RX_0` (`0x9010`, `gpio126..129`), ALSA UCM2 `beyond1qlte` profile, WirePlumber `50-s10-audio.conf`, `s10-audio-init.service`. Verified with `speaker-test` & Firefox ESR YouTube.
   - [x] **3.5mm Wired Headphones (`WCD9341`)** — Verified: Fixed 3 upstream Linux `v6.18` bugs in `sound/soc/codecs/wcd934x.c` ([patches/0006-beyond1qlte-audio.patch](patches/0006-beyond1qlte-audio.patch)): added `wcd_dt_parse_micbias_info()`, passed `comp->dev->parent` to `wcd_dt_parse_mbhc_data()`, and added `mbhc_mclk_lock` + `mbhc_mclk_users` refcount (eliminated `ln_bb_clk2` warnings and hotplug `MBHC Over Current` OCP buzzing loop). Measured `HPH_L = 36 Ω / HPH_R = 34 Ω`, clean L/R separation, automatic PipeWire switching.
   - [x] **Internal Microphone (`DMIC0` / `DMIC2`)** — Raw capture verified (`48 kHz mono`, `47,769` samples/s, `avg=10, max=93`), exposed in PipeWire via UCM2 `SectionDevice."Mic"` (`hw:0,2`). *(User listening test pending — see below.)*
   - [x] **Rear Torch / Flashlight (`S2MPB02` @ `0x59`)** — Verified: Stock hardware uses Samsung `s2mpb02@59` over `i2c-gpio` (`TLMM 169/170`, `gpio171` flash / `gpio174` torch), **not** `pm8150l_flash`. Disassembled stock `s2mpb02_led_en()` to confirm `0x12` (`[7:6]` mode: `0x00` off / `0xC0` torch), `0x14` (`[3:0]` current `0..15`), `0x15` (`[3:0]` timeout `0x0F`). Added native driver `leds-s2mpb02.ko` ([patches/0008-beyond1qlte-s2mpb02-led.patch](patches/0008-beyond1qlte-s2mpb02-led.patch)); `/sys/class/leds/white:torch` (`max_brightness=9`, `root:feedbackd`) auto-loads at boot and works from both sysfs and **Phosh Quick Settings**.
7. **USB-C DisplayPort Alt Mode & USB 3.2/2.1 Dual-Role Host** — Verified (`#40`/`#41`)
   - [x] `MAX77705` polled Type-C / PD / VDM / DP Alt Mode & OTG VBUS driver (`drivers/usb/typec/max77705_usbc.c`), `gpio-sbu-mux` (TLMM `66`/`67`), `usb_1_qmpphy`, `usb_1_dwc3` (`dr_mode = "otg"`), `mdss_dp`, and `muic_usb` guard ([patches/0009-beyond1qlte-max77705-usbc-dp.patch](patches/0009-beyond1qlte-max77705-usbc-dp.patch)).
   - [x] Automatic 2-lane (Pin D Hub) / 4-lane (Pin C/E direct cable) DP lane switching via `phy_set_bus_width()` / `phy_get_bus_width()`. Verified `HBR2 5.4 Gbps × 2` link training, 256-byte EDID (`28E850`, modes up to `4096×2160`), simultaneous USB 3.2 (`5000 Mbps`) + USB 2.1 (`480 Mbps`) Hub enumeration, and `#41` `msm_dp` D3/D0 sink power cycling, hotplug EDID sync, and `dp_debug` NULL-deref fix.

---

## Milestone 5: Repository Organization & Maintenance

- [x] Organized DTS, kernel `defconfig` ([configs/beyond1qlte_defconfig](configs/beyond1qlte_defconfig)), patches (`0001`–`0009`), U-Boot config/env, and build scripts into a standalone Git repo.
- [x] Excluded proprietary firmware, build outputs, raw dumps, and personal SSH keys via [`.gitignore`](.gitignore).
- [x] Recorded firmware SHA-256 checksums and extraction sources in [FIRMWARE.md](FIRMWARE.md) and overview in [README.md](README.md).
- [x] Provided English documentation at repo root and archived Traditional Chinese roadmap in [docs/SM-G9730-Mainline-Linux-Milestones.zh-HK.md](docs/SM-G9730-Mainline-Linux-Milestones.zh-HK.md).
- [ ] *(Optional)* Package as a `pmaports` device port for postmarketOS / upstream reference.

### Pending Tests & Deferred Items

- [ ] **Internal mic listening test:** `DMIC0` / `DMIC2` captures live waveform data; pending user recording/playback quality check.
- [ ] **3.5mm headset mic test:** `AMIC2` (`micbias2 = 2.7 V` fixed in [patches/0006-beyond1qlte-audio.patch](patches/0006-beyond1qlte-audio.patch)); pending physical headset-mic test.
- [ ] **Scrolling colored horizontal stripe (deferred):** Full-width noise stripe at `y ≈ 128–160 px` during touch-scrolling updates (never during steady video). Ruled out UBWC, `core_clk`, GPU/`pixman`, and `DSI EoT`; `MIPI_DSI_CLOCK_NON_CONTINUOUS` is required. Next angle: DPU Command Mode `TE` / `tear_check` or `0x44` tear scanline.
- [ ] **Backlight slider slight lag (deferred):** Improved in Kernel `#34` with zero flicker, still slightly behind rapid finger drags.
- [ ] **Next full `Image` build will include:** DSI EoT re-enabled in [patches/0004-beyond1qlte-s6e3ha9-s2dos05.patch](patches/0004-beyond1qlte-s6e3ha9-s2dos05.patch) (`MIPI_DSI_MODE_NO_EOT_PACKET` removed) and `CONFIG_LEDS_S2MPB02=m` from [patches/0008-beyond1qlte-s2mpb02-led.patch](patches/0008-beyond1qlte-s2mpb02-led.patch) (currently deployed as out-of-tree `.ko`).
- [ ] **Warm reboot occasional hang:** May freeze in ABL/U-Boot before Linux; hold **Vol Down + Power ~7s** to hard reset.
- [ ] **Not feasible:** Cameras (no `camss` in mainline `sm8150.dtsi`, 4 sensors + OIS + dual aperture + closed `cam-res-mgr`), ultrasonic fingerprint, VoLTE.

---

## References

- [U-Boot Qualcomm Phones Guide](https://docs.u-boot.org/en/latest/board/qualcomm/phones.html)
- [U-Boot Qualcomm Board Guide](https://docs.u-boot.org/en/latest/board/qualcomm/board.html)
- [Linux Mainline `sm8150.dtsi`](https://github.com/torvalds/linux/blob/master/arch/arm64/boot/dts/qcom/sm8150.dtsi)
- [`firear/beyond2q-linux`](https://github.com/firear/beyond2q-linux) — Sibling Samsung Galaxy S10+ (`SM-G9750` / `SM8150`) mainline Linux `v6.18` reference
- [postmarketOS Wiki](https://wiki.postmarketos.org/)
- [Samsung Open Source](https://opensource.samsung.com/)

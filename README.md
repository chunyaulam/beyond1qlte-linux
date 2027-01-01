# Samsung Galaxy S10 (`SM-G9730` / `beyond1qlte`) Mainline Linux `v6.18`

Mainline Linux `v6.18` + U-Boot + Debian 13 (`trixie`) + Phosh `0.46` bring-up for the **Snapdragon 855** Samsung Galaxy S10 (`SM-G9730`, Android 12 One UI 4.1 `G9730ZHU8HXE1`, Bootloader U8).

See [SM-G9730-Mainline-Linux-Milestones.md](SM-G9730-Mainline-Linux-Milestones.md) for the full bring-up roadmap & verification log (繁體中文版: [docs/SM-G9730-Mainline-Linux-Milestones.zh-HK.md](docs/SM-G9730-Mainline-Linux-Milestones.zh-HK.md)), and [FIRMWARE.md](FIRMWARE.md) for the proprietary firmware SHA-256 manifest (binaries are excluded via `.gitignore`).

## Repository Layout

| Path | Description |
| --- | --- |
| `docs/` | Translated documentation (Traditional Chinese roadmap) |
| `dts/sm8150-samsung-beyond1qlte.dts` | Mainline Linux `v6.18` device tree for `beyond1qlte` |
| `dts/u-boot-beyond1qlte.dts` | U-Boot device tree (`1440×3040` `simplefb`, `sdhc_2`, keys) |
| `configs/` | U-Boot `beyond1qlte.config` & `beyond1qlte.env` |
| `patches/` | Kernel patch series (`0001`–`0009`) |
| `scripts/` | Build scripts (`build-milestone1.sh`, `build-uboot.sh`, `build-debian-rootfs.sh`, `gen_dtbo_stubs.py`, `mkbootimg_v1.py`) |
| `initramfs/` | Rescue/USB gadget initramfs (`init`, `muic_usb.c`, `udhcpd.conf`) |
| `recon/` | Hardware reconnaissance notes & stock text logs (raw images/DTBs excluded) |
| `Dockerfile`, `dev-shell.sh` | Apple Container (`s10-linux-dev`) cross-build environment |

## Kernel Patch Series

1. `0001-beyond1qlte-sm8150-bringup.patch` — SM8150 early bring-up fixes
2. `0002-beyond1qlte-bcm4375-pcie.patch` — `BCM4375` PCIe legacy INTx support
3. `0003-beyond1qlte-max77705-power.patch` — `MAX77705` PMIC, charger (80% limit), fuel gauge & `bat_therm`
4. `0004-beyond1qlte-s6e3ha9-s2dos05.patch` — `S6E3HA9` AMOLED panel, `S2DOS05` PMIC, flicker-free `0xB1` AID backlight & `dsi_host.c` idle wait
5. `0005-beyond1qlte-touch-bt.patch` — `S6SY761` touch (`y771` flag mask fix) & BT tweaks
6. `0006-beyond1qlte-audio.patch` — `qcom-ngd-ctrl`, `sdm845` sound card, & `wcd934x` 3.5mm hotplug/OCP/micbias fixes
7. `0007-beyond1qlte-geni-uart-fifo.patch` — `uart13` (`0xc8c000`) `GENI_SE_FIFO` + `UART_PARAM_RFR_OPEN` fix for `BCM4375B1` BT @ `3 Mbaud`
8. `0008-beyond1qlte-s2mpb02-led.patch` — `leds-s2mpb02` torch LED driver for Samsung `s2mpb02@59` camera sub-PMIC
9. `0009-beyond1qlte-max77705-usbc-dp.patch` — `MAX77705` USB-C PD / DP Alt Mode & dual-role host driver, automatic 2-lane/4-lane QMP combo PHY lane switching, `msm_dp` D3/D0 sink power cycling, hotplug EDID sync & `dp_debug` NULL-deref fix

## Known Issues & Pending Tests

- **Pending test:** User listening check on internal mic (`DMIC0`/`DMIC2`) and 3.5mm headset mic (`AMIC2` with `micbias2 = 2.7 V` fix).
- **Pending trial (24/7 power & thermal stability):** Currently validating a hybrid protection stack on-device (`s10-power-guard` 3-tier dynamic CPU/GPU scaling `1.79/2.32/2.53 GHz` → `1.63/1.92/2.02 GHz` → `1.38/1.50/1.61 GHz` with 2s temp/load/voltage monitoring and 30s burst window, `cpu*-thermal` passive trips tightened to `76°C/84°C` and `gpu-top-thermal` to `75°C`, `s10-charge-limit` / `s10-charge-thermal` 2.0A USB BYPASS / 1.5A charge, plus optional Docker `700%` CPU / `6G` RAM slice) to prevent PMIC/SoC hard resets under sustained heavy load. Once proven stable, integrate the hardware floor into `dts/sm8150-samsung-beyond1qlte.dts` (passive trip points + `pm8150`/`pm8150l` CPU cooling-maps) and `0003-beyond1qlte-max77705-power.patch` defaults, and package `s10-power-guard`, `s10-charge-limit`, `s10-charge-thermal`, and `s10-powerkey-screen` into `scripts/build-debian-rootfs.sh` alongside the updated `configs/beyond1qlte_defconfig`.
- **Deferred:** Colored horizontal noise stripe (`y ≈ 128–160 px`) during touch-scrolling updates (ruled out UBWC, `core_clk`, GPU/`pixman`, `DSI EoT`; `MIPI_DSI_CLOCK_NON_CONTINUOUS` is required). Next angle: DPU Command Mode `TE` / `tear_check` or `0x44` tear scanline.
- **Deferred:** Backlight slider slight drag lag (improved in `#34`, zero flicker).
- **Pending next full `Image` build:** `0004` already removes `MIPI_DSI_MODE_NO_EOT_PACKET` (enabling DSI EoT to match stock `dtbo-8.dts`), and `0008` adds `CONFIG_LEDS_S2MPB02=m` (currently deployed as out-of-tree `.ko`).
- **Occasional warm reboot hang:** May freeze in ABL/U-Boot before Linux; hold **Vol Down + Power ~7s** to hard reset.
- **Not feasible:** Rear/front cameras (`sm8150.dtsi` has no `camss` node, OIS + dual aperture + closed `cam-res-mgr`), ultrasonic fingerprint, VoLTE.

## References & Sources

### Reference Projects & Upstream Docs

- [`firear/beyond2q-linux`](https://github.com/firear/beyond2q-linux) — Sibling Samsung Galaxy S10+ (`SM-G9750` / `SM8150`) mainline Linux `v6.18` bring-up reference
- [Linux Mainline `sm8150.dtsi`](https://github.com/torvalds/linux/blob/master/arch/arm64/boot/dts/qcom/sm8150.dtsi) — Upstream Linux `v6.18` Qualcomm `SM8150` base device tree
- [U-Boot Qualcomm Phones Guide](https://docs.u-boot.org/en/latest/board/qualcomm/phones.html) & [Qualcomm Board Guide](https://docs.u-boot.org/en/latest/board/qualcomm/board.html) — U-Boot (`af98660d`) secondary bootloader & `simple-framebuffer` setup
- [postmarketOS Wiki](https://wiki.postmarketos.org/) — Mainline mobile Linux conventions and Phosh integration notes
- [Samsung Open Source](https://opensource.samsung.com/) — Stock `SM-G9730` (`G9730ZHU8HXE1`) kernel source reference

### Tools, OS & Firmware Sources

- **OS & Desktop:** [Debian 13 (`trixie`) ARM64](http://deb.debian.org/debian) (`debootstrap`), Phosh `0.46.0`
- **Initramfs & Flashing:** [Dropbear SSH](https://github.com/mkj/dropbear) (built by `scripts/build-milestone1.sh`), BusyBox, `thor` (Download Mode flasher), Magisk `v31.1` (Milestone 0 root recon)
- **Proprietary Firmware & Stock Data:** Not included in this repository. Extracted read-only from the device's own stock `SM-G9730` (`G9730ZHU8HXE1`) partitions (`vendor` `/dev/sda26`, `modem` `/dev/sda10`, and stock `boot.img` / `/sys/firmware/fdt`). See [FIRMWARE.md](FIRMWARE.md) for the exact file list and SHA-256 checksums.

## License & Disclaimer

See [LICENSE](LICENSE) for full details:

- **`patches/`:** `GPL-2.0-only` (matching the Linux kernel SPDX license of each file)
- **`dts/`:** `BSD-3-Clause` (matching upstream Qualcomm Device Tree conventions)
- **`scripts/`, `initramfs/`, `configs/`, `Dockerfile`, docs:** `MIT`

This project is provided **AS IS**, with no warranty. Flashing custom bootloaders or kernels carries risk of data loss or bricking. No proprietary vendor firmware binaries are distributed here. `Samsung`, `Galaxy S10`, `Qualcomm`, `Snapdragon`, and `Broadcom` are trademarks of their respective owners.

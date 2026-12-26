# SM-G9730 (`beyond1qlte`) Hardware Recon Summary (Milestone 0)

> Source: Live rooted dump from `SM-G9730` (`<REDACTED_SERIAL>`, Android 12 `SP1A.210812.016.G9730ZHU8HXE1`, Bootloader U8 `G9730ZHU8HXE1`) using Magisk `31.1:MAGISK:R` (Recovery Mode).

---

## 1. Platform & Boot Identity

| Field | Value |
| --- | --- |
| **Model / Product / Device** | `SM-G9730` / `beyond1qltezh` / `beyond1q` |
| **DT `model`** | `Samsung BEYOND1Q CHNHK PROJECT Rev17` (`androidboot.revision=17`) |
| **DT `compatible`** | `qcom,sm8150-mtp`, `qcom,sm8150`, `qcom,mtp` |
| **SoC / Platform** | Qualcomm `SM8150` v2 (`SOC_HW_REVISION : 2.2`, `ro.board.platform=msmnile`) |
| **Selected DTB / DTBO** | `androidboot.dtb_idx=0` (v2 SoC), `androidboot.dtbo_idx=8` (Rev17) |
| **Bootloader / Region** | `G9730ZHU8HXE1`, `TGY` (`androidboot.carrierid=TGY`), `verifiedbootstate=orange`, `flash.locked=0` |
| **Boot Device** | `1d84000.ufshc` (UFS, `0x01d84000`) |
| **USB Controller** | `a600000.dwc3` (SSUSB DWC3, `0x0a60c100`) |
| **DRAM Info** | `8G` (`androidboot.dram_info=01,06,03,8G`, `MemTotal: 7640540 kB`) |

---

## 2. Stock `boot.img` Header Parameters (`unpack_bootimg`)

Full dump: [boot-header.txt](file:///Users/dereklam/Documents/Projects/Android%20Linux/recon/boot-header.txt)

| Parameter | Value |
| --- | --- |
| `header version` / `header size` | `1` / `1648` |
| `page size` | `4096` |
| `kernel_size` / `kernel load address` | `48118761` / `0x00008000` |
| `ramdisk size` / `ramdisk load address` | `0` / `0x00000000` |
| `second bootloader size` | `0` |
| `tags load address` | `0x01e00000` |
| `os version` / `os patch level` | `12.0.0` / `2023-02` |
| `product name` | `RILRI20B008` |
| **Kernel binary note** | Starts with Samsung **`UNCOMPRESSED_IMG`** header (`554e434f4d505245535345445f494d47`), with 2 appended DTBs (`v2` at `47120420`, `v1` at `47620643`). |
| **AVB / `vbmeta` note** | Stock `vbmeta.img` uses `SHA256_RSA4096` (`flags=0`) and contains `KERNEL_CMDLINE` descriptors (`root=/dev/dm-0` / `root=PARTUUID=$(ANDROID_SYSTEM_PARTUUID)`) plus `Chain Partition` descriptors for `recovery`, `dtbo`, `product`. For custom `boot.img` in Milestone 1, we include an initramfs and keep AVB verification disabled (`flags=3` or `avbtool` unsigned `flags=2`). |

---

## 3. Memory Map (`fdt.dts` & `/proc/iomem`)

From [fdt.dts](file:///Users/dereklam/Documents/Projects/Android%20Linux/recon/fdt.dts):
```dts
memory {
    ddr_device_type = <0x07>;
    device_type = "memory";
    reg = <0x00 0x80000000 0x00 0x3bb00000   /* 0x080000000 - 0x0bbafffff (~955 MiB) */
           0x01 0x80000000 0x01 0x00000000   /* 0x180000000 - 0x27fffffff (4096 MiB) */
           0x00 0xc0000000 0x00 0xc0000000>; /* 0x0c0000000 - 0x17fffffff (3072 MiB) */
};
```

---

## 4. `reserved-memory` Regions (Critical — Do Not Overlap TZ/Modem/Hypervisor!)

| Region | Base Address | Size | Flags | Compatible |
| --- | --- | --- | --- | --- |
| `kaslrOffset_region@80001000` | `0x080001000` | `0x1000` (4 KiB) | `no-map` | `removed-dma-pool` |
| `hyp_mem` | `0x085700000` | `0x600000` (6.00 MiB) | `no-map` | — |
| `xbl_aop_mem` | `0x085e00000` | `0x140000` (1.25 MiB) | `no-map` | — |
| `smem` | `0x086000000` | `0x200000` (2.00 MiB) | `no-map` | — |
| `removed_regions` | `0x086200000` | `0x5d00000` (93.00 MiB) | `no-map` | — |
| `pil_ipa_fw_region` | `0x08c1e4000` | `0x10000` (64 KiB) | `no-map` | `removed-dma-pool` |
| `pil_ipa_gsi_region` | `0x08c1f4000` | `0xa000` (40 KiB) | `no-map` | `removed-dma-pool` |
| `pil_gpu_region` | `0x08c1fe000` | `0x2000` (8 KiB) | `no-map` | `removed-dma-pool` |
| `pil_wlan_fw_region` | `0x08c200000` | `0x180000` (1.50 MiB) | `no-map` | `removed-dma-pool` |
| `pil_npu_region` | `0x08c380000` | `0x80000` (512 KiB) | `no-map` | `removed-dma-pool` |
| `pil_slpi_region` | `0x08c400000` | `0x1400000` (20.00 MiB) | `no-map` | `removed-dma-pool` |
| `modem_region` | `0x08d800000` | `0xa000000` (160.00 MiB) | `no-map` | `removed-dma-pool` |
| `pil_spss_region` | `0x097800000` | `0x100000` (1.00 MiB) | `no-map` | `removed-dma-pool` |
| `cdsp_regions` | `0x097900000` | `0x1a00000` (26.00 MiB) | `no-map` | `removed-dma-pool` |
| `pil_adsp_region` | `0x099300000` | `0x2700000` (39.00 MiB) | `no-map` | `removed-dma-pool` |
| `camera_region` | `0x09ba00000` | `0x500000` (5.00 MiB) | `no-map` | `removed-dma-pool` |
| `pil_video_region` | `0x09bf00000` | `0x500000` (5.00 MiB) | `no-map` | `removed-dma-pool` |
| **`cont_splash_region`** | **`0x09c400000`** | **`0x2000000` (32.00 MiB)** | — | (label `cont_splash_region`) |
| `disp_rdump_region` | `0x09c400000` | `0x2000000` (32.00 MiB) | — | — |
| `cdsp_sec_regions` | `0x0a4c00000` | `0x1400000` (20.00 MiB) | `no-map` | `removed-dma-pool` |
| `qseecom_region` | `0x0a6000000` | `0x1c00000` (28.00 MiB) | `no-map` | `shared-dma-pool` |
| `tima_region@B0000000` | `0x0b0000000` | `0x200000` (2.00 MiB) | `no-map` | `removed-dma-pool` |
| `rkp_region@B0200000` | `0x0b0200000` | `0x200000` (2.00 MiB) | — | `removed-dma-pool` |
| `uh_heap_region` | `0x0b0400000` | `0x1800000` (24.00 MiB) | — | — |
| `modem_shared_mem_region@B6C00000` | `0x0b3900000` | `0x6000000` (96.00 MiB) | `no-map` | `modem-removed-dma-pool` |
| `ss_plog@A1100000` | `0x0c1100000` | `0x200000` (2.00 MiB) | `no-map` | `ss_plog` |
| **`ramoops@A1300000`** | **`0x0c1300000`** | **`0x100000` (1.00 MiB)** | — | `ramoops` (`record`/`console`/`ftrace`/`pmsg` = `0x40000` each) |
| `sec_debug_region@0` | `0x0c1400000` | `0x800000` (8.00 MiB) | `no-map` | `removed-dma-pool` |
| `sec_debug_autocomment@0` | `0x0c1c00000` | `0x1000` (4 KiB) | `no-map` | `removed-dma-pool` |
| `camera_mem_region` | `0x0c2000000` | `0x14000000` (320.00 MiB) | — | — |
| `qseecom_ta_region` | `0x0ff000000` | `0x1000000` (16.00 MiB) | — | — |
| `sec_debug_rdx_bootdev@0` | `0x100000000` | `0xad00000` (173.00 MiB) | — | — |
| Reusable DMA pools | dynamic | `adsp` 16M, `cdsp` 4M, `user_contig` 16M, `sp` 8M, `secure_display` 160M, `mem_dump` 36M, `linux,cma` 40M | `reusable` | `shared-dma-pool` |

---

## 5. Display / Framebuffer (`simple-framebuffer` Target)

| Field | Value |
| --- | --- |
| **Cont Splash Address / Size** | **`0x9c400000` / `0x2000000` (32 MiB)** |
| **AMOLED Panel** | `ss_dsi_panel_S6E3HA9_AMB611WE01_WQHD` (`lcd_id=0xA10013`) |
| **DRM Connector Modes (`card0-DSI-1`)** | `1440x3040@60`, `1080x2280@60`, `720x1520@60` |
| **Expected `simplefb` format** | `a8r8g8b8` (32 bpp, 4 B/px; confirm bootloader splash resolution — `1440x3040` stride `5760` = 16.7 MiB, or `1080x2280` stride `4320` = 9.4 MiB — both fit inside `0x2000000`) |
| **Display/Touch PMIC** | `s2dos05@60` on `i2c-1` (`soc:i2c@21`, IRQ `tlmm` GPIO `119`) |

---

## 6. Key Peripherals for Milestones 1–4

| Subsystem | Hardware / Bus / Address / GPIOs |
| --- | --- |
| **Touchscreen** | `sec,sec_ts` (`i2c-11` / `0x48`), IRQ `tlmm` GPIO `87` (`0x57`), DVDD `s2dos05-ldo2`, AVDD `s2dos05-ldo3`, FW `tsp_sec/y771_beyond1_phole.bin` |
| **MicroSD (`sdhc_2`)** | `sdhci@8804000` (`qcom,sdhci-msm-v5`), `vdd-supply = pm8150l_l9` (2.95–2.96V), `vdd-io-supply = pm8150l_l6` (1.8–2.96V), `cd-gpios = tlmm GPIO 96` (`0x60`, active-low) |
| **Wi-Fi (PCIe)** | **Broadcom `14e4:4475` (`BCM4375`, subsystem `14e4:4375`)** on `0000:01:00.0` (`pcie@1c00000`, mainline driver `brcmfmac`). *Note: `wcn3990` / `cnss-qca6390` nodes in `fdt.dts` are inherited QCOM MTP boilerplate!* |
| **PMICs & Power** | Qualcomm `pm8150@0`, `pm8150l@4`; Samsung/Maxim **`max77705`** (`i2c-0` / `0x66`, IRQ `pm8150l_gpio11`, charger + fuelgauge + MUIC); Wireless `mfc-charger` (`i2c-9` / `0x3b`); `s2mpb02` (`i2c-2` / `0x59`), `s2mpb03` (`i2c-3` / `0x56`) |
| **Audio Amps** | Dual `cs35l41` (`i2c-6` / `0x40`, `0x41`) |
| **NFC** | `pn547` (`i2c-10` / `0x2b`), `nq-nci` (`i2c-7` / `0x28`) |
| **GPIO Keys** | `vol_up`: `pm8150l_gpio12` (`0x0c`, active-low, `KEY_VOLUMEUP`); `key_wink` (Bixby): `pm8150l_gpio8` (`0x08`, active-low, `0x2bf`) |
| **USB Gadget** | `a600000.dwc3` (SSUSB DWC3, `0x0a60c100`) |

---

## 7. Recon Files Index

- [fdt.dtb](file:///Users/dereklam/Documents/Projects/Android%20Linux/recon/fdt.dtb) (712 KiB, live merged `/sys/firmware/fdt`, magic `d00dfeed`)
- [fdt.dts](file:///Users/dereklam/Documents/Projects/Android%20Linux/recon/fdt.dts) (995 KiB, 33,379 lines, decompiled via `s10-linux-dev:latest` `dtc`)
- [iomem.txt](file:///Users/dereklam/Documents/Projects/Android%20Linux/recon/iomem.txt)
- [meminfo.txt](file:///Users/dereklam/Documents/Projects/Android%20Linux/recon/meminfo.txt)
- [cmdline.txt](file:///Users/dereklam/Documents/Projects/Android%20Linux/recon/cmdline.txt)
- [dmesg.txt](file:///Users/dereklam/Documents/Projects/Android%20Linux/recon/dmesg.txt) (753 KiB)
- [partitions.txt](file:///Users/dereklam/Documents/Projects/Android%20Linux/recon/partitions.txt) (`/dev/block/by-name`, `/proc/partitions`, UFS LUN sysfs, `sgdisk`/`blkid`)
- [hw-sysfs.txt](file:///Users/dereklam/Documents/Projects/Android%20Linux/recon/hw-sysfs.txt) (DRM modes, I2C devices, power supplies)
- [getprop.txt](file:///Users/dereklam/Documents/Projects/Android%20Linux/recon/getprop.txt)
- [boot-header.txt](file:///Users/dereklam/Documents/Projects/Android%20Linux/recon/boot-header.txt)
- `recon/stock-dtbs/` (`kernel-dtb-0/1.dts`, `dtbo-0..8.dts` from stock `boot.img` & `recovery_dtbo`)

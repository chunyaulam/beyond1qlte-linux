# Firmware Manifest (Samsung Galaxy S10 `SM-G9730` / `beyond1qlte`)

> **Important:** Do **NOT** commit proprietary vendor firmware binaries to Git. Extract them locally from your own device's stock partitions (strictly read-only: `mount -o ro`, then immediately `umount`).

- **Device:** Samsung Galaxy S10 (`SM-G9730` / `beyond1qlte`, Snapdragon 855 `SM8150` v2)
- **Stock Baseline:** Android 12 One UI 4.1 (`G9730ZHU8HXE1`, Bootloader U8)
- **Extraction Sources:**
  - `/dev/sda26` (`vendor`, mounted `ro`) → Wi-Fi/BT (`BCM4375`), Speaker DSP (`CS35L41`), GPU (`Adreno 640`)
  - `/dev/sda10` (`modem`, mounted `ro`) → `ADSP` (`adsp.*`, `adspr.jsn`, `adspua.jsn`)
  - Stock `vendor` / `linux-firmware` → `a630_sqe.fw`, `a640_gmu.bin`, `a640_zap.*`

## SHA-256 Checksums (verified on live Debian 13 S10)

### Wi-Fi & Bluetooth (`BCM4375B1`) — `/lib/firmware/brcm/`

| File | SHA-256 |
| --- | --- |
| `brcmfmac4375-pcie.bin` | `1676f46ce56b96f58dc70de08beaab4ab3362ee6dd751465a8d6a0023c3c54ad` |
| `brcmfmac4375-pcie.clm_blob` | `5b6067afae41566fe5eb1ec0acc8c9d4158c9055a347e47d872725d249e0d778` |
| `brcmfmac4375-pcie.txt` | `8ffaa1eecc810a83cde3b2e3f73718f1cb1eaafad866380852e46ae5f01b252f` |
| `BCM.hcd` | `de4cc527614c1192a5cd96343663f5b358a44d4a0c857e57155d6a4ab473aaa9` |

### GPU (`Adreno 640`) — `/lib/firmware/qcom/` & `/lib/firmware/qcom/sm8150/`

| File | SHA-256 |
| --- | --- |
| `a630_sqe.fw` | `a0e1b583f620fabe32729ce367959d1960638663244d7d0cfc21b9a5215a018b` |
| `a640_gmu.bin` | `3ff0c02708bbe78641db887fa62f3a7f9337934d0c2ce0b961ef7c43172591d2` |
| `sm8150/a640_zap.b00` | `c9e39868fb6edcc30fc3574657f10dd1dfe22c9cd79e53de213a69703582091f` |
| `sm8150/a640_zap.b01` | `42b87bf1e96acfa6bf4c380c6049ed00846f466f011819c5ea88748a4051a28f` |
| `sm8150/a640_zap.b02` | `e24a4f483b71ea19715910f01e1abf94280756df731cad05df48fd7714e34198` |
| `sm8150/a640_zap.mdt` | `e4c05b2df37703f378c54838e27bf80b52cf442d026fd28d75a107f87599ba0f` |

### Audio DSP (`ADSP`) — `/lib/firmware/qcom/sm8150/`

| File | SHA-256 |
| --- | --- |
| `adsp.b00` | `d435152e6906d2a98b32a45e61840541e5164a4966b6e7a12f8b02e21d06ba35` |
| `adsp.b01` | `c6bb8172fa15c445d03ead537cd54b32bc133c5e35e04e7088304b3c4e0956e0` |
| `adsp.b02` | `b2c560c5e400ce489e16e64f28c368ba13acd061777cc619656211aa20ec4146` |
| `adsp.b03` | `e0c8337a5981d8f5f38a38c538facd41e4a39ba6f50769b53c731aa9fb5bb3fd` |
| `adsp.b04` | `65ae7d11271ec5b0a75b55c29b3ec5f9c4c5fc8ad49dba4a72fbc921c52dd6df` |
| `adsp.b05` | `d6dfca23748c8a33201554f39636a5422d41163c4b02184a9453aeec8a0e1641` |
| `adsp.b06` | `2a8a0a5fde103decee078f1ff993981bb04f9ea57b68a8339c077552c5b36201` |
| `adsp.b07` | `faeec102644334cf52e92a2b4e83d7ff08c980b661575a9a15511211fd76b7a6` |
| `adsp.b08` | `b285c15086022dd51708c28ebca09851993bf99cdeae067254a6a73e45c22dd0` |
| `adsp.b09` | `bad9439c4f71a4575fe3b8f4742b987cd60f807473d639bbe5fba0c24f8f7fc9` |
| `adsp.b10` | `79f35f646af3b8d858801b3cdf2a4a580c150998ac1d9c07ba41f8bb6762b46b` |
| `adsp.b11` | `7eecad6b7128a0eda8903b42e4767dc924f55690c5309dbc5311f65742465e89` |
| `adsp.b13` | `a24fd197ca4157401ab7e15b2a5be102ba0e4429191eed1ebe16cb32a354b77d` |
| `adsp.b14` | `f5434c096d6268b67cbf8a544e4d27f24dcd5d666928cf547b7522b1b4cca607` |
| `adsp.b15` | `37bd218bde247e3f4d4cf6b98ddbea89d1644cabaf71e4b3706388c5c3e6e834` |
| `adsp.b16` | `78675f8dce3c98c20bb422aa7fb537f4f7d2c141c3a56efca8de6d35c1bf67bd` |
| `adsp.mdt` | `464a6b5b2b60dc1c8c1376395e721d9426732aaa22ed4d5908cb30675a455637` |
| `adspr.jsn` | `4781dc9312fa017b0e611c752dae2183c0f205af8300b28417a496dae511b0a5` |
| `adspua.jsn` | `d6c6376f53e5449eb4f7b9e5a30679ebc2a9afaad28c13ff171f979e7b1af1f6` |

### Speaker Smart Amps (Dual `CS35L41`) — `/lib/firmware/cirrus/`

| File | SHA-256 |
| --- | --- |
| `cs35l40-bot-dsp1-spk-prot-calib.bin` | `43099a6624e39277c17fd8c51dc8881e973c510e2adb892e5087dfe29c82d0f` |
| `cs35l40-bot-dsp1-spk-prot.bin` | `3060abb531e1c79c080429e3edebd6fce7bf38a9688416bdb4a191e96c265d9d` |
| `cs35l40-bot-dsp1-spk-prot.wmfw` | `0b04dd0a628554ebaed5daa28275e5368bcf74dc2c7de5690a0653eb4be0614a` |
| `cs35l40-rcv-dsp1-spk-prot-calib.bin` | `5a1c19859116335ae3439797809a0af23b1ff6be41e28e2103b8b6c07bc4cc71` |
| `cs35l40-rcv-dsp1-spk-prot.bin` | `b763bf179d64c654000a8795c348d3966feca8f3f44c441e6e00f14f61a5cbe1` |
| `cs35l40-rcv-dsp1-spk-prot.wmfw` | `0b04dd0a628554ebaed5daa28275e5368bcf74dc2c7de5690a0653eb4be0614a` |

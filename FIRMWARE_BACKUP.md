# ZLT X25 PRO — firmware backup and restore guide

> **Public repo note:** the raw `dump/*.bin` (1 GB) and the full MTD archive
> are **not public** (they contain this unit's IMEI, serial, MAC and NV).
> `dump/` here contains only the manifests. The shareable file is
> `firmware/x25pro_3.5.15_sysupgrade_unlocked.tar.gz`. The image alone does
> not include the unlock config or the IMEI Tool UI - the toolkit's
> `installer/install.sh` adds those on a rooted X25 PRO.

**Snapshot date:** 2026-12-17 (Africa/Lagos), after the IMEI-Tool work, IMEI <new-imei-redacted>.
**Device:** ZLT X25 PRO, `real_fwversion` 3.5.15, board `TZ7.823.450A`, bootslot `a`.
**All backup files live in this `imei-recon/firmware/` folder (and `dump/`).**

See also: [`UNLOCK_ANALYSIS.md`](UNLOCK_ANALYSIS.md) and [`README.md`](README.md).

---

## 0. TL;DR

| file | size (bytes) | SHA-256 |
|---|---:|---|
| `firmware/x25pro_3.5.15_sysupgrade_unlocked.tar.gz` | 63,195,722 | `06da71e3d14b3100e2d3ef8e39b2740d887f4761726f62903866442b74e0d1c9` |
| `firmware/x25pro_3.5.15_full_mtd_backup.tar.gz` | 164,391,519 | `f87e0b1e06399dcff68765b7185c9963e2889313ec81102ef373a988cf95d636` |

- The **sysupgrade** archive is built to be fed to this firmware's own System
  Upgrade. It passed `sysupgrade -T` on this X25 PRO (exit 0) - **test-only;
  I did not actually flash it.**
- The **full MTD backup** is a compressed copy of all 51 MTD partitions
  (1,072,168,960 bytes uncompressed) plus manifests. **It contains this
  device's IMEI / serial / MAC / NV data - do not publish it.**
- Exact per-file hashes are in `dump/SHA256SUMS` and `dump/MANIFEST.json`.

---

## 1. What was captured and how

Read-only dumps from the root shell:

```sh
for i in $(seq 0 50); do cat /dev/mtd${i}ro > ...; done   # conceptually - see below
```

In reality each `/dev/mtdNro` was piped to the host HTTP receiver:

```sh
cat /dev/mtd29ro | curl -s -T - http://<host-lan-ip>:18080/mtd29_rootfs_a.bin
```

Each of the 51 files was size-verified against `/proc/mtd`. The manifest records
MD5 + SHA-256 for every `.bin`. Total: 51 files, 1,072,168,960 bytes.

Raw files: `dump/mtd0_preloader.bin` ... `dump/mtd50_user_data.bin`.
Other manifest files:

- `dump/MANIFEST.json` - per-partition size, SHA-256, MD5
- `dump/SHA256SUMS` - `sha256sum -c`-compatible list
- `dump/MTD_LAYOUT.txt` - raw `cat /proc/mtd` output
- `dump/MTD_OFFSETS.txt` - flash offset (from `/sys/class/mtd/mtdN/offset`) per partition
- `dump_diff_prepost.txt` - the 6 partitions that differed between the pre- and
  post-IMEI-reapply dump (see §5)
- `dump_server.py`, `dump_all_mtd.py`, `build_sysupgrade.py` - the helper
  scripts used (on the host, not needed to restore)

### MTD layout observed (≤ 2026-12-17)

```
mtd0  preloader       mtd1  preloader_backup   mtd2  proinfo        mtd3  misc
mtd4  para            mtd5  expdb             mtd6  nvcfg          mtd7  nvdata
mtd8  protect1        mtd9  protect2          mtd10 mcf1_a         mtd11 mcf2_a
mtd12 mcf1_b          mtd13 mcf2_b            mtd14 seccfg         mtd15 boot_para
mtd16 nvram           mtd17 md1img_a          mtd18 md1dsp_a       mtd19 spmfw_a
mtd20 pi_img_a        mtd21 dpm_a             mtd22 medmcu_a       mtd23 sspm_a
mtd24 mcupm_a         mtd25 lk_a              mtd26 tee_a          mtd27 boot_a
mtd28 rootfs_sig_a    mtd29 rootfs_a          mtd30 md1img_b       mtd31 md1dsp_b
mtd32 spmfw_b         mtd33 pi_img_b          mtd34 dpm_b          mtd35 medmcu_b
mtd36 sspm_b          mtd37 mcupm_b           mtd38 lk_b           mtd39 tee_b
mtd40 boot_b          mtd41 rootfs_sig_b      mtd42 rootfs_b       mtd43 loader_ext_a
mtd44 loader_ext_b    mtd45 raw1              mtd46 raw2           mtd47 qraw
mtd48 user_config     mtd49 productinfo       mtd50 user_data
```

Current boot slot during the snapshot: **a** (`/proc/cmdline` → `bootslot=a`).
A and B copies of boot/rootfs/modem/lk were byte-identical at snapshot time.

---

## 2. System Upgrade image (`x25pro_3.5.15_sysupgrade_unlocked.tar.gz`)

### 2.1 What's inside / why those names

`/lib/upgrade/platform.sh` on this firmware recognises the following patterns
(`IMAGE_*` variables). I named the slot-A dumps accordingly:

| tar entry | source dump | size |
|---|---|---:|
| `MCF_OTA_1.img` | mtd10 mcf1_a | 8,388,608 |
| `MCF_OTA_2.img` | mtd11 mcf2_a | 8,388,608 |
| `modem.img` | mtd17 md1img_a | 83,886,080 |
| `dsp.bin` | mtd18 md1dsp_a | 10,485,760 |
| `spmfw.img` | mtd19 spmfw_a | 1,048,576 |
| `pi_img.img` | mtd20 pi_img_a | 1,048,576 |
| `dpm.img` | mtd21 dpm_a | 1,048,576 |
| `medmcu.img` | mtd22 medmcu_a | 1,048,576 |
| `sspm.img` | mtd23 sspm_a | 2,097,152 |
| `mcupm.img` | mtd24 mcupm_a | 2,097,152 |
| `lk.img` | mtd25 lk_a | 2,097,152 |
| `tee.img` | mtd26 tee_a | 1,048,576 |
| `boot.img` | mtd27 boot_a | 33,554,432 |
| `root_ro.sig` | mtd28 rootfs_sig_a | 1,048,576 |
| `rootfs.squashfs` | mtd29 rootfs_a | 67,108,864 |
| `loader_ext.img` | mtd43 loader_ext_a | 1,048,576 |
| `vendor_info` | created | - |

- `rootfs.squashfs` is actually the **UBI container** dumped from mtd29 (this
  platform's `IMAGE_ROOTFS=*.squashfs` pattern is what selects it; the file
  name is intentionally `rootfs.squashfs`).  `file` says "UBI image, version 1".
- `vendor_info` is a small text file put there because `/sbin/sysupgrade`
  requires it for the ENDC comparison. Its exact content is:
  ```
  ENDC=ENDC_211028
  ```
  (from `mipc_wan_cli --at_cmd AT+QKENDC` → `+QKENDC: ENDC_211028` on this unit).
- **Preloader is deliberately omitted.** On this platform the preloader image
  file would be written at an offset of 262144 *inside* the preloader partition,
  so a whole-partition dump must NOT be named `preloader_*.bin`. Leaving it out
  is safe: `do_upgrade_ab` skips cloning the preloader; the existing preloader
  stays in place.
- Not included (as in a vendor update): `proinfo`, `misc`, `para`, `expdb`,
  `nvcfg`, `nvdata`, `protect1/2`, `seccfg`, `boot_para`, `nvram`, `raw1/2`,
  `qraw`, `user_config`, `productinfo`, `user_data`, and all `*_b` images.
  After the A→B upgrade these are cloned where the script requires it.

### 2.2 Validation we ran

Uploaded the 63,195,722-byte file to `/tmp/x25pro_test.tar.gz` on this router,
then ran the firmware's own **test mode** (`-T` means validate only - it exits
before any write):

```
# /sbin/sysupgrade -T /tmp/x25pro_test.tar.gz
upgrade image decompress check
MCF_OTA_1.img
...
vendor_info
current:ENDC_211028 new:ENDC_211028
ENDC matched!
Image metadata not found
platform_check_image
SURC=0
```

- Exit status **0** = accepted.  "Image metadata not found" is expected for a
  hand-built image; this firmware does not require the optional fwtool
  metadata/signature to be present (neither `REQUIRE_IMAGE_METADATA` nor
  `REQUIRE_IMAGE_SIGNATURE` is set in `/sbin/sysupgrade`).
- **I did not flash it.** So this is "validation passed", not "restore tested".

### 2.3 Restore via the web UI (System Upgrade)

1. Connect to the same X25 PRO (same model and firmware family only!).
2. Log in (admin or senior account). Go to **Management → System Upgrade**
   (the page title is "Local Upgrade").
3. Click **Browse…**, choose `x25pro_3.5.15_sysupgrade_unlocked.tar.gz`, click
   **Upload**. Wait for the upload to complete (the file is 60 MB, below the
   UI's 100 MB rejection threshold of 104,857,600 bytes).
4. Confirm, then click **System Upgrade**. Do not power off during the
   upgrade; the device reboots by itself (typically ~1 minute).
5. After reboot, log in and check the version / configuration.

Notes / caveats:

- This is an **A→B slot switch** `sysupgrade`: from current slot A it writes
  the images to slot B and sets the boot control to boot B. The previous slot A
  stays as a fallback until the next successful boot.
- The regular `/sbin/sysupgrade` "keep config" path saves a config archive to
  `/data/sysupgrade.tgz` (also see §4). The test run did not do this.
- The image contains **no IMEI** and no productinfo/user_config: your router's
  own IMEI is not changed by this package.  (It also does not contain the
  IMEI-Tool UI changes, which live in the `/tzwww` overlay + `/data` - see §4.)
- Only use this on an **X25 PRO**; do not use on X28/X25/X25A. Check checksum
  before upload: `shasum -a 256 -c x25pro_3.5.15_sysupgrade_unlocked.tar.gz.sha256`
  from the `firmware/` folder.

### 2.4 Restore from a root shell (CLI)

If you have the root shell (see README §4 - DMZ command injection):

```sh
# from the host, serve the file or otherwise copy it to the device:
#   the router's curl/wget can fetch it from your host's HTTP server
# then on the router:
/sbin/sysupgrade -T /tmp/x25pro_3.5.15_sysupgrade_unlocked.tar.gz   # validate only
/sbin/sysupgrade /tmp/x25pro_3.5.15_sysupgrade_unlocked.tar.gz      # do upgrade
```

`sysupgrade` will prompt about keeping config; without `-n` it saves config
and provisions the `platform_copy_config` path. Pass `-n` if you do not want
to keep config. Then reboot (the tool normally does it via ubus).

> **Do not run a real sysupgrade while our IMEI-Tool boot hook is installed**
> without reading §4. It overwrites `/data/sysupgrade.tgz`.

### 2.5 Additional sysupgrade naming facts (from platform.sh)

If you need to rebuild a similar image from dumps:

| IMAGE variable | file glob | target |
|---|---|---|
| IMAGE_PRELOADER | `preloader_*.bin` | preloader (special offset!) |
| IMAGE_MCF_1 | `MCF_OTA_1.img` | mcf1_(a/b) |
| IMAGE_MCF_2 | `MCF_OTA_2.img` | mcf2_(a/b) |
| IMAGE_MODEM | `modem*.img` | md1img_(a/b) |
| IMAGE_DSP | `dsp*.bin` | md1dsp_(a/b) |
| IMAGE_SPMFW | `spmfw*.img` | spmfw_(a/b) |
| IMAGE_PI | `pi_img*.img` | pi_img_(a/b) |
| IMAGE_DPM | `dpm*.img` | dpm_(a/b) |
| IMAGE_MEDMCU | `medmcu*.img` | medmcu_(a/b) |
| IMAGE_SSPM | `sspm*.img` | sspm_(a/b) |
| IMAGE_MCUPM | `mcupm*.img` | mcupm_(a/b) |
| IMAGE_LK | `lk*.img` | lk_(a/b) |
| IMAGE_TEE | `tee*.img` | tee_(a/b) |
| IMAGE_BOOT | `boot*.img` | boot_(a/b) |
| IMAGE_ROOTFS_SIG | `root_ro*.sig` | rootfs_sig_(a/b) |
| IMAGE_ROOTFS | `*.squashfs` | rootfs_(a/b) |
| IMAGE_LOADER_EXT | `loader_ext*.img` | loader_ext_(a/b) |

`build_sysupgrade.py` in this folder constructs the exact file above from `dump/`.

---

## 3. Full raw snapshot (`x25pro_3.5.15_full_mtd_backup.tar.gz`)

This is the complete 1 GiB (1,072,168,960 B) dump of the 51 MTD partitions from
this exact unit at the snapshot state. It is **not** the zip to use for ordinary
System Upgrade; it is the full device image for archival and low-level recovery.

It contains the whole flash state including:

- this device's **IMEI** (<new-imei-redacted>), serial `X25PRO<new-imei-redacted>`,
  MAC/WiFi calibration, cellular NV (nvdata/nvcfg), APN/SIM info, user logs
  (user_data), our persistent files `/data/local/imei_ui` and our `/data`
  contents (via the UBIFS user_data image).

**Privacy warning:** do not post or share the full backup or `dump/` publicly.
Only the sysupgrade tar is suitable for sharing.

### 3.1 Verify

```sh
cd dump
shasum -a 256 -c SHA256SUMS        # or sha256sum -c SHA256SUMS
```

Every line should say OK. `dump/MANIFEST.json` has `{file,size,md5,sha256}`.

### 3.2 Restore with root (mtd), if you must

From the root shell, per partition:

```sh
mtd erase <mtd-name>
mtd write <file> <mtd-name>       # e.g. mtd write /tmp/mtd27_boot_a.bin boot_a
```

- restore `mtd27_boot_a.bin` etc. from the raw dump; the manifest names the
  device partition (`mtd27_boot_a.bin` → partition `boot_a`).
- **preloader (`mtd0`/`mtd1`) is special**: do not casually overwrite it and
  do not use a whole-partition dump where the upgrade script expects a
  `preloader_*.bin` at a 262144-byte offset. If you are recovering from a
  brick, use a proper MediaTek BROM/mtkclient + scatter workflow with the raw
  partition image.
- On a **different** X25 PRO do NOT write `mtd49_productinfo`, `mtd48_user_config`,
  `mtd7_nvdata`, `mtd50_user_data` or the NV/protect partitions from this dump -
  they contain *this unit's* identities. Keeping them means exactly cloning the
  IMEI, which is not legal/does not work with two SIMs. Use the sysupgrade tar
  (which deliberately excludes all persistent/unique partitions).
- Were we to restore on this same router, this is the true snapshot: if any
  partition is overwritten from it, you get this unit's state at 2026-12-17.

### 3.3 Another means: MediaTek BROM / mtkclient / SP Flash

The SoC is MediaTek MT6890 (`androidboot.hardware=mt6890`; same family as the
ZLT X28, but the partition tables differ - **never use X28 images**). For a
deep-brick recovery you would use the platform's MediaTek download mode
(BROM) with the raw partition dump. We did not test this path; no scatter file
was generated by us. If you build one, use the values in
`dump/MTD_OFFSETS.txt` and `dump/MTD_LAYOUT.txt`.

---

## 4. ⚠️ System Upgrade vs. our IMEI-Tool persistence file

The IMEI Tool persistence (README §6) re-arms **`/data/sysupgrade.tgz`** at
every boot: boot.sh copies our tar there and `/etc/init.d/1restore` extracts
it at `START=00`, then deletes it. This is the same filename that the stock
`/sbin/sysupgrade` uses for its saved configuration archive
(`BACKUP_FILE=sysupgrade.tgz`, `platform_copy_config` → `/data/sysupgrade.tgz`).

**If a real sysupgrade is run while the IMEI Tool is installed, it will
overwrite `/data/sysupgrade.tgz` with the configuration backup.**
Consequences:

- On the following boot the config archive gets extracted instead of our UI
  archive → `advancedConfig.js` (and the new tab files) may disappear after
  reboot, because `/tzwww` is tmpfs.
- `/data/local/imei_ui/root/...` stays on disk (persistent), but the
  `rc.local` line that runs `boot.sh` may also be gone if it is not in the
  saved config. Re-run README §6 (Phase C) after the upgrade to reinstate the
  UI, or install the IMEI Tool **after** any sysupgrade.
- For this reason I did **not** do an actual sysupgrade on this unit after the
  IMEI Tool was installed - only `sysupgrade -T` (no writes).

If you do plan to sysupgrade and preserve the UI: after the upgrade, check
`/etc/rc.local` for the `boot.sh` line and re-copy the tar:
`cd /data/local/imei_ui/root && tar -czf ... && cp /data/local/imei_ui/sysupgrade.tgz /data/sysupgrade.tgz`, then reboot.

---

## 5. Timeline caveat: the IMEI briefly reverted before this snapshot

While investigating the firmware for this report we found that the IMEI had
reverted to the original **<old-imei-redacted>** in all stores
(`/productinfo/imei`, `/tmp/.devinfo_module_data`, `cmd133.module_imei`,
`device_sn`, `AT+CGSN`). The `/productinfo/imei` mtime was 05:00:58, i.e. just
before a 05:01 reboot (we did not determine the trigger).

- It was **re-applied to <new-imei-redacted> through the IMEI Tool CGI**; all
  sources matched; reboot verified `module_imei=…687` and
  `device_sn=X25PRO…687` again.
- The full raw dump and its manifests were **retaken after** that re-apply
  (that is the snapshot delivered here). The first dump was kept only to make
  the comparison list (`dump_diff_prepost.txt`).
- The 6 partitions that changed across that re-apply: mtd7 nvdata,
  mtd8 protect1, mtd9 protect2, mtd48 user_config, mtd49 productinfo,
  mtd50 user_data. They are the expected modem-identity/config stores.
- The **sysupgrade tar** does not include any of these, so its contents were
  unaffected.

---

## 6. Files at a glance

```
imei-recon/
├── firmware/
│   ├── x25pro_3.5.15_sysupgrade_unlocked.tar.gz       63,195,722 B
│   ├── x25pro_3.5.15_sysupgrade_unlocked.tar.gz.sha256
│   ├── x25pro_3.5.15_full_mtd_backup.tar.gz            164,391,519 B
│   └── x25pro_3.5.15_full_mtd_backup.tar.gz.sha256
├── dump/
│   ├── mtd0_preloader.bin … mtd50_user_data.bin       51 files, 1,072,168,960 B
│   ├── MANIFEST.json, SHA256SUMS, MTD_LAYOUT.txt, MTD_OFFSETS.txt
│   └── dump_diff_prepost.txt
├── dump_all_mtd.py, dump_server.py, build_sysupgrade.py
├── UNLOCK_ANALYSIS.md          ← how it was unlocked
├── FIRMWARE_BACKUP.md          ← this file
└── README.md                    ← root + IMEI Tool + persistence
```

Recompute after copy:

```sh
cd firmware
shasum -a 256 -c x25pro_3.5.15_sysupgrade_unlocked.tar.gz.sha256
shasum -a 256 -c x25pro_3.5.15_full_mtd_backup.tar.gz.sha256
```

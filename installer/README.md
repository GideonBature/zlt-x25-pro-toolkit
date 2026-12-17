# ZLT X25 PRO — one-command installer

This automates the manual steps in [`../README.md`](../README.md) and the
config-level unlock fields from [`../UNLOCK_ANALYSIS.md`](../UNLOCK_ANALYSIS.md).
It embeds the final UI files (IMEI Tool **and** Router Usage), so after downloading the script it needs no
network access on the router.

## Requirements

- ZLT X25 PRO on **firmware 3.5.15**.
- A **root shell** obtained with the DMZ injection (main README section 4.2–4.3:
  login by API, then cmd 172 subcmd 6 `ip:"192.168.1.1 ; telnetd -l /bin/ash"`).

## Run

From the root shell:

```sh
cd /tmp
curl -sL -o install.sh https://raw.githubusercontent.com/GideonBature/zlt-x25-pro-toolkit/main/installer/install.sh
sh install.sh
```

If the router cannot reach GitHub, download `install.sh` on your computer and
copy that single file to `/tmp` by any method, then `sh /tmp/install.sh`.

Expected: exit 0 and a final line starting `SUCCESS: IMEI Tool + Router Usage + persistence + unlock fields installed.`

Then do the normal cleanup and reboot:

1. On the host API: disable DMZ (`cmd 172`, `enabled:"0"`, `ip:""`) and logout (`cmd 101`).
2. In the root shell: `mdlcfg -a TZ_DMZ_DEST_IP=` and `killall telnetd`.
3. `reboot` (takes ~1 minute).
4. Log in → **Device Settings → Advanced Settings → IMEI Tool** or **Router Usage**.

See main README §7 (cleanup) and §8 (verification).

## What the script does

1. Checks `id -u` = 0 and `SYS_HW_MODEL` = `ZLT X25 PRO`.
2. Saves backups under `/data/local/x25pro_toolkit_backup_<timestamp>/`
   (`mdlcfg -e`, rc.local, advancedConfig.js, copyright, existing `sysupgrade.tgz`,
   and the existing `/data/local/imei_ui` if present).
3. Writes and MD5-verifies the IMEI Tool **and Router Usage** UI files:
   `/tzwww/cgi-bin/imei_tool.cgi`, `/tzwww/html/advance/imeiTool.html`,
   `/tzwww/js/advance/imeiTool.js`, `/tzwww/cgi-bin/router_usage.cgi`,
   `/tzwww/html/advance/routerUsage.html`, `/tzwww/js/advance/routerUsage.js`,
   `/tzwww/js/advance/advancedConfig.js`.
4. Applies + saves the config-level unlock fields (same values as the reference unit):
   `SYS_LOCK_OPERATOR_SW=0`, `SYS_LOCK_OPERATOR_LIST=""`,
   `SYS_LOCK_OPERATOR_LIST_1=""`, `SYS_LOCK_PHONE_SW=0`,
   `SYS_LOCK_PHONE_IMSI=""`, `SYS_LOCK_SIM_SW=0`,
   `SYS_UNLOCK_SIM_CODE_ENABLE=0`, `SYS_CFG_VER="X25PRO Unlocked"`; then `mdlcfg -c`.
5. Sets `/tzwww/copyright` to `{"copyright":"2002-2027"}`.
6. Configures the router's existing `vnstat` for hourly WAN traffic (detects the
   default-route interface, usually `ccmni2`), sets its database to
   `/data/local/vnstat`, and adds a one-minute `vnstat -u` loop to `boot.sh`.
   This powers Router Usage → Today → Hours. Hourly history starts when the
   installer runs.
7. Builds the persistent copy `/data/local/imei_ui/root/...`, the `boot.sh`,
   and the `rc.local` hook, then the `/data/local/imei_ui/sysupgrade.tgz`
   and copies it to `/data/sysupgrade.tgz`; `sync`.

It **never writes an IMEI**: no `AT+EGMR`, no `/productinfo/imei`, no serial/MAC/NV
data is touched. The IMEI read/write happens later only through the IMEI Tool tab.
It also does not reboot or do the DMZ cleanup itself.

## Important limitations

- **The unlock fields are an inference**, not a verified lock→unlock procedure (the
  reference unit was already unlocked). It is the config-level method documented
  in `UNLOCK_ANALYSIS.md`. If a target locked unit still refuses SIMs afterward,
  the dialer/PLMN-lock path may need investigation.
- This is specific to firmware 3.5.15. Do not use on another model.
- It replaces `/data/sysupgrade.tgz` (the old one is backed up first). If you later
  run a real stock System Upgrade, re-run this installer afterward (see README
  System Upgrade caveat).
- `mdlcfg -c` changes config; it is applied only after a successful reboot.

## Verification (after reboot)

```sh
curl -s http://192.168.1.1/js/advance/advancedConfig.js | grep -o 'IMEI Tool'
curl -s http://192.168.1.1/copyright        # {"copyright":"2002-2027"}
# API cmd 43 → config_version: X25PRO Unlocked
# API cmd 133 → module_imei unchanged (still the IMEI you had)
```

Then open **Device Settings → Advanced Settings → IMEI Tool**.

The script was tested on the reference X25 PRO on 2026-12-17 — it ran successfully
and the state survived a reboot (UI files, config version, IMEI unchanged, port 23
closed after cleanup).

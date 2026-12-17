# ZLT X25 PRO — how this unit was unlocked (analysis)

**Date of investigation:** 2026-12-17 (Africa/Lagos)
**Device:** ZLT X25 PRO, firmware `3.5.15`, HW `TZ7.823.450A`, modem Quectel RG500L-EU
**Method:** read-only inspection through the admin HTTP API, a root shell obtained with
the DMZ command injection (documented in `README.md`), and the device's own
config tools and AT commands.

See also: [`README.md`](README.md) (root shell + IMEI Tool install) and
[`FIRMWARE_BACKUP.md`](FIRMWARE_BACKUP.md) (what was dumped and how to restore).

---

## 1. Short answer

**This X25 PRO was unlocked in software at the configuration layer, not by a
Quectel modem NCK code.**

The persistent ZLT config has every lock switch **off** and both operator
allowlists **empty**. The previous *config version* string - which is the only
place the word "unlocked" was recorded - read:

```
X25PRO Unlocked By Paragon®
```

It is a branded marker left by the party that made the modification. The
modem's own network tables are not what is blocking other SIMs: the controller
(`/usr/bin/dialer`) reads these ZLT config flags.

**This is an evidence-based inference, not a proven historical record.** We do
not have a "before unlock" dump to diff, and there is no unlock log. What we
can say precisely is what the state is now and which fields are consistent with
the lock having been removed.

---

## 2. Evidence collected

### 2.1 Lock-related configuration (read with `mdlcfg -e`)

```
export SYS_LOCK_SIM_SW="0"                    # SIM PIN lock: off
export SYS_LOCK_SIM_INITIAL_PIN="1234"        # default PIN value, inert while off
export SYS_LOCK_SIM_CHANGED_PIN="665544"
export SYS_LOCK_PHONE_SW="0"                  # phone/device lock: off
export SYS_LOCK_PHONE_IMSI=""                 # no per-IMSI phone lock
export SYS_LOCK_OPERATOR_SW="0"               # operator / network lock: off
export SYS_LOCK_OPERATOR_LIST=""              # allowlist empty
export SYS_LOCK_OPERATOR_LIST_1=""            # allowlist 2 empty
export SYS_UNLOCK_SIM_CODE_ENABLE="0"         # SIM unlock-code entry: disabled
export SYS_UNLOCK_SIM_NCK_CODE=""             # no NCK stored
export SYS_UNLOCK_NCK_CODE_COUNT="5"          # 5 tries left (unused)
```

(Matching raw file: `/mnt/data/etc/tzcfg/main_config`. A saved copy of the
`mdlcfg -e` output is in `unlock_config_evidence.txt` in this folder.)

On ZLT firmware these names map to the unlock guards you see in `/usr/bin/dialer`
(the binary contains the literal strings `SYS_LOCK_OPERATOR_SW`,
`SYS_LOCK_OPERATOR_LIST`, `SYS_LOCK_PHONE_SW`, `SYS_LOCK_PHONE_IMSI`,
`SYS_LOCK_SIM_SW` and log text such as `Enter Operator Lock State`). So the
dialer **does** consult configuration - this is not an allowlist buried only in
the binary.

### 2.2 It is currently working on a non-Airtel network

This is an **Airtel-branded** firmware image: the persistent config still has

```
SYS_SSID_HEAD="Airtel_X25PRO_"
SYS_SSID_WLAN5G_HEAD="Airtel_X25PRO_"
```

but the active SIM is MTN Nigeria and the router is registered:

```
$ mipc_wan_cli --at_cmd_old 'AT+COPS?'
AT response:+COPS: 0,2,"62130",13
OK
```

`621` is Nigeria; `62130` is MTN Nigeria. The config's APN is
`web.gprs.mtnnigeria.net`. So the unit that shipped with Airtel branding is
accepting and connecting on another operator's SIM - the practical proof that
it is unlocked (or at least no longer operator-locked to Airtel).

### 2.3 The normal SIM-unlock-code path is disabled

`UNLOCK_SIM` (cmd 340) GET returns:

```json
{"success":true,"cmd":340,"remainCount":"5","functionSwitch":"0"}
```

The UI interprets `functionSwitch == "0"` as "unlock-code function off". In
addition `SYS_UNLOCK_SIM_NCK_CODE=""` and `SYS_UNLOCK_SIM_CODE_ENABLE="0"`.
So there is no sign the previous owner unlocked with a genuine 16-digit NCK.

### 2.4 What the remaining "Airtel" traces mean

`strings /usr/bin/dialer` contains `62120` (Airtel Nigeria's MCC/MNC) at file
offset 0x51998, surrounded by `profiles_info_json`, an IMSI-looking value and
an eSIM-related string block. That is an **eSIM profile default**, not proof of
an active operator allowlist. The dialer also contains `83583000` (the serial
super-key default) and hard-coded fallback IMEI values.

`/usr/bin/dialer` md5: `1ec968c6abec17831d8bbc5723fcf09e` (480,544 bytes).

### 2.5 Timestamps

On the device (all in the same timezone):

```
/productinfo/imei                         2026-11-12 20:37
/mnt/data/etc/tzcfg/main_config            2026-11-12 20:38
```

This is consistent with a single provisioning/unlock session on 12 Nov 2026
(write IMEI file, then config). It is not proof - just the only time clue.

### 2.6 What we did NOT find

- No unlock scripts/backups named `*unlock*` in `/data`, `/mnt/data`,
  `/productinfo` (our own `/data/local/imei_ui` is from this project).
- No sign of a custom kernel/preloader. A/B images in both slots are identical
  (we compared md5 of boot_a/boot_b, rootfs_a/rootfs_b, md1img_a/b, lk_a/lk_b; all
  equal), and the rootfs/boot files carry the stock 2023-12-05 timestamps.
- No NCK file or code stored.
- We do **not** have a stock ("locked") image from another X25 PRO to diff, so a
  subtle binary patch cannot be ruled out with certainty.

---

## 3. Most likely unlock procedure (inference)

This is the minimal set of fields that are consistent with the observed state.
It is the procedure I would try on another **same-firmware** X25 PRO - but it
has **not** been tested from a locked state on this unit (we only found the
unit already unlocked).

Get a root shell (see `README.md` §4, via the DMZ command injection), back up
first, then:

```sh
# 1. inspect and backup
mdlcfg -e > /tmp/mdlcfg.before
mdlcfg -g SYS_LOCK_OPERATOR_SW
mdlcfg -g SYS_LOCK_OPERATOR_LIST
mdlcfg -g SYS_LOCK_PHONE_SW
mdlcfg -g SYS_LOCK_SIM_SW

# 2. clear the operator / device / SIM lock switches
mdlcfg -a SYS_LOCK_OPERATOR_SW='0'
mdlcfg -a SYS_LOCK_OPERATOR_LIST=''
mdlcfg -a SYS_LOCK_OPERATOR_LIST_1=''
mdlcfg -a SYS_LOCK_PHONE_SW='0'
mdlcfg -a SYS_LOCK_PHONE_IMSI=''
mdlcfg -a SYS_LOCK_SIM_SW='0'
mdlcfg -a SYS_UNLOCK_SIM_CODE_ENABLE='0'

# 3. optional: previous unlocker's visible marker (original was: X25PRO Unlocked By Paragon®)
mdlcfg -a SYS_CFG_VER='X25PRO Unlocked'

# 4. persist and reboot
mdlcfg -c
sync
reboot
```

After reboot verify with `mdlcfg -g ...` and put a non-Airtel SIM in. If the
device still refuses the SIM after these fields are zero, the next place to
look is the dialer's own logic (the X17U/X20 ZLT family has a hardcoded
IMSI-prefix allowlist at a binary offset; the community calls that a "PLMN
lock" and patches `/usr/bin/dialer`). On this X25 PRO the flags themselves
must be read by the dialer, so config is the first place to try. See
[the XDA ZLT X17U thread](https://xdaforums.com/t/zlt-x17u-5g-router-file-system-firmware-dump-unlocking.4787746/)
and its mirrors for that technique.

Important: `mdlcfg -c` is what makes the change stick in flash
(`/mnt/data/etc/tzcfg/system_config.use`). The plain text
`/mnt/data/etc/tzcfg/main_config` was what the device shipped with and still
shows `X25PRO Unlocked By Paragon®`; after we set `SYS_CFG_VER`, the live
value (`mdlcfg -g`, `cmd 43 config_version`) changed to `X25PRO Unlocked`.
So `main_config` is not the file your `mdlcfg -a` edits; use `mdlcfg` rather
than editing `main_config` by hand.

---

## 4. If someone tries to reproduce this

1. **Backup** the config first: `mdlcfg -e > /tmp/mdlcfg.before`, and copy
   `/mnt/data/etc/tzcfg/main_config`.
2. Do not change IMEI during the same session unless you mean to - the IMEI
   write also touches nvdata/protect/user_config/user_data.
3. After `mdlcfg -c`, reboot and re-check every flag.
4. Do the normal cleanup: clear/disable DMZ, `killall telnetd`, logout, and
   verify port 23 is closed. (See README §7.)
5. The legal / warranty risks remain. This is an undocumented third-party
   modification of the vendor firmware.

---

## 5. Open questions I could not answer from this device

- Who performed the unlock and exactly which tool wrote the config (the only
  label is "Paragon®" inside `SYS_CFG_VER`).
- Whether the original locked state had
  `SYS_LOCK_OPERATOR_LIST` populated and exactly which PLMNs it contained.
- Whether any particular rootfs binary was also modded (no stock image to
  compare). Everything we inspected is consistent with a config-only unlock.
- Any change to the modem's own provisioning (the IMEI is separately modified
  to <new-imei-redacted>; the original was <old-imei-redacted>).

---

## 6. Quick reference - commands used in the investigation

```sh
# from the HTTP API (admin session required for cmd 340):
#   {"cmd":340,"method":"GET","sessionId":"<S>","language":"en"}
#   -> {"success":true,"cmd":340,"remainCount":"5","functionSwitch":"0"}

# from the root shell:
mdlcfg -e | grep -iE 'LOCK|UNLOCK|OPERATOR|NCK'
mdlcfg -g SYS_LOCK_OPERATOR_SW
mipc_wan_cli --at_cmd_old 'AT+COPS?'
strings /usr/bin/dialer | grep -E 'SYS_LOCK_OPERATOR_SW|Enter Operator Lock State'
```

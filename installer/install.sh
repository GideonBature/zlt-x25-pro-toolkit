#!/bin/sh
# ZLT X25 PRO toolkit installer
#  - installs the IMEI Tool and Router Usage tabs into Device Settings -> Advanced Settings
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

cat > /tzwww/cgi-bin/router_usage.cgi <<'X25PRO_RU_CGI_EOF'
#!/bin/sh
# Router Usage page data for ZLT X25 PRO (firmware 3.5.15).
# Read-only: returns the router's own statistical flow files as base64.
# Requires a logged-in web session (validated with cmd 207).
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

sid=$(getval sessionId)
printf '%s' "$sid" | grep -qE '^[0-9a-f]{64}$' || {
  printf '{"success":false,"message":"invalid session"}'
  exit 0
}

resp=$(curl -s --max-time 5 -H 'Content-Type: application/json' \
  --data "{\"cmd\":207,\"method\":\"GET\",\"sessionId\":\"$sid\",\"language\":\"en\"}" \
  http://192.168.1.1/cgi-bin/http.cgi)
printf '%s' "$resp" | grep -q '"success":true,"cmd":207' || {
  printf '{"success":false,"message":"not logged in"}'
  exit 0
}

DL=/data/local/run/sys_dl_statistical_flow
UL=/data/local/run/sys_ul_statistical_flow
if [ ! -r "$DL" ] || [ ! -r "$UL" ]; then
  printf '{"success":false,"message":"router flow files not found"}'
  exit 0
fi

printf '{"success":true,"today":"%s","dataMtime":%s,"dl":"' \
  "$(date '+%Y-%m-%d')" "$(stat -c %Y "$DL" 2>/dev/null || echo 0)"
/usr/bin/openssl base64 -A -in "$DL"
printf '","ul":"'
/usr/bin/openssl base64 -A -in "$UL"
WAN_IF=$(ip route 2>/dev/null | awk '/^default/ {for(i=1;i<=NF;i++) if($i=="dev") {print $(i+1); exit}}')
[ -n "$WAN_IF" ] || WAN_IF=ccmni2
printf '","wanIface":"%s","vnstat":' "$WAN_IF"
VN=$(/usr/bin/vnstat --json -i "$WAN_IF" 2>/dev/null | tr -d '\r\n')
if printf '%s' "$VN" | grep -q '"interfaces"'; then
  printf '%s' "$VN"
else
  printf 'null'
fi
printf '}'
exit 0

X25PRO_RU_CGI_EOF
chmod 755 /tzwww/cgi-bin/router_usage.cgi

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

cat > /tzwww/html/advance/routerUsage.html <<'X25PRO_RU_HTML_EOF'
<meta http-equiv="Content-Type" content="text/html; charset=UTF-8">
<script type="text/javascript" src="../../js/echarts.min.js"></script>
<script type="text/javascript" src="../../js/advance/routerUsage.js"></script>
<style>
  [v-cloak] { display: none !important; }
  #child_container { color: #303133; }
  .ru-wrap { max-width: 920px; padding: 4px 0 18px 0; font-size: 13px; }
  .ru-title { font-size: 22px; font-weight: 600; margin-bottom: 3px; }
  .ru-sub { color: #909399; margin-bottom: 6px; }
  .ru-hint { color: #909399; font-size: 12px; margin-bottom: 14px; }
  .ru-cards { display: flex; flex-wrap: wrap; gap: 12px; margin-bottom: 16px; }
  .ru-card { flex: 1 1 150px; background: #f2f6fc; border: 1px solid #e4ecf7; border-radius: 10px; padding: 14px 16px; cursor: pointer; transition: border-color .15s, box-shadow .15s, background .15s; }
  .ru-card:hover { border-color: #c6e2ff; background: #f5f9ff; }
  .ru-card.active { border-color: #409eff; background: #eef6ff; box-shadow: 0 0 0 2px rgba(64, 158, 255, .15); }
  .ru-card-k { color: #606266; font-size: 12px; margin-bottom: 4px; }
  .ru-card-v { font-size: 25px; font-weight: 600; line-height: 1.25; color: #303133; }
  .ru-card-s { color: #909399; font-size: 11px; margin-top: 4px; }
  .ru-panel { border: 1px solid #e4e7ed; border-radius: 10px; padding: 14px 16px 12px 16px; background: #fff; }
  .ru-panel-h { display: flex; justify-content: space-between; align-items: center; margin-bottom: 4px; }
  .ru-panel-title { font-size: 14px; font-weight: 600; }
  .ru-chip { color: #909399; font-size: 12px; margin-left: auto; margin-right: 16px; }
  .ru-chart { width: 100%; height: 330px; }
  .ru-subnote { color: #909399; font-size: 12px; margin-top: 0; line-height: 1.6; }
  .ru-foot { color: #909399; font-size: 12px; line-height: 1.7; margin-top: 10px; }
  .ru-foot b { color: #606266; font-weight: 600; }
  .ru-state { padding: 35px 0; color: #909399; }
  .ru-error { color: #c45656; }
  .ru-link { color: #409eff; cursor: pointer; margin-left: 8px; }
  .ru-refresh { border: 0; background: none; color: #409eff; cursor: pointer; font-size: 12px; padding: 0; }
</style>
<div id="child_container" v-cloak>
  <div class="ru-wrap">
    <div class="ru-title">Router Usage</div>
    <div class="ru-sub">Internet data used by all devices connected to this router.</div>
    <div class="ru-hint">Click a card to change the chart: Today → hours, This week → days, This month → days, This year → months.</div>

    <div v-if="loading" class="ru-state">Reading router counters…</div>
    <div v-if="error" class="ru-state ru-error">
      {{ error }}<span class="ru-link" @click="load">Retry</span>
    </div>

    <template v-if="ready">
      <div class="ru-cards">
        <div class="ru-card" :class="{ active: mode === 'today' }" @click="selectMode('today')">
          <div class="ru-card-k">Today</div>
          <div class="ru-card-v">{{ metrics.today }}</div>
          <div class="ru-card-s">router-wide · all devices</div>
        </div>
        <div class="ru-card" :class="{ active: mode === 'week' }" @click="selectMode('week')">
          <div class="ru-card-k">This week</div>
          <div class="ru-card-v">{{ metrics.week }}</div>
          <div class="ru-card-s">Monday to today</div>
        </div>
        <div class="ru-card" :class="{ active: mode === 'month' }" @click="selectMode('month')">
          <div class="ru-card-k">This month</div>
          <div class="ru-card-v">{{ metrics.month }}</div>
          <div class="ru-card-s">{{ monthName }} · billing total</div>
        </div>
        <div class="ru-card" :class="{ active: mode === 'year' }" @click="selectMode('year')">
          <div class="ru-card-k">This year</div>
          <div class="ru-card-v">{{ metrics.year }}</div>
          <div class="ru-card-s">router’s stored monthly totals</div>
        </div>
      </div>

      <div class="ru-panel">
        <div class="ru-panel-h">
          <span class="ru-panel-title">{{ chartTitle }}</span>
          <span class="ru-chip">GB · router-wide</span>
          <button class="ru-refresh" @click="load">Refresh</button>
        </div>
        <div id="ruUsageChart" class="ru-chart"></div>
        <div class="ru-subnote" v-if="chartSubnote">{{ chartSubnote }}</div>
      </div>

      <div class="ru-foot">
        Last month: <b>{{ metrics.lastMonth }}</b> · Stored days: <b>{{ storedDays }}</b><br>
        These counters come from the router itself and cover all connected devices — no computer
        app needs to be running. Daily history is kept in the router’s own flow records
        (previous month + this month); the yearly figure is the sum of its stored monthly totals.
        Hourly data is recorded by the router’s vnstat collector on its WAN interface (ccmni2).
        <span v-if="dataUpdated">· Data file updated {{ dataUpdated }}.</span>
      </div>
    </template>
  </div>
</div>

X25PRO_RU_HTML_EOF

cat > /tzwww/js/advance/routerUsage.js <<'X25PRO_RU_JS_EOF'
$(document).ready(function () {
    var chart = null;

    function toStats(b64) {
        var raw = atob((b64 || '').replace(/\s/g, ''));
        var bytes = new Uint8Array(raw.length);
        for (var i = 0; i < raw.length; i++) bytes[i] = raw.charCodeAt(i);
        if (bytes.length < 8 + 150 * 8) throw new Error('Unexpected router flow file size');
        var dv = new DataView(bytes.buffer);
        var values = [];
        for (i = 0; i < 150; i++) values.push(dv.getFloat64(8 + i * 8, true));
        return { year: dv.getUint32(0, true), month: dv.getUint32(4, true), v: values };
    }

    function fmtMB(mb) {
        if (!isFinite(mb) || mb < 0) mb = 0;
        if (mb >= 1048576) return (mb / 1048576).toFixed(2) + ' TB';
        if (mb >= 1024) return (mb / 1024).toFixed(1) + ' GB';
        return mb.toFixed(1) + ' MB';
    }

    function pad2(n) { return (n < 10 ? '0' : '') + n; }
    var MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    var WEEKDAYS = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    // vnstat 1.18 JSON traffic values are in KiB (verified against vnstat -h).
    var GB = 1048576;

    // sys_*_statistical_flow: [1..12] monthly totals; [13..43] previous month
    // daily totals; [44..74] current month daily totals. Values are MB.
    var PREV_START = 13, CUR_START = 44;

    new Vue({
        el: '#child_container',
        data: {
            loading: true, error: '', ready: false, mode: 'month',
            metrics: { today: '—', week: '—', month: '—', year: '—', lastMonth: '—' },
            monthName: '', storedDays: 0, dataUpdated: '',
            chartTitle: '', chartXName: 'Days', chartSubnote: '',
            flow: [], ty: 0, tm: 0, td: 0, weekOffset: 0,
            vnHours: null, hourMessage: ''
        },
        mounted: function () { this.load(); },
        beforeDestroy: function () { if (chart) { chart.dispose(); chart = null; } },
        methods: {
            load: function () {
                var self = this;
                self.loading = true; self.error = ''; self.ready = false;
                var params = new URLSearchParams();
                params.set('sessionId', sessionStorage.getItem('sessionId') || '');
                fetch('/cgi-bin/router_usage.cgi', {
                    method: 'POST',
                    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
                    body: params.toString()
                }).then(function (r) { return r.text(); }).then(function (text) {
                    var j;
                    try { j = JSON.parse(text); } catch (e) { throw new Error('Bad server response'); }
                    if (!j.success) throw new Error(j.message || 'Usage data unavailable');
                    self.apply(j);
                }).catch(function (e) {
                    self.error = e.message || String(e); self.loading = false;
                });
            },
            dayTotalFor: function (d) {
                var m = d.getMonth() + 1, day = d.getDate();
                if (m === this.tm) return this.flow[CUR_START + day - 1] || 0;
                if (m === this.tm - 1 || (this.tm === 1 && m === 12)) return this.flow[PREV_START + day - 1] || 0;
                return 0;
            },
            weekTotal: function () {
                var total = 0;
                for (var i = this.weekOffset; i >= 0; i--) {
                    total += this.dayTotalFor(new Date(this.ty, this.tm - 1, this.td - i));
                }
                return total;
            },
            apply: function (j) {
                var dl = toStats(j.dl), ul = toStats(j.ul), v = [];
                for (var i = 0; i < 150; i++) v[i] = Math.max(0, (dl.v[i] || 0) + (ul.v[i] || 0));
                var p = j.today.split('-');
                this.flow = v; this.ty = Number(p[0]); this.tm = Number(p[1]); this.td = Number(p[2]);
                this.weekOffset = (new Date(this.ty, this.tm - 1, this.td).getDay() + 6) % 7;
                this.monthName = new Date(this.ty, this.tm - 1, 1).toLocaleString(undefined, { month: 'long', year: 'numeric' });

                var yearTotal = 0;
                for (var m = 1; m <= 12; m++) yearTotal += v[m] || 0;
                var daysInMonth = new Date(this.ty, this.tm, 0).getDate(), stored = 0;
                for (var d = 1; d <= daysInMonth; d++) {
                    if (d <= this.td && (v[CUR_START + d - 1] || 0) > 0) stored++;
                }

                this.metrics = {
                    today: fmtMB(v[CUR_START + this.td - 1] || 0),
                    week: fmtMB(this.weekTotal()),
                    month: fmtMB(v[12] || 0),
                    year: fmtMB(yearTotal),
                    lastMonth: fmtMB(v[11] || 0)
                };
                this.storedDays = stored;
                this.dataUpdated = j.dataMtime ? new Date(Number(j.dataMtime) * 1000).toLocaleString() : '';

                this.vnHours = null; this.hourMessage = '';
                if (j.vnstat && j.vnstat.interfaces && j.vnstat.interfaces.length) {
                    var iface = null, want = j.wanIface || 'ccmni2';
                    for (var k = 0; k < j.vnstat.interfaces.length; k++) {
                        if (j.vnstat.interfaces[k].id === want) { iface = j.vnstat.interfaces[k]; break; }
                    }
                    if (!iface) iface = j.vnstat.interfaces[0];
                    var hh = (iface.traffic && iface.traffic.hours) || [];
                    var hours = new Array(24).fill(null);
                    for (var h = 0; h < hh.length; h++) {
                        var e = hh[h], dt = e.date || {};
                        if (dt.year === this.ty && dt.month === this.tm && dt.day === this.td && e.id >= 0 && e.id < 24) {
                            hours[e.id] = (e.rx || 0) + (e.tx || 0);
                        }
                    }
                    this.vnHours = hours;
                    var first = -1;
                    for (h = 0; h < 24; h++) if (hours[h] !== null) { first = h; break; }
                    this.hourMessage = first < 0
                        ? 'No hourly samples for today yet.'
                        : 'Hourly data begins at ' + pad2(first) + ':00 today — the router-side hourly collector was added today. Earlier hours are not available.';
                } else {
                    this.hourMessage = 'Hourly data is not available.';
                }

                this.loading = false; this.ready = true; this.mode = 'month';
                this.updateChart();
            },
            selectMode: function (mode) {
                if (this.mode === mode) { this.updateChart(); return; }
                this.mode = mode; this.updateChart();
            },
            updateChart: function () {
                var self = this;
                if (!this.ready) return;
                this.$nextTick(function () { self.renderChart(); });
            },
            renderChart: function () {
                if (!window.echarts) { this.error = 'Chart library is unavailable.'; return; }
                var v = this.flow, labels = [], values = [], xName = 'Days', title = '', sub = '';

                if (this.mode === 'today') {
                    for (var h = 0; h < 24; h++) {
                        labels.push(pad2(h));
                        values.push(this.vnHours && this.vnHours[h] !== null ? Number((this.vnHours[h] / GB).toFixed(3)) : null);
                    }
                    xName = 'Hours'; sub = this.hourMessage;
                    title = 'Hourly traffic · ' + this.td + ' ' + this.monthName;
                } else if (this.mode === 'week') {
                    for (var i = 0; i < 7; i++) {
                        var wd = new Date(this.ty, this.tm - 1, this.td - this.weekOffset + i);
                        labels.push(WEEKDAYS[i] + ' ' + wd.getDate());
                        values.push(i <= this.weekOffset ? Number(((this.dayTotalFor(wd)) / 1024).toFixed(3)) : null);
                    }
                    xName = 'Days';
                    title = 'Daily traffic · week of ' + new Date(this.ty, this.tm - 1, this.td - this.weekOffset).toLocaleDateString(undefined, { day: 'numeric', month: 'long' });
                    sub = 'Monday to today; future days are left empty.';
                } else if (this.mode === 'month') {
                    for (var d = 1; d <= this.td; d++) {
                        labels.push(String(d));
                        values.push(Number(((v[CUR_START + d - 1] || 0) / 1024).toFixed(3)));
                    }
                    xName = 'Days';
                    title = 'Daily traffic · ' + this.monthName;
                    sub = 'Daily totals from the router’s stored flow records.';
                } else {
                    for (var m = 1; m <= 12; m++) {
                        labels.push(MONTHS[m - 1]);
                        values.push(Number(((v[m] || 0) / 1024).toFixed(3)));
                    }
                    xName = 'Months'; title = 'Monthly traffic · ' + this.ty;
                    sub = 'Monthly totals stored by the router.';
                }

                this.chartTitle = title; this.chartXName = xName; this.chartSubnote = sub;

                if (chart) { chart.dispose(); chart = null; }
                var el = document.getElementById('ruUsageChart');
                if (!el) return;
                chart = echarts.init(el);
                chart.setOption({
                    color: ['#409eff'],
                    animationDuration: 250,
                    grid: { left: 58, right: 26, top: 46, bottom: 62 },
                    tooltip: {
                        trigger: 'axis',
                        formatter: function (params) {
                            var p = params[0];
                            if (p.value === null || p.value === undefined || p.value === '-') return p.axisValue + ': —';
                            return p.axisValue + ': ' + Number(p.value).toFixed(2) + ' GB';
                        }
                    },
                    xAxis: {
                        type: 'category', data: labels,
                        name: xName, nameLocation: 'middle', nameGap: 30,
                        nameTextStyle: { color: '#606266', fontSize: 12 },
                        axisLabel: { color: '#606266', interval: 0, fontSize: 11 }
                    },
                    yAxis: {
                        type: 'value', name: 'GB', nameLocation: 'end', nameGap: 12,
                        nameTextStyle: { color: '#606266', fontSize: 12 },
                        axisLabel: { color: '#606266' },
                        splitLine: { lineStyle: { color: '#ebeef5' } }
                    },
                    series: [{
                        type: 'bar', data: values, barMaxWidth: 18,
                        itemStyle: { borderRadius: [3, 3, 0, 0] }
                    }]
                }, true);
                if (!window.__ruResize) {
                    window.__ruResize = function () { if (chart) chart.resize(); };
                    window.addEventListener('resize', window.__ruResize);
                }
            }
        }
    });
});

X25PRO_RU_JS_EOF

cat > /tzwww/js/advance/advancedConfig.js <<'X25PRO_ADV_EOF'
$(document).ready(function(){var e=TAB.advance,l=[];Page.pageHideCheck(33)&&l.push({title:DOC.lbl.ddns,url:"html/advance/ddns.html"}),"2"!=Page.networkMode&&(Page.pageHideCheck(36)&&l.push({title:e.lockFreq,url:"html/advance/lockBand.html"}),Page.pageHideCheck(37)&&l.push({title:e.lockPhyCell,url:"html/advance/lockPhyCell.html"})),Page.pageHideCheck(98)&&l.push({title:DOC.lbl.ecgiLockEnable,url:"html/advance/pciLock.html"}),Page.pageHideCheck(169)&&l.push({title:TAB.advance.alg,url:"html/advance/alg.html"}),l.push({title:"IMEI Tool",url:"html/advance/imeiTool.html"}),l.push({title:"Router Usage",url:"html/advance/routerUsage.html"}),secondMenuClick(l,"ADVANCED_CONFIG")});
X25PRO_ADV_EOF
# the original advancedConfig.js has no trailing newline; strip the heredoc's
printf '%s' "$(cat /tzwww/js/advance/advancedConfig.js)" > /tzwww/js/advance/advancedConfig.js

# verify embedded files landed exactly (MD5 from the verified source files)
for spec in "e0b8f96b8990d73afca57842fa5eb430 /tzwww/cgi-bin/imei_tool.cgi"             "25fa1a522f07f6bea5750c2e41c96776 /tzwww/html/advance/imeiTool.html"             "4cf091d5f032365db6f07ba866b8381c /tzwww/js/advance/imeiTool.js"             "ccbb8ee8ca019c399e82c96fe027d520 /tzwww/js/advance/advancedConfig.js"             "694ff0316fec8561922d630bbdf4c149 /tzwww/cgi-bin/router_usage.cgi" "0609733fb2cd30615b17cc5358ff6405 /tzwww/html/advance/routerUsage.html" "17f62d6c5320b60b08b02ac026837e32 /tzwww/js/advance/routerUsage.js"; do
    set -- $spec
    got=$(md5sum "$2" | awk '{print $1}')
    if [ "$got" != "$1" ]; then
        echo "ERROR: MD5 mismatch for $2 (got $got, want $1). Aborting."
        exit 1
    fi
done
echo "[1/4] IMEI Tool + Router Usage UI files installed."


# ------------------------------------------------- 1b. vnstat hourly capture
if [ -x /usr/bin/vnstat ] && [ -f /etc/vnstat.conf ] && [ -f /etc/config/vnstat ]; then
    WAN_IF=$(ip route 2>/dev/null | awk '/^default/ {for(i=1;i<=NF;i++) if($i=="dev") {print $(i+1); exit}}')
    [ -n "$WAN_IF" ] || WAN_IF=ccmni2
    echo "vnstat WAN interface: $WAN_IF"
    mkdir -p /data/local/vnstat /data/local/imei_ui/root/etc/config
    cp /etc/vnstat.conf /data/local/imei_ui/root/etc/vnstat.conf
    sed -i 's|^[[:space:]]*DatabaseDir[[:space:]].*|DatabaseDir "/data/local/vnstat"|' /data/local/imei_ui/root/etc/vnstat.conf
    sed -i "s|^[[:space:]]*Interface[[:space:]].*|Interface \"$WAN_IF\"|" /data/local/imei_ui/root/etc/vnstat.conf
    cp /data/local/imei_ui/root/etc/vnstat.conf /etc/vnstat.conf
    cp /etc/config/vnstat /data/local/imei_ui/root/etc/config/vnstat
    grep -q "list interface '$WAN_IF'" /data/local/imei_ui/root/etc/config/vnstat || printf "\tlist interface '%s'\n" "$WAN_IF" >> /data/local/imei_ui/root/etc/config/vnstat
    cp /data/local/imei_ui/root/etc/config/vnstat /etc/config/vnstat
    /usr/bin/vnstat -u -i "$WAN_IF" >/dev/null 2>&1 || true
    echo "[1b/4] vnstat hourly collector configured for $WAN_IF (database in /data/local/vnstat)."
else
    echo "WARNING: vnstat not available — Router Usage hourly view will have no data."
fi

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
cp /tzwww/cgi-bin/router_usage.cgi       "$ROOT/tzwww/cgi-bin/"
cp /tzwww/html/advance/routerUsage.html "$ROOT/tzwww/html/advance/"
cp /tzwww/js/advance/routerUsage.js     "$ROOT/tzwww/js/advance/"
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

cat > /data/local/imei_ui/vnstat_update.sh <<'X25PRO_VNSTAT_UPDATE_EOF'
#!/bin/sh
# Keep the vnstat database used by the Router Usage hourly chart fresh.
while true; do
  IF=$(ip route 2>/dev/null | awk '/^default/ {for(i=1;i<=NF;i++) if($i=="dev") {print $(i+1); exit}}')
  [ -n "$IF" ] || IF=ccmni2
  /usr/bin/vnstat -u -i "$IF" >/dev/null 2>&1
  sleep 60
done
X25PRO_VNSTAT_UPDATE_EOF
chmod 755 /data/local/imei_ui/vnstat_update.sh

cat > /data/local/imei_ui/boot.sh <<'X25PRO_BOOT_EOF'
#!/bin/sh
cp -r /data/local/imei_ui/root/tzwww/. /tzwww/
chmod 755 /tzwww/cgi-bin/imei_tool.cgi
chmod 755 /tzwww/cgi-bin/router_usage.cgi
if [ -f /data/local/imei_ui/root/etc/vnstat.conf ]; then
  cp /data/local/imei_ui/root/etc/vnstat.conf /etc/vnstat.conf
  cp /data/local/imei_ui/root/etc/config/vnstat /etc/config/vnstat
  mkdir -p /data/local/vnstat
  [ -x /data/local/imei_ui/vnstat_update.sh ] && /data/local/imei_ui/vnstat_update.sh >/dev/null 2>&1 &
fi
cp /data/local/imei_ui/sysupgrade.tgz /data/sysupgrade.tgz
X25PRO_BOOT_EOF
chmod 755 /data/local/imei_ui/boot.sh

cd "$ROOT"
tar -czf /data/local/imei_ui/sysupgrade.tgz   etc/rc.local   tzwww/cgi-bin/imei_tool.cgi   tzwww/cgi-bin/router_usage.cgi   tzwww/html/advance/imeiTool.html   tzwww/html/advance/routerUsage.html   tzwww/js/advance/imeiTool.js   tzwww/js/advance/routerUsage.js   tzwww/js/advance/advancedConfig.js   tzwww/copyright
cp /data/local/imei_ui/sysupgrade.tgz /data/sysupgrade.tgz
sync
echo "[4/4] Persistence files written (/data/local/imei_ui, /data/sysupgrade.tgz)."
echo "SUCCESS: IMEI Tool + Router Usage + persistence + unlock fields installed."
echo "Now: follow README section 7 to close the root shell/DMZ, then reboot."
echo "Do not run a real System Upgrade before checking the note about /data/sysupgrade.tgz in README."

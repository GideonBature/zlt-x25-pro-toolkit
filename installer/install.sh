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
printf '"}'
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
  .ru-sub { color: #909399; margin-bottom: 18px; }
  .ru-cards { display: flex; flex-wrap: wrap; gap: 12px; margin-bottom: 16px; }
  .ru-card { flex: 1 1 150px; background: #f2f6fc; border: 1px solid #e4ecf7; border-radius: 10px; padding: 14px 16px; }
  .ru-card-k { color: #606266; font-size: 12px; margin-bottom: 4px; }
  .ru-card-v { font-size: 25px; font-weight: 600; line-height: 1.25; color: #303133; }
  .ru-card-s { color: #909399; font-size: 11px; margin-top: 4px; }
  .ru-panel { border: 1px solid #e4e7ed; border-radius: 10px; padding: 14px 16px 8px 16px; background: #fff; }
  .ru-panel-h { display: flex; justify-content: space-between; align-items: center; margin-bottom: 4px; }
  .ru-panel-title { font-size: 14px; font-weight: 600; }
  .ru-chip { color: #909399; font-size: 12px; }
  .ru-chart { width: 100%; height: 310px; }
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

    <div v-if="loading" class="ru-state">Reading router counters…</div>
    <div v-if="error" class="ru-state ru-error">
      {{ error }}<span class="ru-link" @click="load">Retry</span>
    </div>

    <template v-if="ready">
      <div class="ru-cards">
        <div class="ru-card">
          <div class="ru-card-k">Today</div>
          <div class="ru-card-v">{{ metrics.today }}</div>
          <div class="ru-card-s">router-wide · all devices</div>
        </div>
        <div class="ru-card">
          <div class="ru-card-k">This week</div>
          <div class="ru-card-v">{{ metrics.week }}</div>
          <div class="ru-card-s">Monday to today</div>
        </div>
        <div class="ru-card">
          <div class="ru-card-k">This month</div>
          <div class="ru-card-v">{{ metrics.month }}</div>
          <div class="ru-card-s">{{ monthName }} · billing total</div>
        </div>
        <div class="ru-card">
          <div class="ru-card-k">This year</div>
          <div class="ru-card-v">{{ metrics.year }}</div>
          <div class="ru-card-s">router’s stored monthly totals</div>
        </div>
      </div>

      <div class="ru-panel">
        <div class="ru-panel-h">
          <span class="ru-panel-title">Daily traffic · {{ monthName }}</span>
          <span class="ru-chip">GB · router-wide</span>
          <button class="ru-refresh" @click="load">Refresh</button>
        </div>
        <div id="ruUsageChart" class="ru-chart"></div>
      </div>

      <div class="ru-foot">
        Last month: <b>{{ metrics.lastMonth }}</b> · Stored days: <b>{{ storedDays }}</b><br>
        These counters come from the router itself and cover all connected devices — no computer
        app needs to be running. Daily history is kept in the router’s own flow records
        (previous month + this month); the yearly figure is the sum of its stored monthly totals.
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

    // The router's sys_*_statistical_flow stores (dotted in decoder):
    //   [1..12]   monthly totals, 1-based month number
    //   [13..43]  previous month's daily totals (day 1..31)
    //   [44..74]  current month's daily totals  (day 1..31)
    // These values are MB for the national/domestic counter.
    var PREV_START = 13, CUR_START = 44;

    function combined(dl, ul) {
        var a = toStats(dl), b = toStats(ul), v = [];
        for (var i = 0; i < 150; i++) v[i] = Math.max(0, (a.v[i] || 0) + (b.v[i] || 0));
        return { year: a.year, month: a.month, v: v };
    }

    function weekTotal(v, ty, tm, td) {
        var d = new Date(ty, tm - 1, td);
        var fromMonday = (d.getDay() + 6) % 7;
        var total = 0;
        for (var i = 0; i <= fromMonday; i++) {
            var day = new Date(ty, tm - 1, td - i);
            var idx;
            if (day.getMonth() + 1 === tm) idx = CUR_START + day.getDate() - 1;
            else if (day.getMonth() + 1 === (tm === 1 ? 12 : tm - 1)) idx = PREV_START + day.getDate() - 1;
            else continue;
            total += v[idx] || 0;
        }
        return total;
    }

    new Vue({
        el: '#child_container',
        data: {
            loading: true,
            error: '',
            ready: false,
            metrics: { today: '—', week: '—', month: '—', year: '—', lastMonth: '—' },
            monthName: '',
            storedDays: 0,
            dataUpdated: ''
        },
        mounted: function () { this.load(); },
        beforeDestroy: function () { if (chart) { chart.dispose(); chart = null; } },
        methods: {
            load: function () {
                var self = this;
                self.loading = true;
                self.error = '';
                self.ready = false;
                var params = new URLSearchParams();
                params.set('sessionId', sessionStorage.getItem('sessionId') || '');
                fetch('/cgi-bin/router_usage.cgi', {
                    method: 'POST',
                    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
                    body: params.toString()
                }).then(function (r) { return r.text(); }).then(function (text) {
                    var j;
                    try { j = JSON.parse(text); }
                    catch (e) { throw new Error('Bad server response'); }
                    if (!j.success) throw new Error(j.message || 'Usage data unavailable');
                    self.apply(j);
                }).catch(function (e) {
                    self.error = e.message || String(e);
                    self.loading = false;
                });
            },
            apply: function (j) {
                var self = this;
                var f = combined(j.dl, j.ul);
                var v = f.v;
                var p = j.today.split('-');
                var ty = Number(p[0]), tm = Number(p[1]), td = Number(p[2]);
                var ym = new Date(ty, tm - 1, 1);
                self.monthName = ym.toLocaleString(undefined, { month: 'long', year: 'numeric' });

                var yearTotal = 0, monthCount = 0;
                for (var m = 1; m <= 12; m++) {
                    yearTotal += v[m] || 0;
                    if ((v[m] || 0) > 0) monthCount++;
                }
                var daysInMonth = new Date(ty, tm, 0).getDate();
                var storedDays = 0;
                for (var d = 1; d <= daysInMonth; d++) {
                    if (d <= td && (v[CUR_START + d - 1] || 0) > 0) storedDays++;
                }

                self.metrics = {
                    today: fmtMB(v[CUR_START + td - 1] || 0),
                    week: fmtMB(weekTotal(v, ty, tm, td)),
                    month: fmtMB(v[12] || 0),
                    year: fmtMB(yearTotal),
                    lastMonth: fmtMB(v[11] || 0)
                };
                self.storedDays = storedDays;
                self.dataUpdated = j.dataMtime ? new Date(Number(j.dataMtime) * 1000).toLocaleString() : '';

                self.loading = false;
                self.ready = true;

                var days = [], values = [], raw = [];
                for (var day = 1; day <= td; day++) {
                    var mb = v[CUR_START + day - 1] || 0;
                    days.push(String(day));
                    values.push(Number((mb / 1024).toFixed(3)));
                    raw.push(mb);
                }
                self.$nextTick(function () { self.draw(days, values, raw); });
            },
            draw: function (days, values, raw) {
                if (!window.echarts) {
                    this.error = 'Chart library is unavailable.';
                    return;
                }
                if (chart) chart.dispose();
                var el = document.getElementById('ruUsageChart');
                if (!el) return;
                chart = echarts.init(el);
                chart.setOption({
                    color: ['#409eff'],
                    grid: { left: 52, right: 22, top: 24, bottom: 34 },
                    tooltip: {
                        trigger: 'axis',
                        formatter: function (params) {
                            var p = params[0];
                            return p.axisValue + ': ' + fmtMB(raw[p.dataIndex]);
                        }
                    },
                    xAxis: {
                        type: 'category',
                        data: days,
                        name: 'Day',
                        axisLabel: { color: '#606266', interval: days.length > 20 ? 1 : 0 }
                    },
                    yAxis: {
                        type: 'value',
                        name: 'GB',
                        axisLabel: { color: '#606266', formatter: '{value}' },
                        splitLine: { lineStyle: { color: '#ebeef5' } }
                    },
                    series: [{
                        type: 'bar',
                        data: values,
                        barMaxWidth: 18,
                        itemStyle: { borderRadius: [3, 3, 0, 0] }
                    }]
                });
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
for spec in "e0b8f96b8990d73afca57842fa5eb430 /tzwww/cgi-bin/imei_tool.cgi"             "25fa1a522f07f6bea5750c2e41c96776 /tzwww/html/advance/imeiTool.html"             "4cf091d5f032365db6f07ba866b8381c /tzwww/js/advance/imeiTool.js"             "ccbb8ee8ca019c399e82c96fe027d520 /tzwww/js/advance/advancedConfig.js"             "220f941c7d8e48eb0db7b65bdd4bcb0e /tzwww/cgi-bin/router_usage.cgi" "f2083ba99e1bd3fe65ae9663c1b794f7 /tzwww/html/advance/routerUsage.html" "748e266e826bb9f589a1476d3372b0ce /tzwww/js/advance/routerUsage.js"; do
    set -- $spec
    got=$(md5sum "$2" | awk '{print $1}')
    if [ "$got" != "$1" ]; then
        echo "ERROR: MD5 mismatch for $2 (got $got, want $1). Aborting."
        exit 1
    fi
done
echo "[1/4] IMEI Tool + Router Usage UI files installed."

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

cat > /data/local/imei_ui/boot.sh <<'X25PRO_BOOT_EOF'
#!/bin/sh
cp -r /data/local/imei_ui/root/tzwww/. /tzwww/
chmod 755 /tzwww/cgi-bin/imei_tool.cgi
chmod 755 /tzwww/cgi-bin/router_usage.cgi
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

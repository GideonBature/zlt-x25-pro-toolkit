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

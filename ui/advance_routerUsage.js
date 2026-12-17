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

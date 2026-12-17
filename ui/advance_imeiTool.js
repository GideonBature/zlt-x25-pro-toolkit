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

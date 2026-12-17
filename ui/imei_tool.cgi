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

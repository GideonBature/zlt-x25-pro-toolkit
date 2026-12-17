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

#!/bin/sh
# Keep the vnstat database used by the Router Usage hourly chart fresh.
while true; do
  IF=$(ip route 2>/dev/null | awk '/^default/ {for(i=1;i<=NF;i++) if($i=="dev") {print $(i+1); exit}}')
  [ -n "$IF" ] || IF=ccmni2
  /usr/bin/vnstat -u -i "$IF" >/dev/null 2>&1
  sleep 60
done

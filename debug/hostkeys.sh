#!/bin/bash
# Presses the keys the guest asks for on its serial port ("HOSTKEYS a b tab").
done=0
while sleep 0.3; do
  n=$(grep -ac '^HOSTKEYS ' serial.log 2>/dev/null || true); n=${n:-0}
  while [ "$done" -lt "$n" ]; do
    done=$((done + 1))
    for k in $(grep -a '^HOSTKEYS ' serial.log | sed -n "${done}p" | tr -d '\r' | cut -d' ' -f2-); do
      echo "sendkey $k 60" | socat - unix-connect:keys.sock >/dev/null 2>&1; sleep 0.25
    done
  done
done

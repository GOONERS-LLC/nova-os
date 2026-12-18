#!/bin/bash
# Starts the test machine with /mnt/disk.img and runs a script of this commit in it as root.
#   vm.sh <name> <script> <time limit> [more qemu options]
# The script replaces nova-selftest (systemd takes it from the machine's settings), writes to the serial
# port (<name>.log) and asks for key presses there ("HOSTKEYS meta_l-x"). Pictures go to shots/<name>-*.
set -uo pipefail
name=$1 script=$2 limit=$3; shift 3
mkdir -p shots; rm -f mon.sock keys.sock "$name.log"; touch "$name.log"
dropin=$(printf '[Service]\nImportCredential=nova.script\nTimeoutStartSec=infinity\nExecStart=\nExecStart=/bin/bash %%d/nova.script\n' | base64 -w0)
timeout "$limit" qemu-system-x86_64 -enable-kvm -cpu host -smp 4 -m 9216 -machine q35 \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd -drive if=pflash,format=raw,file=vars.fd \
  -drive if=none,id=disk,format=raw,cache=unsafe,discard=unmap,file=/mnt/disk.img -device virtio-blk-pci,drive=disk,bootindex=2 \
  -smbios type=11,value=io.systemd.credential:nova.selftest=1 \
  -fw_cfg "name=opt/io.systemd.credentials/nova.script,file=$script" \
  -smbios "type=11,value=io.systemd.credential.binary:systemd.unit-dropin.nova-selftest.service=$dropin" \
  -device virtio-vga -display none -monitor unix:mon.sock,server,nowait \
  -chardev socket,id=keys,path=keys.sock,server=on,wait=off -mon chardev=keys,mode=readline \
  -audiodev none,id=snd -device intel-hda -device hda-duplex,audiodev=snd \
  -nic user,model=virtio -serial "file:$name.log" "$@" &
vm=$!
( pressed=0
  while kill -0 $vm 2>/dev/null; do
    sleep 0.2
    asked=$(grep -ac '^HOSTKEYS ' "$name.log" || true)
    while [ "$pressed" -lt "${asked:-0}" ]; do
      pressed=$((pressed + 1))
      for k in $(grep -a '^HOSTKEYS ' "$name.log" | sed -n "${pressed}p" | tr -d '\r' | cut -d' ' -f2-); do
        echo "sendkey $k 60" | socat - unix-connect:keys.sock >/dev/null 2>&1; sleep 0.2
      done
    done
  done ) &
( i=0
  while kill -0 $vm 2>/dev/null; do
    sleep 15; i=$((i + 1))
    echo "screendump $PWD/$name.ppm" | socat - unix-connect:mon.sock >/dev/null 2>&1; sleep 1
    [ -s "$name.ppm" ] && convert "$name.ppm" -resize 50% "shots/$name-$(printf %03d $i).png"
  done ) &
wait $vm; code=$?
rm -f "$name.ppm"; cat "$name.log"; echo "the machine ended with $code"

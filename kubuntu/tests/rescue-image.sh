#!/bin/bash
# Makes a small Ubuntu 26.04 disk laid out as Nova OS is, with the real updater, rescue and boot menu.
# The desktop is a stand-in, so this test takes minutes. Usage: sudo rescue-image.sh <disk.img>
set -euxo pipefail
# In a mount space of its own: a service that starts meanwhile would otherwise keep the disk mounted, and the
# virtual machine would start from a half-written one.
[ -n "${NOVA_OWN_MOUNTS:-}" ] || exec env NOVA_OWN_MOUNTS=1 unshare --mount --propagation private bash "$0" "$@"
img=$(realpath -m "$1"); src=$(realpath "$(dirname "$0")/.."); m=/mnt/nova-rescue
truncate -s 32G "$img"
sgdisk -n1:0:+300M -t1:ef00 -n2:0:0 -t2:8300 "$img"
loop=$(losetup -Pf --show "$img"); trap 'umount -R $m 2>/dev/null || true; losetup -d $loop' EXIT
udevadm settle
mkfs.vfat -F32 "${loop}p1"; mkfs.btrfs -q "${loop}p2"
mkdir -p $m; mount "${loop}p2" $m; btrfs subvolume create $m/@; btrfs subvolume create $m/@home; umount $m
mount -o subvol=@ "${loop}p2" $m
c=$(docker create ubuntu:26.04); docker export "$c" | tar -x -C $m; docker rm "$c"
mkdir -p $m/home $m/boot/efi; mount -o subvol=@home "${loop}p2" $m/home; mount "${loop}p1" $m/boot/efi
disk=$(blkid -s UUID -o value "${loop}p2"); esp=$(blkid -s UUID -o value "${loop}p1")
printf 'UUID=%s / btrfs subvol=/@,defaults 0 0\nUUID=%s /home btrfs subvol=/@home,defaults 0 0\nUUID=%s /boot/efi vfat umask=0077 0 1\n' "$disk" "$disk" "$esp" > $m/etc/fstab
mount --rbind /dev $m/dev; mount --make-rslave $m/dev; mount -t proc proc $m/proc; mount --rbind /sys $m/sys; mount --make-rslave $m/sys
rm -f $m/etc/resolv.conf; echo 'nameserver 1.1.1.1' > $m/etc/resolv.conf
printf '#!/bin/sh\nexit 101\n' > $m/usr/sbin/policy-rc.d; chmod 755 $m/usr/sbin/policy-rc.d
chroot $m env DEBIAN_FRONTEND=noninteractive sh -c 'apt-get update -qq && apt-get install -y -qq --no-install-recommends \
  initramfs-tools linux-image-virtual systemd-sysv systemd-resolved dbus libpam-systemd btrfs-progs grub-efi-amd64-signed shim-signed grub-common grub2-common \
  udev kmod python3 curl zstd ca-certificates polkitd' >/dev/null
rm -f $m/usr/sbin/policy-rc.d
cp -r --no-preserve=ownership "$src/files/usr/local/lib/nova" $m/usr/local/lib/
install -m755 "$src"/files/usr/local/sbin/nova-* $m/usr/local/sbin/
install -m755 "$src/files/etc/grub.d/09_nova" $m/etc/grub.d/; chmod -x $m/etc/grub.d/{10_linux*,30_*} 
mkdir -p $m/etc/nova-os; cp "$src/files/etc/nova-os/update-source" $m/etc/nova-os/; echo 20260101.1 > $m/etc/nova-os/version
cp "$src"/files/etc/systemd/system/{nova-boot-check,nova-first-start}.service $m/etc/systemd/system/
cp "$src/files/etc/apt/apt.conf.d/90nova-update" $m/etc/apt/apt.conf.d/
printf 'GRUB_DISTRIBUTOR=Kubuntu\nGRUB_CMDLINE_LINUX_DEFAULT=""\nGRUB_CMDLINE_LINUX="console=ttyS0"\n' > $m/etc/default/grub
# The stand-in desktop: a signed-in user running programs with the names that are looked for.
chroot $m userdel -r ubuntu || true      # the container image has its own user 1000
chroot $m useradd -m -u 1000 -s /bin/bash owner; echo 'owner:first' | chroot $m chpasswd
mkdir -p $m/opt/desk $m/usr/share/linda; cp $m/usr/bin/sleep $m/opt/desk/plasmashell 2>/dev/null || true
printf '#!/usr/bin/python3\nimport time\ntime.sleep(1e6)\n' > $m/usr/share/linda/linda.py
cat > $m/opt/desk/start <<'S'
#!/bin/bash
python3 /usr/share/linda/linda.py &
exec -a plasmashell python3 -c 'import ctypes, time; ctypes.CDLL(None).prctl(15, b"plasmashell"); time.sleep(1e6)'
S
chmod 755 $m/opt/desk/start
cat > $m/etc/systemd/system/desk.service <<'S'
[Service]
User=owner
PAMName=login
TTYPath=/dev/tty7
StandardInput=tty
ExecStart=/opt/desk/start
[Install]
WantedBy=multi-user.target
S
cp "$src/tests/rescue-driver.sh" $m/opt/desk/driver; chmod 755 $m/opt/desk/driver
printf '[Unit]\nAfter=multi-user.target\n[Service]\nExecStart=/opt/desk/driver\nStandardOutput=append:/home/driver.log\nStandardError=append:/home/driver.log\n[Install]\nWantedBy=graphical.target\n' > $m/etc/systemd/system/driver.service
chroot $m systemctl enable desk driver nova-boot-check nova-first-start; chroot $m systemctl set-default graphical.target
chroot $m systemctl mask serial-getty@ttyS0    # its sign-in prompt would hang up the line the driver writes to
mkdir -p $m/var/log/journal $m/var/lib/nova-os; touch $m/var/lib/nova-os/first-start-done
# Payloads for the updates under test.
pay() { local v=$1 body=$2 d; d=$(mktemp -d); mkdir -p "$d/kubuntu" "$m/home/rel/$v"; printf '#!/bin/bash\nset -e\n[ "$1" = update ]\n%s\n' "$body" > "$d/kubuntu/apply.sh"
  tar --zstd -cf "$m/home/rel/$v/nova-payload-$v.tar.zst" -C "$d" kubuntu
  printf '{"version": "%s", "packages": "20261218T000000Z", "sha256": "%s"}\n' "$v" "$(sha256sum "$m/home/rel/$v/nova-payload-$v.tar.zst" | cut -d' ' -f1)" > "$m/home/rel/$v/release.json"; rm -rf "$d"; }
pay 20260102.1 'echo two > /etc/marker; update-grub; [ "$(findmnt -no FSTYPE /)" = btrfs ]'
pay 20260103.1 'echo three > /etc/marker; printf "#!/bin/sh\nexit 1\n" > /opt/desk/start'
pay 20260104.1 'k=$(readlink -f /boot/vmlinuz); truncate -s 4096 "$k"'
pay 20260105.1 'echo five > /etc/marker; exit 1'
pay 20260106.1 'echo six > /etc/marker'
chroot $m grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=ubuntu --uefi-secure-boot --no-nvram
mkdir -p $m/boot/efi/EFI/BOOT; cp $m/boot/efi/EFI/ubuntu/shimx64.efi $m/boot/efi/EFI/BOOT/BOOTX64.EFI; cp $m/boot/efi/EFI/ubuntu/grubx64.efi $m/boot/efi/EFI/BOOT/
chroot $m update-grub; chroot $m nova-boot-menu
cat $m/boot/efi/EFI/ubuntu/grub.cfg; ls -l $m/boot; test -s $m/boot/initrd.img; test -s $m/etc/nova-os/esp-uuid
trap - EXIT; umount -R $m; losetup -d $loop
# Closed for good?
for _ in $(seq 50); do losetup -j "$img" | grep -q . || exit 0; sleep 0.1; done
echo "The disk is still in use"; exit 1

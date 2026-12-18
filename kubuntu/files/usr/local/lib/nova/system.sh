# Shared by nova-update, nova-boot-check and nova-first-start. The disk is one Btrfs partition:
#   @            the system that starts            @home       the owner's files, never rolled back
#   @nova-good   the last version that worked      @nova-next  an update while it is being made
#   @nova-failed the update that did not start, until the next update
# What GRUB must know is in a GRUB environment file on the EFI partition, as GRUB cannot write to Btrfs:
#   nova_pending=1  the system in @ has not been seen working yet
#   nova_tries=N    how often it was started since
#   nova_rescued=1  GRUB started @nova-good because of that
ENV=/boot/efi/EFI/nova/state.env
STATE=/var/lib/nova-os
TOP=/run/nova-os/top

say() { echo "$*"; }
die() { echo "$1" >&2; exit "${2:-1}"; }
env_get() { grub-editenv "$ENV" list 2>/dev/null | sed -n "s/^$1=//p"; }
env_set() { mkdir -p "$(dirname "$ENV")"; [ -e "$ENV" ] || grub-editenv "$ENV" create; grub-editenv "$ENV" set "$@"; sync -f "$ENV"; }
running_subvol() { findmnt -no OPTIONS / | tr ',' '\n' | sed -n 's#^subvol=/##p'; }
supported() { [ "$(findmnt -no FSTYPE /)" = btrfs ] && case "$(running_subvol)" in @|@nova-good) true ;; *) false ;; esac; }
mount_top() {
  mkdir -p "$TOP"
  mountpoint -q "$TOP" || mount -t btrfs -o subvolid=5 "UUID=$(findmnt -no UUID /)" "$TOP"
}
umount_top() { mountpoint -q "$TOP" && umount "$TOP"; return 0; }
drop_subvol() {     # with the subvolumes that snapd or systemd may have made in it
  [ -e "$TOP/$1" ] || return 0
  case "$1" in @nova-good|@nova-next|@nova-failed) ;; *) die "refused to delete $1" ;; esac
  [ "$(running_subvol)" != "$1" ] || die "refused to delete the running system"
  btrfs subvolume delete -R "$TOP/$1" >/dev/null
}
root_in_fstab() {   # root_in_fstab <system folder> <subvolume>
  awk -v s="$2" '$2 == "/" { gsub(/subvol=[^,[:space:]]+/, "subvol=/" s) } { print }' "$1/etc/fstab" > "$1/etc/fstab.nova"
  grep -qE "[[:space:]]/[[:space:]].*subvol=/$2([,[:space:]]|\$)" "$1/etc/fstab.nova" || { rm -f "$1/etc/fstab.nova"; return 1; }
  chmod 644 "$1/etc/fstab.nova"; mv "$1/etc/fstab.nova" "$1/etc/fstab"
}
version_of() { cat "$1/etc/nova-os/version" 2>/dev/null || echo unknown; }

#!/bin/bash
# Runs inside the test disk at every start and plays the owner. /home/phase says how far it is.
. /usr/local/lib/nova/system.sh
p=$(cat /home/phase 2>/dev/null || echo 0); v=$(version_of /); s=$(running_subvol)
echo "RESCUE phase $p: version $v in $s, pending=$(env_get nova_pending) tries=$(env_get nova_tries) rescued=$(env_get nova_rescued)"
fail() { echo "RESCUE-FAIL phase $p: $*";  sync; tail -n 30 $STATE/update.log 2>/dev/null; journalctl -b --no-pager -u nova-boot-check -u nova-first-start -u desk | tail -n 40; sync; systemctl poweroff; exit 1; }
must() { local what=$1; shift; "$@" && echo "ok: $what" || fail "$what"; }
wait_for() { for _ in $(seq 180); do "$@" >/dev/null 2>&1 && return 0; sleep 1; done; return 1; }
is() { [ "$1" = "$2" ]; }
settled() { [ "$(env_get nova_pending)" = 0 ]; }
next() { echo "$1" > /home/phase; sync; systemctl reboot; exit 0; }
update() { NOVA_RELEASE_DIR=/home/rel/$1 nova-update "${2:-now}"; }
case $p in
0) must "first start is version 1 in @" is "$v $s" "20260101.1 @"
   sleep 1; echo "my work" > /home/owner/document
   must "a newer version is found" sh -c "NOVA_RELEASE_DIR=/home/rel/20260102.1 nova-update --check | grep -q 20260102.1"
   r=0; update 20260105.1 || r=$?
   must "an update that cannot be installed says so" is $r 6
   must "and changes nothing" sh -c "[ ! -e /etc/marker ] && [ ! -e /run/nova-os/ready ] && [ ! -d /run/nova-os/top/@ ]"
   must "a good update installs" update 20260102.1
   must "the running system is untouched" test ! -e /etc/marker
   must "the waiting update can be dropped" nova-update --drop
   must "dropping puts @ back" is "$(running_subvol)" @
   must "the good update installs again" update 20260102.1
   mkdir -p /etc/NetworkManager/system-connections; echo wifi > /etc/NetworkManager/system-connections/new
   echo 'owner:second' | chpasswd; grep ^owner: /etc/shadow | cut -d: -f2 > /home/hash
   next 1 ;;
1) must "the update started" is "$v $s" "20260102.1 @"
   must "its change is there" is "$(cat /etc/marker)" two
   must "the document is there" is "$(cat /home/owner/document)" "my work"
   must "the new Wi-Fi password came along" test -s /etc/NetworkManager/system-connections/new
   must "the new sign-in password came along" is "$(grep ^owner: /etc/shadow | cut -d: -f2)" "$(cat /home/hash)"
   must "it is marked as working" wait_for settled
   echo "more work" >> /home/owner/document
   must "a version without a desktop installs" update 20260103.1; next 2 ;;
2|3) must "the broken version started" is "$v $s" "20260103.1 @"
   sleep 45; must "it is not marked as working" is "$(env_get nova_pending)" 1; next $((p + 1)) ;;
4) must "the third start is the last version that worked" is "$v $s" "20260102.1 @nova-good"
   must "it repairs itself" wait_for test -e /run/nova-os-rescued
   must "the document is complete" is "$(wc -l < /home/owner/document)" 2
   must "the daily update skips the broken version" sh -c "NOVA_RELEASE_DIR=/home/rel/20260103.1 nova-update --auto | grep -q 'did not work'"
   next 5 ;;
5) must "the good version is the system again" is "$v $s" "20260102.1 @"
   must "settled" wait_for settled
   must "a version with a damaged kernel installs" update 20260104.1; next 6 ;;
6) must "a damaged kernel starts the last version that worked at once" is "$v $s" "20260102.1 @nova-good"
   must "it repairs itself" wait_for test -e /run/nova-os-rescued; next 7 ;;
7) must "the good version is the system again" is "$v $s" "20260102.1 @"
   must "a newer good version installs" update 20260106.1; next 8 ;;
8) must "the newest version started" is "$v $s $(cat /etc/marker)" "20260106.1 @ six"
   must "it is marked as working" wait_for settled
   must "the old one is kept" sh -c '. /usr/local/lib/nova/system.sh; mount_top; r=$(version_of $TOP/@nova-good); umount_top; [ "$r" = 20260102.1 ]'
   must "the document is complete" is "$(wc -l < /home/owner/document)" 2
   echo RESCUE-PASS; sync; systemctl poweroff ;;
esac

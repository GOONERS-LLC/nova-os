#!/bin/bash
# Collects what apply.sh needs, for the live image and for an update.
#   payload.sh <new folder> <clipboard folder> <nova-settings folder>
# The last two are built by nova-clipboard.yml and nova-settings.yml.
set -euo pipefail
out=$1; repo=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$out/kubuntu" "$out/nixos/apps"
cp -r "$repo/kubuntu/files" "$repo/kubuntu/live" "$repo/kubuntu/apply.sh" "$out/kubuntu/"
cp -r "$repo/nixos/scripts" "$repo/nixos/files" "$out/nixos/"
rm -f "$out"/nixos/files/grub/preview* "$out"/nixos/files/plymouth/preview*
cp -r "$repo/nixos/apps/nova-audio" "$repo/nixos/apps/clipboard-history" "$out/nixos/apps/"
cp -r "$2" "$out/clipboard"
cp -r "$3" "$out/nova-settings"
test -f "$out/clipboard/clipboard-history"; test -f "$out/nova-settings/usr/bin/nova-settings"

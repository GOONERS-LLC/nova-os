#!/bin/bash
# A disk with two updates for the installed test machine: 1 is this commit, 2 is one whose Linda is broken.
#   update-disk.sh <disk.img> <clipboard folder> <nova-settings folder>
set -euxo pipefail
here=$(cd "$(dirname "$0")/.." && pwd); t=$(mktemp -d)
# Ubuntu's package archive as it was this morning, like a real release.
moment=$(date -u -d '-6 hours' +%Y%m%dT%H0000Z)
bash "$here/payload.sh" "$t/one" "$2" "$3"
mkdir -p "$t/two/kubuntu"
printf '#!/bin/bash\nset -e\n[ "$1" = update ]\nrm /usr/local/bin/linda\n' > "$t/two/kubuntu/apply.sh"
n=1
for p in one two; do
  v=20991231.$n; mkdir -p "$t/rel/$n"
  tar --zstd -cf "$t/rel/$n/nova-payload-$v.tar.zst" -C "$t/$p" .
  printf '{"version": "%s", "packages": "%s", "sha256": "%s"}\n' "$v" "$moment" "$(sha256sum "$t/rel/$n/nova-payload-$v.tar.zst" | cut -d' ' -f1)" > "$t/rel/$n/release.json"
  n=2
done
cp -r "$t/rel/1" tested-update       # what a release publishes, when the test passes
truncate -s 1G "$1"; mkfs.ext4 -q -L NOVAREL -d "$t/rel" "$1"

"""Where Nova OS can be installed. Used by nova-install, which asks, and by the installer's novadisk step,
which prepares the chosen place. Only places without the owner's files are offered: blank partitions, free
space, empty disks, empty Windows partitions and old Linux partitions.

  python3 nova_disks.py list            the places, one per line: id, tab, text
  python3 nova_disks.py choose <id>     remembers the choice for the installer
"""
import json
import os
import subprocess
import sys
import tempfile
import time

CHOICE = "/run/nova-install.json"
SMALLEST = 40 * 10**9
ESP = "c12a7328-f81f-11d2-ba4b-00a0c93ec93b"
LINUX = "0fc63daf-8483-4772-8e79-3d69d8477de4"
LINUX_FS = {"ext2", "ext3", "ext4", "btrfs", "xfs", "f2fs"}
WINDOWS_OWN = {"system volume information", "$recycle.bin", "desktop.ini"}


def out(*command):
    return subprocess.run(command, check=True, capture_output=True, text=True).stdout


def size(n):
    return f"{n / 10**9:.0f} GB"


def mounted(device):
    return bool(device.get("mountpoints") and any(device["mountpoints"])) or any(mounted(c) for c in device.get("children", []))


def empty_ntfs(path):
    """True only when the partition was opened and holds nothing but what Windows puts on every disk."""
    folder = tempfile.mkdtemp()
    try:
        subprocess.run(["mount", "-o", "ro", "-t", "ntfs3", path, folder], check=True, capture_output=True)
    except subprocess.CalledProcessError:
        os.rmdir(folder)
        return False
    try:
        return all(name.lower() in WINDOWS_OWN for name in os.listdir(folder))
    finally:
        subprocess.run(["umount", folder], check=True)
        os.rmdir(folder)


def disks():
    columns = "NAME,PATH,TYPE,SIZE,MODEL,RM,RO,TRAN,PTTYPE,FSTYPE,LABEL,PARTN,PARTUUID,PARTTYPE,PARTLABEL,UUID,MOUNTPOINTS"
    found = json.loads(out("lsblk", "-J", "-b", "-o", columns))["blockdevices"]
    return [d for d in found if d["type"] == "disk" and not d["ro"] and not d["rm"] and d.get("tran") != "usb"
            and not d["name"].startswith(("zram", "loop", "ram"))]


def places():
    """A list of {id, text, kind, disk, ...}. The id changes when the disk changes."""
    result = []
    for disk in disks():
        name = (disk.get("model") or disk["name"]).strip()
        parts = [p for p in disk.get("children", []) if p["type"] == "part"]
        if not parts and not disk.get("fstype") and not disk.get("pttype"):
            if disk["size"] >= SMALLEST:
                result.append({"id": f"disk:{disk['path']}:{disk['size']}", "kind": "disk", "disk": disk["path"],
                               "text": f"Empty disk {name}, {size(disk['size'])}", "lost": "The whole disk is used."})
            continue
        if disk.get("pttype") != "gpt":
            continue
        for p in parts:
            if p["size"] < SMALLEST or mounted(p) or (p.get("parttype") or "").lower() == ESP:
                continue
            fs = (p.get("fstype") or "").lower()
            label = p.get("label") or ""
            if not fs:
                what, lost = "Blank partition", "It is blank, so nothing is lost."
            elif fs in LINUX_FS:
                what = "Nova OS partition" if label == "nova-os" else "Linux partition"
                lost = "Everything on this partition is erased."
            elif fs == "ntfs" and empty_ntfs(p["path"]):
                what, lost = "Empty Windows partition", "It has no files on it."
            else:
                continue        # Windows, BitLocker, and anything that may hold files
            result.append({"id": f"part:{p['partuuid']}:{p['size']}", "kind": "part", "disk": disk["path"], "device": p["path"],
                           "number": p["partn"], "lost": lost,
                           "text": f"{what}{' ' + label if label else ''}, number {p['partn']}, {size(p['size'])}, on {name}"})
        for line in out("sfdisk", "--bytes", "-F", disk["path"]).splitlines():
            f = line.split()
            if len(f) == 4 and all(x.isdigit() for x in f) and int(f[3]) >= SMALLEST:
                result.append({"id": f"free:{disk['path']}:{f[0]}:{f[1]}", "kind": "free", "disk": disk["path"], "start": int(f[0]),
                               "end": int(f[1]), "text": f"Free space, {size(int(f[3]))}, on {name}", "lost": "It is unused, so nothing is lost."})
    return result


def settle(path):
    subprocess.run(["udevadm", "settle"], check=False)
    for _ in range(50):
        if os.path.exists(path):
            return
        time.sleep(0.1)
    raise RuntimeError(f"{path} did not appear")


def new_partition(disk, start, end, kind, label):
    """Makes a partition and gives its device."""
    before = {p["path"] for d in disks() if d["path"] == disk for p in d.get("children", [])}
    subprocess.run(["sgdisk", f"--new=0:{start}:{end}", f"--typecode=0:{kind}", f"--change-name=0:{label}", disk], check=True, capture_output=True, text=True)
    subprocess.run(["partprobe", disk], check=False)
    subprocess.run(["udevadm", "settle"], check=False)
    for _ in range(50):
        new = {p["path"] for d in disks() if d["path"] == disk for p in d.get("children", [])} - before
        if len(new) == 1:
            return new.pop()
        time.sleep(0.1)
    raise RuntimeError(f"the new partition on {disk} did not appear")


def prepare(choice):
    """Makes the Btrfs partition. Gives (root device, EFI partition device)."""
    now = next((p for p in places() if p["id"] == choice["id"]), None)
    if now is None:
        raise RuntimeError("The disk has changed since the place was chosen.")
    disk = now["disk"]
    if now["kind"] == "disk":
        subprocess.run(["sgdisk", "--clear", disk], check=True, capture_output=True, text=True)
        efi = new_partition(disk, "0", "+512M", "ef00", "EFI system partition")
        subprocess.run(["mkfs.vfat", "-F", "32", efi], check=True, capture_output=True, text=True)
        root = new_partition(disk, "0", "0", "8300", "Nova OS")
    else:
        def esp(d):
            return [p["path"] for p in d.get("children", []) if (p.get("parttype") or "").lower() == ESP and (p.get("fstype") or "") == "vfat"]
        everything = disks()
        found = [e for d in everything if d["path"] == disk for e in esp(d)] or [e for d in everything for e in esp(d)]
        if not found:
            raise RuntimeError("There is no EFI partition to start from.")
        efi = found[0]
        if now["kind"] == "free":
            root = new_partition(disk, str(now["start"]), str(now["end"]), "8300", "Nova OS")
        else:
            root = now["device"]
            subprocess.run(["sfdisk", "--part-type", disk, str(now["number"]), LINUX], check=True, capture_output=True, text=True)
            subprocess.run(["sfdisk", "--part-label", disk, str(now["number"]), "Nova OS"], check=True, capture_output=True, text=True)
    settle(root)
    subprocess.run(["wipefs", "--all", root], check=True, capture_output=True, text=True)
    subprocess.run(["mkfs.btrfs", "--force", "--label", "nova-os", root], check=True, capture_output=True, text=True)
    subprocess.run(["udevadm", "settle"], check=False)
    return root, efi


def main():
    if sys.argv[1:] == ["list"]:
        for p in places():
            print(f"{p['id']}\t{p['text']}\t{p['lost']}")
    elif len(sys.argv) == 3 and sys.argv[1] == "choose":
        choice = next((p for p in places() if p["id"] == sys.argv[2]), None)
        if choice is None:
            sys.exit("That place is not there.")
        with open(CHOICE, "w", encoding="utf-8") as f:
            json.dump(choice, f)
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()

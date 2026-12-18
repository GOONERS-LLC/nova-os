"""Makes the Nova OS partition and tells the next steps about it, in the form the partition page would."""
import json
import os
import subprocess
import sys

import libcalamares

sys.path.insert(0, "/usr/local/lib/nova")
import nova_disks


def pretty_name():
    return "Preparing the disk for Nova OS."


def describe(device, mount_point, fs, ours):
    def ask(column):
        return subprocess.run(["blkid", "-c", "/dev/null", "-p", "-s", column, "-o", "value", device], capture_output=True, text=True).stdout.strip()
    return {"device": device, "mountPoint": mount_point, "fs": fs, "fsName": fs, "uuid": ask("UUID"), "claimed": ours,
            "partlabel": ask("PART_ENTRY_NAME"), "partuuid": ask("PART_ENTRY_UUID"), "parttype": ask("PART_ENTRY_TYPE"), "partattrs": 0, "features": {}}


def run():
    try:
        with open(nova_disks.CHOICE, encoding="utf-8") as f:
            choice = json.load(f)
        root, efi = nova_disks.prepare(choice)
    except subprocess.CalledProcessError as e:
        return "The disk could not be prepared", f"{' '.join(e.cmd)}: {e.stderr}"
    except (OSError, ValueError, RuntimeError) as e:
        return "The disk could not be prepared", str(e)
    partitions = [describe(root, "/", "btrfs", True), describe(efi, "/boot/efi", "fat32", choice["kind"] == "disk")]
    if not all(p["uuid"] for p in partitions):
        return "The disk could not be prepared", "A new file system has no identifier."
    gs = libcalamares.globalstorage
    gs.insert("partitions", partitions)
    gs.insert("partitionChoices", {"swap": "file"})
    gs.insert("firmwareType", "efi" if os.path.isdir("/sys/firmware/efi") else "bios")
    gs.insert("efiSystemPartition", "/boot/efi")
    gs.insert("bootLoader", {"installPath": choice["disk"]})
    return None

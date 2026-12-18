# Nova OS on Kubuntu: look, updates, rescue, Nova Settings

Approved 2026-12-18. Base: Kubuntu 26.04 LTS, Plasma on Wayland, Linda as the screen reader.

## Why

Installed computers must receive fixes to Linda and the Nova apps without a new stick, must never be
left unable to start by an update, and must look much more like macOS. The owner uses a screen reader,
so nothing may depend on seeing the boot menu.

## Goals

1. Menu bar and dock that look like macOS, with every part readable by Linda.
2. Nova OS Update: daily on the charger, and "Update now".
3. The last version that worked stays on the disk and starts by itself when a new one fails.
4. The old Nova boot menu: Nova OS, Last version that worked, Windows.
5. Nova logos where KDE and Kubuntu logos are shown.
6. Nova Settings: one app with every KDE setting and the Nova settings.

Not goals: changing the keyboard shortcuts, replacing KDE apps that are not named here.
A failure even if it works: an update that loses documents, or a screen that Linda cannot read.

## Order

Look, updater and rescue, boot menu and logos, Nova Settings, full VM test, then one new stick image.
No stick image is published before all of it passes. Images made by CI before that are for tests only.

## Approaches for keeping the last working version

- Btrfs snapshots (chosen): the system and the home folder are separate subvolumes on one partition.
  A snapshot shares unchanged files, takes seconds, and includes the kernel. Needs a fresh install.
- Two system partitions (A/B): simple to start, but every update writes a whole system and uses twice the space.
- Package downgrades: no extra space, but cannot repair a system that does not start.

## Updates

- `nova-release` style rule, on a branch for Kubuntu: it moves only after the VM tests pass on that commit.
- An update is: snapshot the running system, then Kubuntu packages, then the Nova payload, then the boot menu.
- The payload step is the same script the image build uses, so a fresh install and an updated one match.
- A failed step returns the next start to the snapshot. The running desktop is not switched.
- The repository is public, so updates need no key. No key is put in the image.

## Rescue

- A start counts as good when the desktop and Linda have both been running for a short time.
- GRUB counts starts of a new version that were not marked good. After two, it starts the last good one.
- The counter lives on the EFI partition, because GRUB cannot write to Btrfs.
- After a rescue, Linda says so, and that update is not installed again by itself.
- Documents and personal settings are in the home subvolume and are never rolled back.

## Tests that must pass in a VM

Install next to a Windows-like layout; start it; update it; restart into the update; install a broken
update; have it rescue itself; documents still there; Linda speaking at every stage; every Nova
Settings page opens and is read.

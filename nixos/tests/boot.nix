{ inputs, novaos-system, novaos-flake }:
# Installs Nova OS with Setup's installer, then starts the disk it made, as the laptop would: UEFI
# firmware, GRUB, the kernel and the desktop, from an NVMe drive, with no internet. The installed
# system is the real one, with no test tools in it, so the test looks at the screen while it starts
# and reads its log from the disk afterwards.
{ hostPkgs, lib, ... }:
{
  name = "boot";
  enableOCR = true;
  skipTypeCheck = true;

  node.specialArgs = { inherit inputs novaos-system novaos-flake; };

  nodes.machine = { pkgs, lib, ... }: {
    imports = [
      ../modules/setup.nix
      # The test VM is not an ISO; this stands in for the ISO option setup.nix sets.
      { options.isoImage.storeContents = lib.mkOption { type = lib.types.listOf lib.types.package; default = [ ]; }; }
    ];
    virtualisation.useEFIBoot = true;
    virtualisation.memorySize = 6144;
    virtualisation.cores = 4;
    virtualisation.diskSize = 4096;
    virtualisation.emptyDiskImages = [ 36864 ];
    virtualisation.additionalPaths = [ novaos-system ];
    nova.setupSystem = novaos-system;
    environment.systemPackages = with pkgs; [ parted dosfstools ntfs3g ];
  };

  testScript = { nodes, ... }:
    let
      efi = nodes.machine.virtualisation.efi;
      smm = efi.OVMF.systemManagementModeRequired or false;
      qemu = lib.concatStringsSep " " ([
        "${hostPkgs.qemu_test}/bin/qemu-system-x86_64"
        "-machine" (if smm then "q35,smm=on,accel=kvm:tcg" else "q35,accel=kvm:tcg")
        "-cpu max -smp 4 -m 6144 -vga std -nic none"
        "-audiodev none,id=snd0 -device intel-hda -device hda-duplex,audiodev=snd0"
        "-drive if=pflash,format=raw,unit=0,readonly=on,file=${efi.firmware}"
        "-drive if=pflash,format=raw,unit=1,readonly=off,file=VARS"
        "-drive if=none,id=ssd,format=qcow2,file=DISK"
        "-device nvme,drive=ssd,serial=nova"
      ] ++ lib.optional smm "-global driver=cfi.pflash01,property=secure,value=on");
    in ''
      import re
      import subprocess
      import datetime as dt

      disk = "/dev/vdb"
      machine.start()
      machine.wait_for_unit("multi-user.target")

      with subtest("Setup installs Nova OS beside Windows"):
          machine.succeed(
              f"parted -s {disk} mklabel gpt"
              f" mkpart ESP fat32 1MiB 257MiB set 1 esp on"
              f" mkpart Windows ntfs 257MiB 1281MiB"
              f" mkpart NovaOS ext4 1281MiB 100%",
              "udevadm settle",
              f"mkfs.vfat -n SYSTEM {disk}1",
              f"mkfs.ntfs -f -L OS {disk}2",
              f"mkfs.ext4 -q -L NovaOS {disk}3",
          )
          machine.succeed(
              f"(printf 'secret-pw\\n\\nsam\\nSam Test\\nsamsbook\\n' | nova-os-install {disk}3 > /tmp/install.log 2>&1;"
              " echo $? > /tmp/install.rc) > /dev/null 2>&1 &"
          )
          for minute in range(90):
              if machine.execute("test -e /tmp/install.rc")[0] == 0:
                  break
              machine.sleep(60)
              print(f"--- install, minute {minute + 1}: " + machine.execute("tail -n 1 /tmp/install.log")[1])
          out = machine.succeed("cat /tmp/install.log")
          assert machine.succeed("cat /tmp/install.rc").strip() == "0", out[-3000:]
          machine.succeed(f"mount {disk}3 /mnt")
          print(machine.succeed("cat /mnt/boot/grub/grub.cfg"))
          machine.succeed("umount /mnt")
          machine.shutdown()

      # The same disk and the same firmware memory (it holds the start entry Setup made).
      command = "${qemu}".replace("DISK", str(machine.state_dir / "empty0.qcow2")).replace("VARS", str(machine.efi_vars_path))
      installed = create_machine(command, name="installed")
      grub_errors = []
      with subtest("The installed Nova OS starts"):
          installed.start()
          began = dt.datetime.now()
          shot = 0
          while (dt.datetime.now() - began).total_seconds() < 360:
              seconds = int((dt.datetime.now() - began).total_seconds())
              installed.screenshot(f"start-{shot:02d}-at-{seconds:03d}s")
              shot += 1
              if seconds < 45:
                  text = installed.get_screen_text()
                  print(f"--- screen at {seconds} s: {text!r}")
                  grub_errors += [line for line in text.splitlines() if re.search(r"error|press any key", line, re.I)]
              else:
                  installed.sleep(20)
          # A clean restart from a text screen, so the log is complete; -no-reboot ends the VM there.
          installed.send_key("ctrl-alt-f2")
          installed.sleep(5)
          installed.screenshot("text-screen")
          installed.send_key("ctrl-alt-delete")
          try:
              installed.wait_for_shutdown(timeout=dt.timedelta(minutes=3))
          except subprocess.TimeoutExpired:
              installed.screenshot("did-not-restart")
              print("It did not restart from the keyboard; switching it off.")
              installed.crash()

      with subtest("Its log says it reached the desktop"):
          machine.start()
          machine.wait_for_unit("multi-user.target")
          machine.succeed(f"mount {disk}3 /mnt")
          journal = "journalctl -D /mnt/var/log/journal --no-pager"
          machine.succeed(f"{journal} -o short-monotonic > /tmp/nova.log")
          machine.copy_from_machine("/tmp/nova.log")
          log = machine.succeed("cat /tmp/nova.log")
          print(machine.succeed("grep -iE 'failed|error|dumped core|segfault|timed out' /tmp/nova.log | cut -c1-240 | tail -n 150 || true"))
          assert "Reached target Graphical Interface" in log, "the desktop target was never reached"
          assert re.search(r"lightdm.*session opened for user sam", log), "sam was never signed in"
          crashed = re.findall(r"Process \d+ \(([^)]*)\) of user \d+ .*dumped core", log)
          print("Crashed programs:", crashed)
          broken = [p for p in crashed if re.search(r"xorg|marco|mate-panel|mate-session|mate-settings|linda|python|lightdm|piper|speech|\bsd_", p, re.I)]
          assert not broken, broken
      assert not grub_errors, f"the boot menu showed an error: {grub_errors}"
    '';
}

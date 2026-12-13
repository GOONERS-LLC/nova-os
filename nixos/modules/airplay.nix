# AirPlay: an iPhone or Mac shows its screen, or plays its sound, on the laptop (UxPlay),
# as airplay-receiver.service did on Ubuntu. It appears on the phone under the laptop's name.
# On or off: Nova Settings, Bluetooth & devices, AirPlay (the flag ~/.config/nova-os/airplay.off).
{ pkgs, ... }:
{
  environment.systemPackages = [ pkgs.uxplay ];

  # The phone finds the laptop through Bonjour (mDNS).
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    publish = { enable = true; userServices = true; addresses = true; };
  };

  # UxPlay's legacy ports (-p): TCP 7000, 7001, 7100 and UDP 6000, 6001, 7011. mDNS is UDP 5353.
  networking.firewall.allowedTCPPorts = [ 7000 7001 7100 ];
  networking.firewall.allowedUDPPorts = [ 5353 6000 6001 7011 ];

  # Only on the desktop: a user service of the signed-in session, never at start-up. Nothing of
  # it runs before the desktop is up, so it cannot hold up the boot, the boot screen or the
  # graphics driver; it starts 30 seconds after the desktop and stops at sign-out.
  systemd.user.services.airplay-receiver = {
    description = "AirPlay receiver (UxPlay)";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" "pipewire.service" ];
    unitConfig = {
      ConditionPathExists = "!%h/.config/nova-os/airplay.off";
      # A receiver that keeps crashing stops after 3 tries in 5 minutes, in place of a loop.
      StartLimitIntervalSec = 300;
      StartLimitBurst = 3;
    };
    serviceConfig = {
      ExecStartPre = "${pkgs.coreutils}/bin/sleep 30";
      # -nh: no "@hostname" after the name; -p: fixed ports for the firewall; -reg: remember
      # phones that were allowed once; -fs: the mirror fills the screen.
      # -avdec: the video is decoded on the processor (GStreamer's avdec_h264), so UxPlay never
      # uses the graphics card's video decoder (VA-API) and cannot upset its driver.
      # The name on the phone is the laptop's own name, chosen in Setup or Settings, About this
      # device: the pretty name ("Sam's Laptop") when there is one, else the host name.
      ExecStart = pkgs.writeShellScript "airplay-receiver" ''
        n=$(${pkgs.systemd}/bin/hostnamectl --pretty 2>/dev/null) || n=
        [ -n "$n" ] || n=$(cat /proc/sys/kernel/hostname)
        exec ${pkgs.uxplay}/bin/uxplay -n "$n" -nh -p -reg -fs -avdec
      '';
      Restart = "on-failure";
      RestartSec = 10;
      Nice = 10;
    };
  };
}

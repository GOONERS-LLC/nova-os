{ lib, ... }:
{
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    # Off unless an app needs it: Steam (ticked by default) turns it on, and a plain "false" here
    # clashed with that, so every install with Steam ticked failed with "Setup could not finish".
    alsa.support32Bit = lib.mkDefault false;
    pulse.enable = true;
  };
}

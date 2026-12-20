_:

{
  flake.modules.nixos.gaming =
    { pkgs, ... }:
    {
      programs.steam = {
        enable = true;
        gamescopeSession = {
          enable = true;
        };
      };

      # Virpil HOTAS: give the logged-in user hidraw access so Proton can pass
      # the devices through raw (PROTON_ENABLE_HIDRAW). Without it Wine falls
      # back to SDL and its "6 axes + >=14 buttons" heuristic turns the
      # MT-50CM3 throttle into a fake XInput gamepad.
      # Must sort before 73-seat-late.rules for uaccess to apply (extraRules is 99).
      services.udev.packages = [
        (pkgs.writeTextDir "lib/udev/rules.d/70-virpil.rules" ''
          KERNEL=="hidraw*", ATTRS{idVendor}=="3344", TAG+="uaccess"
        '')
      ];

      programs.gamemode.enable = true;
      # gamemode's pkexec helpers (governor, split_lock_mitigate) require group membership
      users.users.wake.extraGroups = [ "gamemode" ];

      services.sunshine = {
        enable = true;
        autoStart = false;
        capSysAdmin = true;
        openFirewall = true;
      };

      environment.systemPackages = with pkgs; [
        heroic
        bottles
        protonup-ng
      ];
    };
}

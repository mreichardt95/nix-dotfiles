_:

{
  # Flagged insecure for its vendored EOL Electron (upstream issue #1970).
  flake.modules.nixos.gaming.nixpkgs.config.permittedInsecurePackages = [
    "awakened-poe-trade-3.30.103"
  ];

  flake.modules.homeManager.gaming =
    { pkgs, lib, ... }:
    {
      # KWin 6.7 gates Xwayland input emulation (XTEST/libei) behind a
      # per-attempt permission prompt. Price-check injects Ctrl+C into PoE to
      # copy the hovered item; the prompt silently drops that injection, so
      # Ctrl+D does nothing (the overlay and Shift+Space still work because they
      # need no injection). XwaylandEisNoPrompt=true lets Xwayland apps emulate
      # input without prompting. It's only re-read at KWin startup, so it needs
      # a re-login to take effect. Set idempotently here rather than managing the
      # whole Plasma-owned kwinrc.
      home.activation.kwinXwaylandEisNoPrompt = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        run ${pkgs.kdePackages.kconfig}/bin/kwriteconfig6 \
          --file kwinrc --group Xwayland --key XwaylandEisNoPrompt true
      '';

      home.packages = with pkgs; [
        # cargo-setup-hook now forces AWS_LC_SYS_USE_SYSTEM / ZSTD_SYS_USE_PKG_CONFIG,
        # but the package doesn't provide those libs. Drop once nixpkgs adds them.
        (rusty-path-of-building.overrideAttrs (o: {
          buildInputs = o.buildInputs ++ [
            aws-lc
            zstd
          ];
        }))
        # Stock package runs the AppImage with its bundled Electron 40, which
        # applies --ozone-platform=x11 itself. Do NOT set XDG_SESSION_TYPE=x11:
        # it forces price-check's Ctrl+C injection down the XTEST path, which
        # KWin-Wayland silently drops for XWayland clients.
        awakened-poe-trade
      ];
    };
}

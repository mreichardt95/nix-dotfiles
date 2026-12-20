_:

{
  flake.modules.homeManager.gaming =
    { pkgs, lib, ... }:
    let
      msfsAppId = "2537590";

      # Run a Windows program (add-on installer or launcher) inside MSFS 2024's
      # Steam Proton prefix. Uses umu so it runs in the Steam Linux Runtime:
      # NixOS's protontricks forces the runtime off, which segfaults GE-Proton 10.
      # The Proton build is read from Steam's own mapping for MSFS, so add-ons
      # always match the sim's wineserver and can run alongside it.
      msfs-run = pkgs.writeShellApplication {
        name = "msfs-run";
        runtimeInputs = with pkgs; [
          umu-launcher
          gawk
          coreutils
        ];
        text = ''
          if [ $# -lt 1 ]; then
            echo "usage: msfs-run <program.exe | C:/path/program.exe> [args...]" >&2
            exit 1
          fi

          steam="$HOME/.local/share/Steam"

          # Locate the MSFS compatdata dir across all Steam libraries.
          compat=""
          while read -r lib; do
            if [ -d "$lib/steamapps/compatdata/${msfsAppId}/pfx" ]; then
              compat="$lib/steamapps/compatdata/${msfsAppId}"
              break
            fi
          done < <(awk -F'"' '$2 == "path" { print $4 }' "$steam/steamapps/libraryfolders.vdf")
          if [ -z "$compat" ]; then
            echo "msfs-run: MSFS prefix (compatdata/${msfsAppId}) not found; launch MSFS once via Steam" >&2
            exit 1
          fi

          # Proton build Steam uses for MSFS (CompatToolMapping), unless overridden.
          proton="''${MSFS_PROTON:-}"
          if [ -z "$proton" ]; then
            tool=$(awk -F'"' '
              $2 == "CompatToolMapping" { inmap = 1 }
              inmap && $2 == "${msfsAppId}" { app = 1 }
              app && $2 == "name" { print $4; exit }
            ' "$steam/config/config.vdf")
            if [ -z "$tool" ] || [ ! -d "$steam/compatibilitytools.d/$tool" ]; then
              echo "msfs-run: can't resolve MSFS Proton build ('$tool') in compatibilitytools.d; set MSFS_PROTON=/path/to/proton" >&2
              exit 1
            fi
            proton="$steam/compatibilitytools.d/$tool"
          fi

          # Accept Windows-style C: paths for programs inside the prefix.
          exe="$1"
          shift
          case "$exe" in
            [Cc]:[/\\]*)
              rest="''${exe:3}"
              exe="$compat/pfx/drive_c/''${rest//\\//}"
              ;;
          esac
          if [ ! -f "$exe" ]; then
            echo "msfs-run: no such file: $exe" >&2
            exit 1
          fi
          exe=$(realpath "$exe")

          echo "msfs-run: $(basename "$proton") -> $exe" >&2
          cd "$(dirname "$exe")"
          # umu treats WINEPREFIX as the compat data dir and uses its pfx/.
          WINEPREFIX="$compat" PROTONPATH="$proton" exec umu-run "$exe" "$@"
        '';
      };

      # Add-on launchers installed into the MSFS prefix, one menu entry each.
      # name = path inside the prefix (C:/... form).
      launchers = { };
    in
    {
      home.packages = [ msfs-run ];

      xdg.desktopEntries = lib.mapAttrs' (
        name: exe:
        lib.nameValuePair "msfs-${lib.toLower (lib.replaceStrings [ " " ] [ "-" ] name)}" {
          name = "${name} (MSFS)";
          exec = "${lib.getExe msfs-run} \"${exe}\"";
          icon = "applications-games";
          categories = [ "Game" ];
        }
      ) launchers;
    };
}

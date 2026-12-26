_:

{
  flake.modules.homeManager.gaming =
    { pkgs, lib, ... }:
    let
      msfsAppId = "2537590";

      # Prefix tweaks applied by msfs-run whenever this file changes (imported
      # with regedit inside the prefix). Per-exe AppDefaults so they apply however
      # the program is started, including by MSFS via exe.xml.
      prefixTweaks = pkgs.writeText "msfs-prefix-tweaks.reg" (
        ''
          REGEDIT4

        ''
        +
          lib.concatMapStrings
            (exe: ''
              [HKEY_CURRENT_USER\Software\Wine\AppDefaults\${exe}\DllOverrides]
              "windows.storage.applicationdata"="disabled"

            '')
            # Microsoft.Data.Sqlite probes WinRT ApplicationData: Wine's Current
            # succeeds but LocalFolder throws E_NOTIMPL, which Sqlite doesn't catch
            # ("type initializer for SqliteConnection threw"). Disabled, Current fails
            # like for an unpackaged app on Windows and Sqlite falls back cleanly.
            [
              "FenixApp.exe"
              "Fenix.exe"
              "FenixBootstrapper.exe"
              "FenixSystem.exe"
              "FenixDisplay.exe"
              "FenixCDU.exe"
            ]
      );

      # Run a Windows program (add-on installer or launcher) inside MSFS 2024's
      # Steam Proton prefix, always in ONE wineserver:
      # - MSFS running (launched with STEAM_COMPAT_LAUNCHER_SERVICE=proton): enter
      #   its container via steam-runtime-launch-client + `proton runinprefix`.
      # - otherwise: umu (Steam Linux Runtime; NixOS's protontricks forces the
      #   runtime off, which segfaults GE-Proton 10) with UMU_CONTAINER_NSENTER so
      #   further msfs-run calls join the first one's container.
      # Each container has its own /tmp, so separate launches would otherwise run
      # separate wineservers on the same prefix (no SimConnect, registry clobbering).
      # The Proton build is read from Steam's mapping for MSFS.
      msfs-run = pkgs.writeShellApplication {
        name = "msfs-run";
        runtimeInputs = with pkgs; [
          umu-launcher
          steam-run
          gawk
          gnugrep
          coreutils
        ];
        text = ''
          if [ $# -lt 1 ]; then
            echo "usage: msfs-run <program.exe | C:/path/program.exe> [args...] | winetricks <verbs...>" >&2
            exit 1
          fi

          steam="$HOME/.local/share/Steam"

          # Launched from the menu (no terminal): log to a file under $HOME. Wine
          # crashed resolving std handles the runtime container can't see.
          if [ ! -t 2 ]; then
            mkdir -p "$HOME/.cache/msfs-run"
            exec </dev/null >"$HOME/.cache/msfs-run/last.log" 2>&1
          fi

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
          # No per-game entry means Steam uses the global default (entry "0").
          proton="''${MSFS_PROTON:-}"
          if [ -z "$proton" ]; then
            tool=$(awk -F'"' '
              $2 == "CompatToolMapping" { inmap = 1; depth = 0; next }
              !inmap { next }
              /\{/ { depth++; next }
              /\}/ { if (--depth < 0) exit; cur = ""; next }
              depth == 1 && NF == 3 { cur = $2 }
              depth == 2 && $2 == "name" {
                if (cur == "${msfsAppId}") app = $4
                if (cur == "0") def = $4
              }
              END { print (app != "" ? app : def) }
            ' "$steam/config/config.vdf")
            if [ -z "$tool" ] || [ ! -d "$steam/compatibilitytools.d/$tool" ]; then
              echo "msfs-run: can't resolve MSFS Proton build ('$tool') in compatibilitytools.d; set MSFS_PROTON=/path/to/proton" >&2
              exit 1
            fi
            proton="$steam/compatibilitytools.d/$tool"
          fi

          # Running MSFS with the launcher service? (bus registered by Steam's container)
          client=""
          for c in "$steam/steamapps/common/SteamLinuxRuntime_4/pressure-vessel/bin/steam-runtime-launch-client" \
            "$HOME/.local/share/umu/steamrt4/pressure-vessel/bin/steam-runtime-launch-client"; do
            if [ -x "$c" ]; then
              client="$c"
              break
            fi
          done
          bus="com.steampowered.App${msfsAppId}"
          in_sim=0
          if [ -n "$client" ] && steam-run "$client" --list 2>/dev/null | grep -qx -- "--bus-name=$bus"; then
            in_sim=1
          fi
          if [ "$in_sim" = 0 ] && pgrep -f 'MSFS2024[/\\]FlightSimulator2024\.exe' >/dev/null; then
            echo "msfs-run: MSFS is running without STEAM_COMPAT_LAUNCHER_SERVICE=proton in its launch options;" >&2
            echo "msfs-run: refusing to start a second wineserver on its prefix" >&2
            exit 1
          fi

          # run_in_prefix <dir> <unix exe or wine builtin> [args...]
          run_in_prefix() {
            local dir="$1"
            shift
            if [ "$in_sim" = 1 ]; then
              local pass=()
              for v in WINEDLLOVERRIDES WINEDEBUG; do
                if [ -n "''${!v:-}" ]; then pass+=("--pass-env=$v"); fi
              done
              steam-run "$client" --bus-name="$bus" --directory="$dir" "''${pass[@]}" -- \
                "$proton/proton" runinprefix "$@"
            else
              (cd "$dir" && WINEPREFIX="$compat" PROTONPATH="$proton" UMU_CONTAINER_NSENTER=1 umu-run "$@")
            fi
          }

          # Import the Nix-managed prefix tweaks when they changed.
          marker="$compat/msfs-run-tweaks"
          if [ "$(cat "$marker" 2>/dev/null)" != "${prefixTweaks}" ]; then
            echo "msfs-run: importing prefix tweaks" >&2
            # install, not cp: the store file is read-only, so a cp'd copy could not be overwritten.
            install -m 644 "${prefixTweaks}" "$compat/msfs-run-tweaks.reg"
            winreg="Z:''${compat//\//\\}\\msfs-run-tweaks.reg"
            run_in_prefix "$HOME" regedit /S "$winreg"
            echo "${prefixTweaks}" >"$marker"
          fi

          # `msfs-run winetricks <verbs>`: umu runs Proton's winetricks in the runtime.
          if [ "$1" = winetricks ]; then
            if [ "$in_sim" = 1 ]; then
              echo "msfs-run: close MSFS before running winetricks" >&2
              exit 1
            fi
            echo "msfs-run: $(basename "$proton") -> winetricks ''${*:2}" >&2
            cd "$HOME"
            WINEPREFIX="$compat" PROTONPATH="$proton" exec umu-run "$@"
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

          where=$([ "$in_sim" = 1 ] && echo "inside running MSFS" || echo "umu")
          echo "msfs-run: $(basename "$proton") ($where) -> $exe" >&2
          run_in_prefix "$(dirname "$exe")" "$exe" "$@"
        '';
      };

      # Add-on launchers installed into the MSFS prefix, one menu entry each.
      # name = { exe = path inside the prefix (C:/... form); args, env = optional; }
      launchers =
        let
          am = "C:/Program Files (x86)/Addon Manager";
        in
        {
          # Installs/updates FSDT products (GSX etc.); same target as the Windows shortcuts.
          "FSDT Installer" = {
            exe = "${am}/Couatl_Updater.exe";
            args = "/SILENT /INSTALLMODE=TRUE";
          };
          "FSDT Live Update".exe = "${am}/Couatl_Updater.exe";
          "GSX Livery Manager".exe = "${am}/GSXLiveryManager/GSXLiveryManager.exe";
          # electron-builder app: its updater's "is OC3 running?" check uses
          # powershell, and Wine's stub always exits 0 ("running"). Disable it.
          "PMDG OC3" = {
            exe = "C:/users/steamuser/AppData/Local/Programs/pmdg-oc3/PMDG OC3.exe";
            env.WINEDLLOVERRIDES = "powershell.exe=d";
          };
          # Velopack stub (same target as the Windows shortcut); runs current/FenixApp.exe
          # and handles the app's self-updates. Sqlite fix: see prefixTweaks.
          "Fenix App".exe = "C:/users/steamuser/AppData/Local/FenixApp/Fenix Installer.exe";
          # Squirrel stub (same target as the Windows shortcut); runs app-<ver>/iniManager.exe.
          "iniManager".exe = "C:/users/steamuser/AppData/Local/iniManager/iniManager.exe";
          # Needs SimConnect: start after MSFS so msfs-run joins the sim's wineserver.
          "vPilot".exe = "C:/users/steamuser/AppData/Local/vPilot/vPilot.exe";
        };
    in
    {
      home.packages = [ msfs-run ];

      xdg.desktopEntries = lib.mapAttrs' (
        name: l:
        lib.nameValuePair "msfs-${lib.toLower (lib.replaceStrings [ " " ] [ "-" ] name)}" {
          name = "${name} (MSFS)";
          exec = lib.concatStringsSep " " (
            lib.optionals (l ? env) ([ "env" ] ++ lib.mapAttrsToList (k: v: "${k}=${v}") l.env)
            ++ [ "${lib.getExe msfs-run} \"${l.exe}\"" ]
            ++ lib.optional (l ? args) l.args
          );
          icon = "applications-games";
          categories = [ "Game" ];
        }
      ) launchers;
    };
}

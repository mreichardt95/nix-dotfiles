_:

{
  flake.modules.homeManager.gaming =
    { pkgs, ... }:
    let
      version = "0.1.6";

      # Upstream release: a self-contained single-file .NET (Avalonia) binary
      # plus Data/runners.json next to it. Not patchelf'd: rewriting the ELF of
      # a .NET single-file bundle can break its embedded bundle offsets, so it
      # runs unmodified inside an FHS env instead.
      dist = pkgs.stdenvNoCC.mkDerivation {
        pname = "americas-launcher-dist";
        inherit version;
        src = pkgs.fetchurl {
          url = "https://github.com/isaac-btw/AmericasLauncher-linux/releases/download/v${version}/AmericasLauncher-v${version}-linux-x64.tar.gz";
          hash = "sha256-JOq1t0B+xQJu69Z6X7pAhuIq4hBjUg2KxA2w4ZtCpac=";
        };
        dontBuild = true;
        dontFixup = true;
        installPhase = ''
          mkdir -p $out/lib/americas-launcher
          cp -r . $out/lib/americas-launcher/
        '';
      };

      # The launcher finds its tools on PATH (Tools.Find) and only falls back to
      # pacman/apt/dnf/zypper via pkexec when they are missing, so everything it
      # would install is provided here instead.
      americas-launcher = pkgs.buildFHSEnv {
        pname = "americas-launcher";
        inherit version;
        targetPkgs =
          p: with p; [
            # .NET runtime + Avalonia (X11/XWayland) native deps
            stdenv.cc.cc.lib
            zlib
            icu
            openssl
            krb5
            fontconfig
            freetype
            libGL
            libxkbcommon
            dbus
            libx11
            libice
            libsm
            libxi
            libxcursor
            libxrandr
            libxext
            libxrender

            # Building the Windows runners: cargo-xwin drives clang-cl/lld-link/
            # llvm-lib; rustup installs the msvc target toolchains it asks for;
            # gcc provides `cc` for Linux-host build scripts; dxc for VODKA.
            git
            rustup
            cargo-xwin
            llvmPackages.clang-unwrapped
            llvmPackages.lld
            llvmPackages.llvm
            gcc
            directx-shader-compiler

            # Running the runners: GE-Proton through umu (downloads Proton itself)
            umu-launcher
            python3
            winetricks

            xdg-utils
          ];
        runScript = "${dist}/lib/americas-launcher/AmericasLauncher";
        extraInstallCommands = ''
          install -Dm644 ${
            pkgs.makeDesktopItem {
              name = "americas-launcher";
              desktopName = "Americas Launcher";
              exec = "americas-launcher";
              categories = [ "Game" ];
            }
          }/share/applications/americas-launcher.desktop \
            $out/share/applications/americas-launcher.desktop
        '';
      };
    in
    {
      home.packages = [ americas-launcher ];
    };
}

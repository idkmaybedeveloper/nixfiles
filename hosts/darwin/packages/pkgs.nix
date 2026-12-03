{
  config,
  pkgs,
  lib,
  attic,
  ...
}:

let
  android = pkgs.androidenv.composeAndroidPackages {
    platformVersions = [
      "34"
      "35"
      "36"
    ];
    buildToolsVersions = [
      "34.0.0"
      "35.0.0"
      "36.0.0"
    ];
    includeNDK = false;
  };

  buildbuddy =
    pkgs.runCommand "buildbuddy"
      {
        # TODO: mb remove in future
        src = pkgs.fetchurl {
          url = "https://github.com/buildbuddy-io/bazel/releases/download/5.0.355/bazel-5.0.355-darwin-arm64";
          sha256 = "sha256-jeHnMQKmJ0DVeHysI7QV9DcoBAvwvnKxxjAw+LOnYxE=";
        };
      }
      ''
        mkdir -p $out/bin
        cp $src $out/bin/bb
        chmod +x $out/bin/bb
      '';

  google-repo = pkgs.runCommand "google-repo" { } ''
    mkdir -p $out/bin
    cp ${
      pkgs.fetchurl {
        url = "https://storage.googleapis.com/git-repo-downloads/repo";
        sha256 = "BfVx3q/W7W2g0g+nB93imqViTb81VT1pekDb3UyNF4o=";
      }
    } $out/bin/repo
    chmod +x $out/bin/repo
  '';

  desktopAppPatches = pkgs.fetchFromGitHub {
    owner = "desktop-app";
    repo = "patches";
    rev = "9aadc4e648f775d2045b648623358f8903418f87";
    hash = "sha256-Kcpx5dWnLy/dr5QGkRwkBuwy2FKyZhfiNSws8s3t9o4=";
  };

  withDesktopAppPatches =
    dir: old:
    let
      patchDir = "${desktopAppPatches}/${dir}";
      names = lib.sort lib.lessThan (
        lib.attrNames (lib.filterAttrs (name: _: lib.hasSuffix ".patch" name) (builtins.readDir patchDir))
      );
      # 6.11.3 win patch refresh added context from a different qt source tree. 
      # these 4 patches have equivalent code changes in the 6.11.2 series,
      # with context that matches the qt 6.11.3 release tarball used by nixpkgs
      qtbasePatchesFrom6112 = [
        "0007-reset-current-context-on-error.patch"
        "0031-optimize-macos-rhi-metal-render.patch"
        "0067-retry-incomplete-rhi-widget-and-compositor-resources.patch"
        "0068-retry-qt-widgets-rhi-recovery-with-backoff.patch"
      ];
    in
    {
      nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ pkgs.buildPackages.git ];
      postPatch =
        (old.postPatch or "")
        + lib.concatMapStrings (
          name:
          let
            sourceDir =
              if dir == "qtbase_6.11.3" && builtins.elem name qtbasePatchesFrom6112 then
                "${desktopAppPatches}/qtbase_6.11.2"
              else
                patchDir;
          in
          ''
            echo "applying desktop-app patch ${name}"
            git apply -p1 ${sourceDir}/${name}
          ''
        ) names;
    };

  pkgsTdesktopQt = import pkgs.path {
    inherit (pkgs.stdenv.hostPlatform) system;
    inherit (pkgs) config;
    overlays = [
      (final: prev: {
        qt6 = prev.qt6.overrideScope (
          qfinal: qprev: {
            qtbase = qprev.qtbase.overrideAttrs (old: withDesktopAppPatches "qtbase_${old.version}" old);
            qtsvg = qprev.qtsvg.overrideAttrs (old: withDesktopAppPatches "qtsvg_${old.version}" old);
            inherit (pkgs.qt6) qttranslations;
          }
        );
      })
    ];
  };

  #FIXME: drop once materialgram stops calling tr:: in the mac global menu.
  #Platform::CreateGlobalMenu() runs inside the Core::Sandbox ctor, before
  #Core::Application exists, and the fork swapped upstream's u"About Telegram"_q
  #literal for tr::lng_mac_menu_about_telegram, so Core::App() asserts and the
  #app segfaults on launch. still broken in v7.3.1.1.
  #ref: https://github.com/telegramdesktop/tdesktop/blob/v7.2.9/Telegram/SourceFiles/platform/mac/global_menu_mac.mm
  materialgram = pkgsTdesktopQt.materialgram.overrideAttrs (old: {
    unwrapped = old.unwrapped.overrideAttrs (oldUnwrapped: {
      patches = (oldUnwrapped.patches or [ ]) ++ [
        ./patches/materialgram-mac-menu-before-app.patch
      ];
    });
  });

  depot-tools = pkgs.stdenv.mkDerivation {
    pname = "depot-tools";
    version = "unstable-2026-06-04";

    src = pkgs.fetchgit {
      url = "https://chromium.googlesource.com/chromium/tools/depot_tools.git";
      rev = "cefcb89275e0f7ff686f305d46cf568b986e888e";
      hash = "sha256-I4tUSpibdTbd/8cIA3Kn1wuJsVDX0Tn/zLiGlFxYcL0=";
    };

    dontBuild = true;

    installPhase = ''
      mkdir -p $out/share/depot_tools
      cp -r . $out/share/depot_tools/
    '';
  };

  composer-no-license = pkgs.symlinkJoin {
    name = "composer-no-license";
    paths = [ pkgs.phpPackages.composer ];
    postBuild = ''
      rm -f $out/LICENSE
    '';
  };

in

{
  home.packages = with pkgs; [
    git
    git-lfs
    pinentry-curses # gpg signing deps
    micro
    gnupg
    coreutils
    fish
    tmux
    jq
    ncdu
    fzf
    bat
    cmatrix
    fastfetch
    binwalk
    eza
    nixfmt
    rustscan
    nmap
    htop
    gh
    go
    btop
    ripgrep
    duf
    dotnet-sdk_10 # NOTE: points at the -bin variant, see lib/fuckyoudotnet.nix
    # dotnet-sdk_9
    # dotnet-sdk_7
    openssh
    android-tools
    android.androidsdk
    # android.android-ndk
    ffmpeg-full
    watch
    curl
    hyfetch
    aria2
    uv
    pwgen
    wget
    hexfiend
    cmake
    pv
    nodejs
    pnpm
    deno
    gitoxide
    pkg-config
    #openssl
    libressl
    # gcc
    gradle
    transmission_4
    scrcpy
    jadx
    apktool
    ssh-audit
    virt-manager
    bmake
    ncurses
    platformio
    python3Packages.pip
    gnumake
    zlib
    xz
    lzo
    sasquatch
    mtr
    hping
    asn
    rustc
    cargo
    ninja
    lld
    # pkgs.pkgsCross.gnu64.stdenv.cc
    upx
    zig
    wimlib
    libiconv
    exiftool
    nuget
    bison
    q
    maven
    gzdoom
    iamb
    nim
    nimble
    ripdrag
    yarn
    cocoapods
    devbox
    cacert
    qemu
    age
    sops
    ruff
    direnv
    presenterm
    google-repo
    protobuf
    cpio
    gdb
    graphviz
    ruby
    libyaml
    yasm
    xorriso
    flutter
    mitmproxy
    hugo
    mercurialFull
    unrar
    quickjs
    rustfmt
    grc
    nix-your-shell
    attic.packages.${pkgs.system}.attic-client
    minisign
    tree
    catgirl
    spleen
    kubectl
    protoc-gen-go
    protoc-gen-go-grpc
    zmap
    zgrab2
    # trezor-agent
    nghttp2
    libnghttp2
    wrk
    caddy
    php
    composer-no-license
    # ^ wheelchair
    #   > pkgs.buildEnv error: two given paths contain a conflicting subpath:
    #   >   `/nix/store/0cqzcp9dl281hd10gx46v9yh49mc2afh-composer-2.8.12/LICENSE' and
    #   >   `/nix/store/r0hj2za0976pv0m5drk3vlxg951a0r8g-flutter-wrapped-3.38.3-sdk-links/LICENSE'
    libsodium
    #bazel
    bazelisk
    angie
    dpkg
    pfetch
    hyfetch
    gtest
    ghidra
    ghidra-extensions.wasm
    # msbuild
    github-linguist
    fd
    garble
    ldid
    libirecovery
    # gvfs
    # ^ wheelchair
    #   > ../common/gvfsutils.h:41:7: error: call to undeclared function 'explicit_bzero'
    #   darwin libc has no explicit_bzero (memset_s instead), and the gnome vfs
    #   daemon is dead weight here anyway. `gio` lives in glib if it is ever needed
    #mpv
    #gomobile
    sapling
    jujutsu
    emscripten
    pixman
    subversion
    nasm
    ant
    buck2
    virt-manager
    virt-viewer
    httpstat
    libimobiledevice
    usbmuxd
    k9s
    bun
    reuse
    amfora
    gleam
    just
    sshfs
    rust-analyzer
    stgit
    colima
    buildbuddy
    forgejo-cli
    #nixd
    nil
    materialgram
    rclone
    packer
    # ostui
    # ^ wheelchair
    #   drags in mpv, which on darwin drags in swift-5.10.1, which means
    #   building llvm+swift from source
    flashrom
    ocamlPackages.ocaml-lsp
    ilspycmd
    atproto-goat
    bsky-cli
    tokei
    yq-go
    copybara
    nh
    sccache
    maturin
    #helium # bye helium hello gay sex (zen)
    picotool
    poppler-utils
  ];

  home.file.".android-sdk".source = "${android.androidsdk}/libexec/android-sdk";

  home.sessionPath = [ "${config.home.homeDirectory}/.cache/depot_tools" ];

  home.activation.syncDepotTools = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    _store="${depot-tools}/share/depot_tools"
    _cache="$HOME/.cache/depot_tools"
    if [ ! -f "$_cache/.nix-stamp" ] || [ "$_store/cipd" -nt "$_cache/.nix-stamp" ]; then
      $DRY_RUN_CMD echo "[depot_tools] syncing to $_cache"
      $DRY_RUN_CMD mkdir -p "$_cache"
      $DRY_RUN_CMD cp -r "$_store/." "$_cache/"
      $DRY_RUN_CMD chmod -R u+w "$_cache"
      $DRY_RUN_CMD touch "$_cache/.nix-stamp"
    fi
  '';

  home.sessionVariables = {
    ANDROID_HOME = "${config.home.homeDirectory}/.android-sdk";
    ANDROID_SDK_ROOT = "${config.home.homeDirectory}/.android-sdk";
    DEPOT_TOOLS_UPDATE = "0";
    DEPOT_TOOLS_METRICS = "0";
  };
}

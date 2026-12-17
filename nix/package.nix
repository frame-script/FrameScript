# FrameScript, built from its source with Nix: the `framescript` command, and FrameScript's source
# (its library, documentation and examples) in share/framescript.
#
# The binary is built from the Rust alone (`unwrapped`), and the command around it says where the
# rest is, so that a change to the library or the documentation doesn't build it again.
#
# What it loads while it runs is put where it is found, so that it runs the same on NixOS and on
# another Linux with Nix: FFmpeg 9 (its libraries for reading videos, its `ffmpeg` for exporting),
# Vulkan's loader, EGL, Wayland, X11 and ALSA. The GPU's driver is the one thing that comes from
# outside: NixOS has the system's in /run/opengl-driver. Elsewhere the system's drivers are built
# for its own libc, which Nix's programs can't load, so Mesa of nixpkgs (AMD, Intel, and drawing on
# the processor) is used instead. FRAMESCRIPT_GPU_DRIVERS=system leaves the drivers to Vulkan's
# loader as it is, and VK_DRIVER_FILES, when it is set, is kept.
{
  lib,
  rustPlatform,
  runCommand,
  callPackage,
  makeWrapper,
  addDriverRunpath,
  makeFontsConf,
  pkg-config,
  fontconfig,
  libxkbcommon,
  libxcb,
  wayland,
  vulkan-loader,
  libglvnd,
  libgbm,
  mesa,
  alsa-lib,
  dejavu_fonts,
  ffmpeg_9,
  # What the binary is built from: Cargo.toml, Cargo.lock and crates/.
  src,
  # Its Cargo.lock, as a path of the flake: read while it is evaluated.
  cargoLockFile,
  # FrameScript's source as it is read: packages/framescript, docs/, examples/, AGENTS.md...
  source,
  version,
  rustyV8Archive ? callPackage ./rusty-v8.nix { },
}:

let
  ffmpeg = ffmpeg_9;

  # What is opened at run time by its name (dlopen): found through the binary's RUNPATH.
  runtimeLibraries = [
    vulkan-loader
    libglvnd
    libgbm
    wayland
    libxkbcommon
    libxcb
    alsa-lib
    (lib.getLib ffmpeg)
  ];

  unwrapped = rustPlatform.buildRustPackage {
    pname = "framescript-unwrapped";
    inherit version src;

    cargoLock = {
      lockFile = cargoLockFile;
      # AntiWebUI and its fork of wgpu are git dependencies, fetched at the commits Cargo.lock
      # names: moving them (`cargo update -p anti-webui`) needs nothing here.
      allowBuiltinFetchGit = true;
    };

    cargoBuildFlags = [
      "-p"
      "framescript-studio"
    ];
    # The tests draw on a GPU, and read the examples.
    doCheck = false;

    nativeBuildInputs = [
      pkg-config
      addDriverRunpath
    ];
    buildInputs = [
      fontconfig
      libxkbcommon
      libxcb
      wayland
    ];

    # The `v8` crate's build script downloads this otherwise.
    RUSTY_V8_ARCHIVE = rustyV8Archive;

    # The libraries opened by name, and on NixOS the drivers' own (/run/opengl-driver/lib).
    postFixup = ''
      patchelf --add-rpath ${lib.makeLibraryPath runtimeLibraries} $out/bin/framescript
      addDriverRunpath $out/bin/framescript
    '';

    meta.mainProgram = "framescript";
  };

  # Fonts where the system has no fontconfig of its own (NixOS and most of Linux have, in
  # /etc/fonts).
  fallbackFonts = makeFontsConf { fontDirectories = [ dejavu_fonts ]; };

  driverLink = addDriverRunpath.driverLink;

  # What the command sets before it runs FrameScript (bash), and the development shells too: the
  # GPU's drivers and the fonts, where the system's can't be used. A directory in VK_DRIVER_FILES
  # stands for the manifests in it.
  environment = ''
    if [ "''${FRAMESCRIPT_GPU_DRIVERS-}" != system ]; then
      if [ ! -d ${driverLink}/share/vulkan/icd.d ] && [ -z "''${VK_DRIVER_FILES-}''${VK_ICD_FILENAMES-}" ]; then
        export VK_DRIVER_FILES=${mesa}/share/vulkan/icd.d
      fi
      if [ ! -d ${driverLink}/share/glvnd/egl_vendor.d ] && [ -z "''${__EGL_VENDOR_LIBRARY_DIRS-}''${__EGL_VENDOR_LIBRARY_FILENAMES-}" ]; then
        export __EGL_VENDOR_LIBRARY_DIRS=${mesa}/share/glvnd/egl_vendor.d
      fi
      if [ ! -d ${driverLink}/lib/dri ]; then
        export GBM_BACKENDS_PATH="''${GBM_BACKENDS_PATH-${mesa}/lib/gbm}"
        export LIBGL_DRIVERS_PATH="''${LIBGL_DRIVERS_PATH-${mesa}/lib/dri}"
        export LIBVA_DRIVERS_PATH="''${LIBVA_DRIVERS_PATH-${mesa}/lib/dri}"
      fi
    fi
    if [ -z "''${FONTCONFIG_FILE-}" ] && [ ! -e /etc/fonts/fonts.conf ]; then
      export FONTCONFIG_FILE=${fallbackFonts}
    fi
  '';
in
runCommand "framescript-${version}"
  {
    nativeBuildInputs = [ makeWrapper ];

    passthru = {
      inherit
        unwrapped
        ffmpeg
        rustyV8Archive
        source
        runtimeLibraries
        environment
        ;
    };

    meta = {
      description = "Videos and motion graphics written in TSX, laid out and drawn by AntiWebUI";
      homepage = "https://github.com/frame-script/FrameScript";
      license = with lib.licenses; [
        mit
        asl20
      ];
      platforms = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      mainProgram = "framescript";
    };
  }
  ''
    mkdir -p $out/share
    ln -s ${source} $out/share/framescript

    makeWrapper ${unwrapped}/bin/framescript $out/bin/framescript \
      --set-default FRAMESCRIPT_LIBRARY ${source}/packages/framescript \
      --set-default FRAMESCRIPT_FFMPEG ${lib.getBin ffmpeg}/bin/ffmpeg \
      --run ${lib.escapeShellArg environment}
  ''

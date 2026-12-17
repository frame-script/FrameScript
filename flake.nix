# FrameScript with Nix, on NixOS and on any Linux with Nix.
#
#   sudo lnix install github:frame-script/FrameScript      NixOS with LightNix (lightnix.recipes.toml)
#   nix profile install github:frame-script/FrameScript    another Linux: framescript, create-framescript
#   create-framescript my-video                            a project, whose shell is `nix develop`
#
# A project's flake.nix takes FrameScript from here (lib.mkShell), at the revision its flake.lock
# pins: see docs/installing.md.
{
  description = "FrameScript: videos and motion graphics written in TSX";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      inherit (nixpkgs) lib;
      # rusty_v8 builds V8 for these (nix/rusty-v8.nix).
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = lib.genAttrs systems;

      date = self.lastModifiedDate or "19700101000000";
      version = "unstable-${builtins.substring 0 4 date}-${builtins.substring 4 2 date}-${builtins.substring 6 2 date}";

      # What the binary is built from; nothing else, so that it isn't built again when the
      # documentation or the library changes.
      buildSrc = lib.fileset.toSource {
        root = ./.;
        fileset = lib.fileset.unions [
          ./Cargo.toml
          ./Cargo.lock
          ./crates
        ];
      };
      # FrameScript's source as a project links it (.framescript): the library, the documentation,
      # the examples and the Rust, as a release has them; not how Nix builds it.
      source = lib.fileset.toSource {
        root = ./.;
        fileset = lib.fileset.difference ./. (
          lib.fileset.unions (
            map lib.fileset.maybeMissing [
              ./nix
              ./flake.nix
              ./flake.lock
              ./lightnix.recipes.toml
            ]
          )
        );
      };
      installerSrc = lib.fileset.toSource {
        root = ./installer;
        fileset = ./installer;
      };

      packagesFor =
        pkgs:
        let
          framescript = pkgs.callPackage ./nix/package.nix {
            src = buildSrc;
            cargoLockFile = ./Cargo.lock;
            inherit source version;
          };
          create-framescript = pkgs.callPackage ./nix/create-framescript.nix {
            src = installerSrc;
            cargoLockFile = ./installer/Cargo.lock;
            inherit source version;
            rev = self.rev or null;
          };
        in
        {
          inherit framescript create-framescript;
          # The FFmpeg 9 FrameScript reads videos and exports with.
          inherit (framescript) ffmpeg;
          default = pkgs.symlinkJoin {
            name = "framescript-${version}";
            paths = [
              framescript
              create-framescript
            ];
            inherit (framescript) meta;
          };
        };
    in
    {
      packages = forAllSystems (system: packagesFor nixpkgs.legacyPackages.${system});

      overlays.default = final: prev: {
        inherit (packagesFor final) framescript create-framescript;
      };

      # `programs.framescript`; lnix imports and enables it.
      nixosModules.default = import ./nix/nixos-module.nix { inherit self; };
      nixosModules.framescript = self.nixosModules.default;

      lib = {
        inherit systems forAllSystems;
        # The development shell of a project: `framescript.lib.mkShell { inherit pkgs; project = ./.; }`
        # (nix/project-shell.nix).
        mkShell =
          args:
          import ./nix/project-shell.nix {
            framescript = self.packages.${args.pkgs.stdenv.hostPlatform.system};
          } args;
      };

      # Working on FrameScript itself: `cargo build`, `cargo test` and `cargo run` as AGENTS.md says.
      devShells = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          framescript = self.packages.${system}.framescript;
        in
        {
          default = pkgs.mkShell {
            inputsFrom = [ framescript.unwrapped ];
            packages = [
              pkgs.clippy
              pkgs.rustfmt
              pkgs.rust-analyzer
              framescript.ffmpeg
            ];
            LD_LIBRARY_PATH = lib.makeLibraryPath framescript.runtimeLibraries;
            RUSTY_V8_ARCHIVE = framescript.rustyV8Archive;
            RUST_SRC_PATH = "${pkgs.rustPlatform.rustLibSrc}";
            shellHook = framescript.environment;
          };
        }
      );

      checks = forAllSystems (system: {
        # The installer's tests run in its build.
        inherit (self.packages.${system}) create-framescript;
      });

      formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixfmt);
    };
}

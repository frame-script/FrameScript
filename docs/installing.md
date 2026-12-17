# Installing

```sh
cargo install --git https://github.com/frame-script/FrameScript create-framescript
create-framescript my-video     # checks, installs FrameScript, and makes the project my-video
framescript my-video            # opens it
```

Rust is needed first: [rustup](https://rustup.rs). On Windows, with Visual Studio's Build Tools
("Desktop development with C++").

On NixOS, and on any Linux with [Nix](https://nixos.org/download), FrameScript comes from its flake
instead, with all it needs: see [with Nix](#with-nix-nixos-lightnix-and-linux).

`create-framescript` (in `installer/`) looks at what FrameScript needs, and asks before it puts in
what is missing: packages with the system's package manager (pacman, apt, dnf, zypper, xbps, or
Homebrew on macOS), Rust's update, and FFmpeg 9. FFmpeg comes from pacman on Arch and from
Homebrew on macOS; elsewhere, where the system's is older, a build of
[FFmpeg-Builds](https://github.com/FFmpeg-Builds/FFmpeg-Builds) is downloaded, checked against the
sums of its release. Then it builds the latest release (or `--version`) from its source, once for
each version, and puts `framescript` on the PATH.

| | |
|---|---|
| `create-framescript doctor` | what is there and what is missing; changes nothing |
| `create-framescript install` | installs or updates FrameScript |
| `create-framescript new <dir> --width 1280 --height 720 --fps 30` | a project of that size |
| `create-framescript ffmpeg` | downloads FFmpeg 9 for FrameScript, even if the system has one |
| `create-framescript sync <dir>` | points a project from another computer at the FrameScript here |

Where FrameScript goes (`--home` or `FRAMESCRIPT_HOME` to choose):

| | |
|---|---|
| Linux | `~/.local/share/framescript` |
| macOS | `~/Library/Application Support/FrameScript` |
| Windows | `%LOCALAPPDATA%\FrameScript` |

In it, `versions/<tag>/` is the source of a release with its binary, `ffmpeg/` is FFmpeg when it was
downloaded, and `bin/framescript` runs the current version. Removing the directory removes
FrameScript.

## A project from another computer

Where FrameScript is differs from one computer to another (and from one system to another), and a
project made by `create-framescript` says it in two places: `tsconfig.json`, where the library's
types are for an editor, and the part of `AGENTS.md` between
`<!-- create-framescript: this computer -->` and `<!-- /create-framescript -->`. After cloning a
project onto another computer, `create-framescript sync <dir>` writes those again for it, and
leaves the rest of the files as they are. It uses the version the project was made for when that is
installed, and the current one otherwise (or `--version`).

## For programs and AI agents

- Without a terminal nothing is asked: what would have been is said, and the exit code is 2.
- `--yes` answers yes to everything; `--no-path` leaves the PATH and the shell's files alone.
- `doctor --json` says what is missing and how it is put in (packages, a command, a download, or
  something for a person to do), and where FrameScript's command, library, documentation and
  source are (`launcher`, `library`, `docs`, `source`), with the commit of AntiWebUI it is built
  with and where that source is (`antiwebui`).
- `sudo` can't ask for a password without a terminal: the packages' command is then said, for a
  person to run.
- A project has an `AGENTS.md` that tells an agent how to work on it.

## FFmpeg

FrameScript reads videos and sounds with FFmpeg's libraries, found when it runs, and exports with
its `ffmpeg` command. It has to be FFmpeg 9 (libavcodec 63). The build of FFmpeg-Builds is under the
GPL: FrameScript only runs it and loads it, and it isn't part of FrameScript.

## With Nix: NixOS, LightNix and Linux

The repository is a flake that builds FrameScript with everything it loads (FFmpeg 9, Vulkan's
loader, EGL, Wayland, X11, ALSA), so nothing is put in with a package manager and no FFmpeg is
downloaded. A project gets a `flake.nix` whose development shell has FrameScript in it.

```sh
sudo lnix install github:frame-script/FrameScript     # NixOS with LightNix
nix profile install github:frame-script/FrameScript   # any Linux with Nix
create-framescript my-video                           # the project, with its flake.nix
cd my-video && nix develop                            # its shell (or `lnix develop`)
framescript .                                         # in it: the studio
```

| | |
|---|---|
| `sudo lnix install github:frame-script/FrameScript` | NixOS with [LightNix](https://github.com/LightNixOrg/LightNix): imports the flake's NixOS module and sets `programs.framescript.enable` (`lightnix.recipes.toml`): `framescript`, `create-framescript`, FFmpeg 9 (`ffmpeg`, `ffprobe`, at a low priority, so that an FFmpeg of your own wins), the GPU's drivers (`hardware.graphics`) and flakes |
| `nixosModules.default` | the same module for a NixOS configuration without LightNix: `programs.framescript.enable = true` |
| `nix profile install github:frame-script/FrameScript` | `framescript` and `create-framescript` for the user, on another Linux |
| `nix run github:frame-script/FrameScript#create-framescript -- my-video` | a project, with nothing installed |
| `packages.<system>.{framescript, create-framescript, ffmpeg}`, `overlays.default` | the packages |

FrameScript is built from its source (10–30 minutes the first time); then it is in the Nix store,
and the projects locked at the same revision use it as it is.

### Projects

Where create-framescript comes from Nix, or with `--nix`, or on NixOS, it makes a project for Nix:
besides the usual files it has

- `flake.nix`, whose `devShells.default` is `framescript.lib.mkShell`: `framescript`, FFmpeg 9
  (`ffmpeg`, `ffprobe`) and `create-framescript`, with FrameScript at the revision `flake.lock`
  pins. create-framescript locks it at the revision of its own FrameScript, so that the shell's is
  the one built already; `nix flake update framescript` moves it on, and `nixpkgs` follows
  FrameScript's.
- `.framescript`, which entering the shell links to FrameScript's source at that revision (and
  keeps from the garbage collector): `tsconfig.json` points at `.framescript/packages/framescript`,
  and `AGENTS.md` at the documentation in `.framescript/docs`. The paths are the project's own, so
  there is nothing to `sync` when it moves to another computer.
- `shell.nix`, the same shell for `nix-shell` and direnv's `use nix`.
- git: the project is made a repository when it isn't in one, since a flake sees only what git
  tracks (and copies a whole directory that isn't in git, exports and all, to the store).
- With `lnix` there, LightNix's files (`lnix init --project`): `lnix develop` enters the shell, and
  the packages `lnix install <package>` puts in `lightnix.toml` join it.

`create-framescript sync <dir>` gives a project made without Nix all of this, and the other way
round, run without Nix, points it back at the FrameScript installed there.

`create-framescript doctor` says what there is with Nix: Nix and flakes, the GPU's driver, git and
LightNix. `install` and `ffmpeg` have nothing to do: Nix does that.

### The GPU's driver

NixOS has the GPU's drivers in `/run/opengl-driver` (`hardware.graphics.enable`, which the module
sets), and FrameScript uses them. On another Linux the system's drivers are built for its own libc,
which a program of Nix can't load: FrameScript draws with Mesa of nixpkgs there, which drives AMD's
and Intel's GPUs (and draws on the processor where there is no GPU for it). NVIDIA's own driver is
the exception: there use [nixGL](https://github.com/nix-community/nixGL) (`nixGL framescript ...`),
or set `FRAMESCRIPT_GPU_DRIVERS=system` and put the driver's libraries on `LD_LIBRARY_PATH`.
`VK_DRIVER_FILES`, when it is set, is used as it is.

### Working on FrameScript with Nix

`nix develop` in the repository has Rust, the libraries and FFmpeg 9 for `cargo build`,
`cargo test` and `cargo run` (AGENTS.md). The V8 of the `v8` crate is downloaded by Nix
(`nix/rusty-v8.nix`, `RUSTY_V8_ARCHIVE`): when Cargo.lock moves to another `v8`, its version and
hashes there move with it. `nix build .#framescript` builds the package; the git dependencies
(AntiWebUI, its wgpu) are fetched at the commits of Cargo.lock, and need nothing in the flake.

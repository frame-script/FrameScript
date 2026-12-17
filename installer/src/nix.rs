//! FrameScript with Nix: on NixOS, and on any Linux where Nix is.
//!
//! There FrameScript isn't built here and nothing is put in with a package manager: the flake of
//! FrameScript's repository builds it, with FFmpeg 9 and all it loads. A project gets a `flake.nix`
//! whose development shell has FrameScript in it (`nix develop`, or `lnix develop` where LightNix
//! set the project up), at the revision its `flake.lock` pins, and that shell links FrameScript's
//! source into the project as [`LINK`]. FrameScript itself goes on the system with
//! `lnix install github:frame-script/FrameScript` (NixOS with LightNix), the flake's NixOS module,
//! or `nix profile install`.
//!
//! The Nix package of create-framescript says where it comes from with variables: `FRAMESCRIPT_NIX`
//! (`1` for this, `0` for the other way), `FRAMESCRIPT_NIX_SOURCE` (FrameScript's source),
//! `FRAMESCRIPT_NIX_FLAKE` (the flake projects take FrameScript from) and `FRAMESCRIPT_NIX_REV`
//! (the revision they are locked at, that of the FrameScript built here already).

use crate::checks::{self, Check, Fix, Need, Report};
use crate::install;
use crate::system::{self, Vendor};
use crate::ui;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

/// Where a project's shell links FrameScript's source.
pub const LINK: &str = ".framescript";
/// What `.gitignore` gets for it.
pub const IGNORED: &str =
    "# FrameScript's source, which the shell of flake.nix links.\n.framescript\n";
/// The flake of FrameScript.
pub const FLAKE: &str = "github:frame-script/FrameScript";
/// What Nix needs to be told for flakes where they aren't on.
const FEATURES: [&str; 2] = ["--extra-experimental-features", "nix-command flakes"];

/// The FrameScript of Nix that projects are made for.
pub struct Nix {
    /// The flake projects take FrameScript from.
    pub flake: String,
    /// The revision they are locked at when they are made: that of the FrameScript here.
    pub rev: Option<String>,
    /// FrameScript's source that came with this create-framescript, in the Nix store.
    pub source: Option<PathBuf>,
}

impl Nix {
    pub fn from_env() -> Nix {
        let var = |name: &str| std::env::var(name).ok().filter(|v| !v.is_empty());
        Nix {
            flake: var("FRAMESCRIPT_NIX_FLAKE").unwrap_or_else(|| FLAKE.to_owned()),
            rev: var("FRAMESCRIPT_NIX_REV").filter(|r| r.chars().all(|c| c.is_ascii_hexdigit())),
            source: var("FRAMESCRIPT_NIX_SOURCE")
                .map(PathBuf::from)
                .filter(|p| p.is_dir()),
        }
    }

    /// The flake, at [`Nix::rev`] when there is one.
    fn locked(&self) -> Option<String> {
        let rev = self.rev.as_ref()?;
        let (base, query) = match self.flake.split_once('?') {
            Some((base, query)) => (base, Some(query)),
            None => (self.flake.as_str(), None),
        };
        // `github:owner/repo` takes the revision as a part of its path; the others as a parameter.
        let forge = ["github:", "gitlab:", "sourcehut:"]
            .iter()
            .any(|f| base.starts_with(f));
        Some(match (forge && base.matches('/').count() == 1, query) {
            (true, None) => format!("{base}/{rev}"),
            (true, Some(query)) => format!("{base}/{rev}?{query}"),
            (false, None) => format!("{base}?rev={rev}"),
            (false, Some(query)) => format!("{base}?{query}&rev={rev}"),
        })
    }
}

/// Whether FrameScript is to be had with Nix here: `--nix`, `FRAMESCRIPT_NIX=1` (which the Nix
/// package sets), or NixOS, where the other way can't work. `FRAMESCRIPT_NIX=0` says no.
pub fn wanted(flag: bool) -> bool {
    if flag {
        return true;
    }
    match std::env::var("FRAMESCRIPT_NIX").as_deref() {
        Ok("1") => true,
        Ok("0") => false,
        _ => is_nixos(),
    }
}

pub fn is_nixos() -> bool {
    Path::new("/etc/NIXOS").exists()
}

/// `flake.nix` of a project.
pub fn flake_nix(flake: &str) -> String {
    FLAKE_NIX.replace("{FLAKE}", flake)
}

const FLAKE_NIX: &str = r#"# The development shell of this FrameScript project: `nix develop` (or `lnix develop`), with
# `framescript`, FFmpeg 9 and `create-framescript` in it. FrameScript is at the revision flake.lock
# pins; `nix flake update framescript` moves it on. Made by create-framescript; the rest is yours.
{
  inputs.framescript.url = "{FLAKE}";
  # The nixpkgs FrameScript is built with, so that it is built once for the projects and the
  # system that share its revision.
  inputs.nixpkgs.follows = "framescript/nixpkgs";

  outputs =
    { nixpkgs, framescript, ... }:
    {
      devShells = framescript.lib.forAllSystems (system: {
        # With LightNix (`lnix init --project`), the packages of lightnix.toml join it.
        default = framescript.lib.mkShell {
          pkgs = nixpkgs.legacyPackages.${system};
          project = ./.;
          # More packages for the shell, e.g. `packages = [ nixpkgs.legacyPackages.${system}.nodejs ];`
        };
      });
    };
}
"#;

/// `shell.nix`, for `nix-shell` and direnv's `use nix`: the shell of `flake.nix`.
pub const SHELL_NIX: &str = r#"# For nix-shell and direnv (`use nix`): the shell of flake.nix, which `nix develop` enters.
(builtins.getFlake (toString ./.)).devShells.${builtins.currentSystem}.default
"#;

/// Gives the project in `dir` what it needs to be worked on with Nix, leaving what it has: a
/// `flake.nix` (and `shell.nix`), `.framescript` in `.gitignore`, git (a flake sees only the
/// files git does, and copies the rest of a directory that isn't in git to the Nix store), a
/// `flake.lock` at the revision of the FrameScript here, and LightNix's files when there is
/// `lnix`. What can't be done is said; the project is usable without it.
pub fn set_up(dir: &Path, nix: &Nix) -> Result<(), String> {
    let path = |name: &str| dir.join(name);
    let write = |name: &str, text: &str| {
        std::fs::write(path(name), text).map_err(|e| format!("{}: {e}", path(name).display()))
    };
    let mut tracked = Vec::new();
    for (name, text) in [
        ("flake.nix", flake_nix(&nix.flake)),
        ("shell.nix", SHELL_NIX.into()),
    ] {
        if !path(name).exists() {
            write(name, &text)?;
            tracked.push(name);
        }
    }
    let ignore = std::fs::read_to_string(path(".gitignore")).unwrap_or_default();
    if !ignore
        .lines()
        .any(|l| l.trim().trim_end_matches('/') == LINK)
    {
        let mut text = ignore;
        if !text.is_empty() && !text.ends_with('\n') {
            text.push('\n');
        }
        text += IGNORED;
        write(".gitignore", &text)?;
    }

    if system::find_program("git").is_some() {
        let in_git = git(dir, &["rev-parse", "--is-inside-work-tree"]);
        if in_git || git(dir, &["init", "-q"]) {
            if !in_git {
                println!(
                    "Made {} a git repository: the flake sees the files git does.",
                    dir.display()
                );
            }
            let mut args = vec!["add", "--intent-to-add", "--", ".gitignore"];
            args.extend(tracked.iter().copied());
            git(dir, &args);
        }
    } else {
        ui::warn(
            "there is no git: `nix develop` copies the whole project to the Nix store each time \
             (videos and exports too); `git init` in it keeps that to the files git tracks",
        );
    }

    if !path("flake.lock").exists() {
        let mut args: Vec<String> = FEATURES.iter().map(|s| (*s).to_owned()).collect();
        args.extend(["flake".into(), "lock".into()]);
        if let Some(locked) = nix.locked() {
            args.extend(["--override-input".into(), "framescript".into(), locked]);
        }
        println!("Locking FrameScript in flake.lock");
        let locked = Command::new("nix")
            .args(&args)
            .current_dir(dir)
            .stdin(Stdio::null())
            .status()
            .is_ok_and(|s| s.success());
        if locked {
            git(dir, &["add", "--intent-to-add", "--", "flake.lock"]);
        } else {
            ui::warn("flake.lock wasn't written: `nix flake lock` in the project writes it");
        }
    }

    if !path(".lightnix").exists() && system::find_program("lnix").is_some() {
        println!(
            "Setting it up for LightNix: `lnix develop` enters its shell, `lnix install` adds to it"
        );
        // What it says is about a shell of its own, which flake.nix has taken in already.
        let output = Command::new("lnix")
            .args(["init", "--project", "--yes", "--dir"])
            .arg(dir)
            .stdin(Stdio::null())
            .output();
        match output {
            Ok(output) if output.status.success() => {
                // The flake sees them only so.
                git(
                    dir,
                    &["add", "--intent-to-add", "--", "lightnix.toml", ".lightnix"],
                );
                if path("lnix.lock").exists() {
                    git(dir, &["add", "--intent-to-add", "--", "lnix.lock"]);
                }
            }
            Ok(output) => {
                print!("{}", String::from_utf8_lossy(&output.stdout));
                eprint!("{}", String::from_utf8_lossy(&output.stderr));
                ui::warn(
                    "LightNix's files weren't written: `lnix init --project` in the project writes them",
                );
            }
            Err(e) => ui::warn(&format!("can't run lnix: {e}")),
        }
    }
    Ok(())
}

/// Runs git in `dir`, quietly. Whether it worked.
fn git(dir: &Path, args: &[&str]) -> bool {
    Command::new("git")
        .args(args)
        .current_dir(dir)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .is_ok_and(|s| s.success())
}

/// The ways to put FrameScript on the system, as they are said.
pub fn ways() -> String {
    let lnix = if is_nixos() {
        format!(
            "  NixOS with LightNix:  sudo lnix install {FLAKE}\n  \
             NixOS:                the flake's nixosModules.default, with programs.framescript.enable = true\n"
        )
    } else {
        String::new()
    };
    format!(
        "{lnix}  Nix:                  nix profile install {FLAKE}\n\
         A project's shell (`nix develop` in it) has FrameScript without any of these."
    )
}

/// The `framescript` on the PATH, when it is Nix's.
fn framescript() -> Option<PathBuf> {
    let program = system::find_program("framescript")?;
    let real = std::fs::canonicalize(&program).unwrap_or_else(|_| program.clone());
    real.starts_with("/nix/store").then_some(program)
}

/// Looks at what FrameScript needs with Nix. Changes nothing.
pub fn checks() -> Report {
    let mut checks = Vec::new();
    let nix_version = system::output("nix", &["--version"]);
    checks.push(Check {
        id: "nix",
        what: "Nix",
        need: Need::Build,
        found: nix_version
            .as_deref()
            .map(|v| v.trim().to_owned())
            .ok_or_else(|| "there is no nix on the PATH".into()),
        fix: Some(Fix::Manual("Nix: https://nixos.org/download".into())),
    });
    let features = system::output("nix", &["config", "show", "experimental-features"])
        .or_else(|| system::output("nix", &["show-config"]))
        .unwrap_or_default();
    let flakes = features
        .lines()
        .filter(|l| !l.contains('=') || l.trim_start().starts_with("experimental-features"))
        .any(|l| l.split_whitespace().any(|w| w == "flakes"));
    checks.push(Check {
        id: "flakes",
        what: "flakes, for `nix develop` in projects",
        need: Need::Build,
        found: if nix_version.is_none() {
            Err("can't tell without nix".into())
        } else if flakes {
            Ok("on".into())
        } else {
            Err("experimental-features has no `flakes`".into())
        },
        fix: Some(Fix::Manual(if is_nixos() {
            "nix.settings.experimental-features = [ \"nix-command\" \"flakes\" ] in the configuration \
             (with LightNix: sudo lnix set --add nix.settings.experimental-features flakes); \
             programs.framescript.enable sets it"
                .into()
        } else {
            "`experimental-features = nix-command flakes` in ~/.config/nix/nix.conf".into()
        })),
    });
    checks.push(gpu_check());
    checks.push(Check {
        id: "ffmpeg",
        what: "FFmpeg 9, with its libraries",
        need: Need::Media,
        found: Ok("FrameScript's Nix package has its own".into()),
        fix: None,
    });
    checks.push(Check {
        id: "framescript",
        what: "framescript on the PATH",
        need: Need::Optional,
        found: framescript()
            .map(|p| p.display().to_string())
            .ok_or_else(|| "it is only in the shells of projects".into()),
        fix: Some(Fix::Manual(format!("one of these:\n{}", ways()))),
    });
    checks.push(Check {
        id: "git",
        what: "git, so that a flake copies only what git tracks",
        need: Need::Optional,
        found: system::find_program("git")
            .map(|p| p.display().to_string())
            .ok_or_else(|| "not installed".into()),
        fix: Some(Fix::Manual("git".into())),
    });
    checks.push(Check {
        id: "lnix",
        what: "LightNix, for `lnix develop` and `lnix install` in projects",
        need: Need::Optional,
        found: system::find_program("lnix")
            .map(|p| p.display().to_string())
            .ok_or_else(|| "not installed".into()),
        fix: Some(Fix::Manual(
            "https://github.com/LightNixOrg/LightNix".into(),
        )),
    });
    Report { pm: None, checks }
}

/// The GPU's driver: the system's on NixOS, Mesa of nixpkgs elsewhere (as the command sets it,
/// nix/package.nix), which has none for NVIDIA's own driver.
fn gpu_check() -> Check {
    let system_drivers =
        std::fs::read_dir("/run/opengl-driver/share/vulkan/icd.d").is_ok_and(|entries| {
            entries
                .flatten()
                .any(|e| e.path().extension().is_some_and(|x| x == "json"))
        });
    let nvidia = system::gpu_vendors().contains(&Vendor::Nvidia);
    let (found, fix) = if system_drivers {
        (Ok("the system's, in /run/opengl-driver".to_owned()), None)
    } else if is_nixos() {
        (
            Ok("Mesa of nixpkgs, which FrameScript brings: the system has none in /run/opengl-driver".to_owned()),
            None,
        )
    } else if nvidia {
        (
            Err("NVIDIA's own driver can't be loaded by Nix's programs: FrameScript would draw with \
                 Mesa on the processor, slowly"
                .to_owned()),
            Some(Fix::Manual(
                "nixGL (https://github.com/nix-community/nixGL): `nixGL framescript ...`, or \
                 FRAMESCRIPT_GPU_DRIVERS=system with the driver's libraries on LD_LIBRARY_PATH"
                    .into(),
            )),
        )
    } else {
        (
            Ok("Mesa of nixpkgs, which FrameScript brings".to_owned()),
            None,
        )
    };
    Check {
        id: "vulkan-driver",
        what: "a Vulkan driver for the GPU",
        need: Need::Run,
        found,
        fix,
    }
}

/// `doctor` with Nix.
pub fn doctor(nix: &Nix, json: bool) -> bool {
    let report = checks();
    let ready = report.ready(&[Need::Build, Need::Run, Need::Media]);
    if json {
        let mut out = checks::to_json(&report);
        let path = |p: PathBuf| p.display().to_string();
        let source = nix.source.clone();
        out["nix"] = true.into();
        out["flake"] = nix.flake.clone().into();
        out["rev"] = nix.rev.clone().into();
        out["launcher"] = framescript().map(path).into();
        out["library"] = source
            .as_ref()
            .map(|s| path(s.join("packages/framescript")))
            .into();
        out["docs"] = source
            .as_ref()
            .map(|s| path(s.join("docs/README.md")))
            .into();
        out["source"] = source.as_ref().map(|s| path(s.clone())).into();
        out["antiwebui"] = source
            .as_deref()
            .and_then(install::antiwebui_in)
            .map(|a| serde_json::json!({ "revision": a.revision, "url": a.url, "checkout": null }))
            .into();
        out["system"] = system::name().into();
        out["arch"] = std::env::consts::ARCH.into();
        println!("{}", serde_json::to_string_pretty(&out).expect("JSON"));
    } else {
        println!("FrameScript with Nix, from {}", nix.flake);
        if let Some(rev) = &nix.rev {
            println!("Revision: {rev}");
        }
        if let Some(source) = &nix.source {
            println!("Its source and documentation: {}", source.display());
        }
        println!("System: {}, {}\n", system::name(), std::env::consts::ARCH);
        checks::print(&report);
    }
    ready
}

#[cfg(test)]
mod tests {
    use super::*;

    fn nix(flake: &str, rev: Option<&str>) -> Nix {
        Nix {
            flake: flake.into(),
            rev: rev.map(str::to_owned),
            source: None,
        }
    }

    #[test]
    fn the_flake_is_locked_at_the_revision_here() {
        assert_eq!(nix(FLAKE, None).locked(), None);
        assert_eq!(
            nix(FLAKE, Some("abc123")).locked().as_deref(),
            Some("github:frame-script/FrameScript/abc123")
        );
        assert_eq!(
            nix("github:a/b?dir=x", Some("abc")).locked().as_deref(),
            Some("github:a/b/abc?dir=x")
        );
        assert_eq!(
            nix("git+https://example.com/fs", Some("abc"))
                .locked()
                .as_deref(),
            Some("git+https://example.com/fs?rev=abc")
        );
        assert_eq!(
            nix("git+file:///src/fs?ref=main", Some("abc"))
                .locked()
                .as_deref(),
            Some("git+file:///src/fs?ref=main&rev=abc")
        );
    }

    #[test]
    fn the_flake_takes_framescript_from_where_it_is_said() {
        let text = flake_nix("github:me/FrameScript");
        assert!(text.contains(r#"inputs.framescript.url = "github:me/FrameScript";"#));
        assert!(text.contains("framescript.lib.mkShell"));
        assert!(text.contains("project = ./.;"));
    }
}

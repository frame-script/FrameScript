# create-framescript as Nix gives it: it makes projects whose FrameScript comes from the flake
# (`nix develop` / `lnix develop` in them), and says what there is here, rather than building
# FrameScript and putting in packages as it does without Nix.
{
  lib,
  rustPlatform,
  makeWrapper,
  # installer/ of FrameScript's source, and its Cargo.lock as a path of the flake.
  src,
  cargoLockFile,
  # The source of FrameScript, which `doctor` says the documentation and the library are in.
  source,
  version,
  # The flake projects take FrameScript from, and the revision they are locked at when they are
  # made (null when it isn't known, as in a build of a working tree): the one this comes from, so
  # that the project's FrameScript is the one built here already.
  flake ? "github:frame-script/FrameScript",
  rev ? null,
}:

rustPlatform.buildRustPackage {
  pname = "create-framescript";
  inherit version src;
  cargoLock.lockFile = cargoLockFile;

  nativeBuildInputs = [ makeWrapper ];

  postFixup = ''
    wrapProgram $out/bin/create-framescript \
      --set-default FRAMESCRIPT_NIX 1 \
      --set-default FRAMESCRIPT_NIX_SOURCE ${source} \
      --set-default FRAMESCRIPT_NIX_FLAKE ${lib.escapeShellArg flake} \
      ${lib.optionalString (rev != null) "--set-default FRAMESCRIPT_NIX_REV ${rev}"}
  '';

  meta = {
    description = "Makes FrameScript projects, and says what FrameScript needs";
    homepage = "https://github.com/frame-script/FrameScript";
    license = with lib.licenses; [
      mit
      asl20
    ];
    mainProgram = "create-framescript";
  };
}

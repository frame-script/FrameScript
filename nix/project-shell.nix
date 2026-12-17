# The development shell of a FrameScript project (`framescript.lib.mkShell`): `framescript`,
# `create-framescript` and FFmpeg 9, and, when entered, `.framescript` in the project links to
# FrameScript's source at that revision, where tsconfig.json finds the library and an agent the
# documentation.
#
# A project that LightNix set up (`lnix init --project`: lightnix.toml and .lightnix/) has the
# packages and the variables of its lightnix.toml in the shell too, so that `lnix install <pkg>`
# there adds to it.
{ framescript }:

{
  pkgs,
  # The project's directory, `./.` of its flake.nix: where lightnix.toml is looked for.
  project ? null,
  packages ? [ ],
  inputsFrom ? [ ],
  shellHook ? "",
}:

let
  has = name: project != null && builtins.pathExists (project + "/${name}");
  lightnix = pkgs.lib.optional (has ".lightnix" && has "lightnix.toml") (
    import (project + "/.lightnix") {
      toml = project + "/lightnix.toml";
      lock = if has "lnix.lock" then project + "/lnix.lock" else null;
      inherit pkgs;
    }
  );
  source = framescript.framescript.source;
in
pkgs.mkShell {
  name = "framescript";
  inputsFrom = lightnix ++ inputsFrom;
  packages = [
    framescript.framescript
    framescript.create-framescript
    framescript.ffmpeg
  ]
  ++ packages;
  shellHook = ''
    # .framescript in the project (the directory of framescript.json, here or above): FrameScript's
    # source, kept from the garbage collector while the link is there.
    __framescript_dir=$PWD
    while [ "$__framescript_dir" != / ] && [ ! -e "$__framescript_dir/framescript.json" ]; do
      __framescript_dir=$(dirname "$__framescript_dir")
    done
    if [ -e "$__framescript_dir/framescript.json" ]; then
      __framescript_link=$__framescript_dir/.framescript
      if [ -L "$__framescript_link" ] || [ ! -e "$__framescript_link" ]; then
        if [ "$(readlink "$__framescript_link")" != ${source} ]; then
          rm -f "$__framescript_link"
          nix-store --add-root "$__framescript_link" --realise ${source} >/dev/null 2>&1 \
            || ln -s ${source} "$__framescript_link"
        fi
      else
        echo "framescript: $__framescript_link is not a link, and is left as it is" >&2
      fi
    fi
    unset __framescript_dir __framescript_link
  ''
  + shellHook;
}

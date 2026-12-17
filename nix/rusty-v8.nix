# V8 as rusty_v8 builds it, for the `v8` crate of Cargo.lock: its build script downloads this at
# build time otherwise, which a Nix build can't. deno_core asks for it with `simdutf` (and the
# custom libc++, which is in the archive). When Cargo.lock moves to another `v8`, `version` and the
# hashes move with it:
#
#   nix store prefetch-file https://github.com/denoland/rusty_v8/releases/download/v<version>/librusty_v8_simdutf_release_<target>.a.gz
{ fetchurl, stdenv }:

let
  version = "150.4.0";
  targets = {
    x86_64-linux = {
      target = "x86_64-unknown-linux-gnu";
      hash = "sha256-9IdiyhDR8fxgWkQcWuQw7Izh6egPFNePvELLh4wwtHY=";
    };
    aarch64-linux = {
      target = "aarch64-unknown-linux-gnu";
      hash = "sha256-U54oOBWjlqV5bzKFi0LlF7hY66rqqtBdAykO6MhkpSc=";
    };
  };
  system = stdenv.hostPlatform.system;
  inherit (targets.${system} or (throw "rusty_v8 has no build of V8 for ${system}")) target hash;
in
fetchurl {
  name = "librusty_v8-${version}-${target}.a.gz";
  url = "https://github.com/denoland/rusty_v8/releases/download/v${version}/librusty_v8_simdutf_release_${target}.a.gz";
  inherit hash;
  passthru = { inherit version; };
}

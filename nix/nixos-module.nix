# `programs.framescript`: FrameScript on NixOS, with what goes with it. `lnix install
# github:frame-script/FrameScript` imports this and enables it (lightnix.recipes.toml).
{ self }:

{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.programs.framescript;
  packages = self.packages.${pkgs.stdenv.hostPlatform.system};
in
{
  options.programs.framescript = {
    enable = lib.mkEnableOption "FrameScript, which makes videos from TSX";

    package = lib.mkOption {
      type = lib.types.package;
      default = packages.framescript;
      defaultText = lib.literalExpression "framescript.packages.\${system}.framescript";
      description = ''
        The `framescript` command. The flake's own, built with the nixpkgs it pins: the same as
        the one in the development shells of projects (`nix develop`), which are locked at the
        same revision when they are made, so that it is built once.
      '';
    };

    createFramescript.package = lib.mkOption {
      type = lib.types.package;
      default = packages.create-framescript;
      defaultText = lib.literalExpression "framescript.packages.\${system}.create-framescript";
      description = "`create-framescript`, which makes projects.";
    };

    ffmpeg = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          Whether to install FFmpeg 9 too, for `ffmpeg` and `ffprobe` in any terminal, which
          checking an exported video uses. FrameScript has its own either way. It is installed at
          a low priority: an FFmpeg installed otherwise wins.
        '';
      };
      package = lib.mkOption {
        type = lib.types.package;
        default = packages.ffmpeg;
        defaultText = lib.literalExpression "framescript.packages.\${system}.ffmpeg";
        description = "The FFmpeg to install.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [
      cfg.package
      cfg.createFramescript.package
    ]
    ++ lib.optional cfg.ffmpeg.enable (lib.lowPrio cfg.ffmpeg.package);

    # The GPU's drivers in /run/opengl-driver. Without them FrameScript draws with its own Mesa.
    hardware.graphics.enable = lib.mkDefault true;
    # Flakes, for the development shells of projects.
    nix.settings.experimental-features = [
      "nix-command"
      "flakes"
    ];
  };
}

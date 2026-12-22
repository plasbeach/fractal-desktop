{
  description = "Live fractal wallpaper you can zoom into almost forever";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

  outputs =
    { self, nixpkgs }:
    let
      each = nixpkgs.lib.genAttrs [
        "x86_64-linux"
        "aarch64-linux"
      ];
    in
    {
      packages = each (system: {
        default = nixpkgs.legacyPackages.${system}.callPackage ./package.nix { };
      });

      # home-manager: services.fractal-desktop.enable = true;
      homeModules.default =
        {
          config,
          lib,
          pkgs,
          ...
        }:
        let
          cfg = config.services.fractal-desktop;
        in
        {
          options.services.fractal-desktop = {
            enable = lib.mkEnableOption "the fractal-desktop wallpaper";
            package = lib.mkOption {
              type = lib.types.package;
              default = pkgs.callPackage ./package.nix { };
              defaultText = lib.literalExpression "fractal-desktop";
              description = "The package to use.";
            };
            settings = lib.mkOption {
              type = lib.types.attrs;
              default = { };
              example = {
                speed = 1.5;
              };
              description = "What goes in ~/.config/fractal-desktop/config.json, see the README.";
            };
          };
          config = lib.mkIf cfg.enable {
            home.packages = [ cfg.package ];
            xdg.configFile."fractal-desktop/config.json" = lib.mkIf (cfg.settings != { }) {
              text = builtins.toJSON cfg.settings;
            };
            systemd.user.services.fractal-desktop = {
              Unit = {
                Description = "fractal-desktop wallpaper";
                PartOf = [ "graphical-session.target" ];
                After = [ "graphical-session.target" ];
              };
              Service = {
                ExecStart = lib.getExe cfg.package;
                Restart = "on-failure";
              };
              Install.WantedBy = [ "graphical-session.target" ];
            };
          };
        };

      formatter = each (system: nixpkgs.legacyPackages.${system}.nixfmt-rfc-style);
    };
}

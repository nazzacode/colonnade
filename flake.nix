{
  description = "Colonnade: columns and tabs for Hyprland. New windows open as tabs, columns always fit the screen.";
  # must be the nixpkgs your Hyprland comes from: the tab bar plugin only loads into the exact build it was made for
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      each = f: nixpkgs.lib.genAttrs systems (s: f nixpkgs.legacyPackages.${s});
      simpleIcons = pkgs: pkgs.fetchzip {
        name = "simple-icons-16.34.0";
        url = "https://registry.npmjs.org/simple-icons/-/simple-icons-16.34.0.tgz";
        hash = "sha256-HhdP+SUxVpuQtMdiqDKcC/kIwEKeNfoTXIChUkQUo6Y=";
      };
      glassTabs = pkgs: pkgs.callPackage ./glass-tabs/package.nix { };
      # the folder `require("colonnade")` loads; plugin = null → plain tab bar
      folder = pkgs: { plugin ? null }: pkgs.runCommand "colonnade" { } ''
        mkdir -p $out && cp -r ${self}/*.lua ${self}/icons ${self}/glass-tabs $out/ && chmod -R u+w $out
        ln -s ${simpleIcons pkgs}/icons $out/icons/simple-icons
        ${pkgs.lib.optionalString (plugin != null) "ln -s ${plugin}/lib/glass-tabs.so $out/glass-tabs/glass-tabs.so"}
      '';
    in
    {
      packages = each (pkgs: rec {
        default = folder pkgs { };
        glass-tabs = glassTabs pkgs;
        with-glass-tabs = folder pkgs { plugin = glass-tabs; };
      });

      # Hyprland that also reports border drags to the layout (rebuilds Hyprland; optional)
      overlays.resize = _: prev: {
        hyprland = prev.hyprland.overrideAttrs (o: { patches = (o.patches or [ ]) ++ [ ./patches/hyprland-lua-layout-resize.patch ]; });
      };

      # Home Manager: colonnade.enable → ~/.config/hypr/colonnade. Built from *your* pkgs, so the plugin matches your Hyprland
      homeModules.default = { config, lib, pkgs, ... }: {
        options.colonnade = {
          enable = lib.mkEnableOption "Colonnade, columns and tabs for Hyprland";
          glassTabs = lib.mkEnableOption "the frosted tab bar with app logos (compiled plugin, tested on Hyprland 0.56.2)";
        };
        config = lib.mkIf config.colonnade.enable {
          xdg.configFile."hypr/colonnade".source = folder pkgs { plugin = if config.colonnade.glassTabs then glassTabs pkgs else null; };
        };
      };

      checks = each (pkgs: {
        layout = pkgs.runCommand "colonnade-tests" { nativeBuildInputs = [ pkgs.lua5_5 ]; } ''
          cp -r ${self} src && chmod -R u+w src
          lua src/tests/layout_test.lua src && lua src/tests/drawers_test.lua src && touch $out
        '';
        config = pkgs.runCommand "colonnade-verify-config" { nativeBuildInputs = [ pkgs.hyprland ]; } ''
          export HOME=$PWD XDG_RUNTIME_DIR=$PWD; mkdir -p .config/hypr
          ln -s ${self} .config/hypr/colonnade
          # on the stock config, and on an empty one: nothing may lean on what the stock config defines
          for base in ${pkgs.hyprland}/share/hypr/hyprland.lua /dev/null; do
            { cat $base; echo 'require("colonnade").setup({ keys = "SUPER", drawers = true })'; } > .config/hypr/hyprland.lua
            Hyprland --verify-config | tee log; grep -q "config ok" log
          done
          touch $out
        '';
      });
    };
}

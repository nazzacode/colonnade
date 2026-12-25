# hypr-glass-tabs (EwhenJoo, MIT) + our patch, built against the hyprland in `pkgs`.
{ lib, hyprlandPlugins, fetchFromGitHub, hyprland, lua, librsvg }:
hyprlandPlugins.mkHyprlandPlugin {
  pluginName = "hypr-glass-tabs";
  version = "1.2.1-colonnade";
  src = fetchFromGitHub {
    owner = "EwhenJoo";
    repo = "hypr-glass-tabs";
    rev = "93a842dc4932d40c1b7e4454dc24907645bb7592";
    hash = "sha256-RY/POUuBWp3MsDrsY7d5yKmTXz3tQ4QdHyV01rZfGKw=";
  };
  patches = [ ./hypr-glass-tabs.patch ];
  buildInputs = [ lua librsvg ];
  makeFlags = [ "HYPRLAND_INCLUDE=${hyprland.dev or hyprland}/include/hyprland" ];
  buildFlags = [ "build/glass-tabs.so" ];
  installPhase = "install -Dm755 build/glass-tabs.so $out/lib/glass-tabs.so";
  meta = {
    description = "Frosted tab bar with app logos for Hyprland";
    homepage = "https://github.com/EwhenJoo/hypr-glass-tabs";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
}

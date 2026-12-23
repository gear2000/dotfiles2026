{ pkgs, ... }:

let
  # Keep the preview tag and its GitHub release SHA-256 digests in sync.
  version = "2026-12-05-47171967debc";
  assets = {
    "aarch64-darwin" = {
      name = "herdr-macos-aarch64";
      sha256 = "1ef354363d60cd34e08520a794fde81e5ed3d7b26feb650c43e2f914d9cb53fe";
    };
    "x86_64-darwin" = {
      name = "herdr-macos-x86_64";
      sha256 = "f9372c70246b85b4cba15c776e3aa3a648d103d027ffeedde2384058e3617e82";
    };
    "aarch64-linux" = {
      name = "herdr-linux-aarch64";
      sha256 = "9f263cff7f5b4299ce6d28e09710fbfc4653eda9a20b19cb257e258d37dd9e56";
    };
    "x86_64-linux" = {
      name = "herdr-linux-x86_64";
      sha256 = "61aef1925cd2a6139bcd12a86a208c8c927c554ee55b02af1c774898113a8f63";
    };
  };
  system = pkgs.stdenv.hostPlatform.system;
  asset = assets.${system} or (throw "herdr ${version}: no release binary for ${system}");

  herdr = pkgs.stdenvNoCC.mkDerivation {
    pname = "herdr";
    inherit version;
    src = pkgs.fetchurl {
      url = "https://github.com/herdrdev/herdr/releases/download/preview-${version}/${asset.name}";
      inherit (asset) sha256;
    };
    dontUnpack = true;
    installPhase = ''
      install -Dm755 "$src" "$out/bin/herdr"
    '';
  };
in
{
  # Binary only. Herdr's config and integrations stay with llm-config-setup.
  home.packages = [ herdr ];
}

{
  description = "Avalon: Qwen3.8-Flash-Next and Qwen4-35B-A3B served by a ROCm llama.cpp fork, packaged for NixOS";

  inputs.nixpkgs.url = "https://channels.nixos.org/nixpkgs-unstable/nixexprs.tar.zst";

  # ROCm 10: ROCn's Nix build of AMD's TheRock, with a public binary cache. Its artifacts are built against
  # ROCn's own nixpkgs pin, and the engine that links them takes that same pin, which is what this follows.
  inputs.rocn.url = "github:clhodapp/rocn";
  inputs.nixpkgs-rocm10.follows = "rocn/nixpkgs";

  # The ROCm 10 engine and everything ROCn's ROCm tree needs come from ROCn's cache, which nothing else
  # mirrors. Honoured when this flake is built from directly; a NixOS host gets it from the module.
  nixConfig = {
    extra-substituters = [ "https://nix-cache.clhodapp.dev" ];
    extra-trusted-public-keys = [
      "nix-cache.clhodapp.dev-1:XV9+Oon4syQ1T63EtZgjcF+FcAQkOLr78BuY88n9pDM="
    ];
  };

  outputs =
    inputs@{ nixpkgs, ... }:
    let
      overlay = import ./overlays/default.nix {
        inherit (inputs) rocn nixpkgs-rocm10;
      };

      # ROCm from nixpkgs and the AMD cards this targets are x86_64-linux. The model and the draft head
      # are unfree redistributable weights, so this package set enables allowUnfree; consumers that only
      # take the engine are unaffected.
      pkgs = import nixpkgs {
        system = "x86_64-linux";
        config.allowUnfree = true;
        overlays = [ overlay ];
      };
    in
    {
      packages.x86_64-linux = {
        inherit (pkgs)
          avalon
          avalon-rocm10
          avalon-mtp
          avalon-mtp-qwen4
          avalon-mmproj
          avalon-mmproj-qwen4
          avalon-langfix
          avalon-hrx
          avalon-model
          avalon-model-qwen4
          ;
        # What the service runs by default: the engine against ROCm 10 from ROCn. `avalon` is the same
        # engine against the ROCm 7 of nixpkgs (services.avalon.rocmVersion).
        default = pkgs.avalon-rocm10;
      };

      nixosModules.avalon = ./modules/services/avalon.nix;

      overlays.default = overlay;
    };

}

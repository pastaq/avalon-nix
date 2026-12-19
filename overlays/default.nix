# The packages of this flake. It takes the flake's inputs because the ROCm 10 engine does not build against
# the package set this overlay is applied to: ROCn's artifacts link the nixpkgs of ROCn's own pin, and a build
# against them has to take that pin too, or it links one glibc and runs against another. See overlays/rocms.nix.
inputs: final: prev:
let
  # The package set ROCn publishes its ROCm 10 from: ROCn's nixpkgs pin with its default overlay.
  rocm10 = import inputs.nixpkgs-rocm10 {
    system = final.stdenv.hostPlatform.system;
    config.allowUnfree = true;
    overlays = [ inputs.rocn.overlays.default ];
  };

  # The two ROCms the engine builds against, and the ISA table of the ROCm 10 one, which the service checks.
  rocms = import ./rocms.nix {
    lib = final.lib;
    inherit (final) stdenv rocmPackages;
    inherit rocm10;
  };

  avalon-mtp = final.callPackage ../pkgs/by-name/av/avalon-mtp/package.nix { };
  avalon-mtp-qwen4 = final.callPackage ../pkgs/by-name/av/avalon-mtp-qwen4/package.nix { };
  avalon-mmproj = final.callPackage ../pkgs/by-name/av/avalon-mmproj/package.nix { };
  avalon-mmproj-qwen4 = final.callPackage ../pkgs/by-name/av/avalon-mmproj-qwen4/package.nix { };
  avalon-langfix = final.callPackage ../pkgs/by-name/av/avalon-langfix/package.nix { };
  avalon-hrx = final.callPackage ../pkgs/by-name/av/avalon-hrx/package.nix { };
in
{
  inherit
    avalon-mtp
    avalon-mtp-qwen4
    avalon-mmproj
    avalon-mmproj-qwen4
    avalon-langfix
    avalon-hrx
    ;

  # What the engine can be built against, and the ISAs ROCn's GPU families cover; services.avalon.rocmVersion
  # picks between the two and the service checks the third.
  avalonRocms = rocms;

  # The engine, once against each ROCm. avalon-rocm10 is built in ROCn's package set, and so is the engine of
  # either: services.avalon.rocmVersion picks which one the service runs.
  avalon = final.callPackage ../pkgs/by-name/av/avalon/package.nix {
    rocm = rocms.nixpkgs;
  };
  avalon-rocm10 = rocm10.callPackage ../pkgs/by-name/av/avalon/package.nix {
    rocm = rocms.rocn;
  };

  # No projector is passed in here: images are the service's choice (services.avalon.vision.enable takes
  # avalon-mmproj for qwen3.8 and avalon-mmproj-qwen4 for qwen4), and a consumer that wants one inside the model
  # directory can override that model with mmprojPackage = pkgs.avalon-mmproj. avalon-langfix is not linked in
  # either: it reaches llama-server as --lora on the service's own command line.
  avalon-model = final.callPackage ../pkgs/by-name/av/avalon-model/package.nix {
    mtpPackage = avalon-mtp;
  };
  avalon-model-qwen4 = final.callPackage ../pkgs/by-name/av/avalon-model-qwen4/package.nix {
    mtpPackage = avalon-mtp-qwen4;
  };
}

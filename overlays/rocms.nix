# The two ROCms the Avalon engine builds against, as pkgs/by-name/av/avalon/package.nix reads them:
#
#   version      - the ROCm the engine is linked with, which the service reads for its checks
#   stdenvFor    - the ISA list -> the stdenv to build the engine with
#   hipCompiler  - the clang that compiles HIP, or null when that stdenv names one itself
#   buildInputs  - the ROCm libraries ggml links
#   env          - what ggml's HIP cmake reads to find the ROCm tree and its device bitcode
#   stdenvArchs  - whether that stdenv names the GPU targets itself, which the engine then clears and puts
#                  back as the ISAs asked for
#
# `nixpkgs` is the ROCm of nixpkgs, 7.x, with this package set's own stdenv. `rocn` is ROCn's build of AMD's
# TheRock 10.2 (https://github.com/clhodapp/rocn), which builds its kernels per GPU family rather than per
# ISA: the engine takes the HIP stdenv of the families its ISAs fall in, and that stdenv carries the merged
# ROCm tree and TheRock's clang.
#
# ROCn's artifacts are built against ROCn's own nixpkgs pin, so `rocm10` is that pin with ROCn's default
# overlay on it - the package set its published binary cache holds, and the one a build against those
# artifacts has to link, since their libraries carry run paths into it.
{
  lib,
  stdenv,
  rocmPackages,
  rocm10,
}:
let
  nixpkgs = {
    version = rocmPackages.clr.version;
    stdenvFor = _hipArchs: stdenv;
    hipCompiler = "${rocmPackages.llvm.clang}/bin/clang";
    buildInputs = [
      rocmPackages.clr
      rocmPackages.hipblas
      rocmPackages.rocblas
    ];
    env = {
      ROCM_PATH = "${rocmPackages.clr}";
      HIP_DEVICE_LIB_PATH = "${rocmPackages.rocm-device-libs}/amdgcn/bitcode";
    };
    stdenvArchs = false;
  };

  # TheRock's GPU families, by the ISA of the card. The families are what ROCn builds its device code per,
  # so an ISA it has no family for has no ROCm 10 kernels (rocn's pkgs/default.nix names the families and
  # the targets of each).
  families = {
    gfx900 = "gfx900";
    gfx906 = "gfx906";
    gfx908 = "gfx908";
    gfx90a = "gfx90a";
    gfx90c = "gfx90c";
    gfx940 = "gfx94X";
    gfx941 = "gfx94X";
    gfx942 = "gfx94X";
    gfx950 = "gfx950";
    gfx1010 = "gfx101X";
    gfx1011 = "gfx101X";
    gfx1012 = "gfx101X";
    gfx1030 = "gfx103X";
    gfx1031 = "gfx103X";
    gfx1032 = "gfx103X";
    gfx1033 = "gfx103X";
    gfx1034 = "gfx103X";
    gfx1035 = "gfx103X";
    gfx1036 = "gfx103X";
    gfx1100 = "gfx110X";
    gfx1101 = "gfx110X";
    gfx1102 = "gfx110X";
    gfx1103 = "gfx110X";
    gfx1150 = "gfx115X";
    gfx1151 = "gfx115X";
    gfx1152 = "gfx115X";
    gfx1153 = "gfx115X";
    gfx1170 = "gfx117X";
    gfx1171 = "gfx117X";
    gfx1200 = "gfx120X";
    gfx1201 = "gfx120X";
    gfx1250 = "gfx125X";
  };
  familyNames = lib.unique (lib.attrValues families);

  familiesOf =
    hipArchs:
    let
      unknown = builtins.filter (isa: !families ? ${isa}) hipArchs;
    in
    if unknown != [ ] then
      throw ''
        ROCn builds no ROCm 10 kernels for ${lib.concatStringsSep ", " unknown}: services.avalon.hipArchs wants
        an ISA of one of its GPU families (${lib.concatStringsSep " " familyNames}), and the ROCm 7 engine of
        nixpkgs takes any gfx9/gfx10/gfx11/gfx12 ISA - set services.avalon.rocmVersion = "7" for that
      ''
    else
      lib.unique (map (isa: families.${isa}) hipArchs);

  # TheRock's release, which ROCn puts in the name of every ROCm tree: rocm-gfx115X-gfx110X-10.2.0.
  version = lib.head (
    lib.strings.match ".*-([0-9]+\\.[0-9]+\\.[0-9]+)" rocm10.rocn.gfx110X.rocm.name
  );

  rocn = {
    inherit version;
    # hipBLASLt, rocBLAS and hipBLAS, with the HIP runtime and the compiler of the tree around them. The
    # stdenv's tree is what the engine links at run time, so it stays out of the package's own inputs.
    stdenvFor =
      hipArchs:
      (rocm10.rocn.forFamilies (familiesOf hipArchs)).hipStdenvWithPackages (rocmPkgs: [ rocmPkgs.blas ]);
    hipCompiler = null;
    buildInputs = [ ];
    env = { };
    stdenvArchs = true;
  };
in
{
  inherit families familyNames;
  inherit nixpkgs rocn;
}

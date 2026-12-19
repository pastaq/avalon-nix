# Avalon: the llama.cpp fork that runs Qwen3.8-Flash-Next and Qwen4-35B-A3B with the experts in system RAM
# (Linux, ROCm). One build serves either model.
# The model and the MTP draft head are separate packages, and the flags the launcher passes are the
# NixOS module's business.
#
#   pkgs.callPackage ./package.nix { rocm = pkgs.avalonRocms.nixpkgs; hipArchs = [ "gfx1100" "gfx1201" ]; }
#
# The kernels are tuned on a gfx1100 (RX 7900 XT); another RDNA3 target builds with the source's own
# warning. The default set adds gfx1151 (Ryzen AI MAX / Strix Halo, RDNA3.5): upstream's install.sh
# refuses APUs, but the fork's own ROCm CI runs gfx1151. RDNA4 (gfx1201 / gfx1200) is accepted by
# install.sh and reported working, but unmeasured upstream and without the RDNA3-only chunked prompt GDN
# kernel, so it is left out of the default set. The build needs no network: the UI is
# disabled rather than downloaded, and the fork vendors its httplib.

{
  lib,
  stdenv,
  fetchFromGitHub,
  cmake,
  ninja,
  pkg-config,
  openssl,
  # The ROCm the engine builds against, in the shape overlays/rocms.nix gives it: version, stdenvFor,
  # hipCompiler, buildInputs, env, and stdenvArchs for a stdenv that names the GPU targets itself.
  rocm,
  hipArchs ? [
    "gfx1100"
    "gfx1101"
    "gfx1102"
    "gfx1151"
  ],
}:

let
  inherit (lib)
    cmakeBool
    cmakeFeature
    optionals
    ;

  # The repository's two tags (main-b11524, main-b11532) point at commits of October, well behind main,
  # so the pin stays a commit: the head of main on 2026-12-17, whose CMakeLists.txt still reports 0.8.0-dev.
  # A bump means re-pinning the unpacked archive's hash.
  #
  # The 26 commits since 1e9a6d4 touch no cmake file: HRX support and the RDNA2 kernels of this range are
  # sources under ggml/src/ggml-cuda, which that cmake picks up with its globs over *.cu and *.cuh, so no
  # option this package sets has changed. What changed is what install.sh hands the server at launch, which
  # is the module's business: Qwen4 drafts up to 4 tokens rather than a fixed 2, RDNA2 (gfx1030 - gfx1032)
  # joins the cards install.sh accepts, the kernel memory tune takes a fourth setting (the engine now mlocks
  # its experts), and the launcher can preload AMD's experimental HRX runtime in place of ROCm's
  # libamdhip64 (pkgs.avalon-hrx, services.avalon.hrx). The engine reads the draft vocabularies from the
  # source tree, and no cmake rule installs them, so postInstall takes them into $out.
  #
  # The ROCm comes from overlays/rocms.nix: nixpkgs' 7.2.4, which upstream measures, or ROCn's TheRock 10.2,
  # which upstream recommends. Either way the cmake call is the same; what differs is the tree the engine
  # compiles against and the stdenv that compiles it - ggml's ggml-hip cmake reads $ROCM_PATH for the tree, and
  # nixpkgs' ROCM_PATH and HIP_DEVICE_LIB_PATH come from this package's own env while ROCn's come from the setup
  # hook and clang resource directory of its HIP stdenv. HRX aside, which is measured on 10.2 alone. The
  # -isystem $ROCM_PATH/include upstream added for hosts that ship HIP's headers in /usr/include/hip is moot in
  # the sandbox.
  version = "0.8.0-dev";

  # ROCm 10 from ROCn comes with its own HIP stdenv, which carries the ROCm tree and TheRock's clang; ROCm 7
  # from nixpkgs builds with this package set's own stdenv and takes rocmPackages as inputs.
  buildStdenv = rocm.stdenvFor hipArchs;
in

buildStdenv.mkDerivation (finalAttrs: {
  pname = "avalon";
  inherit version;

  src = fetchFromGitHub {
    owner = "freriadoc";
    repo = "Avalon";
    rev = "176e0092241bbc53501d3f93aceed0e8f766848a";
    hash = "sha256-RfVCDWmNVgO41h1rRFaMxg2ZJW/0luTlTGLxmoAaIH8=";
  };

  nativeBuildInputs = [
    cmake
    ninja
    pkg-config
  ];

  buildInputs = [
    openssl
  ]
  ++ optionals stdenv.hostPlatform.isLinux rocm.buildInputs;

  cmakeFlags = [
    (cmakeBool "LLAMA_BUILD_SERVER" true)
    (cmakeBool "LLAMA_BUILD_COMMON" true)
    # The server lives under tools/, so the tools tree has to be built; its other binaries come along
    # (llama-cli, quantize, gguf-split), and llama-server needs libllama-server-impl.so from the same tree.
    (cmakeBool "LLAMA_BUILD_TOOLS" true)
    (cmakeBool "LLAMA_BUILD_TESTS" false)
    (cmakeBool "LLAMA_BUILD_EXAMPLES" false)
    (cmakeBool "LLAMA_BUILD_APP" false)
    (cmakeBool "LLAMA_BUILD_UI" false)
    (cmakeBool "LLAMA_USE_PREBUILT_UI" false)
    (cmakeBool "LLAMA_OPENSSL" true)
    (cmakeBool "BUILD_SHARED_LIBS" true)
    (cmakeBool "CMAKE_SKIP_BUILD_RPATH" true)
    (cmakeBool "GGML_NATIVE" false)
    # GGML_NATIVE off takes every x86 ISA option off with it: they default to INS_ENB, which cmake clears
    # under SOURCE_DATE_EPOCH. The CPU backend then builds for baseline x86-64, and part of the hosted
    # MoE's experts is computed there - upstream's install.sh asks for AVX2 outright. So name the ISAs
    # (x86-64-v3) rather than turning GGML_NATIVE on, which would tie the build to the build machine.
    (cmakeBool "GGML_AVX" true)
    (cmakeBool "GGML_AVX2" true)
    (cmakeBool "GGML_BMI2" true)
    (cmakeBool "GGML_FMA" true)
    (cmakeBool "GGML_F16C" true)
    (cmakeBool "GGML_HIP" true)
    (cmakeFeature "CMAKE_HIP_ARCHITECTURES" (lib.concatStringsSep ";" hipArchs))
  ]
  # nixpkgs' ROCm needs the clang that compiles HIP named; ROCn's HIP stdenv puts its own in the flags.
  ++ lib.optionals (rocm.hipCompiler != null) [
    (cmakeFeature "CMAKE_HIP_COMPILER" rocm.hipCompiler)
  ];

  # Two things to put right after ROCn's HIP stdenv has had its say. Its targets hook appends with
  # appendToVar, which flattens the cmakeFlags array into a single word, so cmake would get every flag of this
  # package in one argument and read only the first of them; and the hook names the GPU targets of the whole
  # family these ISAs fall in, where the engine wants the ISAs asked for. So: split the flags back apart, drop
  # the family's targets, and name this package's own at the end, where cmake reads it last.
  preConfigure = lib.optionalString rocm.stdenvArchs ''
    flags=()
    for entry in "''${cmakeFlags[@]}"; do
      for flag in $entry; do
        case "$flag" in
          -DCMAKE_HIP_ARCHITECTURES* | -DGPU_TARGETS* | -DAMDGPU_TARGETS*) ;;
          *) flags+=("$flag") ;;
        esac
      done
    done
    flags+=("-DCMAKE_HIP_ARCHITECTURES=${lib.concatStringsSep ";" hipArchs}")
    cmakeFlags=("''${flags[@]}")
  '';

  # What ggml's HIP cmake reads to find the ROCm tree and the device bitcode.
  env = rocm.env;

  # The token lists --spec-draft-vocab cuts an MTP draft's LM head to (Strata's, MIT, little-endian int32
  # ids for the 248,320-token Qwen tokenizer). Vendored in the source and installed by no cmake rule, so
  # they travel with the engine the service runs.
  postInstall = ''
    install -d $out/share/avalon/draft-vocab
    cp ${finalAttrs.src}/data/draft-vocab/*.bin $out/share/avalon/draft-vocab/
    install -Dm644 ${finalAttrs.src}/licenses/LICENSE-strata $out/share/licenses/avalon/LICENSE-strata
  '';

  passthru = {
    # The ROCm the engine is linked against, which the service reads for its checks.
    rocmVersion = rocm.version;
    inherit hipArchs;
  };

  meta = {
    description = "Inference server for Qwen3.8-Flash-Next and Qwen4-35B-A3B with the MoE experts in system RAM, on one AMD GPU (ROCm)";
    homepage = "https://github.com/freriadoc/Avalon";
    license = lib.licenses.mit;
    mainProgram = "llama-server";
    platforms = [ "x86_64-linux" ];
  };
})

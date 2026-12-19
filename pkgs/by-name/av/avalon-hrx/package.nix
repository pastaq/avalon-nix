# HRX: AMD's experimental HIP runtime, the alternative to ROCm's libamdhip64.so.7 that Avalon's launcher
# preloads with AVALON_HRX=1 (services.avalon.hrx). Upstream's build of the `avalon-1213` branch of its fork of
# github.com/ROCm/hrx-system - the prompt ring's copies on the SDMA engine, and one GPU queue at the process's
# start (HRX_GPU_QUEUE_COUNT). It is a binary built in manylinux_2_28 for glibc 2.27 or later, so there is no
# source here to compile: the release asset is the library itself, and its own dependencies are libstdc++ and
# libgcc, which a service preloading it finds only if they are named - hence the rpath autoPatchelfHook sets.
#
# Both ROCms the engine builds against carry that runtime under this soname - nixpkgs' 7.2.4 and ROCn's TheRock
# 10.2, whose libamdhip64 is 7.17.0 - so preloading it stands in for either, which is no measure of it working:
# it is a binary of upstream's own, built against AMD's TheRock archive rather than either Nix tree.
#
# Measured upstream on a gfx1100 under ROCm 10.2: the MTP generation step -7.4 % with Qwen3.8-Flash-Next and
# -11 % with Qwen4, prompt processing unchanged, nothing busy at idle. The engine turns its DFlash2 GPU drafter
# off under HRX and drafts with ggml instead. It stands in for the runtime the engine is linked against by
# soname, so the engine needs no rebuild - and nothing here is measured: it is a binary built against a ROCm
# other than the 7.2.4 nixpkgs ships. Preloaded on a gfx1151 host against that 7.2.4 it got as far as
# hipBLASLt, which then failed on an undefined ZSTD_getFrameContentSize: ROCm's own runtime pulls libzstd in
# through libhsa and HRX pulls in nothing, so something has to carry libzstd into the process before HRX can
# stand a chance there.

{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
}:

let
  tag = "hrx-avalon-1213"; # upstream's release, its fork at ad6f6d13a2 on HRX upstream c25e59e33a
  baseUrl = "https://github.com/freriadoc/Avalon/releases/download/${tag}";

  runtime = fetchurl {
    url = "${baseUrl}/libamdhip64.so.7";
    hash = "sha256-62gmfS8y4kMO/duvYYeW+fUr2g9wi0de6ptZTEAIgGs=";
  };

  license = fetchurl {
    url = "${baseUrl}/LICENSE-hrx";
    hash = "sha256-V5+mNInKRxR5PpD6d4syD4RSfX6+438XmNtIfoDBPMA=";
  };
in

stdenv.mkDerivation (finalAttrs: {
  pname = "avalon-hrx";
  version = "avalon-1213";

  src = runtime;
  dontUnpack = true;

  nativeBuildInputs = [ autoPatchelfHook ];
  buildInputs = [ stdenv.cc.cc.lib ];

  installPhase = ''
    runHook preInstall

    install -Dm755 ${runtime} $out/lib/libamdhip64.so.7
    install -Dm644 ${license} $out/share/licenses/avalon-hrx/LICENSE-hrx

    runHook postInstall
  '';

  meta = {
    description = "AMD's experimental HRX HIP runtime, which the Avalon service can preload in place of ROCm's libamdhip64";
    homepage = "https://github.com/freriadoc/hrx-system/tree/avalon-1213";
    license = [
      lib.licenses.asl20
      lib.licenses.llvm-exception
    ];
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
  };
})

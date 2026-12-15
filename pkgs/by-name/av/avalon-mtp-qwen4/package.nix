# MTP draft head for Qwen4-35B-A3B, ggml-org's Q8_0 one with a shared draft vocabulary. Unfree.

{
  lib,
  stdenvNoCC,
  fetchurl,
}:

let
  revision = "dadca510e9868e50db75c1da291661bdf6455313"; # HF main, 2026-12-15
  file = {
    name = "mtp-Qwen4-35B-A3B-shared-Q8_0.gguf";
    hash = "sha256-8t+z1NgrTFiJd2aNKq1mZJmgPCa5UoJgi/Zkif09eKM=";
  };
in

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "avalon-mtp-qwen4";
  version = "shared-q8-0";

  src = fetchurl {
    url = "https://huggingface.co/freriadoc/Qwen4-35B-A3B-Avalon-GGUF/resolve/${revision}/MTP/${file.name}";
    hash = file.hash;
  };

  dontUnpack = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out
    ln -s $src $out/${file.name}
    runHook postInstall
  '';

  meta = {
    description = "Shared-vocabulary Q8_0 MTP draft head for Qwen4-35B-A3B";
    homepage = "https://huggingface.co/freriadoc/Qwen4-35B-A3B-Avalon-GGUF";
    license = lib.licenses.unfreeRedistributable;
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    unrestricted = true;
  };
})

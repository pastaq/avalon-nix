# Qwen4-35B-A3B's MTP draft head: the small draft model that shares the main model's expert cache with
# the server. Pinned to the unsloth GGUF revision by the file's LFS SHA-256. Qwen license, so unfree.

{
  lib,
  stdenvNoCC,
  fetchurl,
}:

let
  revision = "252c8a4e6592fd0e6e9a603f0230eb55eddcbe5c"; # HF main, 2026-12-07
  file = {
    name = "mtp-Qwen4-35B-A3B-Q4_K.gguf";
    hash = "sha256-f4wLtIuD0sslvJfREGxtdRqL5YjvjdShCbGLFehuM6o=";
  };
in

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "avalon-mtp-qwen4";
  version = "q4-k";

  src = fetchurl {
    url = "https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/resolve/${revision}/MTP/${file.name}";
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
    description = "MTP draft head for the Qwen4-35B-A3B UD-Q4_K_M quantization";
    homepage = "https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF";
    license = lib.licenses.unfreeRedistributable;
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    unrestricted = true;
  };
})

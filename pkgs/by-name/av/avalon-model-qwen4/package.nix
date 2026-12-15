# Qwen4-35B-A3B hybrid 5-bit (freriadoc): three shards, plus the shared Q8_0 MTP head under MTP/.
# Closer to BF16 than unsloth UD-Q4_K_M, which looped on the gfx906. Unfree, pinned by LFS SHA-256.

{
  lib,
  stdenvNoCC,
  fetchurl,
  mtpPackage ? null,
}:

let
  revision = "dadca510e9868e50db75c1da291661bdf6455313"; # HF main, 2026-12-15
  baseUrl = "https://huggingface.co/freriadoc/Qwen4-35B-A3B-Avalon-GGUF/resolve/${revision}";
  mtpName = "mtp-Qwen4-35B-A3B-shared-Q8_0.gguf";

  files = [
    {
      name = "Qwen4-35B-A3B-Avalon-IQ4K-00001-of-00003.gguf";
      hash = "sha256-wDA7OHwh21OrypgAKXL/lRrLGJGfpQ3m0LYxkjBs5D4=";
    }
    {
      name = "Qwen4-35B-A3B-Avalon-IQ4K-00002-of-00003.gguf";
      hash = "sha256-Op1DaUVT1fg4fFNx+9MgGIT7QHQ9psltedR2fLYrmXQ=";
    }
    {
      name = "Qwen4-35B-A3B-Avalon-IQ4K-00003-of-00003.gguf";
      hash = "sha256-ZPBPBt0h/HWwkgSlgcECYTn4zJk2HgpOEqtCY2cVXI8=";
    }
  ];
in

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "avalon-model-qwen4";
  version = "avalon-iq4k-hybrid";

  srcs = map (
    f:
    fetchurl {
      url = "${baseUrl}/${f.name}";
      hash = f.hash;
    }
  ) files;

  dontUnpack = true;

  # llama.cpp finds the split shards by exact sibling names, so link them under their own names.
  installPhase = ''
    runHook preInstall
    mkdir -p $out
  ''
  + lib.concatStringsSep "\n" (
    lib.zipListsWith (f: path: "ln -s ${path} $out/${f.name}") files finalAttrs.srcs
    ++ lib.optionals (mtpPackage != null) [
      "mkdir -p $out/MTP"
      "ln -s ${mtpPackage}/${mtpName} $out/MTP/"
    ]
  )
  + "\nrunHook postInstall\n";

  meta = {
    description = "Qwen4-35B-A3B in Avalon's hybrid 5-bit, with its shared Q8_0 MTP head";
    homepage = "https://huggingface.co/freriadoc/Qwen4-35B-A3B-Avalon-GGUF";
    license = lib.licenses.unfreeRedistributable;
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    unrestricted = true;
  };
})

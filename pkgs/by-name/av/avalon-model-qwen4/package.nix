# Qwen4-35B-A3B in unsloth's UD-Q4_K_M quantization: two GGUF shards, plus the MTP draft head under MTP/.
#
# The model is a hybrid: three layers of linear attention for each of full attention, four hyper-
# connections per block, a lightning indexer, and 512 routed experts. That shape asks much less of the
# card per token of context than Flash-Next does. Measured on a 16 GB gfx906: KV takes 11 KiB per token,
# so 131072 costs 1.4 GiB and leaves the expert cache its full size; prefill holds 1.2-1.4 M tok/s out
# to 97k tokens of prompt, and decode reaches 60 tok/s once that cache is warm. The weights themselves
# are 37 GB against Flash-Next's 89 GiB.
#
# The GGUF carries the Qwen license, so this package is unfree and needs nixpkgs.config.allowUnfree.
# Nothing is fetched at build time beyond these pinned files: each is held by its LFS SHA-256, so a bump
# re-pins the hashes. Building it alone (nix build .#avalon-model-qwen4) warms the cache before a machine
# switches over. The output symlinks its files into the store rather than copying them.

{
  lib,
  stdenvNoCC,
  fetchurl,
  mtpPackage ? null,
}:

let
  revision = "252c8a4e6592fd0e6e9a603f0230eb55eddcbe5c"; # HF main, 2026-12-07
  baseUrl = "https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/resolve/${revision}/UD-Q4_K_M";
  mtpName = "mtp-Qwen4-35B-A3B-Q4_K.gguf";

  files = [
    {
      name = "Qwen4-35B-A3B-UD-Q4_K_M-00001-of-00002.gguf";
      hash = "sha256-030ZCZ/zwu68WMC+qeCRn7ShpGl9YeYIFmB2JIm19DM=";
    }
    {
      name = "Qwen4-35B-A3B-UD-Q4_K_M-00002-of-00002.gguf";
      hash = "sha256-QZuThW55pvIzgWDZjTtrdQQsV3hq+SwwEEBbe4CNxLQ=";
    }
  ];
in

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "avalon-model-qwen4";
  version = "ud-q4-k-m";

  srcs = map (
    f:
    fetchurl {
      url = "${baseUrl}/${f.name}";
      hash = f.hash;
    }
  ) files;

  dontUnpack = true;

  # The store paths carry a hash prefix, so each file is linked under its own name: llama.cpp resolves
  # the split shards by exact sibling names.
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
    description = "Qwen4-35B-A3B in UD-Q4_K_M, with its MTP draft head";
    homepage = "https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF";
    license = lib.licenses.unfreeRedistributable;
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    unrestricted = true;
  };
})

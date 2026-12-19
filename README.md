# Avalon on NixOS

[Avalon](https://github.com/freriadoc/Avalon) is a llama.cpp fork that serves a large MoE on a single AMD
card: the weights are memory-mapped from system RAM and only a subset of the experts is resident on the
GPU. This flake packages the ROCm engine — built against [ROCn](https://github.com/clhodapp/rocn)'s TheRock
10.2 by default, or against nixpkgs' ROCm 7.2.4 — plus the two models Avalon supports, `qwen3.8`
(Qwen3.8-Flash-Next, the model upstream tunes on) and `qwen4` (Qwen4-35B-A3B), with their MTP draft heads, an
image projector for each, Qwen4's language-fix LoRA, AMD's experimental HRX runtime, and a NixOS service. The engine
itself carries the token lists an MTP draft may propose. Every source is pinned by commit or Hugging Face
revision with its own hash, and the build needs no network.

## Requirements

- **GPU**: RDNA2, RDNA3 or RDNA4 with 20 GiB+ of VRAM — upstream measures `gfx1100` (RX 7900 XT/XTX) and its
  installer detects `gfx1030`–`gfx1032` and `gfx1200`/`gfx1201` on user reports alone, unmeasured there. A
  `gfx1151` APU is refused by that installer but run by upstream's own ROCm CI.
  Below 20 GiB of VRAM the 256k context with MTP may not fit: set `maxContext = 65536`.
- **RAM**: `qwen3.8` — 16 GiB is upstream's floor, 32 GiB is comfortable; `qwen4` — 64 GiB, where its 20.5
  GiB of experts and 15.4 GiB embedding table live. A gfx1151 host wants 64 GiB too, since the card has no
  VRAM and maps system RAM through the GTT (~50% by default; raise it with
  `boot.kernelParams = [ "ttm.pages_limit=26214400" ]`). gfx1151 also wants kernel 6.18.4+.
- **Disk**: ~98 GiB for `qwen3.8` (89 GiB of weights plus the build), ~44 GiB for `qwen4`.

## NixOS module

```nix
{ inputs, ... }:
{
  imports = [ inputs.avalon.nixosModules.avalon ];
  nixpkgs.overlays = [ inputs.avalon.overlays.default ];
  nixpkgs.config.allowUnfree = true;   # the Qwen3.8 weights are redistributable, not free

  services.avalon = {
    enable = true;
    model = "qwen3.8";                 # or "qwen4"

    # What upstream's install.sh measures on its own machine and Nix cannot read. Declaring it
    # derives the card-appropriate defaults and turns install.sh's checks into assertions (which stop
    # the system from evaluating) and warnings; hardware.strict = false waves them through.
    hardware = {
      ramGb = 64;
      vramGb = 24;
      gpu = "gfx1100";
      avx2 = true;
    };

    rocmVersion = "10";                # ROCn's ROCm 10.2 (default), or "7" for nixpkgs' 7.2.4

    openFirewall = false;              # the server binds 127.0.0.1:8080
  };
}
```

`hardware` sets, via `mkDefault`, `hipArchs` to the card's one ISA, `launchBlocking` on gfx1151,
`hipMaxHwQueues` to 5 on RDNA3/RDNA4, and `maxContext` down to 65536 under 20 GiB of VRAM; a value set
beside any of these wins. Left unset, no default is derived and the host's RAM, VRAM and card go
unchecked — an RDNA4 or RDNA2 host then asks for its own ISA in `hipArchs` explicitly.

The unit runs `llama-server` as the `avalon` user from `/var/lib/avalon`, with `/dev/kfd` and `/dev/dri`,
`LimitMEMLOCK=infinity` (the engine mlocks the experts it registers with KFD), `MemorySwapMax = "0"`, and no
start timeout — the first prompt loads the graph and fills the expert cache, which takes minutes on a small
card. It also writes four kernel memory sysctls host-wide, the fourth of them
(`vm.compact_unevictable_allowed = 0`) what keeps compaction from moving those locked pages. Check the server
with:

```console
$ curl -s http://127.0.0.1:8080/v1/models | head
```

### Options

| Option | Default | Notes |
|---|---|---|
| `model` | `"qwen3.8"` | Which quant is served. Sets `modelPackage`, `modelFile`, `mtpFile`, `draftBatchSize`, the projector of `vision.package`, and `GGML_CUDA_MOE_CACHE_MIN_EXPERT_KB=256` for `qwen4`. Changing it does not rebuild the engine |
| `hardware` | `{ }` | `ramGb`, `vramGb`, `gpu`, `avx2`, `strict` — see above |
| `rocmVersion` | `"10"` | Which ROCm the engine is built against: `10` is [ROCn](https://github.com/clhodapp/rocn)'s build of AMD's TheRock 10.2, what upstream measures and recommends, and `7` is nixpkgs' `rocmPackages` at 7.2.4. `10` also adds ROCn's binary cache to `nix.settings`; see below |
| `package` | the engine of `rocmVersion`, overridden with `hipArchs` | `pkgs.avalon-rocm10` or `pkgs.avalon`; changing `hipArchs` rebuilds it |
| `modelPackage` | per model | The quant, whose first shard is opened by name and whose `MTP/` holds the draft head |
| `hipArchs` | `gfx1100 gfx1101 gfx1102 gfx1151` | ISA(s) to compile kernels for. Any gfx9/10/11/12 is accepted; upstream measures the first three, its installer now also detects RDNA2 (`gfx1030`–`gfx1032`) and RDNA4 on user reports, and the chunked prompt GDN kernel is RDNA3-only |
| `launchBlocking` | `false` | `HIP_LAUNCH_BLOCKING=1`, serializing launches. gfx1151 can return wrong output from batched inference without it; it costs throughput, so it stays off on discrete cards |
| `hipMaxHwQueues` | `null` | Compute queues per device (`GPU_MAX_HW_QUEUES`). RDNA3/RDNA4 MES wedges on a process holding 9, reporting the card at 100% busy for its whole life; ROCm 7.2.4 gives a process this cap plus two, so 5 there. Set it when the wedge shows, not to tune — capping queues serializes transfers. A knob of ROCm's runtime: HRX starts one queue |
| `hrx.*` | off | Preload AMD's experimental HRX runtime over ROCm's `libamdhip64.so.7` (`LD_PRELOAD`), what upstream's launcher does with `AVALON_HRX=1`: −7.4 % generation step on `qwen3.8` and −11 % on `qwen4`, measured on a `gfx1100` under ROCm 10.2 only, and off here because nothing about it is measured in NixOS. The engine drops its DFlash2 drafter under HRX |
| `maxContext` | `262144` | `-c`. Above 262144 the IQ3_KS dequant scales overflow |
| `batchSize`, `unifiedBatchSize` | `32768` | `-b`/`-ub`: a ceiling, not a promise. Each prompt runs in the largest ubatch the expert cache can lend VRAM for |
| `draftBatchSize` | 256 / 1024 | `-ubd` for the MTP draft, per model |
| `specType`, `draftMax` | `"draft-mtp"`, `4` | Drafter, and the ceiling on draft tokens per step. Qwen4's launcher names 4 since Dec 14 and Qwen3.8's leaves the engine's default of 4; the engine drafts fewer than the ceiling token by token. Upstream uses `"ngram-simple,draft-mtp"` on `qwen3.8`, which pays on repetitive traffic and loses to plain MTP on agent traffic |
| `draftVocab` | `"en-fr"` | The tokens the MTP draft may propose (`--spec-draft-vocab`), one of the lists the engine ships in its `share/avalon/draft-vocab`, or `full` for none. The draft's LM head is cut to the list at load, which makes each draft step faster; a token outside it is never drafted, so pick the language of the answers (`cjk`, `latin`, `cyrillic`, `arabic`, `fr`, `en`) |
| `languageFix.*` | off | LPFchan's 17.7 MB LoRA over Qwen4's LM head (`--lora`, or `--lora-scaled` at a `strength`), against that model's Han-character and English slips. `qwen4` alone, and off by default upstream too: it costs +0.9 % perplexity |
| `cacheQuantK`, `cacheQuantV`, `draftCacheQuant` | `q8_0`, `q4_0`, `q8_0` | KV cache quants (`-ctk`, `-ctv`, `-ctkd`/`-ctvd`) |
| `arenaMarginMb` | `null` (4096) | RAM the engine leaves free when it sizes the experts at start |
| `kernelMemoryTuning` | `true` | Write `vm.compaction_proactiveness=0`, `vm.watermark_boost_factor=0`, `vm.watermark_scale_factor=30` and `vm.compact_unevictable_allowed=0` through `boot.kernel.sysctl` (each `mkDefault`ed). The experts are registered with KFD unpinned, so compaction moves a page and the driver stalls every GPU queue until it is remapped; the engine mlocks them (`GGML_CUDA_MOE_MLOCK=0` leaves that off) and only the fourth setting keeps compaction away from locked pages |
| `disableSwap` | `true` | `MemorySwapMax = "0"` on the unit |
| `vision.*` | off | Images; see below |
| `modelFile`, `mtpFile` | per model | Files opened within the two packages |
| `host`, `port`, `stateDir`, `user`, `group`, `openFirewall` | `127.0.0.1`, `8080`, `/var/lib/avalon`, `avalon` | Unit plumbing; `stateDir` must be `/var/lib/<user>` |
| `extraArgs`, `env` | `[ ]`, `{ }` | Flags appended after the module's own (so `extraArgs = [ "--spec-type" "none" ]` overrides `specType`), and the engine's tuning switches |

### Which ROCm

`rocmVersion = "10"`, the default, builds the engine against [ROCn](https://github.com/clhodapp/rocn)'s Nix
build of TheRock 10.2 — the ROCm upstream recommends (its installer takes AMD's TheRock archive) and measures
with, and the one HRX was measured under. ROCn builds its device code per **GPU family** rather than per ISA, so
the engine takes ROCn's HIP stdenv for the families `hipArchs` fall in — `gfx110X` for `gfx1100`–`gfx1103`, and
`gfx115X` for the Strix Halo ISAs — and clears the family-wide target flags that stdenv passes so it compiles
exactly the ISAs asked for. An ISA outside ROCn's families has no ROCm 10 kernels, so it fails the evaluation —
with `hardware.strict = false` the service warns and runs the ROCm 7 engine instead of throwing. `rocmVersion =
"7"` takes any gfx9/10/11/12 ISA of nixpkgs' ROCm.

ROCn's artifacts link the nixpkgs of ROCn's own pin, so the ROCm 10 engine is built in that pin rather than in
this flake's unstable one — one glibc to link and to run against — and its binaries come from
`https://nix-cache.clhodapp.dev`, which the module adds to `nix.settings.substituters` and
`extra-trusted-public-keys` with that choice. Outside NixOS the flake's own `nixConfig` offers the same cache.
The ROCm 7 engine builds in this flake's package set against nixpkgs' `rocmPackages`, needs no cache of its
own, and is the ROCm upstream has *not* tested — which is why it is not the default.

The choice is a different engine derivation; nothing else about the service moves with it. HRX (`hrx.enable`)
stands in for the HIP runtime by soname, and both ROCms carry that runtime as `libamdhip64.so.7`, so it
preloads over either — which says nothing about it working: it is upstream's own binary, built against neither
tree here.

### Memory

The experts that do not fit in VRAM are held in memory of the engine's own, not in the page cache: read
once with O_DIRECT into anonymous memory when they all fit, otherwise an arena of registered slots as large
as the free RAM allows (less `arenaMarginMb`), filled from the shipped ranking and kept by LRU. Free *at
start* decides, not installed size, and a cgroup's `memory.max` counts as free, so `MemoryMax=` bounds it.
That memory is mlocked since Dec 17 (`env.GGML_CUDA_MOE_MLOCK = "0"` leaves it off), and the kernel's
compaction leaves a locked page alone only at `vm.compact_unevictable_allowed = 0` — which is why
`kernelMemoryTuning` writes a fourth sysctl beside the other three, and why the unit carries
`LimitMEMLOCK=infinity`. Two cards of one model run as pipeline stages by default (measured on NVIDIA only) —
`env.LLAMA_STAGES = "0"` returns them to the shared-experts path.

### Images

```nix
services.avalon.vision.enable = true;   # -mm, the projector, and --no-mmproj-offload
```

Either model, each with the projector of its own line: Unsloth's `mmproj-F16.gguf` (`pkgs.avalon-mmproj`,
904 MB) for `qwen3.8`, shared by the whole Flash-Next line, and ggml-org's
`mmproj-Qwen4-35B-A3B-Q8_0.gguf` (`pkgs.avalon-mmproj-qwen4`, 614 MB) for `qwen4`. Neither Avalon quant
publishes one of its own; upstream measures each against its own quant, and `qwen4` with Unsloth's F16 file
too (its docs/vision.md).

- The encoder stays on the CPU by default, as upstream's launcher leaves it, so a picture costs a few
  seconds of CPU before its prompt. `vision.offload = true` puts its ~0.9 GiB (0.6 GiB for the Q8_0 file)
  on the card, on top of the ~19.7 GiB the 256k context already holds.
- The tower works at 768x768, so a full-resolution picture is 576 tokens. `vision.maxTokens` caps that,
  `vision.minTokens` floors it; the server warns that Qwen-VL wants 1024 for grounding and bounding boxes.
- There is no web UI (`LLAMA_BUILD_UI` is off), so pictures arrive through the OpenAI-compatible endpoint.
  webp and video are decoded by running `ffmpeg`, which the unit does not carry — png and jpeg are decoded
  in process. To accept webp: `services.avalon.env.PATH = "${pkgs.ffmpeg}/bin:/run/current-system/sw/bin";`
- If a multimodal answer comes back wrong, drop the drafter:
  `services.avalon.extraArgs = [ "--spec-type" "none" ];`

## Packages

```console
$ nix build .#avalon-rocm10          # the engine against ROCn's ROCm 10.2, which the service runs by default
$ nix build .#avalon                 # the same engine against nixpkgs' ROCm 7.2.4
$ nix build .#avalon-mtp             # Qwen3.8's MTP head, no LM head of its own, 1.3 GB
$ nix build .#avalon-mmproj          # Qwen3.8's image encoder, 904 MB
$ nix build .#avalon-model           # the Qwen3.8 quant, 89 GiB, with the draft head in MTP/
$ nix build .#avalon-mtp-qwen4       # Qwen4's MTP head, likewise headless, 0.93 GB
$ nix build .#avalon-mmproj-qwen4    # Qwen4's image encoder, 614 MB
$ nix build .#avalon-langfix         # LPFchan's language-fix LoRA for Qwen4, 17.7 MB
$ nix build .#avalon-hrx             # AMD's experimental HRX runtime, 3.2 MB of libamdhip64.so.7
$ nix build .#avalon-model-qwen4     # the Qwen4 quant, 39 GiB, with that head in MTP/
```

Both draft heads are "shared": no embeddings and no LM head of their own, those two taken from the target
at load and the head then cut to `draftVocab`. The model packages link their files under upstream's names
so llama.cpp resolves the split model from the first shard. `avalon-model` is 33 shards plus the expert
ranking (`moe-cache-ranking.bin`) and the draft head; `avalon-model-qwen4` is three shards, the third being
the per-layer n-gram embedding table in Q5_1, plus the license. Neither projector stays in its model package
by default — `pkgs.avalon-model.override { mmprojPackage = pkgs.avalon-mmproj; }` links it in as `vision/`
for a host that wants one path, and `avalon-model-qwen4` takes `mmprojPackage` the same way. The LoRA never
does: it reaches `llama-server` as `--lora` on the unit's own command line.

The draft vocabularies are Strata's (`share/avalon/draft-vocab` inside the engine), little-endian int32
token ids for the 248,320-token Qwen tokenizer; they come from the pinned source rather than from a package
of their own, so they move with the engine that reads them.

The three Qwen3.8 weight packages are marked `unfree`, so they need `allowUnfree`; the flake's own package
set enables it, but the overlay into your own nixpkgs does not. Qwen4's weights, head, projector and LoRA
are Apache 2.0.

## Without NixOS

`nix run .#avalon -- --help` gives the server on its own — `.#default` and `.#avalon-rocm10` give the ROCm 10
engine the service runs by default. To run it the way upstream's launcher does:

```console
$ nix shell .#avalon .#avalon-model --command llama-server \
    -m $(nix build --no-link --print-out-paths .#avalon-model)/Qwen3.8-Flash-Next-Avalon-IQ3KS-00001-of-00033.gguf \
    -c 262144 -b 32768 -ub 32768 -fa on -ctk q8_0 -ctv q4_0 --jinja --parallel 1 \
    -md $(nix build --no-link --print-out-paths .#avalon-model)/MTP/mtp-Qwen3.8-Flash-Next-shared-IQ3K-IQ4NL-nohead.gguf \
    --spec-type draft-mtp --spec-draft-n-max 4 \
    -ubd 256 -ctkd q8_0 -ctvd q8_0 \
    --spec-draft-vocab $(nix build --no-link --print-out-paths .#avalon)/share/avalon/draft-vocab/en-fr.bin \
    --host 127.0.0.1 --port 8080
```

`qwen4` takes the same line with its own model and head, `-ubd 1024`, and
`GGML_CUDA_MOE_CACHE_MIN_EXPERT_KB=256` in the environment. Images add
`-mm PROJECTOR --no-mmproj-offload`, and Qwen4's language fix adds `--lora ADAPTER`.

Upstream's optional HRX runtime goes in front of ROCm's the way its launcher does, on the command line
rather than in the environment:

```console
$ LD_PRELOAD=$(nix build --no-link --print-out-paths .#avalon-hrx)/lib/libamdhip64.so.7 \
    nix shell .#avalon --command llama-server ...
```

## Development

```console
$ nix flake check                                # evaluates the outputs; builds nothing
$ nix build --impure -f tests/module.nix --no-link    # the service into a bootable system (~91 GiB)
$ nix eval --impure -f tests/hardware.nix ok     # the hardware checks and warnings, without realising weights
```

`tests/module.nix` takes `model`, `ramGb`, `vramGb`, `gpu`, `avx2` and `strict` as arguments, so a bad host
can be seen to fail: `(import ./tests/module.nix { model = "qwen4"; ramGb = 8; })` trips the RAM assertion.
`tests/hardware.nix` covers the ROCms too: an ISA outside ROCn's GPU families fails the evaluation, and the
service says what it gave up when it falls back to nixpkgs' ROCm.

Both tests read this flake's own overlay through `builtins.getFlake`, which is how they get ROCn and its
nixpkgs pin. Building the ROCm 10 engine from the command line wants ROCn's cache too, which the flake's own
`nixConfig` offers:

```console
$ nix build .#avalon-rocm10 --accept-flake-config   # 2.6 GiB of ROCm 10 for one ISA, then the compile
```

To move the engine to a newer Avalon commit, change `rev` in `pkgs/by-name/av/avalon/package.nix` and set
`version` to what that commit's `CMakeLists.txt` reports for `LLAMA_VERSION`; the first build reports the new
SRI hash. Check upstream's `install.sh` when bumping — it holds the per-model names, flags and environment
that `services.avalon.model` copies, and the two weight files each model downloads. The weight pins move on
their own schedule: upstream republishes Hugging Face without a word in this tree, so recheck those hashes
when its file list or its launcher flags change — Qwen4's shards 1 and 2, for instance, were reissued on
2026-12-14 with their hyper-connection weights in Q8_0 instead of BF16. The draft vocabularies come from that
same pinned source, so they move with the engine and need nothing of their own.

## License

MIT for the engine, as upstream — including the draft vocabularies it installs, which are Strata's under
their own MIT notice (`share/licenses/avalon/LICENSE-strata`). The Qwen3.8 quant and its draft head carry
the Qwen community license (redistributable, not free); Qwen4's quant, head, projector and language-fix
LoRA are Apache 2.0; the Qwen3.8 image encoder carries the Qwen community license its own file declares; the
HRX runtime is Apache 2.0 with the LLVM exception, taken as a prebuilt binary from upstream's release rather
than compiled here (`share/licenses/avalon-hrx/LICENSE-hrx`).

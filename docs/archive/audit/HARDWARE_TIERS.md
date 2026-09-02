# Hardware Tier Budget

> What Icons TCG costs today, and which specific changes unlock which class of machine.
> All figures measured on baseline commit `0e2401e7` — methodology in
> [`09_MEASUREMENTS.md`](09_MEASUREMENTS.md).

## The tiers

| tier | RAM | GPU | typical machine |
|---|---|---|---|
| **TIER-2GB** | ~2 GB | Intel GMA / HD 3000-class, GL 3.3, ~256 MB shared VRAM | netbook, 2010-era laptop, thin client |
| **TIER-4GB** | ~4 GB | Intel HD 4000 / Sandy–Ivy Bridge iGPU | CLAUDE.md's stated target |
| **TIER-8GB** | 8 GB | any GL 3.3 GPU | ordinary modern low-end |

## Where the memory actually goes

Two numbers matter, and they are very different:

```
baseline  (engine + 48 autoloads + 492 card .tres, warmer not yet run)   112.3 MiB
steady    (after the boot warmer completes, ~2.4 s in)                   400.5 MiB
peak      (steady + concept-art gallery S25 tab opened)                  697.7 MiB
```

The jump from 112 → 400 MiB is `CardDatabase._preload_textures_async()` warming **all 258 card
textures into an unbounded cache** — 290.9 MiB of uncompressed RGB8, held forever, whether or
not the player opens a screen that shows them. The jump to 697.7 MiB is the concept-art gallery
holding **94 full-resolution 768×1075 RGBA8 images to draw 280 px thumbnails** (+297.0 MiB).

CPU is **not** a problem and needs no work: 4,200 simulated matches ran in 84.9 s
(20.2 ms/match, ~1.4 ms per AI turn). The three dead FF27 autoloads that tick every frame cost a
combined **1.568 µs/frame** — hygiene, not performance.

## Verdict per tier, as shipped today

| tier | steady 400.5 MiB | peak 697.7 MiB | verdict |
|---|---|---|---|
| TIER-8GB | fine | fine | **ships as-is** |
| TIER-4GB | tight but workable | thrashes shared VRAM | **playable if the gallery is fixed** |
| TIER-2GB | ~20 % of all RAM before the menu draws | **does not fit** | **does not run acceptably** |

## The four levers

Each is independent; they stack.

| # | lever | effect on card-texture memory | pack cost | quality cost |
|---|---|---|---|---|
| **L1** | **Bounded LRU cache** (`_texture_cache` → LRU, cap 96) | 290.9 → **108 MiB** | none | **none** |
| **L2** | **Drop / async the boot warmer**, warm per-screen | removes 1.99 s main-thread block; memory follows L1 | none | none |
| **L3** | **`compress/mode=2`** on `assets/card_art/**` | 290.9 → **48 MiB** (6.0×) | **+31.8 MB** (41.9 → ~74 MB) | BC1, ~32–36 dB PSNR |
| **L4** | **`process/size_limit=512`** + `mode=2` | → **~21 MiB** | **+2.3 MB only** | 512×340 source |

Separately, **L5** — virtualize the concept-art grid (assign textures only to tiles in the
visible rect ±1 row) — cuts the gallery's +297 MiB to **~47 MiB** with no quality change at all.
Shipping downscaled thumbnails (`size_limit=384`) does the same job a different way.

> **L3 is not the obvious win it looks like.** It buys 243 MiB of memory for 31.8 MB of download.
> L4 buys nearly as much (270 MiB) for 2.3 MB, because downscaling before block-compressing
> attacks the pixel count rather than the bytes-per-pixel. **Downscaling first is strictly
> better** — measured, not assumed (28-card sample re-imported to a scratch project; the repo's
> own `.import` files were never touched).

## Recommended configuration per tier

| tier | apply | resulting card-texture memory | resulting pack |
|---|---|---|---|
| **TIER-8GB** | L5 only (fix the gallery) | 290.9 MiB | 41.9 MB |
| **TIER-4GB** | **L1 + L2 + L5** | **108 MiB** | 41.9 MB |
| **TIER-2GB** | **L1 + L2 + L5 + L4** | **~21 MiB** | ~44 MB |

The important result: **TIER-4GB needs no art changes at all.** L1 + L2 + L5 are pure code fixes
with zero quality cost and zero download cost, and they take steady memory from 400.5 MiB to
roughly 218 MiB with the peak spike removed. Only TIER-2GB requires touching the art pipeline.

Route the cap through `BuildProfile` so the tier is one switch rather than a scattered set of
constants — it is already the project's single place for product-level decisions.

## Storage — be honest about it

32.58 MB of the 41.91 MB pack is imported textures (card art 20.72 MB, concept art 11.86 MB).
**Removing all the dead sibling-layer code is a maintenance and boot-cost win, not a download
win** — `ff27/` 579 files, `empire_icon/` 92, `icons_td/` 56, `icon_arena/` 38, `icon_brawl/` 37
together are a few MB.

The only meaningful storage lever is concept art: **11.86 MB, 28 % of the pack, for a gallery
extra**. Decide explicitly whether the gallery ships in 0.4.2. If yes, `size_limit=512` roughly
halves it. If no, add `assets/concept_art` to the presets' `exclude_filter`.

S27 does ship despite being dev-cheat-gated, but it is **0.66 MB, not the 4.1 MB** its source
PNGs suggest — not worth acting on for size alone.

## Caveat

Every number here is from the **headless dummy renderer**. Real VRAM behaviour on a GL 3.3 iGPU —
driver-side residency, format promotion, whether `mode=2` resolves to BC1 or something else on
old Intel — is inferred from format math, not observed. **Validate on real hardware before
committing to the TIER-2GB configuration.** The measured `.pck` deltas and the RGB8/RGBA8 figures
are solid; the GPU-side conclusions are the weakest link in this table.

# Efficiency & Optimization

> Part of the Icons TCG 0.4.2-Alpha pre-launch audit. Baseline commit `0e2401e7`.
> Every finding below was checked by an independent adversarial verifier; its verdict and any
> correction are recorded inline. See [`09_MEASUREMENTS.md`](09_MEASUREMENTS.md) for methodology.

## Verdict

Memory is the only real problem, and it is worse than the brief implies at peak but ~33% better than stated at baseline: card art decodes to RGB8 (not RGBA8), so the boot-warmed cache is a measured 290.9 MiB, taking the process to 400.5 MiB before a match starts; opening the concept-art gallery's S25 tab adds a further 297.0 MiB (94 full-res 768x1075 RGBA8 images held for 280 px thumbnails), peaking at 697.7 MiB — which does not fit TIER-2GB and thrashes shared VRAM on TIER-4GB. CPU is emphatically NOT a problem: 4,200 simulated matches ran in 84.9 s (20.2 ms/match, 28.12 mean turns => ~1.4 ms per AI turn), so no optimization effort belongs in the match loop; the dead FF27 autoloads that tick every frame cost a measured 1.568 us/frame combined and are a hygiene issue, not a perf one. Storage: 32.58 MB of the 41.91 MB pack is imported textures, and the honest levers are concept art (11.86 MB, 28% of the pack) and downscaling card art — S27 is only 0.66 MB, not the 4.1 MB the brief cites (that was PNG source, not shipped .ctex). One structural defect surfaced while profiling: aura caches are refreshed exclusively from UI code, so headless AI-vs-AI runs with every aura inert.

**12 findings** — 4 high, 2 medium, 4 low, 2 nit. 5 pre-alpha, 7 post-alpha.

| # | Severity | Phase | Finding | Effort | Risk |
|---|---|---|---|---|---|
| 1 | 🟠 HIGH | pre-alpha | [CardDatabase warms and permanently retains all card art: 290.9 MiB of ](#1-card-texture-cache-unbounded) | small | low |
| 2 | 🟠 HIGH | pre-alpha | [Concept-art gallery holds all 94 season images at full 768x1075 RGBA8 ](#2-concept-gallery-full-res-thumbnails) | medium | low |
| 3 | 🟠 HIGH | pre-alpha | [The boot texture warmer costs a measured 1.99 s of main-thread blockin](#3-boot-warmer-sync-main-thread) | small | low |
| 4 | 🟠 HIGH | post-alpha | [Aura caches are recomputed exclusively from UI code, so headless AI-vs](#4-aura-cache-refreshed-only-by-ui) | medium | medium |
| 5 | 🟡 MEDIUM | post-alpha | [compress/mode=2 cuts card-texture memory 6.0x (291 -> 48 MiB) but adds](#5-vram-compression-tradeoff) | small | medium |
| 6 | 🟡 MEDIUM | post-alpha | [Concept art is 11.86 MB of a 41.91 MB pack (28%) for a gallery extra, ](#6-concept-art-is-the-real-pack-lever) | small | low |
| 7 | 🔵 LOW | pre-alpha | [Three FF27-only autoloads run _process every frame in the TCG standalo](#7-dead-autoloads-tick-every-frame) | trivial | low |
| 8 | 🔵 LOW | pre-alpha | [A block explicitly marked 'TEMP DIAGNOSTIC — remove after root cause i](#8-temp-diagnostic-ships-in-release) | trivial | none |
| 9 | 🔵 LOW | post-alpha | [S27 does ship despite being dev-cheat-gated, but it is 0.66 MB not 4.1](#9-s27-ships-but-is-tiny) | trivial | low |
| 10 | 🔵 LOW | post-alpha | [has_intrinsic_keyword stringifies every StringName before comparing, m](#10-stringname-compared-as-string) | trivial | none |
| 11 | ⚪ NIT | post-alpha | [Nine card-art PNGs ship with no CardDefinition referencing them](#11-orphan-card-art-ships) | trivial | none |
| 12 | ⚪ NIT | post-alpha | [An AI-vs-AI match executes as one unbroken recursive call chain, ~7 st](#12-match-turn-chain-is-recursive) | medium | medium |

---

## 1. card-texture-cache-unbounded

**CardDatabase warms and permanently retains all card art: 290.9 MiB of uncompressed RGB8 with no eviction**

`autoloads/02_card_database.gd:36` &nbsp;·&nbsp; 🟠 HIGH &nbsp;·&nbsp; **pre-alpha** &nbsp;·&nbsp; effort: small &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** _ready() calls _preload_textures_async(), which walks all 492 cards and fills the strong-ref Dictionary _texture_cache (line 31) with every card texture. Nothing anywhere evicts. Measured steady state after boot is 492 entries / 255 real textures / 290.9 MiB of decoded pixels, taking the whole process to 400.5 MiB before a match exists. The realistic working set is far smaller: a board is 9 front + 4 back per side (tcg_constants.gd:63-64) = 26 slots, hands are 7 each (MAX_HAND_SIZE=7), and the largest legal deck is 80 cards (DECK_MODE_RULES, tcg_constants.gd:121-124), so <=40 distinct textures are on screen in a match and <=160 across both decks worst case.

**Evidence.** Probe script /tmp/.../scratchpad/audit/memprobe.gd run as `godot --headless --script memprobe.gd`:
  CARDS_LOADED=492
  TEXCACHE_ENTRIES=492
  TEXCACHE_NULLS=234
  TEXCACHE_DECODED_BYTES=305080314  (290.9 MiB)
  FMT_HIST={ 4: 258 }   # 4 == Image.FORMAT_RGB8, NOT RGBA8
  STATIC_MEM=420038016 (400.6 MiB)
Per-card decoded size confirmed by texprobe.gd: `bc_jester.png 768x512 fmt=4 data_bytes=1179648` — 3 bytes/px, so the brief's 529 MB RGBA8 figure is ~33% high; the true resident figure is 290.9 MiB.

**Fix.** Convert _texture_cache into an LRU in autoloads/02_card_database.gd. Every read already funnels through get_card_texture() -> _get_default_texture() and get_card_texture_async() -> _load_texture_async(), so a single eviction helper called from those three sites is sufficient. Size the cap per tier via BuildProfile: 96 entries covers every screen (board 26 + hands 14 + preview + a filtered deck-builder guild page) with headroom, and 96 x 1,179,648 B = 108 MiB instead of 291 MiB. Keep the existing negative-cache nulls (line 283) out of the eviction budget — they cost nothing and prevent disk re-scans.

> **Verifier correction.** Two detail fixes. (1) The cache holds 258 real textures, not 255 — 492 entries minus 234 nulls, and FMT_HIST confirms 258. The 255 figure is the orphan probe's USED count (distinct art FILES resolved), which is a different quantity; 3 more cards resolve to art already counted. (2) The constant is named DECK_RULES, not DECK_MODE_RULES (tcg_constants.gd:120-125). Separately, a measurement caveat the finding should carry: these bytes were measured under the headless DUMMY rasterizer, where RenderingServer retains decoded images in CPU RAM. On a real GL Compatibility build the same bytes are uploaded to (shared) VRAM and the CPU copy is dropped, so 'process RSS 400.5 MiB' is not what a desktop build's task manager shows — but on the Intel iGPU targets in the tier table that is the same physical memory pool, so the conclusion and the tier grading stand.

---

## 2. concept-gallery-full-res-thumbnails

**Concept-art gallery holds all 94 season images at full 768x1075 RGBA8 to draw 280 px thumbnails — a measured +297.0 MiB spike**

`icons_tcg/ui/concept_art_gallery.gd:335` &nbsp;·&nbsp; 🟠 HIGH &nbsp;·&nbsp; **pre-alpha** &nbsp;·&nbsp; effort: medium &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** _load_thumbnails() streams every entry of the active season through ThreadedLoads.load_async and assigns the full-resolution texture straight onto the tile (`_thumbs[i].texture = texture`, line 344). The grid is not virtualized — all 94 S25 entries stay referenced by their TextureRects for as long as the tab is open — while TILE_WIDTH is 280 px (line 22), so each tile keeps ~7.5x more pixels than it can display. Concept art imports with process/size_limit=0 and compress/mode=1, so it decodes to full RGBA8 (4 B/px). On top of the already-resident card cache this takes the process to 697.7 MiB, which exceeds TIER-2GB outright and forces swap/VRAM thrash on TIER-4GB. Loading is lazy in the sense of 'not at boot', but not in the sense of 'bounded'.

**Evidence.** Probe /tmp/.../scratchpad/audit/conceptprobe.gd run as `godot --headless --script conceptprobe.gd` (loads every concept PNG and holds refs, exactly as the gallery does):
  CONCEPT_FILES=95 DECODED_BYTES=311448576 (297.0 MiB)
  STATIC_DELTA=297.2 MiB (400.5 -> 697.7)
  DIMS={ "768x512/f4": 1, "768x1024/f5": 1, "768x1075/f5": 93 }   # f5 == FORMAT_RGBA8
Per-image: 768*1075*4 = 3,302,400 B. `grep -n "TILE_WIDTH" icons_tcg/ui/concept_art_gallery.gd` -> `22:const TILE_WIDTH: int = 280`.

**Fix.** Two independent fixes, either of which is sufficient; do both for TIER-2GB. (1) Virtualize the grid in _load_thumbnails/_rebuild_content: only assign textures to tiles intersecting the ScrollContainer's visible rect +/- one row and null _thumbs[i].texture on scroll-out — ~15 tiles visible at 1080p gives ~47 MiB instead of 297 MiB. (2) Ship a downscaled thumbnail set (set process/size_limit=384 on the gallery images via tools/set_art_compression.py, matching the existing per-folder enforcement pattern) and load the full image only in _load_viewer_texture(); 384 px wide is 4x less memory and still oversamples the 280 px tile.

> **Verifier correction.** Minor scope tightening: the probe held all 95 files (both seasons); the gallery holds one season at a time, so the real S25 spike is 94 files ≈ 293.9 MiB, not 297.0. Also worth stating that the spike is transient — _rebuild_content() (:164-166) frees the old tiles on a season switch and the whole page frees on tab close, so this is a while-the-tab-is-open peak stacked on top of the permanently-resident card cache, not a permanent leak. Same headless-vs-VRAM residency caveat as card-texture-cache-unbounded applies to the STATIC_DELTA figure.

---

## 3. boot-warmer-sync-main-thread

**The boot texture warmer costs a measured 1.99 s of main-thread blocking loads and 288.2 MiB, using the SYNC loader despite a complete async path existing in the same file**

`autoloads/02_card_database.gd:443` &nbsp;·&nbsp; 🟠 HIGH &nbsp;·&nbsp; **pre-alpha** &nbsp;·&nbsp; effort: small &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** _preload_textures_async() is async only in the sense that it yields between batches of 8 — inside each batch it calls the blocking get_card_texture(card.id), i.e. load() on the main thread. The file already contains a fully-built threaded path (get_card_texture_async -> _load_texture_async -> ThreadedLoads.load_async, lines 372-425) that the warmer does not use. 492 cards / 8 per frame = 62 frames of main-thread decode. It also emits 234 push_warning() calls during boot for cards that have no art. On the stated TIER-4GB target (Sandy/Ivy Bridge, likely spinning disk) this 2 s on a warm-cache NVMe dev box plausibly becomes 15-30 s of an unresponsive window.

**Evidence.** Probe /tmp/.../scratchpad/audit/bootprobe.gd, `godot --headless --script bootprobe.gd`, sampling every frame:
  frame=1   t_ms=423  texcache=0    static_mib=112.3
  frame=10  t_ms=655  texcache=72   static_mib=150.7
  frame=30  t_ms=1818 texcache=232  static_mib=331.4
  frame=70  t_ms=2413 texcache=492  static_mib=400.5
  frame=120 t_ms=2758 texcache=492  static_mib=400.5
Attribution: 423 ms engine + 48 autoloads + 492 card .tres; +1,990 ms and +288.2 MiB for the warmer alone.
Warning count: `godot --headless --script memprobe.gd 2>&1 >/dev/null | grep -c "card art not found"` -> 234.

**Fix.** Replace the get_card_texture() call at line 443 with get_card_texture_async(card.id, func(_t): pass) so the decode lands on the ResourceLoader thread, and gate the whole warmer behind BuildProfile: on TIER-2GB/4GB drop it entirely and warm per-screen instead (the deck builder, browser and board all already have async-capable call sites). Pair with the LRU from card-texture-cache-unbounded so per-screen warming does not re-grow unbounded. Separately, demote the 234 missing-art push_warning() calls at line 284 to a single aggregate warning — a per-card push_warning is a formatted-string + stderr write each.

> **Verifier correction.** The 1.99 s figure is run-to-run variance on a warm FS cache — I measured 1.31 s (245 ms engine + autoloads, 1558 ms at cache-full). Report it as '~1.3-2.0 s of main-thread blocking loads'. The extrapolation to '15-30 s on TIER-4GB with a spinning disk' is asserted, not measured; keep it flagged as an estimate. One hazard the fix does not consider: `get_card_texture_async(card.id, func(_t): pass)` for all 492 cards fires 492 concurrent fire-and-forget coroutines, each polling ResourceLoader.load_threaded_get_status once per frame (threaded_loads.gd:38-46) — that trades main-thread decode for 492 per-frame coroutine resumes and 492 simultaneously-queued loader tasks. Keep the BATCH_SIZE=8 gate (await the batch's callbacks before firing the next) rather than removing it.

---

## 4. aura-cache-refreshed-only-by-ui

**Aura caches are recomputed exclusively from UI code, so headless AI-vs-AI matches run with every aura inert — the balance audit's 129,600 matches had auras disabled**

`icons_tcg/ui/game_board_controller.gd:406` &nbsp;·&nbsp; 🟠 HIGH &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: medium &nbsp;·&nbsp; risk: medium &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** update_aura_bonuses()/update_board_awareness() have exactly one caller in the whole repo: reconcile_aura_shields() in the UI's game_board_controller, reached from refresh_full_board(). TCGMatchManager never calls them. tools/tcg_sim/sim_matches.gd never instantiates a game board (no reference to it in the file), so in every simulated match _cached_aura_bonuses stays at its constructor default {damage:0, shield:0, speed:0} (tcg_card_instance.gd:166) and _cached_aura_keywords stays empty. get_effective_attack/shield/speed read those caches (lines 342/400/520), so VALOR, RALLY, INSPIRE, FORMATION, COMMAND, MAGIC_CIRCLE, TENURE and every aura-granted keyword contribute nothing in the sim. docs/S25_EXOTIC_BALANCE_AUDIT.md and its 129,600-match dataset were produced on that engine. Secondarily, this makes a game-state MUTATION (current_shield is rewritten in reconcile_aura_shields) a function of repaint frequency — the code comment at lines 388-398 acknowledges this.

**Evidence.** `grep -rn "update_aura_bonuses\|update_board_awareness" --include='*.gd' .` returns only:
  icons_tcg/ui/game_board_controller.gd:406  creature.update_aura_bonuses(board_state, is_player)
  icons_tcg/ui/game_board_controller.gd:407  creature.update_board_awareness(board_state, is_player)
  icons_tcg/scripts/tcg_board_state.gd:288   card.update_board_awareness(self, defending_player)   # awareness only, not bonuses
  (plus the definitions in tcg_card_instance.gd:1221/1227)
`grep -n "game_board\|GameBoard\|aura\|Aura" tools/tcg_sim/sim_matches.gd` -> no matches.
Sim ran clean regardless: `godot --headless --script tools/tcg_sim/sim_matches.gd -- --games=200 --seed=20250 --shard=0 --shards=16` -> `sim_matches: 21 pairs x 200 games in 84.9s`, i.e. it silently produces aura-free results.

**Fix.** Move the aura recomputation into the engine: have TCGMatchManager call a new board_state.refresh_all_auras() at the points board composition changes (_do_spawn, _handle_creature_death/_cleanup_dead_creatures, transfer_control, gear equip/unequip, stance switch), and reduce game_board_controller.reconcile_aura_shields() to the pure shield-reconciliation half so a repaint stops mutating game state. Until that lands, add an explicit caveat to docs/S25_EXOTIC_BALANCE_AUDIT.md and tools/tcg_sim/README.md that simulated results exclude auras — the shipped single-player game is unaffected because its UI is always present, but any future headless or host-authoritative path inherits the bug.

> **Verifier correction.** One nuance to add rather than a correction: because reconcile_aura_shields() is coalesced to one call per frame by the battle controller and the entire AI turn chain executes inside a single frame (see match-turn-chain-is-recursive — ai_action_delay defaults to 0.0 and the await at tcg_match_manager.gd:731 is gated on >0.0), the SHIPPED single-player game also reads aura caches that are up to one repaint stale, not merely 'unaffected'. Auras are populated there (the UI exists), but their values reflect the board as of the last repaint, not the board as of the attack being resolved. The recommended engine-side refresh_all_auras() fixes both; the doc caveat for docs/S25_EXOTIC_BALANCE_AUDIT.md and tools/tcg_sim/README.md should say 'auras are inert in the sim and one-repaint-stale in the game'.

---

## 5. vram-compression-tradeoff

**compress/mode=2 cuts card-texture memory 6.0x (291 -> 48 MiB) but adds a measured +31.8 MB to a 41.9 MB pack; downscaling first is the strictly better lever**

`assets/card_art/s25/bc_jester.png.import:26` &nbsp;·&nbsp; 🟡 MEDIUM &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: small &nbsp;·&nbsp; risk: medium &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** All card art imports at compress/mode=1 with vram_texture:false, so it lands in memory as uncompressed RGB8 (1,179,648 B per 768x512 card). Re-importing an identical 28-card sample at compress/mode=2 produces exactly 196,608 B payloads = FORMAT_DXT1/BC1 at 0.5 B/px — 6.0x less memory, but 2.58x larger on disk. Downscaling is the better first move because it shrinks BOTH axes for free: card art is never displayed above ~500 px (board slots at 1080p are ~200 px wide; the largest consumer is the deck-builder preview panel), so 768 px is 1.5-4x oversampled.

**Evidence.** Sample of 28 card PNGs copied to /tmp/.../scratchpad/audit/vramtest{,2}/art (repo .import files untouched), each imported with `godot --headless --path <dir> --editor --quit`:
  mode=1: `du -sb vramtest/.godot/imported`  -> 2,136,976 B  (76,320 B/card)
  mode=2: `du -sb vramtest2/.godot/imported` -> 5,509,028 B  (196,751 B/card)
  delta = +120,431 B/card; x 264 flat card-art files = +31.8 MB pack
Format confirmed: probe.gd in vramtest2 -> `bc_dj_ghot.png 768x512 fmt=17 bytes=196608`, Image.FORMAT_DXT1=17.
Shipped baseline measured from the repo's own .ctex files: card_art 354 files / 20.72 MB; concept_art 99 files / 11.86 MB (total 32.58 MB of the 41.91 MB pack, `ls -l tcg.pck`).

**Fix.** Per tier, applied via tools/set_art_compression.py (which already owns import-setting enforcement) plus a BuildProfile switch: (TIER-8GB) leave as-is, only fix the gallery. (TIER-4GB) set compress/mode=2 on assets/card_art/** — cache 290.9 -> ~48 MiB, pack 41.9 -> ~74 MB. (TIER-2GB) set process/size_limit=512 AND compress/mode=2: 512x340 BC1 = 87,040 B/card, giving a ~21 MiB full cache and a pack that grows only ~+2.3 MB. Note BC1 is fixed-rate 4:1 with no alpha and typically lands 32-36 dB PSNR on painted art versus the ~41 dB CLAUDE.md measured for q=0.9 WebP — visible on close inspection, so validate on a few gradient-heavy cards first. If a download-size-neutral option is wanted with no quality risk, size_limit=512 alone keeps mode=1 and still gives 290.9 -> ~127 MiB and 20.7 -> ~9.2 MB.

> **Verifier correction.** Two corrections. (1) The cited line is wrong: compress/mode lives at assets/card_art/s25/bc_jester.png.import:18, not :26 (line 26 is `mipmaps/generate=false`). (2) My per-card numbers differ slightly from the finder's 28-card sample: delta is 196,660 - 72,650 = 124,010 B/card, so 264 flat card-art files gives +32.7 MB (not +31.8 MB); pack 41.9 -> ~74.6 MB. Same conclusion. Two hazards the fix should note: mode=2 emits a per-platform `.s3tc.ctex` variant, so if any preset ever targets mobile/ETC2 the pack grows again per extra variant; and BC1 requires dimensions that are multiples of 4 — card art (768x512) is fine, but the concept-art 768x1075 is not, so do NOT blanket-apply mode=2 to assets/concept_art without checking what Godot does to the odd dimension.

---

## 6. concept-art-is-the-real-pack-lever

**Concept art is 11.86 MB of a 41.91 MB pack (28%) for a gallery extra, and is the only meaningful storage saving available**

`icons_tcg/scripts/concept_art_library.gd:1` &nbsp;·&nbsp; 🟡 MEDIUM &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: small &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** The pack is 41.91 MB, of which 32.58 MB (77.7%) is imported textures — so all the dead sibling-layer code the export filter leaves in (ff27 358 scripts, empire_icon, icons_td, icon_arena, icon_brawl) together accounts for well under a quarter of the download, exactly as the brief states. The single largest removable block is concept art: 99 imported .ctex totalling 11.86 MB for a Player-Profile gallery tab that has no gameplay function. It is also the block with the worst memory profile (see concept-gallery-full-res-thumbnails).

**Evidence.** Python walk of every .png.import's dest .ctex under the repo:
  card_art    ctex files=354 bytes=20,722,162 (20.7 MB)
  concept_art ctex files= 99 bytes=11,856,664 (11.9 MB)
`ls -l /tmp/.../scratchpad/audit/tcg.pck` -> 41,914,876 B. `grep -cE "concept_art" pack_manifest.txt` -> 100 entries present in the shipped pack.

**Fix.** Decide explicitly whether the gallery ships in 0.4.2-Alpha. If it does, add process/size_limit=512 to the concept-art import params (via tools/set_art_compression.py, which already has the --check drift mode) — the source is already a 768 px downscale of print originals and the viewer needs ~740 px at 1440p, so 512 is the honest floor and roughly halves the 11.86 MB. If it does not, add assets/concept_art to the Icons TCG presets' exclude_filter alongside the existing asset strips and hide the Gallery tab behind BuildProfile — a clean 28% download reduction.

> **Verifier correction.** The '99 imported .ctex' count is 4 too high. Those 4 come from ORPHAN .import files in assets/concept_art/s25/mages_guild/ (Amulet_of_Arkay, Fire_Mage_Mik, Staff_of_Soul_Harvest, Water_Mage_Christian) whose source PNGs no longer exist — they are still committed to git, and at least Amulet_of_Arkay's .ctex is present in the shipped pack, so dead concept art is shipping. Live total is 95 files / 11.85 MB. Note also that any headless Godot editor run on this project silently DELETES those 4 tracked .import files (it happened during my verification; I restored with git checkout) — so this is a small standalone nit the finder missed, and it means audit tooling that runs `--editor` dirties the tree.

---

## 7. dead-autoloads-tick-every-frame

**Three FF27-only autoloads run _process every frame in the TCG standalone — measured 1.568 us/frame, negligible, but FF27SaveManager also writes an FF27 save on window close**

`autoloads/player_vitals.gd:67` &nbsp;·&nbsp; 🔵 LOW &nbsp;·&nbsp; **pre-alpha** &nbsp;·&nbsp; effort: trivial &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** Of the 19 non-TCG autoloads that load unconditionally, three implement _process and therefore tick forever in the Icons TCG standalone: PlayerVitals._process -> _regen() (three SkillEffects channel lookups per frame for a character that does not exist), FF27SaveManager._process (resolves get_node_or_null("/root/GameLayerMgr") every frame via _is_ff27_active), and OceanState._process. Measured combined cost is 1.568 us/frame = 0.01% of a 16.6 ms frame; even scaled 10x for a TIER-2GB core it is 0.1%. So: this is NOT a performance problem and should not be sold as one. What IS a real defect is FF27SaveManager._notification(NOTIFICATION_WM_CLOSE_REQUEST) -> save_game(AUTO_SAVE_SLOT) + get_tree().quit() (ff27_save_manager.gd:52-55), which makes closing the Icons TCG standalone window write an FF27 tactical-RPG save file.

**Evidence.** Scan: for each of the 19 dead autoloads, `grep -n "func _process\|func _physics_process"` on its registered script -> only ocean_state.gd:61, player_vitals.gd:67, ff27_save_manager.gd:35.
Benchmark /tmp/.../scratchpad/audit/deadbench.gd, `godot --headless --script deadbench.gd`, 20k direct calls each against the live autoload instances:
  PlayerVitals._process   = 0.858 us/frame
  FF27SaveMgr._process    = 0.510 us/frame
  OceanState._process     = 0.200 us/frame
  TOTAL dead per-frame    = 1.568 us/frame (0.0016 ms)

**Fix.** Since Godot 4.7 will not honour feature-tag overrides in [autoload], gate at runtime rather than at registration: add `if BuildProfile.is_tcg_only(): set_process(false)` (and skip the _notification handler) to the _ready() of ocean_state.gd, player_vitals.gd and ff27_save_manager.gd. That is three lines, removes the per-frame work, and — more importantly — stops the standalone writing FF27 saves on exit. Do not frame this as a frame-time optimization; the measured saving is 1.6 us.

> **Verifier correction.** Timings re-measure at 1.455 us/frame total (vs 1.568) — same conclusion. I could NOT empirically confirm the save actually lands on disk, because NOTIFICATION_WM_CLOSE_REQUEST needs a real window and I declined to fire it synthetically (it would overwrite the user's real FF27 autosave in user://). The code path is unambiguous, but flag the save-on-close as verified-by-reading. Also add ff27_save_manager.gd:58-59 to the cleanup list: a `# DEBUG — remove before release` _unhandled_input handler sits right below the notification handler and is also live in the standalone.

---

## 8. temp-diagnostic-ships-in-release

**A block explicitly marked 'TEMP DIAGNOSTIC — remove after root cause is found' runs on every boot of the shipping alpha**

`autoloads/02_card_database.gd:35` &nbsp;·&nbsp; 🔵 LOW &nbsp;·&nbsp; **pre-alpha** &nbsp;·&nbsp; effort: trivial &nbsp;·&nbsp; risk: none &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** _ready() calls _diagnose_card_loading(), whose own header comment (lines 52-55) says it is a temporary diagnostic to be removed and that it 'must land on stdout so the exported binary launched from a terminal shows it'. It re-opens and re-parses the card manifest JSON and re-enumerates the whole card directory — work _load_all_cards() has already done immediately above it — on every launch, inside the 423 ms pre-warm boot window. Shipping a self-declared temporary debug path in a release alpha is exactly the kind of thing a 0.4.2 cut should clear.

**Evidence.** `sed -n '33,80p' autoloads/02_card_database.gd`:
  33: func _ready() -> void:
  34:   _load_all_cards()
  35:   _diagnose_card_loading()  # TEMP DIAGNOSTIC — remove after root cause is found
  36:   _preload_textures_async()
  ...
  52: # ===== TEMP DIAGNOSTIC — remove after root cause is found =====
It performs a second FileAccess.open + JSON.parse_string of MANIFEST_PATH (lines 67-74) and a second DirAccess enumeration of CARD_DIR (lines 78-80). Boot probe shows frame 1 lands at t_ms=423 with all of this already done.

**Fix.** Delete the call at line 35 and the _diagnose_card_loading() function (lines 52-~100) along with the DebugLog.CARDDB_DIAG_ENABLED gate if nothing else uses it. If the diagnostic is still wanted for field bug reports, move it behind the dev console rather than _ready().

> **Verifier correction.** Strengthen it: the finding says the gate exists; verify-level fact is that CARDDB_DIAG_ENABLED is currently TRUE, so the shipping alpha prints the full [DIAG] block to stdout on every boot, and the I/O runs regardless of the gate's value. The function body is lines 56-92 (the END marker is :93), not 52-~100.

---

## 9. s27-ships-but-is-tiny

**S27 does ship despite being dev-cheat-gated, but it is 0.66 MB not 4.1 MB — the brief's figure was PNG source, not shipped .ctex**

`shared/data/cards/s27:1` &nbsp;·&nbsp; 🔵 LOW &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: trivial &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** 42 S27 CardDefinition .tres (57,426 B) and 8 S27 card-art images ship in the pack even though S27 is hidden everywhere until the /opensesame dev-console cheat. The shipped cost is the imported .ctex, not the 4.1 MB of PNG source: 8 files totalling 597,094 B. Total removable footprint is 0.66 MB = 1.6% of the pack. Worth correcting because it is small enough that it should NOT be prioritised as a storage lever.

**Evidence.** `find shared/data/cards/s27 -name '*.tres' | wc -l` -> 42; `du -sb shared/data/cards/s27` -> 57,426.
`du -sb assets/card_art/s27` -> 4,216,680 (the 4.1 MB PNG source figure).
Python walk of s27 .png.import dest files -> `s27 card_art ctex files=8 bytes=597094 (0.6 MB)`.
`grep -c "s27" pack_manifest.txt` -> 50 entries in the shipped pack.

**Fix.** Leave S27 in for 0.4.2-Alpha — 0.66 MB does not justify the risk of breaking the /opensesame reveal path or the season-filter code paths that reference S27 folders (CardDatabase._default_texture_path iterates ["s25","s26","s27"] unconditionally at line 291). If it is later stripped, it must be done via the export preset's exclude_filter and paired with removing S27 from that season-folder loop, or every card lookup gains a wasted ResourceLoader.exists() probe.

> **Verifier correction.** The fix should mention BOTH season-folder loops (lines 291 and 312), not just line 291 — _theme_texture_path has the identical hardcoded list.

---

## 10. stringname-compared-as-string

**has_intrinsic_keyword stringifies every StringName before comparing, measured 2.6x slower than native comparison and contrary to the project's own stated rationale**

`icons_tcg/scripts/tcg_card_instance.gd:1163` &nbsp;·&nbsp; 🔵 LOW &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: trivial &nbsp;·&nbsp; risk: none &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** has_intrinsic_keyword() builds `var kw_str: String = str(keyword)` and then compares `str(kw) == kw_str` for every keyword on the definition, all three abilities, and all four gear slots' keywords and abilities — a heap String allocation per element. has_active_stance_keyword() (line 1202) does the same. This defeats the whole reason CLAUDE.md mandates StringName for ID fields ('for fast comparison'). Honest magnitude: 143 ns wasted per 6-keyword scan, so with the ~35 has_keyword call sites in tcg_match_manager.gd and a few thousand calls per turn this is well under 1 ms/turn even on TIER-2GB. It is a trivial free win and a standards violation, not a bottleneck.

**Evidence.** Microbenchmark /tmp/.../scratchpad/audit/kwbench.gd, `godot --headless --script kwbench.gd`, 300k iterations of a 6-keyword scan in both shapes:
  N=300000  str_compare=69279 us (0.231 us/call)  stringname_compare=26389 us (0.088 us/call)  speedup=2.6x
Call-site density: `grep -c "has_keyword(" icons_tcg/scripts/tcg_match_manager.gd` -> 35; tcg_card_instance.gd -> 19; effects/*.gd -> 18 combined.

**Fix.** Delete the kw_str locals in has_intrinsic_keyword (tcg_card_instance.gd:1163) and has_active_stance_keyword (:1202) and compare StringNames directly (`if kw == keyword`). Behaviour is identical — StringName equality is already the interned-pointer comparison the String round-trip was emulating. Ten-line change, no callers affected.

> **Verifier correction.** Speedup re-measures at 3.0x, not 2.6x (run variance; both are the same conclusion). Also note the benchmark's probe keyword sits at index 2 of a 6-element array and breaks on match, so it measures a partial scan — the real per-call saving on a full miss across all 11 comparison sites is larger than 143 ns, but the finding's honest framing ('well under 1 ms/turn, a free win and a standards violation, not a bottleneck') remains correct and should not be upgraded.

---

## 11. orphan-card-art-ships

**Nine card-art PNGs ship with no CardDefinition referencing them**

`assets/card_art/s25:1` &nbsp;·&nbsp; ⚪ NIT &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: trivial &nbsp;·&nbsp; risk: none &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** Of the 264 flat card-art images, 255 resolve to a loaded card via CardDatabase._default_texture_path(); 9 are orphans that ship in the pack and are never loaded. They are not a size problem (~0.5 MB of .ctex) but they are dead content that will confuse anyone auditing the art set, and four of them are S27 grenades/railgun that suggest an abandoned card batch.

**Evidence.** Probe /tmp/.../scratchpad/audit/orphan.gd, `godot --headless --script orphan.gd`, resolving every loaded card's art path against the on-disk set:
  ART_FILES_FLAT=264 USED=255 ORPHANS=9
  ORPHAN_DECODED_BYTES=10616832 (10.1 MiB if they were ever loaded — they are not)
  orphans: il_rachels_amulet.png, il_special_firebomb.png, mg_special_dispel.png, sl_vampire.png, tf_dawnbreaker_matt.png, s27/mt_emp_grenade.png, s27/mt_ping_grenade.png, s27/mt_railgun.png, s27/rs_toxic_grenade.png

**Fix.** Either author the five missing S25 CardDefinitions (the art already exists, so this is the cheap direction) or move the files to shared/migrate/assets/, which every export preset's exclude_filter already strips. Add an orphan check to tools/set_art_compression.py --check so the drift is caught the same way import-setting drift is.

> **Verifier correction.** Scope note: the probe only checks the 264 flat season files, so theme-variant subfolders (assets/card_art/s26/halloween/, beach/) are not covered by the orphan scan — an orphan check added to tools/set_art_compression.py --check should walk those too, resolving through get_available_art_themes rather than only _default_texture_path. Also worth folding in: the same class of drift exists in assets/concept_art/s25/mages_guild/, where 4 .import files are committed with no source PNG at all and at least one dead .ctex ships in the pack.

---

## 12. match-turn-chain-is-recursive

**An AI-vs-AI match executes as one unbroken recursive call chain, ~7 stack frames per turn, unwound only at match end**

`icons_tcg/scripts/tcg_match_manager.gd:2477` &nbsp;·&nbsp; ⚪ NIT &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: medium &nbsp;·&nbsp; risk: medium &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** _execute_end_phase() tail-calls _begin_turn() (line 2477), which calls _execute_draw_phase() -> _execute_play_phase() -> _run_ai_play_phase() -> _execute_combat_phase() -> _execute_end_phase(). In single-player this unwinds every player turn because _execute_play_phase() emits player_play_phase_started and returns (line 462), so depth stays bounded. In AI-vs-AI (both seats have controllers, line 456-459) nothing breaks the chain: depth accumulates across all turns up to TCG_MAX_TURNS=50, plus effect-resolution nesting. Sim backtraces show frame indices past [180]. It works today and Godot's default max_call_stack (1024, not overridden in project.godot) accommodates it, but it leaves no headroom and it is why a simulated match cannot yield mid-match.

**Evidence.** Backtrace captured in /tmp/.../scratchpad/audit/perf.log during the 200-game run shows the repeating unit and its depth:
  [3] _run_ai_play_phase (tcg_match_manager.gd:779)
  [4] _execute_play_phase (tcg_match_manager.gd:471)
  [5] _execute_draw_phase (tcg_match_manager.gd:446)
  [6] _begin_turn (tcg_match_manager.gd:325)
  [7] _execute_end_phase (tcg_match_manager.gd:2477)
  ... repeating to [183] _play_match (sim_matches.gd:298)
`grep -n "TCG_MAX_TURNS" autoloads/constants/tcg_constants.gd` -> `180:const TCG_MAX_TURNS: int = 50`; `grep -n "max_call_stack" project.godot` -> no match (engine default 1024).

**Fix.** Low priority — it is correct today. If touched, convert the phase chain to a `while match_state == IN_PROGRESS` loop in _begin_turn that dispatches phases iteratively and returns to the caller when a phase parks on player/remote input, rather than each phase tail-calling the next. That also gives the headless sim a natural yield point per turn.

> **Verifier correction.** One engine detail: the 1024 default for debug/settings/gdscript/max_call_stack is a DEBUG-build check only — an exported release template does not enforce a GDScript call-stack limit, so the real ceiling in the shipped standalone is the native thread stack (~8 MB), not 1024 frames. That makes the headroom argument weaker as stated but the priority unchanged (nit): the shipped single-player path unwinds every player turn, so only the headless sim ever accumulates depth.

---

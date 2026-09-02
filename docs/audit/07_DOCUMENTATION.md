# Documentation

> Part of the Icons TCG 0.4.2-Alpha pre-launch audit. Baseline commit `0e2401e7`.
> Every finding below was checked by an independent adversarial verifier; its verdict and any
> correction are recorded inline. See [`09_MEASUREMENTS.md`](09_MEASUREMENTS.md) for methodology.

## Verdict

The engineering docs are in far better shape than the player-facing ones: docs/systems/build/icons-tcg.md, docs/ICONS_AND_MINIONS.md and docs/CORE_DATA_SPINE.md verified almost clean against code, and AI_LOGIC.md already carries a NOT-YET-BUILT banner on AIDeckAnalyzer. The real gap is the *product* layer — README.md is stale on nearly every hard fact (Godot 4.6 vs 4.7, "Multiplayer: None" while LAN ships ungated on the standalone's main menu, a directory tree with two wrong paths, "License: TBD"), and there is no LICENSE, no CHANGELOG, no known-issues list and no controls reference anywhere in the repo. Two items are ship-blocking beyond staleness: the repo has no license at all, and the shipping About screen credits the solo author for "Music" and "Sound Design" over audio that assets/audio/LICENSES.md documents as third-party CC0 (Kenney, RandomMind, XCVG, rubberduck) — and that LICENSES.md does not ship, because export_filter="all_resources" drops .md files. Separately, docs/ has 54 files against a 21-row CLAUDE.md table; 20 of them are point-in-time and need an archive that does not exist yet.

**14 findings** — 2 blocker, 2 high, 7 medium, 3 low. 6 pre-alpha, 8 post-alpha.

| # | Severity | Phase | Finding | Effort | Risk |
|---|---|---|---|---|---|
| 1 | 🔴 BLOCKER | pre-alpha | [Repo has no LICENSE file; README says "License: TBD" on the eve of fir](#1-no-license-file) | small | none |
| 2 | 🔴 BLOCKER | pre-alpha | [Shipping About screen credits the author for Music and Sound Design ov](#2-credits-misattribute-third-party-audio) | small | low |
| 3 | 🟠 HIGH | pre-alpha | [README.md is stale on almost every verifiable fact and does not serve ](#3-readme-stale-throughout) | medium | none |
| 4 | 🟠 HIGH | pre-alpha | [No CHANGELOG, release notes, or known-issues document exists for a bui](#4-missing-alpha-release-docs) | small | none |
| 5 | 🟡 MEDIUM | pre-alpha | [docs/CORE_DATA_SPINE.md hardcodes a stale BUILD_VERSION, adding a four](#5-core-data-spine-build-version-stale) | trivial | none |
| 6 | 🟡 MEDIUM | pre-alpha | [docs/systems/build/icons-tcg.md's size figure is unverifiable and its exc](#6-standalone-doc-size-and-filter-drift) | small | none |
| 7 | 🟡 MEDIUM | post-alpha | [20 of 54 docs are point-in-time artifacts with no docs/archive/ to hol](#7-docs-no-archive-move-list) | small | none |
| 8 | 🟡 MEDIUM | post-alpha | [CLAUDE.md's "Fix Alpha Border = Off" art rule is violated by 352 of 35](#8-claude-md-fix-alpha-border-unenforced) | trivial | low |
| 9 | 🟡 MEDIUM | post-alpha | [CLAUDE.md claims ff27/ can be deleted with Icons TCG still working; si](#9-claude-md-ff27-deletable-claim-false) | trivial | none |
| 10 | 🟡 MEDIUM | post-alpha | [AI_LOGIC.md's Decision Scoring section describes synergy-driven behavi](#10-ai-logic-decision-scoring-describes-unbuilt-synergy) | small | none |
| 11 | 🟡 MEDIUM | post-alpha | [tools/set_art_compression.py's docstring presents only two compress mo](#11-set-art-compression-forecloses-vram-mode) | trivial | none |
| 12 | 🔵 LOW | post-alpha | [CLAUDE.md's "Resource Types (30 total)" section undercounts by 19 and ](#12-claude-md-resource-type-counts-stale) | trivial | none |
| 13 | 🔵 LOW | post-alpha | [Two vegetation docs cite sibling docs that were never committed](#13-broken-doc-crossrefs) | trivial | none |
| 14 | 🔵 LOW | post-alpha | [CLAUDE.md's doc table omits six evergreen references, including the mo](#14-claude-md-table-omits-evergreen-docs) | trivial | none |

---

## 1. no-license-file

**Repo has no LICENSE file; README says "License: TBD" on the eve of first public release**

`README.md:81` &nbsp;·&nbsp; 🔴 BLOCKER &nbsp;·&nbsp; **pre-alpha** &nbsp;·&nbsp; effort: small &nbsp;·&nbsp; risk: none &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** There is no LICENSE, COPYING, or NOTICE file anywhere in the repository, and the only statement of terms is README.md's "TBD". Shipping a public binary with no license grant leaves distribution, modding and redistribution rights undefined — which directly conflicts with the modding pipeline the project actively advertises (user mods, Export Mod → zip, ModLoader scanning user://mods/).

**Evidence.** $ find . -maxdepth 2 -iname 'LICENSE*' -o -iname 'COPYING*' -o -iname 'CREDITS*'  → (no results)
README.md:79-81:
  ## License

  TBD
Meanwhile assets/audio/LICENSES.md:82-84 already instructs contributors to "check it against the project's distribution terms before committing — nothing in this tree may be share-alike or non-commercial", i.e. the project assumes distribution terms that were never written down.

**Fix.** Add a root LICENSE. Because code and art have different needs, the practical split is: (a) a LICENSE file for the GDScript (a permissive OSS license if modding/derivative work is wanted, or a clearly-worded proprietary EULA if not); (b) an explicit asset clause covering assets/card_art, assets/concept_art and the CC0 audio; (c) a THIRD_PARTY_NOTICES.md at root that inlines assets/audio/LICENSES.md's tables plus the Godot Engine MIT notice and the Quaternius rig terms referenced by docs/systems/character/animation.md. Then replace README.md's "TBD" section with a one-line summary plus links.

> **Verifier correction.** Two evidence details are slightly off. (a) 'Export Mod → zip' is ff27/scripts/character_creator.gd:29,358 — the character-creator mod exporter, which is NOT reachable in the tcg_only standalone; the standalone's modding surface is ModLoader's user://mods/ scan plus the card editor. (b) The line cited as README.md:81 is the 'TBD' body; the heading is at :79. Neither weakens the finding.

---

## 2. credits-misattribute-third-party-audio

**Shipping About screen credits the author for Music and Sound Design over third-party CC0 audio, and the attribution file does not ship**

`icons_tcg/ui/about_screen.gd:53` &nbsp;·&nbsp; 🔴 BLOCKER &nbsp;·&nbsp; **pre-alpha** &nbsp;·&nbsp; effort: small &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** The in-game Credits roll lists "Music" and "Sound Design" as Mara Vexa, but every clip under assets/audio/ is third-party CC0 from Kenney, RandomMind, XCVG, rubberduck, Bart Kelsey, Sound Spark LLC, Kistol and qubodup. The provenance record (assets/audio/LICENSES.md) is a .md file, and both Icons TCG presets use export_filter="all_resources" — .md is not a Godot resource, so it is absent from the exported pack. The result is a public build that claims authorship of other people's work with no counter-record anywhere in the shipped artifact.

**Evidence.** icons_tcg/ui/about_screen.gd:53-57:
	{"department": "Audio", "roles": [
		{"role": "Audio Director", "people": ["Mara Vexa"]},
		{"role": "Music", "people": ["Mara Vexa"]},
		{"role": "Sound Design", "people": ["Mara Vexa"]},
	]},
assets/audio/LICENSES.md:24-25: menu_theme.ogg → RandomMind (CC0); battle_theme.ogg → XCVG (CC0)
assets/audio/LICENSES.md:75-76: "Kenney asks for an optional credit to 'Kenney' / https://www.kenney.nl"
$ grep -i 'licen' scratchpad/audit/pack_manifest.txt → (no results)
$ grep -c '\.md$' scratchpad/audit/pack_manifest.txt → 0
export_presets.cfg:396,446: export_filter="all_resources"

**Fix.** Two changes. (1) In about_screen.gd's CREDITS table, retitle the Audio department roles to reflect reality — e.g. {"role": "Audio Implementation", "people": ["Mara Vexa"]} plus a new {"role": "Placeholder Audio (CC0)", "people": ["Kenney", "RandomMind", "XCVG", "rubberduck", "Bart Kelsey", "Sound Spark LLC", "Kistol", "qubodup"]}. (2) Make the attribution ship: add a third stacked section to AboutScreen ("Licenses & Attribution") backed by a const table, or convert assets/audio/LICENSES.md into a .tres/.txt that survives all_resources export and render it in-screen. Do not rely on the .md — it is provably stripped.

> **Verifier correction.** Severity framing needs one qualifier the finding omits: assets/audio/LICENSES.md:1-7 states the audio is CC0 1.0, under which attribution is NOT legally required. So this is a credibility/integrity defect and a breach of Kenney's requested courtesy credit, not a copyright violation — 'blocker' is a judgment call, not a legal necessity. The factual claim (build claims authorship of others' work with no counter-record in the artifact) is fully correct.

---

## 3. readme-stale-throughout

**README.md is stale on almost every verifiable fact and does not serve an Icons TCG player**

`README.md:3` &nbsp;·&nbsp; 🟠 HIGH &nbsp;·&nbsp; **pre-alpha** &nbsp;·&nbsp; effort: medium &nbsp;·&nbsp; risk: none &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** README.md predates the standalone product, LAN multiplayer, and three of the five mini-games. Every hard technical claim in it is now wrong, and it never mentions Icons TCG as a separately-shipping artifact, a version number, or an alpha status — so a player who downloads IconsTCG_0.4.x and lands on this README learns nothing about what they have.

**Evidence.** README.md:3 and :29 — "Godot 4.6"; project.godot:21 config/features=PackedStringArray("4.7", "GL Compatibility").
README.md:32 — "**Multiplayer:** None — single-player only"; icons_tcg/scripts/tcg_main_controller.gd:108,161 wires a MultiplayerButton on the TCG main menu with no BuildProfile gate (the only BuildProfile check in that file is at :264, on a different path), and docs/games/icons-tcg/networking.md documents a complete live match — tcg_match_manager.gd:1054-1107 has apply_remote_spawn/equip/special/end_play.
README.md:33 — "core autoload singletons, 30 resource types"; project.godot registers 49 autoloads, and shared/types + ff27/types hold 23 + 26 = 49 Resource classes.
README.md:38 — tree is rooted at "fantasy_fest/"; the repo is FestQuest2027.
README.md:39 — "10 singleton managers"; 49.
README.md:47 — lists "ui/"; $ ls -d */ shows no ui/ directory. The tree also omits icons_td/, empire_icon/, icon_arena/, icon_brawl/, plugin_api/, core/, addons/, festquest/.
README.md:75-77 — Installation points at a Releases page and gives a macOS gatekeeper note, but .github/workflows/release.yml builds no macOS Icons TCG artifact and no Icons TCG artifact at all.

**Fix.** Rewrite as a player-first README with the developer material demoted. Proposed structure: (1) H1 "Icons & Minions" with a one-line hook and a badge line carrying the version (0.4.2-Alpha) and "Godot 4.7 · Windows/Linux"; (2) **What this is** — the standalone card game, and one sentence noting it is extracted from the larger FestQuest 2027 project; (3) **Alpha status** — an explicit "this is an alpha" paragraph linking KNOWN_ISSUES.md and CHANGELOG.md; (4) **Download & run** — real filenames from export_presets.cfg (IconsTCG_<version>.x86_64 / .exe), minimum specs stated against the 4 GB / GL 3.3 target from CLAUDE.md, and the macOS note removed until a macOS TCG preset exists; (5) **How to play** — 30 lines: the board (9 front / 4 back), stances, the Living/Undead/Mech heal matrix, seasons and the S25→S26 unlock, and a controls table (mouse, right-click stance toggle, TAB/arrow cursor, Escape); (6) **LAN multiplayer** — that it exists, that it is LAN-only, link to docs/games/icons-tcg/networking.md; (7) **Modding** — link docs/modding/mod_json_schema.md and name the user://mods/ path; (8) **License & credits** — real terms plus the CC0 audio attribution; (9) a short **For developers** section that links CLAUDE.md, docs/systems/build/icons-tcg.md and docs/CORE_DATA_SPINE.md and carries the corrected directory tree. Move the FestQuest 2027 vision, layer descriptions, the 11 development phases and the festival backstory into a separate docs/PROJECT_OVERVIEW.md — they are not what a downloader needs first.

> **Verifier correction.** One evidence nit: README.md:33 reads '**Architecture:** core autoload singletons, 30 resource types, multiple combat engines' — it gives no autoload *number*, so on that line only '30 resource types' is stale. The '10 singleton managers' figure is on README.md:39, which the finding also cites correctly.

---

## 4. missing-alpha-release-docs

**No CHANGELOG, release notes, or known-issues document exists for a build about to be released publicly**

`-:0` &nbsp;·&nbsp; 🟠 HIGH &nbsp;·&nbsp; **pre-alpha** &nbsp;·&nbsp; effort: small &nbsp;·&nbsp; risk: none &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** The repo has no CHANGELOG.md, no RELEASE_NOTES, and no KNOWN_ISSUES anywhere. For a first public alpha this is the documentation that manages expectations and collects bug reports; without it every rough edge reads as an undisclosed defect. Several known-rough areas are documented only in engineering docs the player never sees — the CC0 placeholder audio (docs/systems/audio.md:6 "Status: proof of concept"), the absence of accessibility options, and the LAN-only (no internet) multiplayer scope.

**Evidence.** $ find . -maxdepth 2 -iname 'CHANGELOG*' -o -iname 'RELEASE*' -o -iname 'KNOWN*' → (no results)
docs/systems/audio.md:6: "**Status: proof of concept.** The pipeline is real and finished; the *content* is placeholder CC0"
assets/audio/LICENSES.md:9-12: "These are **proof-of-concept placeholders**... Expect to replace most of them with authored audio before ship"
Git tag trigger exists (.github/workflows/release.yml:5-6 on push tags v*) but nothing generates or attaches notes.

**Fix.** Add three root files before tagging: (1) CHANGELOG.md in Keep-a-Changelog form, seeded with a 0.4.2-Alpha entry derived from `git log 0e2401e7..HEAD --oneline`; (2) KNOWN_ISSUES.md naming at minimum — placeholder CC0 audio pending replacement, no accessibility/colorblind/UI-scale options, LAN-only multiplayer with no internet play, S27 content hidden and incomplete, and the alpha save-format caveat (SaveManager.SAVE_VERSION = 3, migrations exist but format may still change); (3) CONTROLS.md, or a Controls section in README, since the game ships no in-game controls screen. Then extend .github/workflows/release.yml's softprops/action-gh-release step with `body_path: CHANGELOG.md` so the notes reach the Releases page automatically.

---

## 5. core-data-spine-build-version-stale

**docs/CORE_DATA_SPINE.md hardcodes a stale BUILD_VERSION, adding a fourth place the version drifts**

`docs/CORE_DATA_SPINE.md:30` &nbsp;·&nbsp; 🟡 MEDIUM &nbsp;·&nbsp; **pre-alpha** &nbsp;·&nbsp; effort: trivial &nbsp;·&nbsp; risk: none &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** CORE_DATA_SPINE.md quotes BUILD_VERSION as "0.4.0-Alpha" while Constants holds "0.4.1-Alpha" — already one release behind, and it will be two behind after the 0.4.2 bump. docs/systems/build/icons-tcg.md:110-112 correctly enumerates the version-bump checklist as "four places" (the constant plus three export_presets.cfg filenames) but does not know about this fifth copy, so following that checklist still leaves this doc stale. The same section also states "~48 entries" for the autoload list against an actual 49.

**Evidence.** docs/CORE_DATA_SPINE.md:30: 'BUILD_VERSION: "0.4.0-Alpha" (single source of truth in `autoloads/constants/constants.gd`...)'
autoloads/constants/constants.gd:20: const BUILD_VERSION: String = "0.4.1-Alpha"
docs/CORE_DATA_SPINE.md:5: "~48 entries in dependency order"; project.godot [autoload] has 49 entries (lines 30-77).
docs/systems/build/icons-tcg.md:110-112: "The version is *also* spelled out by hand in three `export_presets.cfg` output filenames... **Bump all four together**" — the count excludes CORE_DATA_SPINE.md.

**Fix.** In docs/CORE_DATA_SPINE.md:30, drop the literal and write 'BUILD_VERSION — the single source of truth in `autoloads/constants/constants.gd`; see docs/systems/build/icons-tcg.md for the bump checklist.' Change "~48 entries" to "49 entries" or, better, to "see the [autoload] section" with no count at all. Then, because the version genuinely lives in four files, add a `tools/check_version_sync.py` that parses Constants.BUILD_VERSION and greps the three export_path lines, and run it in the release workflow so a stale filename fails the build instead of shipping.

---

## 6. standalone-doc-size-and-filter-drift

**docs/systems/build/icons-tcg.md's size figure is unverifiable and its exclude_filter listing has drifted from the presets**

`docs/systems/build/icons-tcg.md:74` &nbsp;·&nbsp; 🟡 MEDIUM &nbsp;·&nbsp; **pre-alpha** &nbsp;·&nbsp; effort: small &nbsp;·&nbsp; risk: none &nbsp;·&nbsp; verdict: **PLAUSIBLE**

**What's wrong.** Otherwise the most accurate doc in the tree, STANDALONE_TCG_BUILD.md has three drifts that matter now that the standalone is the shipping product: the headline "1.1 GB → 108 MB" is undated and unattributed against a measured 41.9 MB pack; the quoted exclude_filter omits `shared/migrate/assets/*`, which is the first entry in all five real presets and which CLAUDE.md's concept-art section explicitly relies on; and the "What the standalone drops" table reads as if the sibling mini-games are removed from the build when only their *runtime registration* is filtered — all of icons_td/, empire_icon/, icon_arena/, icon_brawl/ and ff27/ ship as code. The Building section also documents only a manual local export and never notes that CI cannot produce this artifact.

**Evidence.** docs/systems/build/icons-tcg.md:74: "## Size: 1.1 GB → 108 MB" — no date, no measurement method. Measured pack (scratchpad/audit/pack_manifest.txt, from a real --export-pack) is 41.9 MB across 4839 entries, of which ~33 MB is imported textures.
docs/systems/build/icons-tcg.md:78-81 quotes the filter as starting at `ff27/assets/*`; export_presets.cfg:398 and :448 both read exclude_filter="shared/migrate/assets/*, ff27/assets/*, shared/data/outfits/*, ...". CLAUDE.md's concept-art section depends on that entry: "Keep originals in `shared/migrate/assets/` — that tree is in every export preset's `exclude_filter`".
docs/systems/build/icons-tcg.md:51 lists "Icons TD / Empire Icon / Icon Arena / Icon Brawl" under a **Removed** column; pack manifest top-level counts: empire_icon 92, icons_td 56, icon_arena 38, icon_brawl 37, ff27 579 files all present.
docs/systems/build/icons-tcg.md:114-137 documents only manual local `godot --headless --export-release`; .github/workflows/release.yml has no Icons TCG job and pins GODOT_VERSION "4.6" against a 4.7 project.

**Fix.** Four edits. (1) Retitle the size section "Size" and state measured numbers with provenance: pack 41.9 MB at commit <sha>, ~33 MB of which is imported card+concept textures, plus the Godot binary for the embedded total; drop "1.1 GB → 108 MB" or footnote it as the historical first measurement. (2) Re-copy the exclude_filter verbatim from export_presets.cfg:398 including `shared/migrate/assets/*`. (3) Rename the table's "Removed" column to "Disabled at runtime" and add an explicit sentence: "Sibling-layer *code* still ships — only assets are excluded and only plugin registration is filtered. The standalone is a runtime scoping, not a code strip." (4) Add a "CI" subsection under Building recording that release.yml currently builds only the three full-game presets on Godot 4.6, and that the Icons TCG release is a manual local export until a job is added.

> **Verifier correction.** Drop the size complaint. '## Size: 1.1 GB → 108 MB' at docs/systems/build/icons-tcg.md:74 is not unverifiable or contradicted — a real embedded-pck build in build/iconstcg/ is 108.3 MiB right now, matching to within rounding. The legitimate ask is only to add provenance (date + commit + method) and to note the split (~41.9 MB pack, ~33 MB of which is imported card+concept textures, plus ~71 MB Godot 4.7.1 release template). Keep sub-claims (2) exclude_filter re-copy, (3) rename the 'Removed' column and add an explicit 'sibling-layer code still ships' sentence, and (4) the CI subsection — those three are valid and worth doing.

---

## 7. docs-no-archive-move-list

**20 of 54 docs are point-in-time artifacts with no docs/archive/ to hold them**

`docs/computer_api_documentation.md:1` &nbsp;·&nbsp; 🟡 MEDIUM &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: small &nbsp;·&nbsp; risk: none &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** docs/ holds 54 files against a 21-row CLAUDE.md table. The unlisted 33 are a mix of genuinely evergreen references that should be *added* to the table and completed/superseded point-in-time work that should be archived or deleted. docs/archive/ does not exist, so there is currently no landing place and the noise stays in the agent's search path.

**Evidence.** $ ls docs/*.md docs/*/*.md | while read f; do grep -q "$f" CLAUDE.md || echo "$f"; done → 33 files.
Inbound-reference count (grep across *.md/*.gd/*.py, excluding self): 0 for docs/computer_api_documentation.md, docs/discovery_report.md, docs/KEYWORD_AUDIT.md, docs/LORE_BIBLE_2027.md, docs/MINIGAMES_AUDIT_2026.md, docs/MULTIPLAYER_FOLLOWUP_PROMPT.md, docs/OVERWORLD_REFACTOR_AUDIT_2026.md, docs/plans/PALM_TREE_REFACTOR.md, docs/VEGETATION_PHASE4A_NOTES.md, docs/modding/mod_json_schema.md.
docs/discovery_report.md is 0 bytes.
docs/computer_api_documentation.md:1-8 is Anthropic computer-use tool reference ("computer.mouse / mouse.click / mouse.double_click") — unrelated to this project.
docs/MULTIPLAYER_FOLLOWUP_PROMPT.md:1-5 is a paste-into-a-fresh-session prompt for work that is now merged: tcg_match_manager.gd:1054-1107 implements the live match it asks for.
docs/KEYWORD_AUDIT.md:168 recommends "Delete Group A (24 keywords) from KEYWORD_REGISTRY" — already applied per established ground truth.

**Fix.** Create docs/archive/ with a one-paragraph README stating it is frozen history and not maintained, then:
DELETE (2): docs/discovery_report.md (0 bytes, no content to preserve); docs/computer_api_documentation.md (belongs to a different product entirely, zero inbound refs).
ARCHIVE — completed/superseded audits (5): docs/KEYWORD_AUDIT.md (its recommendations were applied), docs/CARD_POSITIONING_REFRESH_AUDIT.md, docs/MINIGAMES_AUDIT_2026.md, docs/OVERWORLD_REFACTOR_AUDIT_2026.md, docs/OVERWORLD_UI_REFACTOR.md (the shell/map split it plans is shipped and described in docs/FESTQUEST_2027.md).
ARCHIVE — completed phase notes / plans (9): docs/VEGETATION_PHASE2_NOTES.md, VEGETATION_PHASE4A_NOTES.md, VEGETATION_PHASE4B_NOTES.md, VEGETATION_PHASE4C_NOTES.md, VEGETATION_PHASE4D_NOTES.md, VEGETATION_SCHEMA_MAPPING.md, VEGETATION_SPECIES_COVERAGE.md, docs/plans/PALM_TREE_REFACTOR.md, docs/MULTIPLAYER_FOLLOWUP_PROMPT.md (its work is merged).
ARCHIVE — findings (10): move docs/findings/ wholesale to docs/archive/findings/. These are 2026 weapon/combat-migration investigations against ff27, none referenced by CLAUDE.md, and none load-bearing for the TCG standalone.
KEEP + PROMOTE into CLAUDE.md's table (6): docs/systems/combat/damage.md (self-describes as authoritative, 4 inbound refs), docs/BODY_V1_EXPORT.md (regeneration contract for a committed binary — cannot be reconstructed), docs/LORE_BIBLE_2027.md (design bible, not an audit), and docs/modding/{mod_json_schema.md,making_a_head.md,making_an_outfit.md,making_a_tattoo.md} as a single "Modding" row.
KEEP as-is: docs/S25_EXOTIC_BALANCE_AUDIT.md — despite the "audit" name it is a living tuning ledger, not a point-in-time report: it tracks rounds R1–R6 in a running table (lines 16-24), documents the live tools/tcg_sim/ tooling that still exists (deck_stats.gd, sim_matches.gd both present), and is referenced 10 times. It should stay in docs/ and in the table; add a provenance line naming the commit SHA and date the sim was last run so future drift is detectable.

---

## 8. claude-md-fix-alpha-border-unenforced

**CLAUDE.md's "Fix Alpha Border = Off" art rule is violated by 352 of 354 card-art imports and its named enforcement tool does not check the field**

`CLAUDE.md:232` &nbsp;·&nbsp; 🟡 MEDIUM &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: trivial &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** CLAUDE.md states the card-art import contract as three settings and points at tools/set_art_compression.py to "enforce" it. The script only rewrites compress/mode and compress/lossy_quality — it never reads or writes process/fix_alpha_border, so `--check` reports a clean tree while 352/354 card-art and 99/99 concept-art .import files sit at the opposite of the documented value. The documentation asserts an invariant that nothing upholds and nothing detects.

**Evidence.** CLAUDE.md:232: "Godot import settings for card art AND concept art: **Compress Mode = Lossy, `lossy_quality` = 0.9**, Fix Alpha Border = Off."
CLAUDE.md:236: "Enforce after adding art with `python3 tools/set_art_compression.py` (`--check` reports drift without writing)"
$ grep -rh 'process/fix_alpha_border' assets/card_art --include='*.import' | sort | uniq -c
      2 process/fix_alpha_border=false
    352 process/fix_alpha_border=true
$ grep -rh 'process/fix_alpha_border' assets/concept_art --include='*.import' | sort | uniq -c
     99 process/fix_alpha_border=true
tools/set_art_compression.py:47-56 — _patch() only runs two re.subn calls, on ^compress/mode= and ^compress/lossy_quality=. No other key is touched, and 'fix_alpha_border' appears nowhere in the file.

**Fix.** Decide which side is right, then make them agree. If the rule stands: extend tools/set_art_compression.py's _patch() with a third re.subn on ^process/fix_alpha_border=\\w+$ → false, add it to the docstring's settings list, and re-run + reimport. If the true=default is actually fine for opaque painted art (these cards have no alpha to bleed), delete the clause from CLAUDE.md:232 rather than leaving a rule nothing enforces. Either way the script and CLAUDE.md must describe the same contract.

> **Verifier correction.** Worth stating in the writeup: `process/fix_alpha_border=true` is Godot's importer DEFAULT, so this is documented-rule-vs-default drift on freshly imported files, not 352 deliberate overrides. The two `=false` files are the only ones ever hand-set to the documented value — which reinforces that nothing sustains the rule.

---

## 9. claude-md-ff27-deletable-claim-false

**CLAUDE.md claims ff27/ can be deleted with Icons TCG still working; six autoloads live in ff27/**

`CLAUDE.md:263` &nbsp;·&nbsp; 🟡 MEDIUM &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: trivial &nbsp;·&nbsp; risk: none &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** The Directory Conventions section states the layer-separation invariant as a deletability test that the project fails. project.godot registers six autoloads whose scripts are under ff27/, and Godot resolves the entire [autoload] list at boot regardless of feature tags — so deleting ff27/ would fail six autoload registrations before any TCG scene loads. The intended invariant (icons_tcg/ references no other layer's scenes) is true and is stated correctly in docs/systems/build/icons-tcg.md:11; CLAUDE.md overstates it into something false.

**Evidence.** CLAUDE.md:263: "You should be able to delete `ff27/` entirely and Icons TCG still works."
project.godot:
  38: OceanState="*res://ff27/scripts/ocean_state.gd"
  56: InventoryManager="*res://ff27/scripts/inventory_manager.gd"
  60: BlacksmithManager="*res://ff27/scripts/blacksmith_manager.gd"
  61: RangedStateStore="*res://ff27/scripts/ranged_state_store.gd"
  62: ShipyardManager="*res://ff27/scripts/shipyard_manager.gd"
  63: FF27SaveManager="*res://ff27/scripts/ff27_save_manager.gd"
docs/systems/build/icons-tcg.md:64-68 independently documents that [autoload] does NOT honour feature-tag overrides, confirming these cannot be conditionally dropped.

**Fix.** Reword CLAUDE.md:263 to the invariant that actually holds and is actually load-bearing: "Nothing under `icons_tcg/` may reference another layer's scenes or scripts — that is what makes the standalone product possible (see docs/systems/build/icons-tcg.md). Note that six autoloads still live under `ff27/`, so the directory is not physically removable; relocating those to `autoloads/` is tracked separately." Cross-link it to the autoload row so the two docs stop disagreeing.

> **Verifier correction.** The finding undercounts the coupling: project.godot:19 is `run/main_scene="res://ff27/scenes/main_menu.tscn"`. The project's default boot scene itself lives under ff27/ (the standalone only escapes it via a tcg_only feature-tag override on run/main_scene). So deleting ff27/ breaks the default main scene *and* six autoloads — seven dependencies, not six.

---

## 10. ai-logic-decision-scoring-describes-unbuilt-synergy

**AI_LOGIC.md's Decision Scoring section describes synergy-driven behaviour that does not exist, outside the NOT-YET-BUILT banner**

`docs/AI_LOGIC.md:57` &nbsp;·&nbsp; 🟡 MEDIUM &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: small &nbsp;·&nbsp; risk: none &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** AI_LOGIC.md correctly banners AIDeckAnalyzer and Synergy Detection as unbuilt (lines 24-28), but the "Decision Scoring" section immediately below sits outside that banner and describes all four scoring functions as consuming synergy groups. The string "synergy" appears zero times in icons_tcg/scripts/ai/. A reader who scrolls past line 28 — or greps for _score_gear — is told the AI protects "key synergy pieces" when it does no such thing.

**Evidence.** docs/AI_LOGIC.md:59-64:
  All AI decisions use scoring functions that combine personality weights + deck profile:
  - _score_spawn(): synergy groups influence spawn order
  - _choose_stance(): synergy-aware (acrobats always attack, formation creatures defend)
  - _score_gear(): protect key synergy pieces
$ grep -rn 'synergy' icons_tcg/scripts/ai/*.gd → (no results)
The functions themselves exist and are correctly named — ai_play_scorer.gd:77 (_score_spawn), :128 (_score_gear), ai_controller.gd:126 (_choose_stance), :156 (_choose_target) — so only the synergy attribution is fiction.
Separately, AI_LOGIC.md:80 cites `tcg_match_manager._consume_offensive_potion_if_needed` as "used by both the player and AI equip paths"; $ grep -rn '_consume_offensive_potion_if_needed' --include='*.gd' . returns nothing. The real consumption path is inside tcg_match_manager.gd:586 _do_equip.

**Fix.** Extend the existing NOT-YET-BUILT banner's scope, or (cleaner) rewrite the four Decision Scoring bullets to describe what the code does today: _score_spawn reads AuraCalculator.wants_adjacent_placement (ai_play_scorer.gd:94) and personality weights, not synergy groups; _score_gear self-buffs with the POISON-potion exception at ai_play_scorer.gd:139; _choose_stance reads AIPersonalityProfile stance rules plus the burrow/expendable overrides. Move the synergy sentences under a clearly-marked "Planned" heading. Fix line 80's dead reference to name tcg_match_manager.gd:_do_equip.

---

## 11. set-art-compression-forecloses-vram-mode

**tools/set_art_compression.py's docstring presents only two compress modes, foreclosing the VRAM-compressed option the RAM target needs**

`tools/set_art_compression.py:11` &nbsp;·&nbsp; 🟡 MEDIUM &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: trivial &nbsp;·&nbsp; risk: none &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** The script's docstring is the project's canonical explanation of texture compression and is quoted almost verbatim into CLAUDE.md. It enumerates the importer's compress/mode as exactly two values, 0 = Lossless and 1 = Lossy, and frames the decision purely as disk/pack size with a PSNR argument. Mode 2 (VRAM Compressed, S3TC/BPTC) is never mentioned. That omission matters because mode 1 decodes to full RGBA8 at runtime — 354 card PNGs and 95 concept PNGs are ~826 MB of RGBA8 — on a stated 4 GB / integrated-GPU target. The documentation makes the size/quality tradeoff look settled when the RAM/VRAM axis was never written down.

**Evidence.** tools/set_art_compression.py:9-12:
    importer's `compress/mode`:
        0 = Lossless   -> .ctex holds lossless WebP   (the project's original setting)
        1 = Lossy      -> .ctex holds lossy WebP at `compress/lossy_quality`
tools/set_art_compression.py:44: MODE_LOSSY = 1  (the only mode constant defined)
All 354 card-art .import files are at compress/mode=1 ($ grep -rh 'compress/mode' assets/card_art --include='*.import' | sort | uniq -c → 354 compress/mode=1).
CLAUDE.md:232-235 reproduces the same two-mode framing and the same PSNR/pack-size argument, with no runtime-memory discussion.
Both Icons TCG presets already enable the required format: export_presets.cfg texture_format/s3tc_bptc=true.

**Fix.** Extend the docstring's mode table with '2 = VRAM Compressed -> .ctex holds S3TC/BPTC, stays compressed in VRAM (~4-6x smaller at runtime, larger .pck, block-artifact loss on painted art)' and add a short WHEN-TO-USE paragraph naming the runtime-memory tradeoff against the 2 GB/4 GB tiers. Mirror the same paragraph into CLAUDE.md's Card Art Convention so the two stay in sync. Leave the current default at mode 1 — this finding is that the option was never documented, not that it should be flipped; the flip itself belongs to the memory audit stream.

> **Verifier correction.** Worth flagging that the finder correctly scopes this as a documentation-omission finding and explicitly defers the actual mode flip to the memory stream — do not let a reader treat it as a recommendation to switch to mode 2 without the quality/pack-size measurement.

---

## 12. claude-md-resource-type-counts-stale

**CLAUDE.md's "Resource Types (30 total)" section undercounts by 19 and is duplicated into README**

`CLAUDE.md:185` &nbsp;·&nbsp; 🔵 LOW &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: trivial &nbsp;·&nbsp; risk: none &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** CLAUDE.md declares 30 resource types across 10 shared + 14 FF27 (+ 6 enums). The actual counts are 23 Resource classes in shared/types/ and 26 in ff27/types/ — 49. The hand-maintained name lists are correspondingly incomplete (they omit CardAbility, AIPersonalityProfile, CharacterDef, UITheme, CutsceneDefinition, IconUnitProfile and others that other CLAUDE.md sections reference by name). README.md:33 repeats the stale "30 resource types".

**Evidence.** CLAUDE.md:185: "## Resource Types (30 total)"
CLAUDE.md:188: "- 10 shared resources: ..." / CLAUDE.md:189: "- 14 FF27 resources: ..."
$ grep -l 'extends Resource' shared/types/*.gd | wc -l → 23
$ grep -l 'extends Resource' ff27/types/*.gd | wc -l → 26
README.md:33: "core autoload singletons, 30 resource types"

**Fix.** Replace the hand-maintained lists with a pointer, matching how the autoload table already defers to project.godot: "Resource classes live in `shared/types/` (cross-layer) and `ff27/types/` (FF27-only). Those directories are the authoritative list — `grep -l 'extends Resource'` them rather than maintaining a count here." Keep the 6-enum list (it is short and stable) and the HackDefinition deprecation note, which is still true and useful. Drop the count from README.md:33 in the same pass.

> **Verifier correction.** The finder's 49 is itself an undercount, because `shared/types/*.gd` and `ff27/types/*.gd` are non-recursive globs. Recursive: shared/types → 26, ff27/types → 28, plus plugin_api → 9; repo-wide `grep -rl '^extends Resource' --include='*.gd' .` → 82 files. The fix (replace the hand-maintained lists with a pointer to the directories and a grep recipe) is the right call precisely because any number written down is wrong within a release — but state 'the number is ~82 repo-wide and directory-dependent', not 49.

---

## 13. broken-doc-crossrefs

**Two vegetation docs cite sibling docs that were never committed**

`docs/VEGETATION_SCHEMA_MAPPING.md:8` &nbsp;·&nbsp; 🔵 LOW &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: trivial &nbsp;·&nbsp; risk: none &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** Two docs cite `docs/VEGETATION_DISCOVERY_FINDINGS.md` and `docs/VEGETATION_PHASE3_CUTOVER_PLAN.md` as sources; neither file exists in the repo. In VEGETATION_SCHEMA_MAPPING.md the missing file is cited as the provenance for its headline counts, so the numbers are unverifiable. VEGETATION_PHASE4D_NOTES.md at least flags its own reference as branch drift.

**Evidence.** $ grep -rn 'VEGETATION_PHASE3_CUTOVER_PLAN\|VEGETATION_DISCOVERY_FINDINGS' --include='*.md' .
docs/VEGETATION_SCHEMA_MAPPING.md:8: "(`docs/VEGETATION_DISCOVERY_FINDINGS.md`): **~86 vegetation entries** of **~219 total** `ASSETS`."
docs/VEGETATION_PHASE4D_NOTES.md:42: "- **Drift.** `docs/VEGETATION_PHASE3_CUTOVER_PLAN.md` is not on this branch lineage (Phase 3 was a..."
$ ls docs/VEGETATION_DISCOVERY_FINDINGS.md docs/VEGETATION_PHASE3_CUTOVER_PLAN.md → both missing.

**Fix.** These files are being archived anyway (see docs-no-archive-move-list). Resolve as part of that move: in VEGETATION_SCHEMA_MAPPING.md:8, replace the dead citation with the regeneration command against the live source it already names — `SceneAssetRegistry.ASSETS` in ff27/scripts/scene_asset_registry.gd — so the counts stay reproducible after archiving. Leave VEGETATION_PHASE4D_NOTES.md:42 as-is; it already discloses the reference is missing.

---

## 14. claude-md-table-omits-evergreen-docs

**CLAUDE.md's doc table omits six evergreen references, including the modding schema a public alpha needs**

`CLAUDE.md:9` &nbsp;·&nbsp; 🔵 LOW &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: trivial &nbsp;·&nbsp; risk: none &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** CLAUDE.md instructs "Read the relevant doc BEFORE working on that system" and then lists 21 of 54 docs. Six of the 33 unlisted are current, load-bearing references with no route to them: notably docs/modding/mod_json_schema.md (20 KB, the JSON contract for the user-mod pipeline the game ships and the README should link) and docs/systems/combat/damage.md, which self-describes as "Authoritative reference... Claude Code reads this before any combat/defense sub-phase" while never appearing in the table that decides what gets read.

**Evidence.** CLAUDE.md:9: "Detailed reference docs live in `docs/`. Read the relevant doc BEFORE working on that system." followed by a 21-row table.
docs/systems/combat/damage.md:3: "Authoritative reference for the four-type damage system... Claude Code reads this before any combat/defense sub-phase." — 4 inbound refs from other docs, 0 from CLAUDE.md.
Unlisted evergreen set: docs/systems/combat/damage.md, docs/BODY_V1_EXPORT.md, docs/LORE_BIBLE_2027.md, docs/modding/mod_json_schema.md, docs/modding/making_a_head.md, docs/modding/making_an_outfit.md, docs/modding/making_a_tattoo.md.

**Fix.** Add three rows to CLAUDE.md's table: `docs/systems/combat/damage.md` ("FF27 physical damage types, layered defense, per-hit resolution, harvest-tool mapping"), `docs/BODY_V1_EXPORT.md` ("regenerating the committed body_v1.glb — the contract a committed export must satisfy"), and a single `docs/modding/` row covering mod_json_schema.md plus the three authoring guides. Fold docs/LORE_BIBLE_2027.md in as a "narrative/setting reference" row or move it to a docs/design/ subfolder if it should not be in an agent's read path. Then link docs/modding/mod_json_schema.md from the rewritten README's Modding section — public alpha players are the audience for it.

> **Verifier correction.** Priority note for the writeup: of the six, only docs/modding/mod_json_schema.md is player-facing and alpha-relevant. COMBAT_DAMAGE_MATRIX.md, BODY_V1_EXPORT.md and the making_a_* guides are FF27/character-standard docs with no bearing on the Icons TCG standalone, so adding those rows is agent-hygiene, not launch work.

---

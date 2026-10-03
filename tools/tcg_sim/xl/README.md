# tools/tcg_sim/xl — DeckXL deck generation + sweep analysis

Python tooling that generated and analyzed the 183 XL decks under `shared/data/decks/xl/`.
Findings: `docs/XL_SWEEP_0.5.9.md` (current, round-53 AI) and `docs/XL_SWEEP_0.5.0.md` (the
pre-r53-AI reference — its meta ranking inverted under the volley-aware AI). Rainbow synergy
evidence: `docs/XL_RAINBOW_SYNERGY_AUDIT.md`.

Run order (all deterministic):

1. `inventory.py` — parses every S25 card `.tres` into `s25_cards.json` (id, faction, rarity,
   class, subclass, hp/atk, keywords). Regenerate after any S25 card change.
2. `gen_decks.py` — writes the 177 pillar-derived decks (pillarmax / mono_duo / mono_trio / duo)
   into `shared/data/decks/xl/`. Support packages are ordered by the tuned Exotic archetype
   decks' card usage, so every mono deck of a guild shares one support package and the variants
   measure PILLAR effects, not support choices.
3. `gen_rainbow.py` — validates `rainbow_synergies.json` (the audited cross-guild exploit lists)
   against the XL caps and writes the 6 rainbow decks.
4. Sweeps via `../sim_matches.gd` with `--deck-mode=xl` (or `rainbow` for mixed/rainbow pools)
   and comma-separated `--decks=` folder unions; see `docs/XL_SWEEP_0.5.0.md` §1.
5. `analyze_xl.py <sweep_out_dir>` — folds sharded results into seat-combined matchups, per-deck
   Wilson CIs, variant/guild rollups and extreme cells; writes `summary.json` into the dir.

Paths in these scripts are absolute to the repo root (`ROOT`) or script-relative; run them with
`python3` from anywhere.

`tcg_sweep.py --preset XL_AllSeasons` is the full mixed-pool XL run: it includes the 183 S25 XL
decks plus the three ready S26 Redfang Armada decks. Its report labels those three decks as the
separate Redfang Armada variant; the generated S25 XL folders remain S25-only.

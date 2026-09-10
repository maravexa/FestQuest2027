# Known Issues — 0.6.4-Alpha

Things that are wrong, that we know are wrong. Please don't file bugs for these; do file anything
not on this list.

The full engineering record — 97 findings with evidence and file references — is in
[`docs/audit/`](docs/audit/), and [`08_REMEDIATION_PLAN.md`](docs/audit/08_REMEDIATION_PLAN.md)
tracks what is scheduled when.

---

## Content

**Season 26 is switched off.** Its card art is 22% complete, so unlocking it would show you 196
coloured placeholders. Season 25 is complete and is the whole of this alpha. Your Season 25
progress carries over when S26 ships.

**Season 27 does not exist yet.** Some S27 cards are in the data files. They are not finished, not
balanced, and not reachable.

---

## The AI

Substantially rebuilt for 0.4.2 — it now declines bad plays, targets specials deliberately, and
has four difficulty tiers that genuinely differ. What remains:

- **The difficulty ladder's *ordering* is unproven.** Tiers 1–4 run distinct code and the
  aggregate measures move in the expected direction, but the simulator cannot rank them against
  each other because both seats share one tier setting. "Tier 4 is harder than tier 3" is a
  reasonable expectation, not a measured fact.
- **The AI understands 3 of the game's 77 keywords** when valuing a card, so it will misjudge
  creatures whose worth comes from an ability rather than raw stats.
- **Gear is scored without reading the gear's own stats or keywords.**
- **Split personalities are untested.** Icons that switch personality mid-match are implemented
  but no shipped content triggers the switch, and the simulator generates opponents with it off.

## Interface

- **No colourblind mode and no UI or font scaling option.** Stat-change pills now carry a letter
  (`D`/`S`/`P`/`H`) so colour is no longer the only channel, but element pips are still colour-only
  and there is no global accessibility layer.
- **The Theme editor's in-battle context does nothing.** Themes apply to menus, not to the battle
  board. The editor says so when you open it, but it should not be offering the option at all.
- **Themes are wired on 1 of 15 screens.** Most of the interface still uses hardcoded colours, so
  a custom theme changes far less than it looks like it should.

## Cards and rules

- **Specials do not always preview correctly.** Four drain-style specials show only their damage
  in the hover preview and hide the heal.
- **A few specials are inert.** Seven Season 27 specials have written rules text and no
  implementation — they resolve as nothing. They are unreachable in normal play.
- **Area heals ignore creature type in one path**, and can heal a Mech that should require Repair.
- **Splash healing ignores the Undead damage multiplier** and the Twilight Ward protection.

## Save data

- Bracket rewards for Season 27 are written to an inventory the standalone build cannot open.
  Harmless — S27 is unreachable — but the rewards are lost.
- The card game's own save manager has an unused API surface that will need a schema change before
  it is relied on. Your saves work; the unused path is the concern.

---

## For developers

Deliberately deferred for this release, tracked in the audit:

- **CI cannot build this artifact.** The release workflow pins Godot 4.6 (the project is 4.7.1)
  and has no Icons TCG job. Builds are currently made locally. *(Audit Batch C — deferred by
  choice to the end of the release cycle.)*
- **The simulator self-test is a coin flip at its default seed.** It runs 18 independent 95%
  confidence intervals with no multiplicity correction, so it fails at random roughly 60% of the
  time. Run it with an explicit `--seed` until this is corrected. *(Batch C, same deferral.)*
- **Auras were disabled in every balance measurement before 0.4.2 — now fixed.** Aura
  recalculation ran only from UI code, so headless simulation was aura-free. It now lives in
  `TCGBoardState`/`TCGMatchManager`, and `docs/S25_EXOTIC_BALANCE_AUDIT.md` has been re-run as
  round 7 against a working engine. **The balance consequences are real and not yet addressed**:
  Imperial Legion moved +8.8 points and the guild spread widened from 4.7 to 12.1. Card tuning
  from rounds 1–6 was fitted to a broken engine and some of it needs undoing — see that document's
  §11. Card balance is therefore a known rough edge of this alpha.
- **The boot-time dependency cascade is only partly severed.** Three autoloads no longer drag the
  overworld scene set into the card game, but `InventoryManager → ItemDatabase` and
  `ModLoader → {CharacterRegistry, OutfitRegistry, CosmeticsCatalog, …}` still do. This is the
  "delete `ff27/` and Icons TCG still works" invariant, broken in 34 places. *(Batch L.)*
- **4 leaked ObjectDB instances at process exit** (first seen in 0.4.2, still present in 0.4.3).
  Deterministic in the exported build, reported alongside "2 resources still in use at exit".
  This is a *shutdown-order* warning, not a runtime leak — nothing accumulates during play and
  memory is reclaimed by the OS on exit. The 0.4.3 verbose run names the culprits: it is the
  **menu music stream** (`assets/audio/music/menu_theme.ogg`) — an `AudioStreamOggVorbis`, its
  `OggPacketSequence`, and the matching playback pair — held past `AudioMgr` teardown. Reproduce
  with:
  `./build/iconstcg/IconsTCG_0.4.3-Alpha.x86_64 --headless --quit-after 240 --verbose`.
  Worth root-causing before 0.5, not worth blocking the alpha.
- **Special card effects are hand-written code, not data** — a 700-line dispatch shadowed by a
  hand-maintained preview table that can silently disagree with it. Most of the "Cards and rules"
  issues above are symptoms. *(Batch J.)*

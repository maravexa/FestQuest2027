# S25 balance playtest

This is an experimental local S25 balance pass approved by Mara on 2026-11-16.
The [decision](../../architecture/decisions/0200-s25-authored-balance.md) owns the scope.

## Play on Xena

From the repository root, run:

```sh
tools/play_s25_balance.sh
```

The launcher checks Godot 4.7.2, uses a separate persistent balance-test profile,
grants ten copies of S25 cards, saves the eight named Exotic decks, unlocks the
S25 campaign tiers, and starts standalone TCG. Its default profile location is
`~/.local/state/festquest-s25-balance/`; set `TCG_BALANCE_TEST_ROOT` to choose another
new test directory. `--prepare-only` prepares without opening the game.
Normal player profiles are neither copied nor modified. Mods are disabled for
this controlled playtest. Editor/mod round-trip checks run independently.

In Quick Play choose a saved `EXOTIC - <Icon name>` deck. Campaign includes the
named encounters alongside the original eighteen packages. The eight leaders are
Ram, Mik, Mara, Misha, Rachel, Charlie, Rio, and Squatch. Each has a distinct
40-card roster at every campaign tier. Named portraits remain fixed; older
encounters retain rotating posters. Standard S25 Campaign samples a faction first,
then a deck, so the extra Mage/Imperial encounters do not dominate its frequency.
No guaranteed leader draw is added.

Compare Ram/Mik, Mara/Misha, Rachel/Charlie and Rio/Squatch first, then try ranged
Imperial lists into Gourmet/Bards and magic/healing into skeletons. Record the
decks, first player, owner turns, key purchases, taxes, freezes, board clears,
recovery opportunities and any action whose displayed price differs from payment.
A saved replay is presentation evidence, not deterministic resimulation.

## Current experimental contracts

- CardDefinition `spawn_point_cost` is an authored 0–5 integer. Positive values
  override legacy class/rarity prices. Zero keeps the legacy fallback, including
  old custom cards and untouched seasons. Shop doubloons remain separate.
- Every shipped S25 card has an explicit price: Icons 4–5, Common Minions 1–2,
  Odd Minions 2–3, Gear and Specials 1–3. Income stays +3 and banks do not expire.
- S25 standing/one-shot denial shares a maximum tax of one base SP per refresh.
  It cannot touch banks or bonus income; custom base incomes of one or zero are
  not taxed further. One-shot taxes are consumed even when capped.
- Authored S25 recruited Minions cost at least one SP, and discounts save at most
  two SP per owner turn. Queries do not consume that budget. Successful normal
  deployment and Restless Bones do; the budget is part of match checkpoints.
  Generic Gear discounts and legacy/custom pricing retain their existing rules.
- Restless Bones pays the live body price plus one. Ordinary Raise Dead remains
  printed cost minus one and returns a creature as Undead. These are distinct
  actions. Necromancy now raises at most three Common Minions, from either grave.
- Conscription costs two and pays +1 now plus +1 at the next two owner refreshes.
  Blood Ritual grants at most four SP from its sacrificed creature's current HP.
- Mara's Energy Siphon contributes at most +4 attack. Squatch gains one consumable
  overshield from a friendly Skeleton death, up to four stored; enemy corpses and
  friendly non-Skeletons do not pay him. Generic death triggers are unchanged.
- Delivery (Melee/Ranged/Spell), element, and area footprint remain separate.
  Selected defensive abilities express faction tendencies. No automatic faction
  immunity or extra damage multiplier is imposed.
- Campaign difficulty is explicit on authored S25 encounters. Zero/missing metadata
  preserves legacy name-derived behavior. Original deck paths/card IDs remain.

Strong S25 AI tiers (3–4) establish a board, then preserve enough SP toward an
Icon in hand instead of always buying support/draws or recurring Skeletons. Once
affordable, that Icon is the first planned spawn. At 25 player HP or less the
reserve is released for emergency defense. Introductory tiers, scripted tutorials
and other-season cards retain their existing policy. This uses no new saved AI
state or RNG draw. Card-balance sweeps at tier 2 and named Campaign sweeps at tier 4
measure different things and are reported separately.

## Shared authoring and compatibility

The Card Editor exposes Spawn points under Stats & Economy. Its working copy,
core-copy workflow, JSON export, validation, actual mod save/reopen, ModLoader
conversion and checkpoint definition fingerprint all carry the field. Existing
resistance keyword/value and element coverage fields remain the authoring surface;
this pass adds no resistance serialization format.

IconsTD consumes the same CardDefinition combat stats and abilities. Its tower
placement uses its separate Essence economy, not TCG spawn points. Its combat and
Special checks, plus the direct custom-card tower round trip, are separate evidence.
Shared authored combat changes can still alter other consumers' gameplay.

Collections and saved deck IDs are retained. In-progress matches require matching
rules and card fingerprints; old balance checkpoints are deliberately rejected
without being overwritten. Finish old matches with their original checkout.
The launcher keeps this test's saves separate for that reason.

Iconic Elements' separate S25 native catalogue retains its pre-balance programs.
Its generator verifies content-addressed source witnesses instead of mutable core
cards; core authoring no longer blocks packaging. Native content changes require
new builds, while older checksummed engines remain available for recovery. See
[ADR 0201](../../architecture/decisions/0201-sealed-elements-source-snapshot.md).
The source playtest uses `--no-mods`; Elements has its own rules and verification.

## Reproducible checks

```sh
python3 tools/tcg_sim/sync_s25_campaign_decks.py
python3 tools/tcg_sim/sync_named_s25_decks.py
python3 tools/verify_tcg_docs.py
python3 tools/run_tcg_contract_checks.py --godot /path/to/godot --checks s25_balance s25_balance_editor rules canon parry specials undead aoe restless_bones_admission graveyard_action_admission
python3 tools/run_td_contract_checks.py --godot /path/to/godot --checks combat specials
```

The legacy generator reconciles eighteen original packages; the named generator
owns its forty additional resources. `giant_skeleton` remains a distinct historical
ID and is explicitly excluded from generated coverage (196 of 197 definitions).
It is not silently merged with `sl_giant_skeleton` or removed from saves.

Simulation uses [the existing coordinator](../../../tools/tcg_sim/README.md),
fixed seeds, explicit AI tiers, both seat orders, and isolated XDG profiles.
The screening grid has sixty games per ordered cell, so individual cell estimates
are preliminary. Mirror self-tests use four hundred games; investigate failures
with independent seed blocks rather than editing the acceptance threshold after
seeing results. Report all failures, source fingerprints and incomplete outcomes.

Desktop screenshots and simulated input/geometry checks do not certify physical
touch/controller acceptance. The portrait editor currently scales densely and
needs a dedicated device/layout follow-up.

Observed results and remaining acceptance gaps are recorded in the [Xena playtest evidence](../../audit/2026-11-16-s25-balance-playtest.md).

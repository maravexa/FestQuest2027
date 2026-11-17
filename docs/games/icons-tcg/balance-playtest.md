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

In Quick Play choose a saved named deck such as `EXOTIC - Ram's Frostborn`. Campaign includes the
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
  override class/rarity defaults. Zero or omission uses the current fallback,
  including older custom cards. Shop doubloons remain separate.
- Every shipped S25 card has an explicit price: Icons 4–5, Common Minions 1–2,
  Odd Minions 2–3, Gear 1–2 and Specials 1–3. Default Common/Odd Gear costs one,
  Rare/Exotic two. Positive user-authored overrides remain valid. Income stays +3
  and banks do not expire.
- S25 standing/one-shot denial shares a maximum tax of one base SP per refresh.
  It cannot touch banks or bonus income; custom base incomes of one or zero are
  not taxed further. One-shot taxes are consumed even when capped.
- Authored S25 recruited Minions cost at least one SP, and discounts save at most
  two SP per owner turn. Queries do not consume that budget. Successful normal
  deployment and Restless Bones do; the budget is part of match checkpoints.
  Generic Gear discounts can reach zero; their discount rules are unchanged.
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
  preserves name-derived behavior. Profile Standard/XL saves and editing retain
  explicit difficulty. Original deck paths/card IDs remain.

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

## Environments, weather and Barrier

[ADR 0202](../../architecture/decisions/0202-tcg-side-environments.md) owns timing.
Each side has one environment: Blizzard, Firestorm, Thunderstorm or Arcane Barrier.
A new weather replaces weather on the opposing side. Barrier replaces the caster's
own environment and rejects hostile weather installation while protected. Shield
Wall and ordinary timed stat auras are independent; casting them never removes a
storm. Creature dispels do not erase a side environment.

The weather trio has no immediate damage or pips. At each of the affected side's
next two upkeeps it applies half its authored damage and half its pips to creatures.
Odd values use the larger half first, smaller half second: three means two then one;
one means one then zero. Totals are preserved and a zero pulse consumes no random
roll. Weather resolves before that side's ordinary element ticks; new pips participate
in that upkeep. Existing cast-turn matching-element surges remain. Spawning/ordinary
untargetability is not immunity to these untargeted hazards. Barrier blocks them.

Barrier covers all thirteen creature cells and the player square, including empty
positions and later spawns. Protected creatures cannot attack or be explicitly
targeted by either side; the identity cannot be attacked. HP/shield damage and new
pips are blocked, including true damage and exhaustion. Protection lasts through
the side's second complete upkeep (including damage-over-time, regeneration and
income), then expires before PLAY. Durations and existing pip decay continue;
blocked damage is never queued for repayment. Untargeted owner support and healing
remain available. Offensive damage casts, including harmful HEAL conversion, cannot
originate behind Barrier; Blight keeps its separate resource operations. Known
sourced recurring Specials/weather pause their damage while their caster is
protected. Anonymous pips already on an unprotected enemy are that body's autonomous
upkeep statuses; they do not carry a historical caster identity.

Consuming one Storm pip at owner upkeep arcs one base STORM shock to one live,
immediately adjacent same-row ally, or to self if isolated. Gaps and opposing rows
are not jumped. A unique or absent neighbour consumes no choice RNG; multiple
neighbours use the match stream. Shocks use shields and ordinary resistance, grant
no pips, and cannot recursively arc. Recharge is taxed by the pre-consumption stack
count for that upkeep, then the captured tax clears. Other games retain their own
scheduling/tick behavior.

Blight keeps its poison payload, adds one SP to its caster immediately and books
one nonstacking tax against the opponent's next refresh. Barrier blocks that side's
poison and tax, never the caster's gain. AI keeps additional copies while denial is
pending and offers at most one copy per plan, extending denial after refresh instead
of wasting overlapping copies. It also holds weather into Barrier or matching active
weather and accounts for Barrier's lost friendly offense.

Purple glowing borders communicate protection; weather shows bounded elemental
particles. Effects Off stops animation while keeping static state borders. Public
views, replays and checkpoints carry side environments; LAN snapshot version is four.
The player popup shows the environment's remaining owner upkeeps.

Canonical deck titles are flavorful at every tier, such as `ODD - Misha's Healers`.
Saved player titles/tuning are preserved. The isolated launcher adds missing current
named decks and leaves old test decks available; it does not grant the collection
again or reset campaign progress. The three historical Mage-pillar aliases retain
their narrow migration; other user tier prefixes are preserved.

Authoring uses the existing Special ability damage modifier and stack count for
weather totals. Actual detached core save/reopen is tested for three/three totals.
These four environment handlers belong to their authored TCG IDs; copying numbers
into a new custom-ID Special does not automatically install an environment handler.
The shared raw Special catalogue and TD adapter retain TD's own costs, cooldowns,
leak-defense Barrier and instant area rules; TCG environments are not a TD feature.

The [environment-round evidence](../../audit/2026-11-16-s25-environments.md) records the next approved mechanics, visual checks and measured named-deck outcomes.

The three two-SP Novice Mages have three base HP, five ATTACK damage and
[one DEFENSE damage](turns-and-combat.md#novice-mage-defense-damage) in TCG.
The measured follow-up changes Rio's generated list to ten Guards, six Recruits,
two Huntresses and four Sellswords, with three Swords and no Bows. The generator
applies copy limits and fills remaining slots; inspect its reported distribution
and actual resources rather than assuming the preferred base list survives intact.
Existing saved named decks keep their composition; Campaign uses the current
shipped lists. These remain experimental changes with reported matchup outliers.

The subsequent [line-of-sight and forward-order pass](../../audit/2026-11-16-tcg-forward-combat.md)
is implemented on Xena main. Reload the normal Godot editor for the current source,
or use the separate balance launcher above. Rachel's ATTACK action confirms on herself;
Stampede orders ready friendly Beasts. The report identifies the current Linux candidate,
its checksums, actual simulations and remaining balance/device limits.

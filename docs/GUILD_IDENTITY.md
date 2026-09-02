# Guild Identity & Stat Bands — S25

**Status: authoritative for card AUTHORING and BALANCE LEVERS. Written 2026-08-18.**

This document is the **design constraint** that balance tuning works inside. `docs/games/icons-tcg/balance/0.6.md`
owns the *measurement* (win rates, sweeps, lever pricing); this file owns the *shape* every guild is
allowed to have. When a lever would move a guild outside its band, the lever is wrong, not the band.

Read alongside `docs/games/icons-tcg/balance/0.6.md` (method + round log; the 0.5 doc is a frozen archive) and `docs/systems/combat/elements.md`
(element rules).

---

## 1. The universal cap

**10 HP is the maximum printed starting HP for ANY creature, in any season, at any rarity.**

This is a hard ceiling, not a band edge. It exists so the damage curve, the element pip economy
(1 pip = 1 damage) and the 50-turn limit all stay in a fixed relationship. A body above 10 HP
re-prices every sweeper in the game.

Runtime HP may exceed 10 via gear, buffs, REGENERATE/REGENERATE/MAX_HEAL and `health_modifier`. The cap
governs the **printed `hp` field on `CardDefinition` only**.

## 2. HP bands by guild — Icons (S25)

Icons exist at RARE and EXOTIC only. The band is the guild's *body identity*; it is the first thing
checked when a card is authored and the last thing checked before a lever ships.

| Guild | Icon HP band | Identity in one line |
|---|---|---|
| **Gourmet Guild** | **8–10** | Tankiest. Highest default HP in the game; the body IS the plan. |
| **Imperial Legion** | **7–9** | Tanky, but trades a point of HP for a point of SHD. Formation and aura discipline. |
| **Bards College** | **6–8** | Balanced utility. Every stat sits in the middle of the pool by design. |
| **Shadow Legion** | **5–9** | Bag of tricks. Widest band in the game: mostly frail and slippery, with a small handful of genuinely tanky shadows. |
| **Trashfighters** | **5–7** | Berserkers and HP-growers. Below-average HP paying for above-average speed and damage. |
| **Mages Guild** | **5–6** | Glass cannons. The lowest HP in the game, compensated with shields and spell damage/utility. |

### Minion tiers derived from the bands

Minions exist at COMMON and ODD only. They are **downscaled bodies of the same guild**, and their
HP must preserve the guild's rank order — a guild whose Icons are the tankiest cannot have the
frailest commons.

| Guild | COMMON HP | ODD HP |
|---|---|---|
| Gourmet Guild | 4 | 5–6 |
| Imperial Legion | 3–4 | 4–5 |
| Bards College | **3** | 4–5 |
| Shadow Legion | 2–3 | 4–5 |
| Trashfighters | 1–2 | 3–5 |
| Mages Guild | 2 | 4 |

Rule of thumb: **COMMON ≈ 45% of the guild's Icon band midpoint, ODD ≈ 65%**, rounded, then adjusted
for the guild's own texture. Gourmet and Imperial sit at the top of both rows; Trashfighters and
Mages at the bottom; Bards and Shadow in the middle.

**Costing an HP change to a minion tier (round 17):** an HP point is worth its **fraction of the
body**, not its absolute value — +1 on a 2 HP common measured 0.63 pts of deck win rate per copy,
against 0.27–0.45 for −1 on a 7 HP Icon. Moving a COMMON tier up a point is therefore one of the
strongest levers in the game, and granting one guild its band row can be worth **+5 to +7 guild
points** on its own. Expect to pay for it on the guild's own axis (§5.2) rather than granting it
free; see `docs/0.5_BALANCE_AUDIT.md` round 17, where both Bards doses overshot ~2×.

## 3. What each guild compensates WITH

HP is only one axis. A guild that is low on HP must be paid back somewhere specific, and that
"somewhere" is as much identity as the HP number is. Charge for a buff on the guild's own axis.

| Guild | Pays in | Gets back | Never |
|---|---|---|---|
| **Gourmet** | Low damage, low mobility, no elemental defence beyond fire | Highest HP, RESIST @ FIRE, REGENERATE sustain, DOUBLE_HEALING heal scaling | Burst. Gourmet wins long, not fast. |
| **Imperial** | Almost no elemental interaction; nothing tricky | Highest SHD, FORMATION / VALOR / INSPIRE auras, PARRY + DUELIST melee exchange, UNDEAD_BANE | Splash / AoE. Imperial's answer to a board is a better board. |
| **Bards** | No extreme in any single stat | RESIST_MELEE (halves any weapon blow, melee **and** ranged), AUTO_BRACE stance freedom, STUN + TAUNT tempo, fire-flavoured utility | Being best-in-class at anything. Their edge is flexibility. |
| **Shadow** | Zero elemental defence; frail commons | DIRECT (reaches back-row Icons), poison + SHRED true damage, gear theft, SP_DRAIN / tempo denial, DODGE, RECYCLE | Damage on their sweepers. **Shadow's sweepers deal ZERO damage on purpose** — they are denial cards. |
| **Trashfighters** | Below-average HP, no premium Icon body, and a hard **4 printed DMG ceiling** in ATTACK stance | TURNS. Speed and the things that spend it: element stacking off many small swings, HP→damage growth (ATTACK_PLUS_HALF_HP, ATTACK_PLUS_HP, ATTACK_EQUALS_HP), STUN_MELEE / PIP_MELEE retaliation, OVERHEAL_PER_UNSPENT_TURN, HASTE, HERDSTRIKE swarm, RECYCLE / REGENERATE_ADJACENT | Static tanking, and **hitting hard**. A Trash body should be *becoming* strong, not starting strong — and it should win by swinging more often, never by swinging harder. |
| **Mages** | Lowest HP in the game | Highest raw spell damage, the only real AoE (SPLASH / banded splash), element stacking, STUN, RESIST (element-gated), ATTACK_PER_MAGE, ANTIDOTE / CLEANSE | Durable printed bodies. Their survivability must be **conditional** (shields, resists, stance abilities), never printed HP. |

### 3a. Trashfighters are the SPEED guild — what that commits the engine to

The guild's currency is **combat sub-turns**, in both directions, and two engine rules exist to make
that a real identity rather than a flavour note:

- **Speed = turns, and every turn tax is counted in turns.** FROST has always spent one sub-turn per
  pip. **Stun now does the same** (`TCGCardInstance.get_effective_speed`): a 1-turn stun on a 2-speed
  body costs it one swing of two, not its whole combat. Stun used to be an on/off flag in
  `_is_combat_ready()`, which meant the *faster* a creature was the *more* a single stun was worth —
  precisely backwards for a guild that buys speed to outrun control. `is_stunned` / `is_frozen` are
  now display signals; `combat_turns_remaining` is the only gate.
- **Printed damage is capped at 4 in ATTACK stance.** Base + the ATTACK ability's `damage_modifier`
  must not exceed 4 on any Trashfighter creature. Scaling comes from stacking speed and from the
  HP→damage family, never from a bigger printed number.

The **HP-scalers are the named exception** to that ceiling: Earth Witch Kat, Oak Witch Hannah
(ATTACK_PLUS_HP), Slippin Cyd, Sliding Christian (ATTACK_PLUS_HALF_HP) and the Deer Herd (ATTACK_EQUALS_HP) all read
above 4 live, because their damage IS their body and the ceiling constrains the *printed* stat.
That is the Wild Growth identity and it is deliberate; see §6.

`OVERHEAL_PER_UNSPENT_TURN` is the same currency spent defensively: a witch bracing in DEFENSE stance banks every
sub-turn it did NOT spend as overheal at the end of the turn. Anything that taxes those turns shrinks
the payout by exactly what it took, because the count was derived from an effective speed the tax had
already reduced — so frost and beacons cut a witch's sustain as well as its output.

## 3b. The element proc standard is NOT a per-guild lever

A card's chance to apply its element's stack is fixed by class and rarity — 50% for a Common Minion,
100% for an Odd-or-better Minion, 100% + a 50% double roll for an Icon — across every guild and
season. It is resolved in engine from the card's class/rarity, so **`elemental_chance` is not a dial
a balance round may turn on a creature.** The levers that remain for an elemental guild are which
element a card carries, its `stack_count`, and the ordinary stat chassis.

STUN abilities and GEAR are exempt and keep their authored numbers. Full rule:
`docs/systems/combat/elements.md` → "THE ELEMENT PROC STANDARD".

## 4. The intended counterplay meta

Counterplay should be a **cycle, not a hierarchy**, and its amplitude should be roughly equal
everywhere. A designed counter is a matchup around **55–60%**; anything past ~62% is a hard counter
and reads as an unplayable matchup rather than a meta.

Named counters (design intent):

- **Gourmet fire-resist decks counter Bards fire decks.** Scrumptious Sizzle / Iron Chef carry
  fire RESIST en masse; Bardic Flames' offence is FIRE. Flame Resist > Flame DMG.
- **Mages splash/AoE counters Imperial formation and aura decks.** Legion Bulwark and Fury of the
  Empress win by assembling a wide, mutually-buffing board; banded splash is the answer to a wide
  board, and Imperial has no elemental defence to blunt it.
- **Bards RESIST_MELEE counters weapon-damage decks** (Imperial, Gourmet cleavers, Shadow cutlasses).
- **Shadow tempo denial counters Trashfighters' growth curve** — SP_DRAIN and gear theft punish a
  deck whose bodies need time to become threats.
- **Trashfighters' swarm + PIP_MELEE counters Mages** — 2 HP mage bodies die to chip damage,
  and every melee swing into a warded Trash body pays an element stack back.

That last three form the intended cycle: **Mages > Shadow > Trashfighters > Mages**, sitting
alongside **Imperial > Gourmet > Bards > Imperial**. Both cycles are real in the current build; the
first one's amplitude is roughly 3× the second's, which is the standing balance problem (§5 of the
audit round log).

### 4a. What "balanced" means here — the guild-pair ship criterion

**A cycle is measured between GUILDS, not between decks.** Deck-level matchups across guild lines
are allowed to be lopsided — that is where matchup texture lives, and a 30/70 deck cell is *content*
rather than a defect, **provided the guild-vs-guild aggregate it sits inside is level.** A guild may
be generally weak to another and still be balanced against it, if one of its three decks is built to
hard-counter that opponent and pulls the pairing back.

Three consequences:

1. **The gate is the 9-cell guild aggregate, not the cell.** Each guild pair is 3 decks × 3 decks ×
   both seat orders; that aggregate is what must sit near 50, and the deck cells inside it are free
   to spread as far as the design wants.
2. **Not every guild pair needs a triangle.** A pair that is simply even is fine. A triangle is one
   way to reach a level aggregate, not a requirement of every triple.
3. **A triangle that exists and is balanced at the guild band is shippable as it stands.** An
   amplified cycle is a defect only when it drags a guild aggregate off 50 or a guild off its band.

**Statistical significance is not the test.** At n=7200 per guild pair a 95% interval is about
±1.2 points, so almost any real design difference reads as "polarized" and the test says nothing
useful. Judge guild pairs on a DESIGN tolerance: within **±2.5** of 50 is level, out to **±7.5** is
the acceptable edge, and past that the pair needs either a counter-deck built inside it or the
counter's amplitude brought down.

Measured 2026-08-22 (audit round 48): 8 of the 20 guild triples are cycles and 12 are hierarchies.
The `Mages > Shadow > Trashfighters > Mages` cycle above is real and is the most amplified of the
eight (10.8 against a median of ~4), confirming §4's "roughly 3×". The
`Imperial > Gourmet > Bards > Imperial` cycle has **collapsed to a hierarchy** — Bards > Imperial >
Gourmet — because the Gourmet-over-Bards edge flattened to 49.4/50.6, a coin flip. Three guild pairs
are outside the ±7.5 tolerance: Shadow vs Trash 60.0, Bards vs Shadow 58.0, and **Mages vs Trash
34.2**, whose nine deck cells span only 25–40 — no Mages deck counters Trashfighters at all, which
is the textbook case this section exists to name.

### 4b. The SPECIAL rarity standard — 4 ODD / 3 RARE / 1 EXOTIC per guild

**Every guild prints exactly eight Specials, split 4 ODD / 3 RARE / 1 EXOTIC.** Ruled 2026-08-22 and
applied to all six S25 guilds in audit round 51. No guild prints a COMMON Special.

The split is a deck-building constraint before it is a flavour one, because rarity IS the copy cap
(`Constants.MAX_COPIES`): ODD 3, RARE 1, EXOTIC 1. So the standard reads, in deck terms:

| Rarity | Count | Copies each | What it is for |
|---|--:|--:|---|
| ODD | 4 | up to 3 | the guild's repeatable plan — the effects a deck is allowed to lean on |
| RARE | 3 | 1 | strong singletons; drawn sometimes, never built around |
| EXOTIC | 1 | 1 | the guild's signature Special, one per guild, one per deck |

Consequences worth knowing before authoring:

1. **Promoting a Special ODD → RARE breaks every deck holding more than one copy.** The r51 pass had
   to reseed 22 decks across six tiers for four promotions. Check holdings first.
2. **Demoting RARE → ODD is free on legality** and is the lever that lets a deck lean on an effect —
   Steal went RARE → ODD in r51 precisely so the Shadow decks could run three of it.
3. **A guild's EXOTIC should be the thing the guild is FOR**, since it is the one Special that can
   never appear twice: Recall (Mages), Pyrotechnics (Bards), Necromancy (Shadow), Feast of Champions
   (Gourmet), Bombard (Imperial), Nature's Mending (Trashfighters).
4. **Authoring S26 and S27 starts from this shape**, not from the effect list. Decide the 4/3/1 slots
   first, then fill them — a guild with five good ODD ideas has to promote one, and promotion means
   the effect must be worth printing at a single copy.

## 5. Rules for levers (how this doc constrains balance tuning)

1. **The band is a constraint, not a target.** A guild sitting at 51% win rate with an out-of-band
   Icon is still wrong; a guild at 47% with every card in band is a *tuning* problem, not an
   identity problem, and the lever must be found off the HP axis.
2. **Buy points on the guild's own axis** (§3, "Gets back"). Mages needing points takes spell
   damage or shields, never printed HP. Trashfighters takes speed/growth, never static bulk.
   Shadow takes tricks, never sweeper damage.
3. **Minion HP must preserve the Icon rank order** (§2). A minion-chassis lever that inverts the
   ladder is rejected regardless of what it does to the sweep.
4. **A counter cell above ~62% is a bug in the counter when the GUILD PAIR around it is also
   tilted.** Bring the counter down before buffing the victim. Where the guild aggregate is already
   level (§4a), a >62% deck cell is texture and may stand — the cell is evidence of a problem only
   when the pairing it belongs to has not been balanced by a counter-deck on the other side.
5. **Exemptions are named, not implied.** Any card deliberately outside its band is listed in §6
   with its reason. A card outside its band and not in §6 is a defect.
6. **ONE STAT MODIFIER PER STANCE ABILITY.** An attack or defense ability may move exactly one of
   DMG / SHD / SPD / HP. Two is an ability being paid twice for one slot: Royal Guard's Twin Strike
   was +1 DMG *and* +1 SPD, which is a damage buff and an extra attack on the same line, and the
   card's real price was set as if it were one. Where a card needs both, the second one goes into
   its **printed stat** instead — Royal Guard's +1 DMG moved to base attack 3, so its ATTACK stance
   hits for exactly what it always did while DEFENSE stance gains the point it was never paid.

   A keyword's PARAMETER is not a stat modifier however it happens to be stored. REGENERATE's
   amount used to live in `damage_modifier`, which is inert on a defense ability but would be a real
   buff on an attack one; it now reads `keyword_value` first, like every other parameterised
   keyword, so the rule is expressible for a card that regenerates. Gated by
   `godot --headless tools/verify_card_canon.tscn`, which fails the build on any second modifier.

## 6. Named band exemptions

| Card | Guild | Band | Actual | Reason |
|---|---|---|---|---|
| Imperial Trebuchet | Imperial Legion | 7–9 | 5 | Siege engine, not a legionnaire: 0 printed attack, LAUNCHER-only. Its identity is "fragile artillery". **MEASURED 2026-08-18** (round 17): raising it 5→7 HP made both decks that run it *worse* (Legion Bulwark −1.4, Blades for Hire −1.2) while the Imperial deck that doesn't run it gained — a 0-attack body that survives longer holds a board slot and soaks targeting without contributing damage. Exemption kept on evidence, not on flavour. |
| Huntress | Imperial Legion | COMMON 3–4 | 2 | **Designer-specified nerf, 2026-08-30 (audit round 55).** The ranged Merc skirmisher is priced under the legion line: her value is the Sharpshooter reach + BOUNTY_HUNTER Icon damage, not the body. She was 2 HP until round 8's guild-wide chassis buff; this returns her while the rest of the commons keep the r8/r9 line. |

## 7. Season 26 — the Vampirates

Authored with the S26 pillar wave (2026-08-30). **§1's 10 HP cap now holds across S26** — Chef
Admiral Tony was the season's one violation at 11 and was brought to 10. S27 still has 5 bodies over
the cap and no bands; that remains follow-up work.

### 7a. The three-pillar rule extends unchanged

Every S26 guild is built from **three pillars**, and its shipped Icons are what each pillar is read
*from* — the pillars were derived from the roster, not imposed on it. The wave authors exactly one
COMMON + one ODD minion per pillar as the starting chassis; Redfang, Crescent and the Sirens carry
wider benches they shipped with, so `Constants.MINION_PILLARS` allows a pillar to hold more than one
pair (both readouts iterate the arrays at any length).

| Guild | Pillars | What the guild is for |
|---|---|---|
| **Redfang Armada** | Bleeder · Blitzer · Parasite | SANGUINE chip, HASTE speed, LIFESTEAL sustain. Undead throughout. |
| **Crescent Academy** | Offense · Defense · Control | The BROADCAST aura sorted by what each Professor broadcasts. Undead throughout. |
| **ScrapHaulers** | Salvager · Rustcutter · Scrapper | The gear-denial loop: Scrappers DISABLE_GEAR, Salvagers grow on the debris (OVERSHIELD_ON_GEAR_BREAK) and RECYCLE it back. |
| **Motley Flotilla** | Flamesurf · Entertainer · Musician | Fire acrobatics, DODGE evasion, HEX stage-rig control. |
| **Gilded Galleon** | Chef · Rum Runner · Baker | S25 Gourmet with a vampirate twist: DOUBLE_HEALING heals, ANTIDOTE rum, ATTACK_EQUALS_HALF_HP bread. |
| **Painted Sirens** | Tidecaller · Colorshifter · Bloodfin | Living brawlers, elemental control, and the undead sharks that drink to heal. |
| **Black Banner** | Merc · Sea Witch · Pirate | BOUNTY_HUNTER contracts, HEX curses, and every flavour of theft. |

### 7b. Provisional HP bands (S26)

Read off the shipped Icons rather than invented, and the wave's minion statlines are derived from
them by §2's 45% / 65% rule. **Provisional**: these are the shape the first S26 sweep will be judged
against, not a measured result.

| Guild | Icon HP band | COMMON HP | ODD HP | S25 analogue |
|---|---|---|---|---|
| Gilded Galleon | 6–10 | 4 | 5–6 | Gourmet — tankiest, the body IS the plan |
| Crescent Academy | 5–8 | 3 | 4 | Mages, but aura-tanky rather than frail |
| ScrapHaulers | 4–8 | 3 | 4 | Imperial — industrial shields |
| Painted Sirens | 2–9 | 2 | 3–4 | Shadow — widest band in the season |
| Black Banner | 5–9 | 2–3 | 4 | Shadow — bag of tricks |
| Redfang Armada | 4–6 | 2 | 3 | Trashfighters — speed bought with HP |
| Motley Flotilla | 3–10 | 2 | 3–4 | Bards — flexible middle |

**Named S26 exemptions** (the §5.5 rule: outside a band and not listed here is a defect):

| Card | Guild | Band | Actual | Reason |
|---|---|---|---|---|
| Tidecaller line (Callie, Jemma, Neal, Ruby) | Painted Sirens | 5–9 | 2 | Glass-speed brawlers. HASTE + RESIST on a 2 HP body is the whole design; they are priced as a fast chip line, not as Icons that hold a slot. |
| Big Daddy GHØT | Motley Flotilla | 3–7 | 10 | The headliner. The Flotilla's one genuinely big body, carrying VALOR + INSPIRE + AUTO_BRACE for the whole guild. |

### 7c. What each S26 guild pays in and gets back

| Guild | Pays in | Gets back | Never |
|---|---|---|---|
| **Redfang** | Frail bodies, no elemental defence, no healing (undead) | SANGUINE max-HP drain, HASTE, LIFESTEAL, BLOODLUST kill-scaling | Fire. The two fire cannoneers were **deleted** in the wave — burn is not what the Armada does. |
| **Crescent** | Almost no printed damage; every number is borrowed from an aura | BROADCAST broadcast + AMPLIFY/AMPLIFY_X2 amplification, permanent Tenure growth, potion-only gear as a deliberate gimmick | Weapons, shields, armour or amulets. **The Academy prints potions and nothing else** — a named exemption from the "≥1 of each gear type" rule. |
| **ScrapHaulers** | The lowest damage ceiling in the season; its keywords are worth nothing against an ungeared board | DISABLE_GEAR gear destruction, OVERSHIELD_ON_GEAR_BREAK armour off every wreck, RECYCLE/REUSE graveyard reach, POISON + SHRED attrition | Burst. The Haulers win by removing what the other deck was built around. |
| **Motley** | No extreme in any stat | DODGE stacking, AUTO_BRACE stance freedom, HEX attack-sapping, fire AoE | Being best at anything — the Bards' inheritance. |
| **Gilded** | Low speed, low reach | Highest HP band, DOUBLE_HEALING doubled healing, fire RESIST + ANTIDOTE resistance, ATTACK_EQUALS_HALF_HP HP→damage | Tempo. The Galleon wins long. |
| **Sirens** | A guild split across two living types, so its own heals skip a third of the board | RESIST_LAST_ELEMENT/COPY_ELEMENT_ON_HIT element control, the tattoo gear set, six Bloodfins each stacking a different element | Consistency. Their edge is the matchup they shift into. |
| **Black Banner** | No aura, no sustain engine | BOUNTY_HUNTER vs Icons, LOOT/PICKPOCKET/RECYCLE theft, HEX curses, PRESS GANG resurrection | Fair fights. |

### 7d. Blood is not a heal

Redfang and Crescent are **entirely undead**, and `can_heal()` is false for an undead creature — so
a "heal all friendly" Special resolves to nothing on the guild that prints it. The four vampire
sustain Specials (Crimson Tithe, Drain the Prize, Blood Tithe, Transfusion) therefore resolve
through `SpecialResolver._aoe_drain`, not `_aoe_heal`: a **drain** restores HP the way LIFESTEAL and
HEAL_ON_KILL already do, bypassing the undead restriction, because that restriction exists to stop an
undead being *healed* and taking blood is not being healed. Author any future undead-guild sustain
the same way.

## 8. Other seasons

S27 has no authored bands, and **5 S27 bodies are over §1's universal 10 HP cap** (see the audit
round log). Bringing them under 10 is not optional.

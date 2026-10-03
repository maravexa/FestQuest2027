# TD Special adaptations

[TDSpecialCatalog](../../../icons_td/scripts/sim/td_special_catalog.gd) maps the 48 S25 and eight Redfang Armada Special IDs to TD effects. Shared card definitions and [SpecialEffectCatalog](../../../icons_tcg/scripts/effects/special_effect_catalog.gd) supply authored identity, type and numeric payloads. [TD Special runtime](../../../icons_td/scripts/sim/td_special_runtime.gd) owns spatial selection, timing, base protection, corpses and support. It does not construct a TCG board or invoke the turn-based Special resolver. See [ADR 0018](../../architecture/decisions/0018-td-campaign-waves-and-specials.md) for unlocks and cooldowns; the effect adaptations retain [ADR 0016](../../architecture/decisions/0016-td-runtime-and-profile-contracts.md).

## Casting contract

Each equipped Special is **unlocked once per match**. Unlocks cost **100, 150, 200 and 250 Essence**, counting only unlocked Specials; Icon purchases have their own cost sequence. Clicking a locked portrait or pressing its **1–4** shortcut buys and arms it if affordable. Casting then costs no Essence. It requires an active wave, an in-bounds aim point, a registered supported card, a completed cooldown and an eligible local target. Invalid casts start no cooldown. Recall’s source selection also starts none; a valid destination commits it.

Broad effects use a **2.5-cell radius**, authored splash uses **1.5**, and single-target effects use **0.6**; Recall and Blood Ritual explicitly use the small radius. Former single-target effects can affect multiple eligible creeps within their TD circle. Enemy queries intersect visible bodies; tower/base queries include their body allowance. Preview and commit use the same live target query, but preview does not promise random combat outcomes.

Successful casts start a **20/25/30-second cooldown for Odd/Rare/Exotic**. Wave transitions do not reset it. The portrait’s progress donut and countdown show recharging; readiness returns when the timer expires. Buff turns convert to five simulation seconds each; stuns have explicit one-, two- or three-second durations. Periodic effects pulse at one-second intervals. Pause stops timers and game speed scales them with the simulation. Read `TDSpecialCatalog.describe()` for a particular card's current TD cooldown, radius and description; `TDEngine.get_special_info()` adds live unlock price and readiness.

## Effect families

The IDs below are the complete S25 registry. They are grouped by runtime adapter; numeric damage/buff values remain in the source catalogs.

| Adapter | Card IDs |
| --- | --- |
| Damage, stacks and hit riders | `il_special_arrow_volley`, `il_special_bombard`, `il_special_fire_bomb`, `il_special_siege_volley`, `bc_special_fire_dance`, `bc_special_pyrotechnics`, `bc_special_ring_toss`, `gg_special_kitchen_fire`, `gg_special_spice_bomb`, `mg_special_ball_lightning`, `mg_special_blizzard`, `mg_special_firestorm`, `mg_special_thunderstorm`, `sl_special_assassinate`, `sl_special_blight_spores`, `tf_special_forest_stampede`, `tf_special_rusted_chains` |
| Timed control | `bc_special_lullaby`, `bc_special_tangled_silks`, `bc_special_showstopper`, `gg_special_food_coma` |
| Tower buffs and mixed riders | `bc_special_encore`, `bc_special_war_drums`, `il_special_rally_the_banner`, `mg_special_magic_surge`, `sl_special_eclipse`, `tf_special_feral_rage`, `tf_special_horn_of_fury`, `tf_special_overgrowth` |
| Base protection | `il_special_fortify`, `il_special_shield_wall`, `mg_special_arcane_barrier`, `gg_special_liquid_courage`, `sl_special_fog_of_war`, `gg_special_iron_chef` |
| Base healing/buffer | `gg_special_royal_feast`, `gg_special_soothing_broth`, `tf_special_natures_mending` |
| Periodic local effects | `gg_special_feast_of_champions`, `tf_special_noxmist` |
| Collection and sacrifice | `il_special_conscription`, `sl_special_blood_ritual` |
| Relocation and restoration | `mg_special_recall`, `tf_special_regrowth` |
| Dispel, theft and corpses | `mg_special_mass_dispel`, `sl_special_steal`, `sl_special_grave_robbing`, `sl_special_necromancy` |

Damage uses typed resistance and the authored element. Assassinate bypasses shields. Splash falloff cards use concentric distance bands; they do not all inherit tower splash's generic half-damage rule. Forest Stampede changes affected creeps to ATTACK stance. Blizzard/Firestorm/Thunderstorm also buff enclosed towers' matching elemental damage/procs temporarily.

**Blight Spores** applies one Poison stack without immediate damage, following its card description; affected creeps grant an additional 25% kill Essence for five seconds. This is an explicit TD override of the shared profile's immediate-damage field.

Attack/speed buffs affect eligible enclosed towers. Magic Surge requires spell attackers. Eclipse applies to Shadow Legion/Undead towers and also gives eligible enclosed enemy creeps temporary shield and increased leak damage. Because towers are not attacked, HP/shield/resistance/dodge riders protect the base only when the circle encloses it. Base resistance/dodge use the strongest active percentage; leaks consume shields, then overheal, then normal HP. Unused timed protection expires; fractional resistance carry lets small leaks benefit from percentage resistance.

## Healing, economy and utilities

- **Royal Feast / Soothing Broth:** heal the enclosed base's normal HP to full / by three, capped at starting base HP. Healing does not recreate a consumed temporary buffer. The base has no elemental stacks to cleanse. **Nature's Mending** grants one overheal buffer that remains until consumed instead.
- **Feast of Champions:** three local HEAL pulses, immediately and at one-second intervals, plus a three-second halt for susceptible initially enclosed creeps. Pulses heal an enclosed base and Living creeps, harm Undead for 150% true damage, and do nothing to Mech. Targets are rechecked at each pulse.
- **Noxmist:** local Poison damage immediately and once more after one second. An initially enclosed base receives 30% leak dodge for ten seconds.
- **SP benefits:** add 25% earned kill/wave Essence per +1 SP. Bonuses stack additively and retain fractional rewards. Early-dispatch bonuses, sales, spending and flat utility payouts do not receive this multiplier. Conscription requires the base in its circle; War Drums and Overgrowth carry their collection rider with a valid buff cast.
- **Blood Ritual:** sacrifice the nearest eligible permanent tower, preserving it for Regrowth. Grant a five-second collection bonus based on its stance-adjusted HP, capped at +100%; grant no sale refund. Ordinary redeployment of that sacrificed Icon is blocked for the same wave.
- **Recall:** select a permanent tower, then an empty build cell. Relocation keeps the tower's identity, XP and paid price, without a sale refund.
- **Regrowth:** restore one sacrificed Icon at its original build cell if that cell is free and the permanent Icon cap permits it. Preserve its XP; do not create a duplicate of an already deployed Icon.
- **Mass Dispel:** remove temporary positive creep effects, preserving innate shield. A circle with no such effect is invalid.
- **Steal:** halt susceptible enclosed creeps for one second and grant two Essence per affected creep, capped at ten.
- **Grave Robbing:** consume nearby corpses once for one Essence each, ten for an Icon corpse, capped at twenty per cast. Corpses expire after thirty simulation seconds and the engine bounds retained corpse history.
- **Necromancy:** consume nearby Common Minion corpses to create up to three temporary Undead support towers on available local build cells. They expire after fifteen seconds, use a separate support cap and are not permanent loadout Icons.

The engine records distinct successful Special IDs and deduplicated kills per cast, including attributed damage-over-time and periodic kills. These metrics feed qualified [TD achievements](README.md#td-achievements). No S25 Special currently draws cards; unsupported IDs fail validation rather than appearing as successful no-op casts.

[Special verification](verification.md) enumerates the authored S25 registry and exercises representative targeting, time, economy and utility boundaries. Support and fixture coverage do not establish campaign balance for every loadout or interaction.

## Season 26: Redfang Armada

All eight Specials follow the same independent purchase ladder, 1–4 shortcuts, cooldowns and donut indicators as S25. Large circles are 2.5 cells, medium 1.5 and small 0.6; none cover the whole map. Hostile damage targets creeps, since TD towers have no personal HP.

| Special | TD effect |
| --- | --- |
| Boarding Hook | Large circle: 3 Physical damage; each surviving susceptible creep has a 50% chance of a five-second stun. |
| Blood Empress Reserve | Enclose the base: +75% earned kill/wave Essence for five seconds; additive with other collection buffs. |
| Chainball Cannon | Medium circle: nearest creep takes 6 Shred damage and two pips; other enclosed creeps take 3 damage and one pip. |
| Feeding Frenzy | Large circle: enclosed towers gain +1 damage for five seconds; existing active Lifesteal heals the base for twice its normal amount. Repeated doubling windows do not multiply together. |
| Drain the Prize | Small circle: 7 Sanguine damage; surviving connected targets become Undead and lose Undead-immune pips. Card resources remain unchanged. |
| Broadside Barrage | Large circle: 3 Physical damage to creeps. |
| Crimson Tithe | Large circle: 2 Sanguine damage to creeps; enclosed base gains one persistent overheal buffer. |
| Crimson Wrath | Large circle: 3 Sanguine damage, one guaranteed Bleed pip and a 50% chance of a second, subject to the shared immunity rules. |

[Season verification](../../../tools/verify_td_seasons.gd) checks all eight real cast payloads, remote-creep exclusion, cooldown entry, collection expiry, and Lifesteal duration. Campaign balance across all loadouts still requires separate gameplay evidence.

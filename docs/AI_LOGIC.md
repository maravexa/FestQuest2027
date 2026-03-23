# AI Logic — Architecture Reference

## AI Personality System (Existing)

5 personalities controlling tempo and risk tolerance:
- ALL_IN: dump creatures fast, attack aggressively, ignore defense
- DEFENSIVE: fill front row, prioritize shields, trade efficiently
- CONTROL: hold resources, target key threats, stack elements
- ATTRITION: slow grind, healing, outlast opponent
- COUNTERSTEAL: reactive, LOOT-focused, exploit enemy weaknesses

## Deck Analysis (AIDeckAnalyzer)

Run once at match start. Scans full deck to produce a profile:
- element_vector: {ElementType: float} — distribution of attack elements
- primary_element / secondary_element
- keywords: {StringName: int} — count per keyword
- synergy_groups: Array[String] — detected combos
- aggro_score / control_score / sustain_score / combo_score (0.0-1.0)
- detected_flavor: descriptive name for debug

## Synergy Detection

| Synergy | Trigger | AI Behavior |
|---------|---------|-------------|
| momentum_chains | MOMENTUM + avg_damage ≥ 3 | Target weakest front-row for overkill |
| formation_wall | FORMATION + minion_count ≥ 6 | Fill front row, defense stance |
| aura_army | VALOR/INSPIRATION + minion_count ≥ 5 | Spawn aura Icon first |
| growing_tank | TRANSMUTATION_WARD + FORAGE/REGENERATE | Protect ward creature |
| vampire_sustain | LIFESTEAL | Target killable enemies for heal |
| icon_sniper | DIRECT + STEALTH_100 | Bypass front row, snipe Icons |
| pirate_loot | LOOT | Target geared enemies |
| stance_dance | ACROBAT/GRACEFUL_TRANSITIONS | Always attack stance (auto-flip) |
| freeze_lock | Frost > 30% + ELEMENTAL_PARRY | Stack frost, deny turns |
| stun_chain | Storm > 40% | Stack storm, shock/stun |
| poison_immune | Poison > 30% + ROTBORN | Flood poison |
| master_healer | CHEF_MASTERY + HEAL > 20% | Double healing output |
| companion_pair | COMPANION | Spawn partner Icon early |
| body_double_anchor | BODY_DOUBLE | Spawn cheap minions as shields |

## Decision Scoring

All AI decisions use scoring functions that combine personality weights + deck profile:

- _score_spawn_priority(): synergy groups influence spawn order
- _score_attack_target(): element stacking, keyword interactions
- _choose_stance(): synergy-aware (acrobats always attack, formation creatures defend)
- _score_gear_target(): protect key synergy pieces

## 18 Guild Flavors

### Imperial: Siege (momentum), Formation (stat wall), Hunters (anti-undead)
### Mages: Flame (fire stacks), Storm (stun), Frost (freeze)
### Trashfighters: Poison (true damage), Heal (growth), Speed (multi-attack)
### Bards: Fire Dance (acrobat), Hex (debuff damage), Skewer (debuff shields)
### Gourmet: Fire Chef (resist + heal), Frost Chef (parry + heal), Sustain (pure heal)
### Shadow: Assassin (direct + stealth), Pirate (loot), Undead (lifesteal + sanguine)

## ALL_KEYWORDS Master List

DIRECT, RANGED, MOMENTUM, BURN_ON_HIT, DODGE_50, REFLECT_MELEE, PARRY, ELEMENTAL_PARRY, TAUNT, FURY, ACROBAT, GRACEFUL_TRANSITIONS, RALLY, LOOT, BODY_DOUBLE, COMPANION, INSPIRATION, INSPIRE, VALOR, FORMATION, BOUNTY_HUNTER, UNDEAD_BANE, LIFESTEAL, TRANSMUTATION_WARD, CHEF_MASTERY, REGENERATE, FORAGE, HIGH_HEAT, STEALTH_100, ROTBORN, BONE_COLLECTOR, BONEY, POISON_BLADES, LAUNCHER

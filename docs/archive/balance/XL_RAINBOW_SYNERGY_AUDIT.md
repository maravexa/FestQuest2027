# S25 Cross-Guild Synergy Audit (for RAINBOW XL decks)

Audited 2026-08-22 against engine code, not card text. Every claim below carries file evidence.

## The enabler: what is NOT faction-gated

- **Auras**: every broadcast (VALOR, COMMAND, INSPIRE/INSPIRATION, RALLY, TENURE, MAGNUM_OPUS)
  and every self-referential aura (FORMATION, FERAL_GUARDIAN, COMPANION, PACK_LEADER,
  ENERGY_SIPHON) iterates `board_state.get_all_creatures(is_player)` — side-scoped, never
  guild-scoped (`icons_tcg/scripts/effects/aura_calculator.gd:96-135, 175-264`).
- **Gear**: `can_equip_gear()` checks only null-ness; `equip_gear()` dispatches on subclass slot
  (`icons_tcg/scripts/tcg_card_instance.gd:1953-1985`). Any guild's gear fits any body.
- **Specials**: exactly ONE faction-gated special in S25 — `sl_special_eclipse`
  (`special_resolver.gd:446-460`, Shadow-or-Undead, both sides). Everything else (ALL_ALLIES
  buffs, heals, AoE) is side-scoped.

## Exploits found (one rainbow deck each)

1. **Imperial Stampede** (`aura_stampede`) — aura stacking × swarm speed. VALOR×2 + COMMAND +
   INSPIRE×3-4 side-wide over 30 Trashfighter HASTE/BODYWEIGHT/HERDSTRIKE bodies. Flat aura DMG
   multiplies through combat sub-turns (speed): +3 DMG × 3-4 swings/body.
2. **The Mead Engine** (`mead_engine`) — free-potion max-HP inflation. Hearty Mead is a COMMON
   potion (0 spawn points, `SPAWN_COST_GEAR_COMMON=0`) carrying MAX_HEAL (overheal → max-HP
   growth). Feeds BODYWEIGHT (attack = current HP) and VITALITY (+1 DMG/HP) bodies; Overgrowth is
   a PERMANENT +3 max HP to ALL allies (`special_resolver.gd` `turns: 0`); CHEF_MASTERY doubles heals.
3. **Phantom Court** (`phantom_court`) — additive DODGE to the 80% cap
   (`tcg_card_instance.gd:1118-1124`): Ring of Shadows 30% + Shadow Cloak 20% + Fog of War +25%
   ALL allies + printed dodge on out-of-guild bodies (Bards firedancers, Mages alchemists).
4. **Venom Cavalry** (`venom_cavalry`) — Poison Knives (stack per hit, ranged) on the speed
   guild's multi-swing chassis + team-wide speed buffs (Encore/Horn of Fury/Feral Rage are
   ALL_ALLIES) + DIRECT back-row reach. Poison is true damage.
5. **Permafrost Lockdown** (`permafrost_lock`) — STUN additive to 100%
   (`tcg_card_instance.gd:1138-1142`), stun+freeze both tax `combat_turns_remaining`: free
   Murkwater Wine (+50% stun) + Light Whip/Poi on Mages frost bodies (-1 speed per frost stack)
   + MESMERIZE. Whole-board combat-turn denial.
6. **Infinite Encore** (`infinite_encore`) — RECYCLE/REUSE spend a combat action to return gear
   (RECYCLE) or gear+specials (REUSE) from the graveyard to hand
   (`tcg_match_manager.gd:1088-1101`, `card_battle_controller.gd:2628-2631`) — looping 1-copy
   RARE/EXOTIC nukes (Bombard 8, Assassinate 6 true, Ball Lightning, Pyrotechnics) past their
   copy limits.

## Dead-ends ruled out

- **DESPAWN stacking to zero enemy spawn points**: only ONE S25 carrier
  (`sl_mushroom_spirit_taylor`, a 1-copy Icon) — the per-carrier penalty cannot stack. Dead.
- **Cross-guild undead Eclipse army**: S25 has exactly 3 UNDEAD cards (`living_type = 1`), all
  Shadow Legion (minor vampire, both skeletons). Eclipse is effectively mono-guild in S25. Dead
  (revisit in S26 where undead are plentiful).
- **MAGIC_CIRCLE cross-guild**: counts only allies whose subclass ends in "mage"
  (`aura_calculator.gd:598-601`); no other guild prints mage subclasses. Faction-locked in practice.
- **ENERGY_SIPHON**: single carrier (Arch Mage Mara) and counts casters on BOTH sides — a
  rainbow deck cannot concentrate it beyond what Mages already do.
- **RALLY / PACK_LEADER**: no S25 carriers print them.
- **TENURE/RESEARCH amplification**: S26 Crescent Academy machinery; no S25 carriers.

## SpecialResolver — central handler for special card effects.
## Dispatches by card ID for explicit, per-card effect resolution.
## Returns result dictionaries — the caller (match manager) handles death and signals.
class_name SpecialResolver
extends RefCounted


## Preview-only numeric profiles for special cards. Each entry mirrors the damage / heal value
## baked into the matching arm of resolve_special()'s per-card dispatch, so get_special_preview()
## can show hover damage/heal numbers without re-running (and mutating through) the resolver.
##
## ⚠ THIS IS A PREVIEW MIRROR. The authoritative values still live in resolve_special()'s dispatch;
## keep each entry in sync with its arm. docs/ICONS_AND_MINIONS.md ("Special Number Migration")
## tracks folding these into a single data-driven source. Damage / heal / buff specials carry an
## entry; stun / dispel / recall / resurrect / dynamic (blood_ritual) specials have no previewable
## number and are intentionally absent (the UI simply shows no number on them).
##
## Fields (all optional): damage:int, element:ElementType, true_damage:bool (bypasses resistances),
## heal:int (fixed amount), heal_to_full:bool. SPLASH adjacency damage is derived as floor(damage/2)
## at preview time, matching creature SPLASH and ball_lightning's banded core; a card whose splash does
## NOT decay states the adjacency number outright as `splash_damage:int` (Ring Toss, 2 everywhere),
## which overrides that derivation. Keep `splash_damage` in step with the card's `splash_decay`.
##
## `stacks:int` (+ optional `stack_element:ElementType`, defaulting to `element`) mirrors the element
## pips a special applies per target, so a card whose whole payload is stacks — Blight Spores, which
## deals no damage at all — still previews a number instead of reading as "affects nothing". Damaging
## specials that ALSO stack may carry it; the pip count then rides alongside their damage entry.
##
## `splash_full_radius:int` widens the FULL-damage core of a SPLASH card. The default (absent, i.e.
## 0) is the classic shape: only the aimed creature takes full damage and every neighbour is halved.
## Siege Volley states 1, meaning the aimed creature and both its neighbours take the full hit and
## only the ring beyond them is halved. Keep it ≤ the card's own `splash_radius`.
##
## Buff specials carry `buffs`: an Array of { stat:String, amount:int, is_percent:bool (optional) }
## mirroring the apply_buff() calls in the matching arm — the UI colours each token by stat (attack
## red, defense blue, hp green, speed purple, anything else white) and shows them as side-by-side
## "+N" tokens. `minions_only:true` (Conscription) restricts the buff preview to MINION targets;
## `shadow_or_undead_only:true` (Eclipse) restricts it to Shadow Legion or Undead bodies. Each flag
## mirrors the `continue` guard in its resolver arm, so the preview never promises a buff the commit
## path will skip.
##
## `both_sides:true` (Eclipse) widens an ALL_ALLIES card's preview to the OPPONENT's board as well,
## because its resolver arm iterates `friendly + enemies`. Without it the tracers would show only
## half of what the cast does and hide the card's whole drawback.
const SPECIAL_PREVIEW: Dictionary = {
	# ── AoE damage ──
	&"il_special_arrow_volley": {"damage": 3, "element": Constants.ElementType.PHYSICAL},
	&"bc_special_fire_dance": {"damage": 3, "element": Constants.ElementType.FIRE},
	# Pyrotechnics is the third instance of the banded-splash shape (Siege Volley, Ball Lightning),
	# so it carries the same mirror. It was a 4-damage ALL_ENEMIES sweep with 3 burn until round 23.
	&"bc_special_pyrotechnics": {"damage": 5, "element": Constants.ElementType.FIRE, "splash_full_radius": 1},
	# Blight Spores (was Poison Cloud) is a three-part card: 1 POISON damage, one poison pip, and
	# the spawn-point tax. `stacks` alongside `damage` is what makes the pip half previewable — the
	# mirror carries both numbers so the AI values the cast for its board effect as well as its
	# chip, and the tracers show the pip rather than only the point of damage.
	&"sl_special_blight_spores": {"damage": 1, "stacks": 1, "stack_element": Constants.ElementType.POISON},
	# Forest Stampede scales with the caster's own board, so its number is not a constant. It is
	# deliberately absent from this table — a fixed mirror would advertise the wrong damage on every
	# board but one, and AIPlayScorer values it structurally instead (see _unpreviewable_board_value).
	&"tf_special_noxmist": {"damage": 1, "element": Constants.ElementType.POISON},
	&"gg_special_kitchen_fire": {"damage": 4, "element": Constants.ElementType.FIRE},
	&"gg_special_spice_bomb": {"damage": 2, "element": Constants.ElementType.FIRE},
	# Banded splash: 5 damage to a 3-wide core (the aimed creature + both neighbours), half that to
	# the ring beyond it — a five-creature footprint in one row. See _banded_splash.
	&"il_special_siege_volley": {"damage": 5, "element": Constants.ElementType.FIRE, "splash_full_radius": 1},
	# The elemental sweep trio: flat damage + 2 stacks, no bonus roll, identical bar the element.
	&"mg_special_blizzard": {"damage": 2, "element": Constants.ElementType.FROST, "stacks": 2},
	&"mg_special_firestorm": {"damage": 2, "element": Constants.ElementType.FIRE, "stacks": 2},
	&"mg_special_thunderstorm": {"damage": 2, "element": Constants.ElementType.STORM, "stacks": 2},
	# ── Single-target damage ──
	&"il_special_bombard": {"damage": 8, "element": Constants.ElementType.PHYSICAL},
	&"il_special_fire_bomb": {"damage": 3, "element": Constants.ElementType.FIRE},
	# ── Single-target TRUE damage (ignores shields/resistances) ──
	&"sl_special_assassinate": {"damage": 6, "element": Constants.ElementType.PHYSICAL, "true_damage": true},
	# Ball Lightning is Siege Volley in storm — same banded core, so the same mirror shape.
	&"mg_special_ball_lightning": {"damage": 5, "element": Constants.ElementType.STORM, "splash_full_radius": 1},
	# ── Flat splash (SPLASH_ENEMY, no decay): 2 to the target and to each neighbour. `splash_damage`
	#    suppresses the usual halving. Ring Toss also stuns the primary for 1 turn; the mirror carries
	#    the numbers only, like every other entry whose secondary effect does not change them.
	&"bc_special_ring_toss": {"damage": 3, "splash_damage": 3, "element": Constants.ElementType.PHYSICAL},
	# ── Fixed AoE heals (ALL_ALLIES) ──
	&"tf_special_natures_mending": {"heal_to_full": true},
	&"gg_special_soothing_broth": {"heal": 2},
	&"gg_special_royal_feast": {"heal": 4},
	# ── Buffs (ALL_ALLIES) — `buffs` mirrors the apply_buff() calls in resolve_special() ──
	#
	# `turns` mirrors those calls' DURATION argument, and exists so the card can print how long its
	# buff lasts. Card-level rather than per-buff because no shipped special applies two buffs with
	# different lifetimes — if one ever does, move the key onto the individual buff entries.
	# `turns: 0` means PERMANENT (Overgrowth writes max_hp directly and is never ticked down).
	# Read it through buff_duration(); do not index the key inline.
	&"il_special_fortify": {"buffs": [{"stat": "resist", "amount": 50, "is_percent": true}], "turns": 3},
	&"il_special_conscription": {"buffs": [{"stat": "attack", "amount": 2}], "minions_only": true, "turns": 2},
	&"il_special_rally_the_banner": {"buffs": [{"stat": "attack", "amount": 2}, {"stat": "defense", "amount": 2}], "turns": 2},
	&"il_special_shield_wall": {"buffs": [{"stat": "defense", "amount": 3}], "turns": 2},
	&"mg_special_arcane_barrier": {"buffs": [{"stat": "resist", "amount": 50, "is_percent": true}], "turns": 2},
	&"mg_special_magic_surge": {"buffs": [{"stat": "attack", "amount": 3}], "turns": 2},
	&"bc_special_encore": {"buffs": [{"stat": "speed", "amount": 1}], "turns": 1},
	&"bc_special_war_drums": {"buffs": [{"stat": "attack", "amount": 1}, {"stat": "defense", "amount": 1}, {"stat": "hp", "amount": 1}], "turns": 2},
	&"sl_special_fog_of_war": {"buffs": [{"stat": "dodge", "amount": 25, "is_percent": true}], "turns": 2},
	&"sl_special_eclipse": {"buffs": [{"stat": "attack", "amount": 2}, {"stat": "defense", "amount": 2}], "shadow_or_undead_only": true, "both_sides": true, "turns": 1},
	&"tf_special_feral_rage": {"buffs": [{"stat": "speed", "amount": 2}], "turns": 1},
	&"tf_special_horn_of_fury": {"buffs": [{"stat": "speed", "amount": 1}], "turns": 2},
	&"tf_special_overgrowth": {"buffs": [{"stat": "hp", "amount": 3}], "turns": 0},
	&"gg_special_liquid_courage": {"buffs": [{"stat": "attack", "amount": 2}], "turns": 2},
	&"gg_special_iron_chef": {"buffs": [{"stat": "attack", "amount": 1}, {"stat": "defense", "amount": 2}], "turns": 3},
	# Feast of Champions was omitted here while its .tres special_target_type still defaulted to
	# ALL_ENEMIES (the resolver heals the FRIENDLY side), because a preview number attached to the
	# wrong side is worse than none. The card now declares ALL_ALLIES, so the mirror entry is live.
	&"gg_special_feast_of_champions": {"heal_to_full": true, "turns": 1},
	# NOTE: Season 26 had 46 entries here. Its Minion/Gear/Special cards were removed pending
	# reauthoring, so the mirrors were dropped with them (they would otherwise fail
	# validate_preview_coverage every debug run). The resolve_special() arms for those cards are
	# deliberately KEPT below — re-adding a card under the same id restores its behaviour, and
	# only its hover number needs re-mirroring here.
}

## How many turns this special's buff lasts, from the SPECIAL_PREVIEW mirror.
##
## Returns -1 when the card grants no timed buff at all (a damage or heal special, or one that is not
## mirrored), and 0 when the effect is PERMANENT. Callers should treat those two differently: -1 means
## "say nothing about duration", 0 means "say permanent".
static func buff_duration(card_def: CardDefinition) -> int:
	if card_def == null:
		return -1
	var profile: Dictionary = SPECIAL_PREVIEW.get(card_def.id, {})
	if not profile.has("turns"):
		return -1
	return int(profile["turns"])

## One-shot guard so the debug-build coverage check below runs once per session, not per special cast.
static var _preview_coverage_checked: bool = false

## Dev-only drift guard for the hand-maintained SPECIAL_PREVIEW mirror. The authoritative special
## numbers still live in resolve_special()'s per-card dispatch, so the mirror can rot when a special is
## renamed, removed, or mistyped. This verifies every mirror key still names a real SPECIAL-class card
## and returns the problems (also push_warning'd at first cast in debug builds). It canNOT detect the
## reverse — a damaging special with no mirror entry — because that needs the resolver's arm list, which
## is code not data; the full unification (docs: "Special Number Migration", Phase C/D) therefore stays
## gated on a Godot run, as the team documented.
static func validate_preview_coverage() -> PackedStringArray:
	var problems: PackedStringArray = []
	for key: StringName in SPECIAL_PREVIEW:
		var def: CardDefinition = CardDatabase.get_card(key)
		if def == null:
			problems.append("SPECIAL_PREVIEW key '%s' names no known card (renamed/removed?)" % key)
		elif def.card_class != Constants.CardClass.SPECIAL:
			problems.append("SPECIAL_PREVIEW key '%s' is not a SPECIAL card (class=%d)" % [key, def.card_class])
	return problems


## Resolve a special card's effect.
## Returns a Dictionary with: targets_hit, total_damage, total_healed, special_effect, splash_pattern
static func resolve_special(
	card: TCGCardInstance,
	target: TCGCardInstance,
	board_state: TCGBoardState,
	is_player: bool
) -> Dictionary:
	var card_def := card.definition
	# Dev-only, once per session: flag any SPECIAL_PREVIEW mirror entry that has drifted from the cards.
	if OS.is_debug_build() and not _preview_coverage_checked:
		_preview_coverage_checked = true
		for problem: String in validate_preview_coverage():
			push_warning("SpecialResolver preview drift: " + problem)
	# UNTARGETABLE / BURROW (and STEALTH, BODY_DOUBLE, sleeping Icons, PORTAL) protect a creature
	# from being aimed at — that includes AoE specials and auto-targeted picks, not just single
	# targets. Filter both sides to targetable creatures so no whole-side effect (damage, buff,
	# heal, dispel, stun, auto-pick) ever reaches a creature the player couldn't aim at directly.
	var friendly: Array[TCGCardInstance] = _targetable_only(board_state.get_all_creatures(is_player))
	var enemies: Array[TCGCardInstance] = _targetable_only(board_state.get_all_creatures(not is_player))

	var results: Dictionary = {
		"targets_hit": [] as Array[Dictionary],
		"total_damage": 0,
		"total_healed": 0,
		"special_effect": "",
		"splash_pattern": [] as Array[Dictionary],
	}

	match card_def.id:

		# ── Imperial Legion ────────────────────────────────────────────────
		&"il_special_arrow_volley":
			_aoe_damage(enemies, Constants.ElementType.PHYSICAL, 3, 0, results)

		&"il_special_bombard":
			if target:
				_single_damage(target, Constants.ElementType.PHYSICAL, 8, 0, results)

		&"il_special_fire_bomb":
			if target:
				_single_damage(target, Constants.ElementType.FIRE, 3, 3, results)

		&"il_special_siege_volley":
			# A bombardment, not a volley — see _banded_splash for the shape. Fire.
			if target:
				_banded_splash(target, board_state, is_player, Constants.ElementType.FIRE, 5, results)
			results["special_effect"] = "siege_volley"

		&"il_special_fortify":
			# All friendly 50% damage resistance for 3 turns.
			#
			# Was +3 SHD for 1 turn, then +3 SHD for 2 turns, and neither version moved either
			# Imperial deck that runs it by more than the field drift: a shield buffer is spent by
			# the first hit that lands, so in a 21–24 turn format it is one absorbed swing. A
			# multiplier is spent by nothing and scales with the size of what is coming, which is
			# what a "fortify" should read as. See docs/S25_EXOTIC_BALANCE_AUDIT.md §12, R5-5.
			# Promoted ODD -> RARE with the 4/3/1 special standard, and the duration went 2 -> 3
			# turns to carry the rarity.
			for creature: TCGCardInstance in friendly:
				creature.apply_damage_resist_buff(0.5, 3, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"il_special_conscription":
			# All friendly MINIONS +2 ATK for 2 turns
			for creature: TCGCardInstance in friendly:
				if creature.definition.card_class == Constants.CardClass.MINION:
					creature.apply_buff("attack", 2, 2, card_def.card_name, EffectSource.SPECIAL)
					results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"il_special_rally_the_banner":
			# All friendly +2 DMG +2 SHD for 2 turns (raised from 1 turn in round 5 of the S25
			# Exotic balance pass, matching Fortify and Conscription — Imperial's buff specials all
			# hold for a full round now).
			for creature: TCGCardInstance in friendly:
				creature.apply_buff("attack", 2, 2, card_def.card_name, EffectSource.SPECIAL)
				creature.apply_buff("defense", 2, 2, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"il_special_shield_wall":
			# All friendly +3 SHD (defense) for 2 turns. Was +2 until round 26 — Shield Wall is
			# exclusive to Legion Bulwark at 3 copies, the deck's one high-concentration lever.
			for creature: TCGCardInstance in friendly:
				creature.apply_buff("defense", 3, 2, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		# ── Mages Guild ────────────────────────────────────────────────────
		&"mg_special_blizzard":
			# The elemental sweep trio are pure and identical bar their element: flat damage plus two
			# stacks, no bonus roll. Each used to end on a 50% roll for a third pip (a stun, on
			# Thunderstorm) — removed so the three read and price as one card in three colours.
			_aoe_damage(enemies, Constants.ElementType.FROST, 2, 2, results)

		&"mg_special_ball_lightning":
			# Siege Volley in storm: the SAME _banded_splash — same damage, same guaranteed core
			# proc, same radius — differing only in element. It used to be a narrower chain (4 to
			# the primary, 2 to each neighbour, radius 1); the guild's big single-target-plus-splash
			# scroll is now one shape shared by two guilds rather than two near-misses.
			if target:
				_banded_splash(target, board_state, is_player, Constants.ElementType.STORM, 5, results)
			results["special_effect"] = "siege_volley"

		&"mg_special_firestorm":
			# See the Blizzard arm: the trio carry no bonus roll.
			_aoe_damage(enemies, Constants.ElementType.FIRE, 2, 2, results)

		&"mg_special_thunderstorm":
			# See the Blizzard arm. This arm is where the trio lost the most: its roll was a STUN.
			_aoe_damage(enemies, Constants.ElementType.STORM, 2, 2, results)

		&"mg_special_arcane_barrier":
			# All friendly gain 50% resistance to all damage types for 2 turns
			for creature: TCGCardInstance in friendly:
				creature.apply_damage_resist_buff(0.5, 2, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"mg_special_magic_surge":
			# All friendly SPELL attackers +3 DMG for 2 turns.
			#
			# "Spell damage only" is applied by filtering the RECIPIENTS rather than gating the buff
			# at damage time: apply_buff() bakes its amount straight into current_attack and reverses
			# it on expiry, so a live attack-type gate would need its own recomputed term, the way the
			# Magic Potion bonus does in TCGCardInstance.get_effective_attack.
			#
			# The filter reads the ATTACK-stance ability rather than the ACTIVE one on purpose:
			# "is this a spell attacker" must not depend on which stance the body happens to be
			# holding when the scroll is played.
			for creature: TCGCardInstance in friendly:
				var atk_ability: CardAbility = creature.definition.attack_ability if creature.definition != null else null
				if atk_ability == null or atk_ability.attack_type != Constants.AttackType.SPELL:
					continue
				creature.apply_buff("attack", 3, 2, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"mg_special_recall":
			# Return friendly creature to hand and reset transient state
			if target:
				_recall_creature(target, board_state, results)

		&"mg_special_mass_reset":
			# MASS RESET — a whole side RESPAWNED. Not a mass dispel: every creature on the chosen
			# board ends up exactly as if it had been recalled and immediately replayed —
			#
			#   • all five gear slots go back to their OWNER'S HAND (graveyard only on overflow),
			#     where a DISPEL would have destroyed them;
			#   • every transient effect goes, element stacks included — a respawned body is a new
			#     body, so unlike a plain DISPEL nothing carries over;
			#   • stats return to printed and over-stats vanish, but HP and SHIELD are RESTORED
			#     rather than clamped down. That is the half that makes this a recovery play;
			#   • summoning sickness is reimposed. A reset board cannot act on the turn it reforms,
			#     and that is the whole price of the card.
			#
			# The CLICKED creature names the side, as before. On your own board it is a mass
			# recovery — heal, cleanse, and your gear back in hand to replay — bought with a turn of
			# tempo. On theirs it strips the buffs, over-stats and gear off an assembled board and
			# puts it to sleep, but hands their gear back to them and HEALS them on the way out.
			#
			# Costs no EXTRA spawn points: it is a SPECIAL, and its cost was paid to play the card.
			var reset_side: Array[TCGCardInstance] = friendly if (target != null and friendly.has(target)) else enemies
			var reset_returned: Array[String] = []
			var reset_discarded: Array[String] = []
			for victim: TCGCardInstance in reset_side:
				var moved: Dictionary = board_state.reset_creature(victim)
				reset_returned.append_array(moved["returned"])
				reset_discarded.append_array(moved["discarded"])
				results["targets_hit"].append({"creature": victim})
			results["reset_gear_names"] = reset_returned
			results["discarded_gear_names"] = reset_discarded
			results["dispelled_own_side"] = target != null and friendly.has(target)
			results["special_effect"] = "mass_reset"

		# ── Bards College ──────────────────────────────────────────────────
		&"bc_special_fire_dance":
			_aoe_damage(enemies, Constants.ElementType.FIRE, 3, 1, results)

		&"bc_special_pyrotechnics":
			# The Bards' big fire scroll, rebuilt on the shared _banded_splash shape it now makes a
			# trio with (Siege Volley in fire, Ball Lightning in storm). Was an ALL_ENEMIES sweep for
			# 4 + 3 burn; it is now aimed, hitting a 3-wide core at full and the ring beyond at half.
			if target:
				_banded_splash(target, board_state, is_player, Constants.ElementType.FIRE, 5, results)
			results["special_effect"] = "siege_volley"

		&"bc_special_encore":
			# All friendly +1 combat turn for 1 turn (speed feeds into combat_turns_remaining)
			for creature: TCGCardInstance in friendly:
				creature.apply_buff("speed", 1, 1, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"bc_special_war_drums":
			# All friendly +1 ATK +1 DEF +1 max HP for 2 turns (raised from 1 in round 6)
			for creature: TCGCardInstance in friendly:
				creature.apply_buff("attack", 1, 2, card_def.card_name, EffectSource.SPECIAL)
				creature.apply_buff("defense", 1, 2, card_def.card_name, EffectSource.SPECIAL)
				creature.apply_buff("hp", 1, 2, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"bc_special_showstopper":
			# Stun ALL enemy creatures for 1 turn
			for enemy: TCGCardInstance in enemies:
				if enemy.is_alive():
					enemy.apply_stun(card_def.card_name, EffectSource.SPECIAL, 1)
					results["targets_hit"].append({"creature": enemy})
			results["special_effect"] = "stun"

		&"bc_special_lullaby":
			# Sleep 1 enemy for 3 turns
			if target:
				target.apply_stun(card_def.card_name, EffectSource.SPECIAL, 3)
				results["targets_hit"].append({"creature": target})
			results["special_effect"] = "lullaby"

		&"bc_special_tangled_silks":
			# Stun 1 enemy for 2 turns. Raised from 1 turn when the card moved COMMON → ODD: as a
			# Common it was a one-turn tempo tap available five to a deck, which is the same effect
			# Ring Toss now carries as a rider. At ODD (3 copies) it is the guild's dedicated
			# single-target lock, and the two no longer overlap — see Ring Toss below.
			if target:
				target.apply_stun(card_def.card_name, EffectSource.SPECIAL, 2)
				results["targets_hit"].append({"creature": target})
			results["special_effect"] = "stun"

		&"bc_special_ring_toss":
			# 3 PHYSICAL damage to the target AND both its row neighbours, then stun the TARGET
			# alone for 1 turn. (Was 2 until round 24 — see the audit: Magical Music is the only
			# deck that runs this card, so it is the guild's one deck-local lever.)
			#
			# The split with Tangled Silks: Silks is the long single-target lock (2 turns, no
			# damage), Ring Toss is the damage card with a one-turn tap on whoever it was aimed at.
			# The stun deliberately does NOT spread to the neighbours — a 3-wide stun plus 3-wide
			# damage would strictly dominate Silks at the same rarity.
			#
			# Unlike the banded scrolls (full damage only out to the core) the neighbours
			# take the FULL 3, because the ring lands on a cluster rather than arcing off a primary.
			# The card carries splash_decay = 0 to say the same thing to the AI's splash scorer, and
			# SPECIAL_PREVIEW carries an explicit `splash_damage` so the hover numbers do not apply
			# the usual halving.
			#
			# Adjacents go into splash_pattern (not targets_hit) so the UI draws them as splash
			# lines FROM the primary, exactly as Ball Lightning and creature SPLASH do.
			if target:
				_single_damage(target, Constants.ElementType.PHYSICAL, 3, 0, results)
				target.apply_stun(card_def.card_name, EffectSource.SPECIAL, 1)
				for adj: TCGCardInstance in _get_adjacent_in_row(target, board_state, not is_player):
					if not adj.is_alive() or not adj.can_be_targeted():
						continue
					var adj_dr: Dictionary = _apply_resisted_damage(adj, Constants.ElementType.PHYSICAL, 3)
					results["splash_pattern"].append({
						"primary_target": target,
						"splash_target": adj,
						"damage": adj_dr["damage"],
						"result": adj_dr["result"],
					})
					results["total_damage"] += adj_dr["damage"]
			results["special_effect"] = "stun"

		# ── Shadow Legion ──────────────────────────────────────────────────
		&"sl_special_blight_spores":
			# A tempo card that now also chips: it does THREE things — 1 POISON damage, 1 poison
			# pip, and the spawn-point tax. The instant point of damage was added because the card
			# read as "affects nothing" on the board the turn it landed; the pip ticks once for
			# POISON_TICK_DAMAGE and is then decayed away, so the poison still lasts exactly one
			# round. The SP tax is the same "opponent refreshes 1 fewer spawn point" effect
			# Mushroom Spirit Taylor's Spore Blight ability broadcasts via DESPAWN, fired once
			# instead of held as an aura. UNDEAD are poison-immune and ROTBORN transmutes it, so
			# _aoe_damage's immunity guard denies them BOTH the damage and the pip — the SP tax
			# lands regardless, since it is a player-level effect.
			_aoe_damage(enemies, Constants.ElementType.POISON, 1, 1, results)
			results["enemy_sp_penalty"] = Constants.DESPAWN_SP_PENALTY
			results["special_effect"] = "blight_spores"

		&"sl_special_fog_of_war":
			# All friendly 25% dodge for 2 turns. Deliberately weaker per-turn than the other
			# dodge specials (Drift Away / Smoke and Mirrors, both still 70% for 1 turn) — the fog
			# hangs around instead of blanking a single swing.
			#
			# Round 2 of the S25 Exotic balance pass raised this to 35% alongside the guild's
			# printed DODGE (30% → 40%) and it bought nothing: Shadow Legion's dodges more than
			# doubled while the damage it took was unchanged. Round 3 reverted both — evasion is a
			# spent lever for this guild (docs/S25_EXOTIC_BALANCE_AUDIT.md §2).
			for creature: TCGCardInstance in friendly:
				creature.apply_dodge_buff(0.25, 2, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"sl_special_eclipse":
			# EVERY SHADOW LEGION *or* UNDEAD creature ON THE FIELD gains +2 DMG and +2 DEF for 1
			# turn — the caster's and the opponent's alike.
			#
			# It is gated on faction/type rather than on side, and deliberately not on ownership: an
			# eclipse falls on the whole board, so it empowers the night's own wherever they stand. A
			# Shadow Legion body qualifies whatever its living type and any Undead qualifies whatever
			# guild it came from, while a living out-of-guild mercenary gets nothing on either side.
			#
			# That makes it the guild's one buff with a real cost attached: cast into a Shadow Legion
			# mirror or against a deck running Undead and it hands the opponent the same +2/+2, so it
			# is a card the player has to read the board for rather than a free team pump.
			for creature: TCGCardInstance in friendly + enemies:
				if creature.definition.faction != Constants.GuildFaction.SHADOW_LEGION \
						and not creature.is_undead():
					continue
				creature.apply_buff("attack", 2, 1, card_def.card_name, EffectSource.SPECIAL)
				creature.apply_buff("defense", 2, 1, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"sl_special_assassinate":
			# Deal 6 true damage to target creature (ignores shields, hits HP directly)
			if target and target.is_alive():
				var dmg_result: Dictionary = target.take_true_damage(6)
				results["targets_hit"].append({"creature": target, "damage": 6, "result": dmg_result})
				results["total_damage"] = 6
			results["special_effect"] = "assassinate"

		&"sl_special_steal":
			# Steal gear: 1st always, 2nd 50%, 3rd 10% (random order)
			if target:
				_steal_gear(target, is_player, board_state, results)

		&"sl_special_blood_ritual":
			# Sacrifice friendly creature (target) → deal its current HP as true damage to one enemy.
			if target and target.is_alive():
				var sacrifice_hp: int = target.current_hp
				target.current_hp = 0
				results["targets_hit"].append({
					"creature": target,
					"result": {
						"killed": true, "hp_lost": sacrifice_hp, "shield_absorbed": 0,
						"overkill": 0, "total_damage": sacrifice_hp,
					},
				})
				# Auto-target the highest-value enemy for the true damage
				var strongest: TCGCardInstance = null
				var best_val: int = -1
				for enemy: TCGCardInstance in enemies:
					if enemy.is_alive():
						var val: int = enemy.get_effective_attack() + enemy.current_hp
						if val > best_val:
							best_val = val
							strongest = enemy
				if strongest:
					var td: Dictionary = strongest.take_true_damage(sacrifice_hp)
					results["targets_hit"].append({
						"creature": strongest, "damage": sacrifice_hp, "result": td,
					})
					results["total_damage"] = sacrifice_hp
			results["special_effect"] = "blood_ritual"

		&"sl_special_necromancy":
			# Raise most-valuable creature from enemy graveyard as UNDEAD on caster's side
			resurrect_from_graveyard(not is_player, is_player, true, board_state, results)

		&"sl_special_grave_robbing":
			# Same mechanic as Necromancy — steal from opponent graveyard, raise as undead
			resurrect_from_graveyard(not is_player, is_player, true, board_state, results)

		# ── Trashfighters ──────────────────────────────────────────────────
		&"tf_special_forest_stampede":
			# The herd grows with the forest: 3 physical to every enemy, +1 for every 4 friendly
			# creatures standing on the caster's side. A full board (13 slots) tops out at +3.
			# Counted BEFORE any damage resolves, so a body that dies to the stampede itself still
			# contributed to the wave that killed it.
			var herd: int = 0
			for ally: TCGCardInstance in board_state.get_all_creatures(is_player):
				if ally.is_alive():
					herd += 1
			@warning_ignore("integer_division")
			var stampede_damage: int = 3 + herd / 4
			_aoe_damage(enemies, Constants.ElementType.PHYSICAL, stampede_damage, 0, results)

		&"tf_special_noxmist":
			_aoe_damage(enemies, Constants.ElementType.POISON, 1, 2, results)

		&"tf_special_rusted_chains":
			# Stun 1 enemy for 2 turns
			if target:
				target.apply_stun(card_def.card_name, EffectSource.SPECIAL, 2)
				results["targets_hit"].append({"creature": target})
			results["special_effect"] = "stun"

		&"tf_special_natures_mending":
			# Fully heal all friendly and clear every poison stack. No single heal number can express
			# "to full" — each body's heal is its own missing HP — so this does not route through
			# _aoe_heal.
			for creature: TCGCardInstance in friendly:
				if not creature.is_alive() or not creature.can_heal():
					continue
				# heal_up_to_max, not `current_hp = max_hp`: a body sitting above its maximum on
				# overheal must not be SHAVED by a heal (mirrors Feast of Champions).
				var mended: int = creature.heal_up_to_max(creature.max_hp)
				creature.element_stacks.erase(Constants.ElementType.POISON)
				results["targets_hit"].append({"creature": creature, "healed": mended})
				results["total_healed"] += mended
			results["special_effect"] = "heal"

		&"tf_special_feral_rage":
			# All friendly +2 combat turns for 1 turn
			for creature: TCGCardInstance in friendly:
				creature.apply_buff("speed", 2, 1, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"tf_special_horn_of_fury":
			# All friendly +1 combat turn for 2 turns — the horn is the guild's speed enabler, and a
			# one-turn version could never stack with the gear route (a potion equipped and an amulet
			# hung on the same turn the horn sounds) before it expired.
			for creature: TCGCardInstance in friendly:
				creature.apply_buff("speed", 1, 2, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"tf_special_overgrowth":
			# All friendly +3 max HP and +3 current HP (permanent — direct stat write)
			for creature: TCGCardInstance in friendly:
				creature.max_hp += 3
				creature.current_hp += 3
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"tf_special_regrowth":
			# Return most-valuable creature from OWN graveyard in Awakening state (alive, not undead)
			resurrect_from_graveyard(is_player, is_player, false, board_state, results)

		# ── Gourmet Guild ──────────────────────────────────────────────────
		&"gg_special_kitchen_fire":
			_aoe_damage(enemies, Constants.ElementType.FIRE, 4, 2, results)

		&"gg_special_spice_bomb":
			_aoe_damage(enemies, Constants.ElementType.FIRE, 2, 2, results)

		&"gg_special_food_coma":
			# Stun 1 enemy for 2 turns
			if target:
				target.apply_stun(card_def.card_name, EffectSource.SPECIAL, 2)
				results["targets_hit"].append({"creature": target})
			results["special_effect"] = "stun"

		&"gg_special_liquid_courage":
			# All friendly +2 ATK for 2 turns
			for creature: TCGCardInstance in friendly:
				creature.apply_buff("attack", 2, 2, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"gg_special_iron_chef":
			# All friendly +1 ATK +2 DEF for 3 turns
			for creature: TCGCardInstance in friendly:
				creature.apply_buff("attack", 1, 3, card_def.card_name, EffectSource.SPECIAL)
				creature.apply_buff("defense", 2, 3, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"gg_special_soothing_broth":
			# Heal all friendly 2 HP + clear ALL element stacks
			_aoe_heal(friendly, 2, false, true, results)

		&"gg_special_royal_feast":
			_aoe_heal(friendly, 4, false, false, results)

		&"gg_special_feast_of_champions":
			# Heal all friendly to full HP and grant +1 to all four base stats
			# (HP / ATK / DEF / SPD) for 1 turn.
			for creature: TCGCardInstance in friendly:
				if not creature.is_alive():
					continue
				# heal_up_to_max rather than `current_hp = max_hp`: a heal-to-full must not SHAVE a
				# creature already sitting above its maximum on overheal.
				var healed: int = creature.heal_up_to_max(creature.max_hp)
				creature.apply_buff("hp", 1, 1, card_def.card_name, EffectSource.SPECIAL)
				creature.apply_buff("attack", 1, 1, card_def.card_name, EffectSource.SPECIAL)
				creature.apply_buff("defense", 1, 1, card_def.card_name, EffectSource.SPECIAL)
				creature.apply_buff("speed", 1, 1, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature, "healed": healed})
				results["total_healed"] += healed
			results["special_effect"] = "feast"

		# ── Crescent Academy ───────────────────────────────────────────────
		&"s26_ca_special_final_exam":
			# 3 MAGIC damage to all enemies (unresisted element, no pips).
			_aoe_damage(enemies, Constants.ElementType.MAGIC, 3, 0, results)

		&"s26_ca_special_blood_tithe":
			# 4 SANGUINE damage to one enemy, then heal all friendly 2 HP (the vampire tithe).
			if target:
				_single_damage(target, Constants.ElementType.SANGUINE, 4, 0, results)
			_aoe_heal(friendly, 2, false, false, results)

		&"s26_ca_special_transfusion":
			# Heal all friendly 4 HP.
			_aoe_heal(friendly, 4, false, false, results)

		&"s26_ca_special_matriculation":
			# All friendly +1 DMG for 1 turn.
			for creature: TCGCardInstance in friendly:
				creature.apply_buff("attack", 1, 1, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"s26_ca_special_clockwork_bulwark":
			# All friendly +2 SHD (defense) for 1 turn.
			for creature: TCGCardInstance in friendly:
				creature.apply_buff("defense", 2, 1, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"s26_ca_special_accelerated_curriculum":
			# All friendly +1 SPD for 1 turn.
			for creature: TCGCardInstance in friendly:
				creature.apply_buff("speed", 1, 1, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"s26_ca_special_tenure":
			# Permanently grant a friendly creature +2 DMG and +2 HP (an instant Tutelage burst —
			# uses the same permanent-buff path as a Scholar's RESEARCH).
			if target:
				target.apply_permanent_buff("attack", 2)
				target.apply_permanent_buff("hp", 2)
				results["targets_hit"].append({"creature": target})
			results["special_effect"] = "buff"

		&"s26_ca_special_headmistress_decree":
			# All friendly +2 DMG, +2 SHD and +1 SPD for 2 turns (Exotic capstone).
			for creature: TCGCardInstance in friendly:
				creature.apply_buff("attack", 2, 2, card_def.card_name, EffectSource.SPECIAL)
				creature.apply_buff("defense", 2, 2, card_def.card_name, EffectSource.SPECIAL)
				creature.apply_buff("speed", 1, 2, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"
		# ── Motley Flotilla (S26) ──────────────────────────────────────────
		&"s26_mf_special_heckle":
			# HEX damage + 2 hex stacks (each lowers the target's effective ATK by 1)
			if target:
				_single_damage(target, Constants.ElementType.HEX, 2, 2, results)

		&"s26_mf_special_slow_clap":
			# Sleep 1 enemy for 2 turns
			if target:
				target.apply_stun(card_def.card_name, EffectSource.SPECIAL, 2)
				results["targets_hit"].append({"creature": target})
			results["special_effect"] = "stun"

		&"s26_mf_special_mass_yawn":
			# Stun ALL enemy creatures for 1 turn
			for enemy: TCGCardInstance in enemies:
				if enemy.is_alive():
					enemy.apply_stun(card_def.card_name, EffectSource.SPECIAL, 1)
					results["targets_hit"].append({"creature": enemy})
			results["special_effect"] = "stun"

		&"s26_mf_special_hammock_nap":
			# Heal all friendly 3 HP
			_aoe_heal(friendly, 3, false, false, results)

		&"s26_mf_special_drift_away":
			# All friendly 70% dodge for 1 turn
			for creature: TCGCardInstance in friendly:
				creature.apply_dodge_buff(0.70, 1, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"s26_mf_special_cant_be_bothered":
			# All friendly 50% damage resistance for 1 turn
			for creature: TCGCardInstance in friendly:
				creature.apply_damage_resist_buff(0.5, 1, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		# ── ScrapHaulers ───────────────────────────────────────────────────
		&"s26_sh_special_bucket_brigade":
			# The fire brigade douses the line: 2 FROST to all enemies, 50% chance to freeze each.
			_aoe_damage_with_proc(enemies, Constants.ElementType.FROST, 2, 1, 50, "freeze", results, card_def.card_name)

		&"s26_sh_special_backdraft":
			# Crack a sealed hold: 5 FIRE damage + 2 fire pips to one enemy.
			if target:
				_single_damage(target, Constants.ElementType.FIRE, 5, 2, results)

		&"s26_sh_special_foam_blanket":
			# Protective foam — all friendly gain 50% resistance to all damage types for 1 turn.
			for creature: TCGCardInstance in friendly:
				creature.apply_damage_resist_buff(0.5, 1, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"s26_mf_special_limelight_loaf":
			# All friendly +2 ATK for 1 turn
			for creature: TCGCardInstance in friendly:
				creature.apply_buff("attack", 2, 1, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"s26_mf_special_encore_maybe":
			# All friendly +1 combat turn for 1 turn (speed feeds combat_turns_remaining)
			for creature: TCGCardInstance in friendly:
				creature.apply_buff("speed", 1, 1, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"
		&"s26_sh_special_salvage_the_wreck":
			# Return most-valuable creature from OWN graveyard in Awakening state (alive, not undead).
			resurrect_from_graveyard(is_player, is_player, false, board_state, results)

		&"s26_sh_special_pick_the_bones":
			# Strip the target's gear: 1st 100%, 2nd 50%, 3rd 10% (random order).
			if target:
				_steal_gear(target, is_player, board_state, results)

		# ── Black Banner (S26) — vampirate "bag of tricks" mercenaries ──────
		&"s26_bb_special_plunder":
			# Strip the target's gear: 1st 100%, 2nd 50%, 3rd 10% (random order).
			if target:
				_steal_gear(target, is_player, board_state, results)

		&"s26_bb_special_cutlass_volley":
			# A boarding party's opening broadside — 3 PHYSICAL to all enemies.
			_aoe_damage(enemies, Constants.ElementType.PHYSICAL, 3, 0, results)

		&"s26_bb_special_blood_price":
			# 4 SANGUINE to one enemy (drains max HP), then the crew drinks: heal all friendly 2 HP.
			if target:
				_single_damage(target, Constants.ElementType.SANGUINE, 4, 0, results)
			_aoe_heal(friendly, 2, false, false, results)

		&"s26_bb_special_smoke_and_mirrors":
			# Vanishing act — all friendly gain 70% dodge for 1 turn.
			for creature: TCGCardInstance in friendly:
				creature.apply_dodge_buff(0.70, 1, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"s26_bb_special_marked_for_death":
			# Collect the bounty: 4 true damage to one enemy (ignores shields and resistances).
			if target and target.is_alive():
				var bounty_dmg: Dictionary = target.take_true_damage(4)
				results["targets_hit"].append({"creature": target, "damage": 4, "result": bounty_dmg})
				results["total_damage"] = 4
			results["special_effect"] = "assassinate"

		&"s26_bb_special_press_gang":
			# Press-gang the enemy dead — raise the most valuable creature from the opponent's
			# graveyard as an UNDEAD conscript on the caster's side (same mechanic as Necromancy).
			resurrect_from_graveyard(not is_player, is_player, true, board_state, results)

		&"s26_bb_special_dead_mans_chest":
			# Crack the cursed chest: 2 HEX damage + 1 hex pip to all enemies (each pip saps ATK).
			_aoe_damage(enemies, Constants.ElementType.HEX, 2, 1, results)

		&"s26_bb_special_no_quarter":
			# No quarter — the whole crew turns vicious: +2 ATK and +1 SPD for 2 turns.
			for creature: TCGCardInstance in friendly:
				creature.apply_buff("attack", 2, 2, card_def.card_name, EffectSource.SPECIAL)
				creature.apply_buff("speed", 1, 2, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		# ── New S26 specials (Redfang Armada / Gilded Galley / Painted Sirens) ──
		# ── Redfang Armada (S26) ──
		&"s26_ra_special_boarding_broadside":
			_aoe_damage(enemies, Constants.ElementType.PHYSICAL, 3, 0, results)

		&"s26_ra_special_crimson_tithe":
			if target:
				_single_damage(target, Constants.ElementType.SANGUINE, 3, 0, results)
			_aoe_heal(friendly, 2, false, false, results)

		&"s26_ra_special_bloodlust":
			for creature: TCGCardInstance in friendly:
				creature.apply_buff("attack", 2, 2, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"s26_ra_special_feeding_frenzy":
			for creature: TCGCardInstance in friendly:
				creature.apply_buff("attack", 1, 2, card_def.card_name, EffectSource.SPECIAL)
				creature.apply_buff("speed", 1, 2, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"s26_ra_special_powder_keg":
			if target:
				_single_damage(target, Constants.ElementType.FIRE, 4, 2, results)

		&"s26_ra_special_drain_the_prize":
			if target:
				_single_damage(target, Constants.ElementType.SANGUINE, 5, 0, results)
			_aoe_heal(friendly, 3, false, false, results)

		&"s26_ra_special_wrath_of_rachel":
			_aoe_damage(enemies, Constants.ElementType.SANGUINE, 4, 0, results)

		&"s26_ra_special_no_survivors":
			if target and target.is_alive():
				var dmg_result: Dictionary = target.take_true_damage(5)
				results["targets_hit"].append({"creature": target, "damage": 5, "result": dmg_result})
				results["total_damage"] = 5
			results["special_effect"] = "assassinate"

		# ── Gilded Galley (S26) ──
		&"s26_gg_special_galley_fire":
			_aoe_damage(enemies, Constants.ElementType.FIRE, 3, 2, results)

		&"s26_gg_special_hearty_broth":
			_aoe_heal(friendly, 3, false, false, results)

		&"s26_gg_special_spiced_rations":
			for creature: TCGCardInstance in friendly:
				creature.apply_buff("attack", 2, 2, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"s26_gg_special_mise_en_place":
			for creature: TCGCardInstance in friendly:
				creature.apply_buff("attack", 1, 2, card_def.card_name, EffectSource.SPECIAL)
				creature.apply_buff("defense", 2, 2, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"s26_gg_special_flambe":
			if target:
				_single_damage(target, Constants.ElementType.FIRE, 4, 2, results)

		&"s26_gg_special_second_helping":
			_aoe_heal(friendly, 4, false, false, results)

		&"s26_gg_special_raiding_party":
			_aoe_damage(enemies, Constants.ElementType.FIRE, 4, 0, results)

		&"s26_gg_special_grand_feast":
			for creature: TCGCardInstance in friendly:
				if not creature.is_alive():
					continue
				# heal_up_to_max rather than `current_hp = max_hp`: a heal-to-full must not SHAVE a
				# creature already sitting above its maximum on overheal.
				var healed: int = creature.heal_up_to_max(creature.max_hp)
				creature.apply_buff("hp", 1, 1, card_def.card_name, EffectSource.SPECIAL)
				creature.apply_buff("attack", 1, 1, card_def.card_name, EffectSource.SPECIAL)
				creature.apply_buff("defense", 1, 1, card_def.card_name, EffectSource.SPECIAL)
				creature.apply_buff("speed", 1, 1, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature, "healed": healed})
				results["total_healed"] += healed
			results["special_effect"] = "feast"

		# ── Painted Sirens (S26) ──
		&"s26_ps_special_sirens_verse":
			_aoe_damage(enemies, Constants.ElementType.MAGIC, 3, 0, results)

		&"s26_ps_special_tidal_mend":
			_aoe_heal(friendly, 3, false, false, results)

		&"s26_ps_special_lullaby_of_the_deep":
			if target:
				target.apply_stun(card_def.card_name, EffectSource.SPECIAL, 2)
				results["targets_hit"].append({"creature": target})
			results["special_effect"] = "stun"

		&"s26_ps_special_resonant_ward":
			for creature: TCGCardInstance in friendly:
				creature.apply_buff("defense", 2, 2, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"s26_ps_special_crashing_wave":
			if target:
				_single_damage(target, Constants.ElementType.FROST, 4, 1, results)

		&"s26_ps_special_inked_empowerment":
			for creature: TCGCardInstance in friendly:
				creature.apply_buff("attack", 2, 2, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		&"s26_ps_special_chorus_of_the_deep":
			_aoe_damage_with_proc(enemies, Constants.ElementType.STORM, 4, 1, 50, "stun", results, card_def.card_name)

		&"s26_ps_special_hannahs_aria":
			for creature: TCGCardInstance in friendly:
				creature.apply_buff("attack", 2, 2, card_def.card_name, EffectSource.SPECIAL)
				creature.apply_buff("defense", 2, 2, card_def.card_name, EffectSource.SPECIAL)
				creature.apply_buff("speed", 1, 2, card_def.card_name, EffectSource.SPECIAL)
				results["targets_hit"].append({"creature": creature})
			results["special_effect"] = "buff"

		_:
			push_warning("SpecialResolver: unhandled special card id '%s'" % str(card_def.id))

	return results


# (Graveyard-sourced combat actions — GRAVE_ROB conjures and RECYCLE/REUSE —
# live in GraveyardResolver. The shared resurrection placement below is also
# used by the resurrection specials, so it stays here.)

# ---------------------------------------------------------------------------
# Public helpers used by UI and AI
# ---------------------------------------------------------------------------

## Returns true if this special target type requires the player to pick a target.
static func is_targeted(target_type: Constants.SpecialTarget) -> bool:
	return target_type in [
		Constants.SpecialTarget.SINGLE_ENEMY,
		Constants.SpecialTarget.SINGLE_ALLY,
		Constants.SpecialTarget.SINGLE_ANY,
		Constants.SpecialTarget.SPLASH_ENEMY,
		Constants.SpecialTarget.SPLASH_ALLY,
		# ALL_EITHER_SIDE is "targeted" in the only sense this predicate means: it needs a click
		# before it can resolve. The click names a SIDE rather than a victim, and is_aoe() stays
		# false for it so the controller passes the clicked creature through instead of resolving
		# with a null target.
		Constants.SpecialTarget.ALL_EITHER_SIDE,
	]


## Returns true if the targeted special targets the enemy side.
static func targets_enemy_side(target_type: Constants.SpecialTarget) -> bool:
	return target_type in [
		Constants.SpecialTarget.SINGLE_ENEMY,
		Constants.SpecialTarget.SPLASH_ENEMY,
	]


## Returns true if the targeted special may target a creature on either side.
static func targets_both_sides(target_type: Constants.SpecialTarget) -> bool:
	return target_type in [
		Constants.SpecialTarget.SINGLE_ANY,
		Constants.SpecialTarget.ALL_EITHER_SIDE,
	]


## Returns the resolved target type for a card.
## Now simply reads the explicit special_target_type field (set on all .tres files).
static func get_target_type(card_def: CardDefinition) -> Constants.SpecialTarget:
	return card_def.special_target_type


# ---------------------------------------------------------------------------
# Unified targeting helpers (UI). Every special now goes through a targeting phase,
# so these describe which board squares to highlight / accept and what the hover
# tracers should point at. Distinct from is_targeted()/targets_enemy_side() above,
# which the AI uses to gate single-target picking.
# ---------------------------------------------------------------------------

## True if the special highlights / accepts ENEMY creatures (single, splash, AoE, or either side).
static func highlights_enemy_creatures(target_type: Constants.SpecialTarget) -> bool:
	return target_type in [
		Constants.SpecialTarget.SINGLE_ENEMY,
		Constants.SpecialTarget.SPLASH_ENEMY,
		Constants.SpecialTarget.ALL_ENEMIES,
		Constants.SpecialTarget.SINGLE_ANY,
		Constants.SpecialTarget.ALL_EITHER_SIDE,
	]


## True if the special highlights / accepts FRIENDLY creatures (single, splash, AoE, or either side).
static func highlights_ally_creatures(target_type: Constants.SpecialTarget) -> bool:
	return target_type in [
		Constants.SpecialTarget.SINGLE_ALLY,
		Constants.SpecialTarget.SPLASH_ALLY,
		Constants.SpecialTarget.ALL_ALLIES,
		Constants.SpecialTarget.SINGLE_ANY,
		Constants.SpecialTarget.ALL_EITHER_SIDE,
	]


## True if the special is confirmed by clicking the caster's OWN identity square — player-side
## effects with no board creature to pick (e.g. the resurrection specials raise from a graveyard).
static func targets_self_face(target_type: Constants.SpecialTarget) -> bool:
	return target_type == Constants.SpecialTarget.SELF_PLAYER


## True if the special is confirmed by clicking the OPPONENT'S identity square (direct face damage).
static func targets_enemy_face(target_type: Constants.SpecialTarget) -> bool:
	return target_type == Constants.SpecialTarget.ENEMY_PLAYER


## True for whole-side AoE specials. The player still picks a target square (per design), but the
## specific creature is irrelevant — the effect hits every creature on the side — so the resolved
## target is passed as null and the resolver iterates the whole side.
static func is_aoe(target_type: Constants.SpecialTarget) -> bool:
	return target_type in [
		Constants.SpecialTarget.ALL_ENEMIES,
		Constants.SpecialTarget.ALL_ALLIES,
	]


## True for specials whose effect covers an entire SIDE of the board rather than a picked creature:
## the two AoE types, plus ALL_EITHER_SIDE where the click chooses which side gets hit.
##
## Wider than is_aoe() on purpose. is_aoe() answers "does the resolver ignore the target argument"
## (ALL_EITHER_SIDE does not — it reads the side off the creature it is handed); this answers "does
## the effect cover a whole side", which is the question the CLICK TARGET depends on.
static func is_whole_side(target_type: Constants.SpecialTarget) -> bool:
	return target_type in [
		Constants.SpecialTarget.ALL_ENEMIES,
		Constants.SpecialTarget.ALL_ALLIES,
		Constants.SpecialTarget.ALL_EITHER_SIDE,
	]


## True when a click ANYWHERE on `side_is_player`'s half of the board should fire this special —
## an empty square, an untargetable body, or the bare board between squares, not just a creature.
##
## A whole-side special does not care WHICH creature was clicked, so demanding a precise hit on one
## was friction with no rule behind it: a player throwing Arrow Volley at the enemy board would clip
## a gap between squares and have the aim cancelled from under them. Anything narrower than a whole
## side still needs a real target and keeps the strict behaviour.
static func accepts_side_click(target_type: Constants.SpecialTarget, side_is_player: bool) -> bool:
	if not is_whole_side(target_type):
		return false
	return highlights_ally_creatures(target_type) if side_is_player \
		else highlights_enemy_creatures(target_type)


## Returns the board positions a special would affect, for drawing translucent hover-preview
## tracers (one per affected creature / face) from the caster's identity square. Each entry is:
##   {"creature": TCGCardInstance}      — a board creature the special touches
##   {"face": true, "is_player": bool}  — an identity square (SELF_PLAYER / ENEMY_PLAYER)
## `hovered` is the creature under the cursor (may be null). Single / splash specials only resolve
## a preview when a valid creature is hovered; AoE and face specials ignore `hovered` entirely and
## always return their full affected set so the player sees every tracer at once.
static func get_targeting_preview(
	card_def: CardDefinition,
	hovered: TCGCardInstance,
	board_state: TCGBoardState,
	is_player: bool
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	# Mirror resolve_special: untargetable creatures are not part of any whole-side or splash set,
	# so their tracers never draw.
	var allies: Array[TCGCardInstance] = _targetable_only(board_state.get_all_creatures(is_player))
	var enemies: Array[TCGCardInstance] = _targetable_only(board_state.get_all_creatures(not is_player))
	match card_def.special_target_type:
		Constants.SpecialTarget.ALL_ENEMIES:
			for c: TCGCardInstance in enemies:
				if c.is_alive():
					out.append({"creature": c})
		Constants.SpecialTarget.ALL_ALLIES:
			# `both_sides` cards (Eclipse) resolve over the enemy board too, so their tracers have to
			# reach it — the mirror's own flag decides, so the preview cannot drift from the arm.
			var both: bool = bool(SPECIAL_PREVIEW.get(card_def.id, {}).get("both_sides", false))
			for c: TCGCardInstance in (allies + enemies if both else allies):
				if c.is_alive():
					out.append({"creature": c})
		Constants.SpecialTarget.SINGLE_ENEMY:
			if hovered != null and hovered.is_alive() and enemies.has(hovered):
				out.append({"creature": hovered})
		Constants.SpecialTarget.SINGLE_ALLY:
			if hovered != null and hovered.is_alive() and allies.has(hovered):
				out.append({"creature": hovered})
		Constants.SpecialTarget.SINGLE_ANY:
			if hovered != null and hovered.is_alive() and (allies.has(hovered) or enemies.has(hovered)):
				out.append({"creature": hovered})
		Constants.SpecialTarget.ALL_EITHER_SIDE:
			# The hovered creature names a SIDE — trace every living body on it, so the player sees
			# which whole team the click is about to reset before committing.
			if hovered != null and hovered.is_alive():
				var side: Array[TCGCardInstance] = allies if allies.has(hovered) else (enemies if enemies.has(hovered) else [] as Array[TCGCardInstance])
				for c: TCGCardInstance in side:
					if c.is_alive():
						out.append({"creature": c})
		Constants.SpecialTarget.SPLASH_ENEMY:
			if hovered != null and hovered.is_alive() and enemies.has(hovered):
				# Radius comes from the CARD, so a wide-footprint shell (Siege Volley, radius 2)
				# previews everything it will actually hit. Absent/0 keeps the classic one hop.
				var r_e: int = maxi(1, card_def.splash_radius)
				for e: Dictionary in _get_row_band(hovered, board_state, not is_player, r_e):
					var c_e: TCGCardInstance = e["creature"]
					if c_e == hovered or c_e.can_be_targeted():
						out.append({"creature": c_e, "distance": e["distance"]})
		Constants.SpecialTarget.SPLASH_ALLY:
			if hovered != null and hovered.is_alive() and allies.has(hovered):
				var r_a: int = maxi(1, card_def.splash_radius)
				for e: Dictionary in _get_row_band(hovered, board_state, is_player, r_a):
					var c_a: TCGCardInstance = e["creature"]
					if c_a == hovered or c_a.can_be_targeted():
						out.append({"creature": c_a, "distance": e["distance"]})
		Constants.SpecialTarget.SELF_PLAYER:
			out.append({"face": true, "is_player": is_player})
		Constants.SpecialTarget.ENEMY_PLAYER:
			out.append({"face": true, "is_player": not is_player})
	return out


## Per-affected-creature damage/heal preview for the special-targeting hover UI — the special-card
## analogue of TCGMatchManager.preview_attack(). Builds on get_targeting_preview()'s affected set and
## attaches the numeric outcome each creature would see, resolved through that creature's own
## resistances/transmutes (non-destructively via resolve_incoming_damage — nothing is mutated).
## Returns entries:
##   {"creature": TCGCardInstance, "amount": int, "is_heal": bool, "element": ElementType}
##       — a board creature with a previewable damage/heal number (green when net healing, incl.
##         ROTBORN transmuting poison; red otherwise, even when trimmed to 0)
##   {"creature": TCGCardInstance, "is_buff": true, "buffs": Array}
##       — a board creature a buff special would buff; `buffs` is the stat list from SPECIAL_PREVIEW
##         (the UI renders one stat-coloured "+N" token per stat)
##   {"face": true, "is_player": bool}  — identity square (carries no number)
## Creatures the special touches but whose outcome isn't a previewable number (stuns, dispels,
## dynamic sacrifices) are omitted, so the UI shows no number on them. Amounts come from
## SPECIAL_PREVIEW; specials absent from that table yield only face entries / nothing.
static func get_special_preview(
	card_def: CardDefinition,
	hovered: TCGCardInstance,
	board_state: TCGBoardState,
	is_player: bool
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var affected: Array[Dictionary] = get_targeting_preview(card_def, hovered, board_state, is_player)
	var profile: Dictionary = SPECIAL_PREVIEW.get(card_def.id, {})
	var tt: Constants.SpecialTarget = card_def.special_target_type
	var is_splash: bool = tt in [Constants.SpecialTarget.SPLASH_ENEMY, Constants.SpecialTarget.SPLASH_ALLY]
	var heals: bool = profile.has("heal") or profile.get("heal_to_full", false)
	var base_damage: int = int(profile.get("damage", 0))
	var element: Constants.ElementType = profile.get("element", Constants.ElementType.PHYSICAL)
	var buffs: Array = profile.get("buffs", [])
	var minions_only: bool = profile.get("minions_only", false)
	var shadow_or_undead_only: bool = profile.get("shadow_or_undead_only", false)
	var stack_pips: int = int(profile.get("stacks", 0))
	var stack_element: Constants.ElementType = profile.get("stack_element", element)

	for entry: Dictionary in affected:
		if entry.get("face", false):
			out.append(entry)  # identity squares carry no number
			continue
		var creature: TCGCardInstance = entry["creature"]

		if not buffs.is_empty():
			# Buff specials show what each affected creature gains (one or more stat-coloured "+N"
			# tokens). Conscription only buffs MINIONS, so it skips Icons — matching its resolver arm.
			if minions_only and creature.definition.card_class != Constants.CardClass.MINION:
				continue
			# Eclipse only empowers the night's own — Shadow Legion bodies or Undead of any guild.
			if shadow_or_undead_only \
					and creature.definition.faction != Constants.GuildFaction.SHADOW_LEGION \
					and not creature.is_undead():
				continue
			out.append({"creature": creature, "is_buff": true, "buffs": buffs})
			continue

		if heals:
			# Heal specials skip non-living targets (resolver guards on can_heal()).
			if not creature.can_heal():
				continue
			var missing: int = maxi(0, creature.max_hp - creature.current_hp)
			var heal_amt: int = missing if profile.get("heal_to_full", false) else mini(int(profile["heal"]), missing)
			out.append({"creature": creature, "amount": heal_amt, "is_heal": true, "element": Constants.ElementType.HEAL})
			continue

		if base_damage > 0:
			# SPLASH adjacency lands floor(primary/2) by default; the primary always takes the full
			# hit. `splash_full_radius` widens that full-damage core (Siege Volley: the aimed
			# creature AND its neighbours), and a profile carrying `splash_damage` states its
			# adjacency number outright instead (Ring Toss does not decay).
			var raw: int = base_damage
			if is_splash and creature != hovered:
				var full_r: int = int(profile.get("splash_full_radius", 0))
				var dist: int = int(entry.get("distance", 1))
				if dist > full_r:
					raw = int(profile["splash_damage"]) if profile.has("splash_damage") \
						else int(base_damage * Constants.SPLASH_FRACTION)
			if profile.get("true_damage", false):
				# True damage bypasses shields/resistances (assassinate is physical, not poison, so no
				# ROTBORN transmute applies) — show it straight.
				out.append({"creature": creature, "amount": raw, "is_heal": false, "element": element})
				continue
			var resolved: Dictionary = creature.resolve_incoming_damage(element, raw)
			if resolved.get("heal", 0) > 0:
				# ROTBORN transmutes an incoming poison special into healing.
				var transmuted: int = mini(int(resolved["heal"]), maxi(0, creature.max_hp - creature.current_hp))
				out.append({"creature": creature, "amount": transmuted, "is_heal": true, "element": Constants.ElementType.HEAL})
			else:
				out.append({"creature": creature, "amount": int(resolved.get("damage", 0)), "is_heal": false, "element": element})
			continue

		if stack_pips > 0:
			# Stacks-only special (Blight Spores): no instant number, but the pips ARE the payload,
			# so they preview as their own entry. A target immune to the element — UNDEAD/ANTIDOTE
			# against poison, FIRE_IMMUNE against fire — gets no pip from _aoe_damage's guard, so it
			# is skipped here too rather than promised one. `amount: 0` is carried so every consumer
			# can read the entry uniformly.
			if creature.resolve_incoming_damage(stack_element, 0).get("immune", false):
				continue
			out.append({
				"creature": creature, "amount": 0, "is_heal": false,
				"element": stack_element, "stacks": stack_pips,
			})
			continue
		# No previewable number (buff / stun / dispel / dynamic) — omit; the UI shows no number.
	return out


## Returns true if this special card draws from a graveyard as its source.
## is_player: the side playing the card (false = AI).
## The source graveyard differs per card: steal specials read the opponent's
## graveyard; regrowth reads the caster's own graveyard.
static func graveyard_has_valid_source(card_def: CardDefinition, board_state: TCGBoardState, is_player: bool) -> bool:
	var steal_ids: Array[StringName] = [&"sl_special_necromancy", &"sl_special_grave_robbing", &"s26_bb_special_press_gang"]
	var own_ids: Array[StringName] = [&"tf_special_regrowth", &"s26_sh_special_salvage_the_wreck"]
	var source_is_player: bool
	if card_def.id in steal_ids:
		source_is_player = not is_player  # steal from opponent
	elif card_def.id in own_ids:
		source_is_player = is_player      # return from own graveyard
	else:
		return true  # not a graveyard-source card — no constraint
	var graveyard: Array[TCGCardInstance] = board_state.get_graveyard(source_is_player)
	for card: TCGCardInstance in graveyard:
		var cc: Constants.CardClass = card.definition.card_class
		if cc != Constants.CardClass.SPECIAL and cc != Constants.CardClass.GEAR:
			return true
	return false


## Calculate a splash damage/stun preview for UI hover display.
## Returns Array[Dictionary] with {slot, row, distance, damage} for each affected creature.
static func get_splash_preview(
	center_target: TCGCardInstance,
	card_def: CardDefinition,
	board_state: TCGBoardState,
	is_player: bool
) -> Array[Dictionary]:
	var preview: Array[Dictionary] = []
	if card_def.special_target_type != Constants.SpecialTarget.SPLASH_ENEMY:
		return preview

	var radius: int = card_def.splash_radius if card_def.splash_radius > 0 else 1
	var decay: int = card_def.splash_decay

	# For damage preview use the special ability's damage_modifier; for stun cards use 1 as indicator.
	# SPECIAL_PREVIEW wins when it carries a number, so this and the hover preview quote the same
	# damage rather than drifting apart (the mirror is the maintained figure).
	var base_value: int = 1
	var special_ability: CardAbility = card_def.get_special_ability()
	if special_ability and special_ability.damage_modifier > 0:
		base_value = special_ability.damage_modifier
	var mirror: Dictionary = SPECIAL_PREVIEW.get(card_def.id, {})
	if int(mirror.get("damage", 0)) > 0:
		base_value = int(mirror["damage"])
	# A banded card (Siege Volley) keeps FULL damage out to splash_full_radius and halves beyond it,
	# instead of the linear per-hop decay. Without this the AI reads its whole 5-slot footprint as
	# full damage and over-values aiming it.
	var full_radius: int = int(mirror.get("splash_full_radius", -1))

	var center_pos: Dictionary = board_state.find_card_position(center_target)
	if center_pos.is_empty():
		return preview

	var row_array: Array
	if center_pos["row"] == Constants.BoardRow.FRONT:
		row_array = board_state.get_front_row(not is_player)
	else:
		row_array = board_state.get_back_row(not is_player)

	var center_slot: int = center_pos["slot"]

	for distance: int in range(0, radius + 1):
		var value_at_distance: int
		if full_radius >= 0:
			value_at_distance = base_value if distance <= full_radius else int(base_value * Constants.SPLASH_FRACTION)
		else:
			value_at_distance = maxi(0, base_value - (decay * distance))
		if value_at_distance <= 0:
			break
		var slots_to_check: Array[int] = []
		if distance == 0:
			slots_to_check.append(center_slot)
		else:
			if center_slot - distance >= 0:
				slots_to_check.append(center_slot - distance)
			if center_slot + distance < row_array.size():
				slots_to_check.append(center_slot + distance)
		for slot: int in slots_to_check:
			if row_array[slot] != null:
				preview.append({
					"slot": slot,
					"row": center_pos["row"],
					"distance": distance,
					"damage": value_at_distance,
				})

	return preview


# ---------------------------------------------------------------------------
# Internal helpers
# ---------------------------------------------------------------------------

## Applies a single damage instance to a target through its elemental resistances.
## Specials deal element-typed damage, so — like a direct attack — the target's
## RESIST / HIGH_HEAT / undead-physical / ANTIDOTE reductions and ROTBORN /
## FIRE_IMMUNE immunities must be honoured (previously specials bypassed them).
## Returns {"result": take_damage dict, "damage": int (post-resistance), "immune": bool}.
static func _apply_resisted_damage(
	target: TCGCardInstance,
	element: Constants.ElementType,
	raw_damage: int
) -> Dictionary:
	var resisted: Dictionary = target.resolve_incoming_damage(element, raw_damage)
	if resisted["immune"]:
		# ROTBORN transmutes immune poison damage into healing (resolve_incoming_damage reports
		# the would-be damage as a "heal" amount). Other immunities heal nothing.
		var heal_amt: int = mini(resisted.get("heal", 0), maxi(0, target.max_hp - target.current_hp))
		if heal_amt > 0:
			target.current_hp += heal_amt
		return {
			"result": {
				"shield_absorbed": 0, "hp_lost": 0, "killed": false,
				"overkill": 0, "total_damage": 0, "immune": true, "healed": heal_amt,
				"element": element,
			},
			"damage": 0,
			"immune": true,
			"healed": heal_amt,
		}
	var final_damage: int = resisted["damage"]
	# Stamp the attack element onto the take_damage result so the UI draws the tracer and floating
	# number in the special's element colour. A special card's instance reports PHYSICAL from
	# get_active_element() (it has no attack_ability), so without this the committed tracer would
	# fall back to physical/tan even when the preview correctly used the special's element.
	var dmg_result: Dictionary = target.take_damage(final_damage)
	dmg_result["element"] = element
	return {"result": dmg_result, "damage": final_damage, "immune": false}


## AoE damage to all living targets. Applies element stacks if stacks > 0.
static func _aoe_damage(
	targets: Array[TCGCardInstance],
	element: Constants.ElementType,
	damage: int,
	stacks: int,
	results: Dictionary
) -> void:
	for target: TCGCardInstance in targets:
		if not target.is_alive():
			continue
		var dr: Dictionary = _apply_resisted_damage(target, element, damage)
		if not dr["immune"] and stacks > 0 and element in Constants.STACKING_ELEMENTS:
			target.apply_element_stack(element, stacks)
		results["targets_hit"].append({"creature": target, "damage": dr["damage"], "result": dr["result"]})
		results["total_damage"] += dr["damage"]
	results["special_effect"] = "aoe_damage"


## AoE damage with a per-target proc chance for a secondary effect.
## proc_effect: "stun" | "freeze" | "burn"
## `source_name` is the casting special's display name, recorded on any status this procs so the
## preview's Active Effects column can attribute it.
static func _aoe_damage_with_proc(
	targets: Array[TCGCardInstance],
	element: Constants.ElementType,
	damage: int,
	stacks: int,
	proc_chance_pct: int,
	proc_effect: String,
	results: Dictionary,
	source_name: String = ""
) -> void:
	for target: TCGCardInstance in targets:
		if not target.is_alive():
			continue
		var dr: Dictionary = _apply_resisted_damage(target, element, damage)
		if not dr["immune"]:
			if stacks > 0 and element in Constants.STACKING_ELEMENTS:
				target.apply_element_stack(element, stacks)
			if randi() % 100 < proc_chance_pct:
				match proc_effect:
					"stun":
						target.apply_stun(source_name, EffectSource.SPECIAL, 1)
					"freeze":
						# A real extra FROST stack, then the display flag — mirroring "burn" below.
						# apply_freeze() alone only sets `is_frozen`, which effect_elements.gd
						# documents as "just the player-facing signal, cleared each turn"; the
						# actual speed denial comes from the FROST STACK (get_effective_speed
						# subtracts one per stack). Without this the proc was cosmetic, which made
						# Blizzard strictly weaker than its two siblings — Firestorm's burn is a
						# real damage tick and Thunderstorm's stun is a real skipped turn.
						target.apply_element_stack(Constants.ElementType.FROST, 1)
						target.apply_freeze(source_name, EffectSource.SPECIAL)
					"burn":
						target.apply_element_stack(Constants.ElementType.FIRE, 1)
		results["targets_hit"].append({"creature": target, "damage": dr["damage"], "result": dr["result"]})
		results["total_damage"] += dr["damage"]
	results["special_effect"] = "aoe_damage"


## The banded-splash footprint shared by Siege Volley (fire) and Ball Lightning (storm): a WIDE core
## — the aimed creature and both its row-neighbours — takes the full `damage` and a GUARANTEED element
## stack; the ring beyond it takes Constants.SPLASH_FRACTION of that damage and half the stack chance.
## Five bodies across one row, three of them at full force.
##
## The aimed creature goes in targets_hit and the rest in splash_pattern, so the UI draws one line
## caster→impact and smaller lines outward from it.
##
## Both callers pass through here rather than each spelling the band out: the two cards are defined as
## the same shape in two elements, and a copy would let them drift apart silently. `splash_full_radius`
## in SPECIAL_PREVIEW is the AI-facing mirror of this core width — keep the two in step.
static func _banded_splash(
	target: TCGCardInstance,
	board_state: TCGBoardState,
	is_player: bool,
	element: Constants.ElementType,
	damage: int,
	results: Dictionary
) -> void:
	var band: Array[Dictionary] = _get_row_band(target, board_state, not is_player, 2)
	for entry: Dictionary in band:
		var creature: TCGCardInstance = entry["creature"]
		var in_core: bool = int(entry["distance"]) <= 1
		var dmg: int = damage if in_core else int(damage * Constants.SPLASH_FRACTION)
		var proc_pct: int = 100 if in_core else 50
		var dr: Dictionary = _apply_resisted_damage(creature, element, dmg)
		if not dr["immune"] and randi() % 100 < proc_pct:
			creature.apply_element_stack(element, 1)
		if creature == target:
			results["targets_hit"].append({
				"creature": creature, "damage": dr["damage"], "result": dr["result"],
			})
		else:
			results["splash_pattern"].append({
				"primary_target": target, "splash_target": creature,
				"damage": dr["damage"], "result": dr["result"],
			})
		results["total_damage"] += dr["damage"]


## Single-target damage with optional element stacks.
static func _single_damage(
	target: TCGCardInstance,
	element: Constants.ElementType,
	damage: int,
	stacks: int,
	results: Dictionary
) -> void:
	if not target.is_alive():
		return
	var dr: Dictionary = _apply_resisted_damage(target, element, damage)
	if not dr["immune"] and stacks > 0 and element in Constants.STACKING_ELEMENTS:
		target.apply_element_stack(element, stacks)
	results["targets_hit"].append({"creature": target, "damage": dr["damage"], "result": dr["result"]})
	results["total_damage"] += dr["damage"]
	results["special_effect"] = "single_damage"


## AoE heal. Skips undead (can_heal() = false). Optionally clears element stacks.
static func _aoe_heal(
	targets: Array[TCGCardInstance],
	amount: int,
	clear_poison: bool,
	clear_all_stacks: bool,
	results: Dictionary
) -> void:
	for target: TCGCardInstance in targets:
		if not target.is_alive() or not target.can_heal():
			continue
		var actual_heal: int = mini(amount, target.max_hp - target.current_hp)
		if actual_heal > 0:
			target.current_hp += actual_heal
		if clear_poison:
			target.element_stacks.erase(Constants.ElementType.POISON)
		if clear_all_stacks:
			target.element_stacks.clear()
		results["targets_hit"].append({"creature": target, "healed": actual_heal})
		results["total_healed"] += actual_heal
	results["special_effect"] = "heal"


## Returns the up-to-2 adjacent creatures in the same row as center_target on the given side.
## Every creature within `radius` slots of `center` in the SAME row, paired with its slot distance:
## Array of {creature: TCGCardInstance, distance: int}, `center` itself included at distance 0 and
## always first. Ordered by increasing distance so a caller can band the effect (full damage inside
## one distance, halved beyond it) without re-deriving positions.
##
## The radius-aware generalisation of _get_adjacent_in_row below, which stays as-is because Chain
## Lightning and Ring Toss both want exactly the one-hop neighbours and read better saying so.
static func _get_row_band(
	center: TCGCardInstance,
	board_state: TCGBoardState,
	target_is_player: bool,
	radius: int
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var pos: Dictionary = board_state.find_card_position(center)
	if pos.is_empty():
		return out
	var row: Array
	if pos["row"] == Constants.BoardRow.FRONT:
		row = board_state.get_front_row(target_is_player)
	else:
		row = board_state.get_back_row(target_is_player)
	var center_slot: int = pos["slot"]
	out.append({"creature": center, "distance": 0})
	for d: int in range(1, maxi(0, radius) + 1):
		for slot: int in [center_slot - d, center_slot + d]:
			if slot < 0 or slot >= row.size():
				continue
			var c: TCGCardInstance = row[slot] as TCGCardInstance
			if c != null and c.is_alive():
				out.append({"creature": c, "distance": d})
	return out


static func _get_adjacent_in_row(
	center: TCGCardInstance,
	board_state: TCGBoardState,
	target_is_player: bool
) -> Array[TCGCardInstance]:
	var pos: Dictionary = board_state.find_card_position(center)
	if pos.is_empty():
		return []
	var row: Array
	if pos["row"] == Constants.BoardRow.FRONT:
		row = board_state.get_front_row(target_is_player)
	else:
		row = board_state.get_back_row(target_is_player)
	var center_slot: int = pos["slot"]
	var adjacent: Array[TCGCardInstance] = []
	if center_slot - 1 >= 0 and row[center_slot - 1] != null:
		adjacent.append(row[center_slot - 1] as TCGCardInstance)
	if center_slot + 1 < row.size() and row[center_slot + 1] != null:
		adjacent.append(row[center_slot + 1] as TCGCardInstance)
	return adjacent


## Filters a creature list down to those that may currently be aimed at, dropping any that are
## untargetable (UNTARGETABLE / BURROW, STEALTH_100, BODY_DOUBLE, sleeping Icons, PORTAL). Used to
## keep AoE specials and auto-targeted picks from reaching protected creatures — the same rule the
## single-target and gear flows already enforce via can_be_targeted().
static func _targetable_only(creatures: Array[TCGCardInstance]) -> Array[TCGCardInstance]:
	var out: Array[TCGCardInstance] = []
	for c: TCGCardInstance in creatures:
		if c != null and c.can_be_targeted():
			out.append(c)
	return out


## Recall: unequip everything the creature carried, return it to its owner's hand, and wipe all
## transient combat state.
##
## The four permanent gear slots are STRIPPED rather than travelling with the creature. Each piece
## goes back to its own owner's hand as a separate card, so the creature and its kit have to be
## replayed and re-equipped individually — a recalled creature must not arrive in hand pre-loaded
## with a full gear set that costs nothing to redeploy. Stripping also reverses the gear's baked-in
## stat bonuses, so the card in hand carries its printed stats rather than a geared-up copy.
##
## An equipped potion is a partly-spent consumable, not a returnable card, so it expires to the
## graveyard exactly as a timed-out potion does. Returning it to hand would let Recall refund a
## potion the holder had already drawn ticks from.
##
## Because one Recall can now hand back up to five cards (the creature plus four gear), gear that
## does not fit under Constants.MAX_HAND_SIZE is graveyarded instead of overflowing the hand — with
## the creature's own slot reserved first, since the creature returning is the special's primary
## effect and must never be squeezed out by its own kit.
##
## `results` carries the recalled creature plus the names of the gear that returned to hand and the
## gear that was discarded, so the combat log can report the unequip (see
## CardBattleController._log_recall_result).
static func _recall_creature(
	target: TCGCardInstance,
	board_state: TCGBoardState,
	results: Dictionary
) -> void:
	# The creature coming home is the whole point of the special, and unlike stripped gear it has
	# somewhere to stay — the board. So a destination hand with no room REFUSES the recall outright
	# rather than overflowing (an eighth card) or discarding (destroying a creature because a hand
	# was full). Checked first, before anything is stripped or removed, so a refused recall leaves
	# the board exactly as it found it. Mirrors GraveyardResolver's "destination hand is full" guard.
	if board_state.get_hand(target.owner_is_player).size() >= Constants.MAX_HAND_SIZE:
		results["special_effect"] = "no_space"
		results["recall_blocked"] = true
		return
	results["recall_target"] = target
	# Strip BEFORE the state wipe below: strip_gear() reverses each piece's stat bonuses, so the
	# creature must still be holding them when it runs.
	var returned_gear: Array[String] = []
	var discarded_gear: Array[String] = []
	for slot: Variant in [target.equipped_weapon, target.equipped_shield_gear,
			target.equipped_armor, target.equipped_amulet]:
		var gear_card: TCGCardInstance = slot as TCGCardInstance
		if gear_card == null or not target.strip_gear(gear_card):
			continue
		# The gear returns to whoever OWNS it, which is not always the recalled creature's side —
		# a piece taken by PICKPOCKET/Steal had its ownership flipped to the thief at steal time.
		# Only that side's hand has to keep a slot free for the creature.
		var gear_hand: Array[TCGCardInstance] = board_state.get_hand(gear_card.owner_is_player)
		var reserved: int = 1 if gear_card.owner_is_player == target.owner_is_player else 0
		if gear_hand.size() < Constants.MAX_HAND_SIZE - reserved:
			gear_hand.append(gear_card)
			returned_gear.append(gear_card.definition.card_name)
		else:
			board_state.move_to_graveyard(gear_card)
			discarded_gear.append(gear_card.definition.card_name)
	# The potion comes home too. RECALL's contract is "the creature and everything it is holding go
	# back to hand" — a consumable was a card its owner paid for, and burning it on the way out made
	# recalling your own geared body a partial loss. Same owner-hand and full-hand rules as the four
	# permanent slots above; only a genuinely full hand sends it to the graveyard instead.
	var spent_potion: TCGCardInstance = target.expire_consumable()
	if spent_potion != null:
		var potion_hand: Array[TCGCardInstance] = board_state.get_hand(spent_potion.owner_is_player)
		var potion_reserved: int = 1 if spent_potion.owner_is_player == target.owner_is_player else 0
		if potion_hand.size() < Constants.MAX_HAND_SIZE - potion_reserved:
			potion_hand.append(spent_potion)
			returned_gear.append(spent_potion.definition.card_name)
		else:
			board_state.move_to_graveyard(spent_potion)
			discarded_gear.append(spent_potion.definition.card_name)

	results["recalled_gear_names"] = returned_gear
	results["discarded_gear_names"] = discarded_gear

	target.element_stacks.clear()
	target.clear_all_buffs()
	target.clear_stun()
	target.clear_freeze()
	target.lost_turn_count = 0
	target._living_type_overridden = false
	# Reimpose summon sickness so it must be replayed properly
	var sickness: int = Constants.SUMMON_SICKNESS.get(target.definition.card_class, 1)
	target.turns_until_active = sickness
	target.creature_state = Constants.CreatureState.PORTAL if sickness >= 2 else Constants.CreatureState.SLEEPING
	board_state.remove_from_board(target)
	var hand: Array[TCGCardInstance] = board_state.get_hand(target.owner_is_player)
	hand.append(target)
	results["targets_hit"].append({"creature": target})
	results["special_effect"] = "recall"


## Resurrect a creature from a graveyard onto the board. Shared by the
## resurrection specials in resolve_special() and by
## GraveyardResolver.resolve_graveyard_attack (GRAVE_ROB conjures).
## source_is_player: whose graveyard to draw from.
## dest_is_player: whose board side to place on.
## make_undead: if true, overrides living_type to UNDEAD at runtime.
## random_pick: if true, choose a random eligible creature instead of the most valuable.
## minions_only: if true, only Minion-class creatures are eligible (e.g. Conjure Minion).
## chosen: an explicit creature to raise (player's pick). When supplied and eligible it overrides
## random_pick/value selection; otherwise the usual automatic selection applies.
static func resurrect_from_graveyard(
	source_is_player: bool,
	dest_is_player: bool,
	make_undead: bool,
	board_state: TCGBoardState,
	results: Dictionary,
	random_pick: bool = false,
	minions_only: bool = false,
	chosen: TCGCardInstance = null,
	sp_budget: int = -1
) -> void:
	var graveyard: Array[TCGCardInstance] = board_state.get_graveyard(source_is_player)
	var candidates: Array[TCGCardInstance] = []
	for card: TCGCardInstance in graveyard:
		var cc: Constants.CardClass = card.definition.card_class
		if cc == Constants.CardClass.SPECIAL or cc == Constants.CardClass.GEAR:
			continue
		if minions_only and cc != Constants.CardClass.MINION:
			continue
		# Raising costs spawn points now, so anything the caster cannot pay for is not a candidate
		# at all. Filtering HERE rather than charging afterwards is what makes overdraw impossible:
		# the cost depends on which body the picker lands on, and for the random/AI path that
		# choice is made below. sp_budget < 0 means "not spending points" (the battle sandbox).
		if sp_budget >= 0 and TCGDeckMetrics.resurrect_cost(card.definition) > sp_budget:
			continue
		candidates.append(card)

	if candidates.is_empty():
		results["special_effect"] = "no_target"
		DebugLog.match_event("[MATCH] resurrect — graveyard has no valid creatures")
		return

	var best: TCGCardInstance
	if chosen != null and candidates.has(chosen):
		best = chosen  # Player picked a specific minion from the conjure menu
	elif random_pick:
		best = candidates[randi() % candidates.size()]
	else:
		best = candidates[0]
		var best_value: int = -1
		for card: TCGCardInstance in candidates:
			var val: int = card.definition.attack + card.definition.hp + card.definition.defense
			if val > best_value:
				best_value = val
				best = card

	graveyard.erase(best)

	# Reset to a fresh Sleeping state. clear_combat_status() covers element stacks, buffs, stun,
	# freeze and lost turns, and stands the creature up in DEFENSE stance with full shields — a
	# raised creature must arrive as a fresh body, not resume the pose and broken shield it died in.
	# It runs here as well as at death because a card can reach the graveyard without dying (the
	# battle sandbox moves creatures there directly), so this is the guarantee that actually holds.
	# Clear BEFORE refilling HP: dropping an hp buff lowers max_hp, so filling first would top up to
	# a buffed maximum that is about to be taken away.
	best.clear_combat_status()
	best.current_hp = best.max_hp
	best.slain_counted = false  # Back on the board — a future death is a fresh kill/loss to tally.
	best.creature_state = Constants.CreatureState.SLEEPING
	best.turns_until_active = 1
	best.owner_is_player = dest_is_player
	best.controller_is_player = dest_is_player

	if make_undead:
		best._living_type_overridden = true
		best.current_living_type = Constants.LivingType.UNDEAD
	else:
		best._living_type_overridden = false
		best.current_living_type = best.definition.living_type

	# Class-segregated placement: Icons → back (icon) row, Minions → front (minion) row.
	# No cross-row fallback — a minion must never land in the icon row (or vice versa). If the
	# creature's own row is full it stays in the graveyard and the caller reports "no_space".
	var row: Constants.BoardRow = Constants.BoardRow.FRONT
	if best.definition.card_class == Constants.CardClass.ICON:
		row = Constants.BoardRow.BACK
	var slot: int = board_state.get_first_empty_slot(dest_is_player, row)
	if slot >= 0:
		board_state.place_creature(best, row, slot, dest_is_player)
		results["targets_hit"].append({"creature": best})
		results["special_effect"] = "resurrect"
		# The caller deducts this. Only set on the success arm — a no_space/no_target resurrect
		# costs nothing, so an absent key reads as zero everywhere.
		results["resurrect_cost"] = TCGDeckMetrics.resurrect_cost(best.definition)
	else:
		graveyard.append(best)
		results["special_effect"] = "no_space"
		DebugLog.match_event("[MATCH] resurrect — no empty board slot for '%s'" % best.definition.card_name)


## Steal gear from target in random order: 1st piece always, 2nd 50%, 3rd 10%.
## Stolen gear is stripped from the target (reversing its stat bonuses), re-homed to the
## thief (owner + controller flipped so it lives in the thief's hand and later routes to the
## thief's graveyard), and appended to the thief's hand. The target creature and the list of
## stolen gear names are recorded on `results` so the UI can log each theft and float a
## "STEAL" indicator over the victim.
static func _steal_gear(
	target: TCGCardInstance,
	is_player: bool,
	board_state: TCGBoardState,
	results: Dictionary
) -> void:
	results["special_effect"] = "steal"
	results["steal_target"] = target
	results["stolen_gear_names"] = [] as Array[String]
	# Same key Recall reports its overflow under, so the combat log's "no room in hand" line covers
	# both paths (CardBattleController._log_steal_result / _log_recall_result).
	results["discarded_gear_names"] = [] as Array[String]

	var all_gear: Array[TCGCardInstance] = []
	if target.equipped_weapon:
		all_gear.append(target.equipped_weapon)
	if target.equipped_shield_gear:
		all_gear.append(target.equipped_shield_gear)
	if target.equipped_armor:
		all_gear.append(target.equipped_armor)
	if target.equipped_amulet:
		all_gear.append(target.equipped_amulet)
	all_gear.shuffle()

	if all_gear.is_empty():
		return

	var steal_chances: Array[float] = Constants.GEAR_STEAL_CHANCES

	for i: int in range(mini(all_gear.size(), steal_chances.size())):
		if randf() < steal_chances[i]:
			var gear_card: TCGCardInstance = all_gear[i]
			if target.strip_gear(gear_card):
				# The gear now belongs to the thief — flip ownership so it sits in the thief's
				# hand and later graveyards to the thief's side rather than the victim's.
				gear_card.owner_is_player = is_player
				gear_card.controller_is_player = is_player
				# Through the hand cap — this rolls up to three pieces in one cast, so a nearly-full
				# hand could take the thief several cards past seven in a single special.
				if not board_state.add_to_hand(gear_card, is_player):
					results["discarded_gear_names"].append(gear_card.definition.card_name)
				results["stolen_gear_names"].append(gear_card.definition.card_name)
				results["targets_hit"].append({
					"creature": target,
					"stolen_gear": gear_card.definition.card_name,
				})

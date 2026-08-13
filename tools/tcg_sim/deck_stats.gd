## deck_stats.gd — static balance metrics for a folder of DeckDefinition .tres decks.
##
## Resolves every deck through the real CardDatabase autoload (never by re-parsing .tres text),
## computes copy-weighted metrics per deck, then adds cross-deck ranks and z-scores so outliers
## surface by themselves. Writes one JSON blob for the report generator to consume.
##
## Usage:
##   godot --headless --script tools/tcg_sim/deck_stats.gd -- \
##       [--decks=res://shared/data/decks/exotic/] [--out=tools/tcg_sim/out/deck_stats.json]
##
## Autoload _ready() runs AFTER SceneTree._initialize(), so all work happens on a later frame
## from _process(). See tools/tcg_sim/README.md.
extends SceneTree

## Autoload names (Constants, CardDatabase, …) are NOT registered as global identifiers yet when a
## `--script` main-loop script is compiled — the script is what creates the main loop, so it is
## compiled before the autoload list is applied. The enum/const tables are therefore preloaded
## straight from the scripts the Constants facade re-exports, and CardDatabase is fetched from the
## tree at run time (_card_db).
const CoreEnums := preload("res://autoloads/constants/core_enums.gd")
const TCGConst := preload("res://autoloads/constants/tcg_constants.gd")

const DEFAULT_DECK_DIR: String = "res://shared/data/decks/exotic/"
const DEFAULT_OUT: String = "res://tools/tcg_sim/out/deck_stats.json"

## Keywords whose presence answers an incoming attack. Reported as a per-deck coverage count.
const DEFENSIVE_KEYWORDS: Array[StringName] = [
	&"ANTIDOTE", &"CLEANSE", &"RESIST", &"RESIST_ALL", &"RESIST_MELEE", &"DODGE",
	&"PARRY", &"DUELIST", &"FIRE_IMMUNE", &"TRANSMUTATION_WARD", &"HIGH_HEAT",
	&"REFLECT_MELEE", &"ELEMENTAL_WARD", &"BODY_DOUBLE", &"TAUNT", &"BURROW",
	&"UNTARGETABLE", &"STEALTH_100", &"COLORSHIFT",
]

## Keywords that add damage, reach, or extra swings.
const OFFENSIVE_KEYWORDS: Array[StringName] = [
	&"UNDEAD_BANE", &"BEAST_WHISPERER", &"BOUNTY_HUNTER", &"DIRECT", &"SPLASH",
	&"MOMENTUM", &"LIFESTEAL", &"POISON_BLADES", &"BURN_ON_HIT", &"FURY",
	&"BLOODLUST", &"BONEHUNTER", &"STUN", &"LAUNCHER", &"PICKPOCKET", &"LOOT",
]

## The only uncapped, linear-in-current-HP scalers in the engine. VITALITY and BODYWEIGHT turn HP
## into attack; HERDSTRIKE turns HP into extra combat sub-turns. A deck that also grows max HP
## (AURA_FARM / TRANSMUTATION_WARD / MAX_HEAL) compounds them.
const HP_SCALER_KEYWORDS: Array[StringName] = [
	&"VITALITY", &"BODYWEIGHT", &"HERDSTRIKE",
]

## HP/max-HP growth keywords. All but one are per-turn and resolved by TCGUpkeepResolver;
## TRANSMUTATION_WARD is counted here too because it grows the same resource, but it is paid out
## per incoming DAMAGE SOURCE (TCGCardInstance.take_damage) rather than per turn — a deck's ward
## count says how much sustain it has *while being attacked*, not how much it ticks for.
const SUSTAIN_KEYWORDS: Array[StringName] = [
	&"TRANSMUTATION_WARD", &"MAX_HEAL", &"REGENERATE", &"FORAGE", &"SCAVENGER",
	&"AURA_FARM", &"MENDING",
]

## Board-wide stat auras resolved by AuraCalculator.
const AURA_KEYWORDS: Array[StringName] = [
	&"VALOR", &"INSPIRE", &"INSPIRATION", &"RALLY", &"COMPANION", &"PACK_LEADER",
	&"FORMATION", &"MAGIC_CIRCLE", &"ENERGY_SIPHON", &"COMMAND",
]

var _frames: int = 0
var _deck_dir: String = DEFAULT_DECK_DIR
var _out_path: String = DEFAULT_OUT
var _card_db: Node = null


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--decks="):
			_deck_dir = arg.trim_prefix("--decks=")
		elif arg.begins_with("--out="):
			_out_path = arg.trim_prefix("--out=")
	if not _deck_dir.ends_with("/"):
		_deck_dir += "/"


func _process(_delta: float) -> bool:
	# Frame 0 is too early: the autoloads' _ready() has not run yet, so CardDatabase is empty.
	_frames += 1
	if _frames < 2:
		return false
	_run()
	return true


func _run() -> void:
	_card_db = root.get_node_or_null("CardDatabase")
	if _card_db == null:
		printerr("deck_stats: CardDatabase autoload not found")
		quit(1)
		return

	var decks: Array[Dictionary] = _load_decks(_deck_dir)
	if decks.is_empty():
		printerr("deck_stats: no decks found in %s" % _deck_dir)
		quit(1)
		return

	var rows: Array[Dictionary] = []
	for entry: Dictionary in decks:
		rows.append(_analyze_deck(entry["file"], entry["deck"]))

	var payload: Dictionary = {
		"deck_dir": _deck_dir,
		"deck_count": rows.size(),
		"card_db_size": _card_db.get_all_cards().size(),
		"decks": rows,
		"cross_deck": _cross_deck(rows),
		"faction_rollup": _faction_rollup(rows),
	}
	_write_json(_out_path, payload)
	print("deck_stats: analyzed %d decks from %s -> %s" % [rows.size(), _deck_dir, _out_path])
	quit(0)


# ---------------------------------------------------------------------------
# Loading
# ---------------------------------------------------------------------------

## Returns [{file: String, deck: DeckDefinition}], sorted by filename for stable output.
func _load_decks(dir_path: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		printerr("deck_stats: cannot open %s" % dir_path)
		return out
	var names: Array[String] = []
	for entry: String in dir.get_files():
		if entry.ends_with(".tres"):
			names.append(entry)
	names.sort()
	for entry: String in names:
		var res: Resource = load(dir_path + entry)
		if res is DeckDefinition:
			out.append({"file": entry, "deck": res})
		else:
			push_warning("deck_stats: %s is not a DeckDefinition" % entry)
	return out


# ---------------------------------------------------------------------------
# Per-deck analysis
# ---------------------------------------------------------------------------

func _analyze_deck(file_name: String, deck: DeckDefinition) -> Dictionary:
	# Resolve every copy. Cards are counted per copy (a 5-of contributes 5×) because that is what
	# the deck actually draws; unique-card metrics are tracked separately alongside.
	var cards: Array[CardDefinition] = []
	var missing: Array[String] = []
	for cid: StringName in deck.card_ids:
		var card: CardDefinition = _card_db.get_card(cid)
		if card == null:
			missing.append(String(cid))
			continue
		cards.append(card)

	var copies: Dictionary = {}          # StringName -> int
	for cid: StringName in deck.card_ids:
		copies[cid] = int(copies.get(cid, 0)) + 1

	var by_class: Dictionary = {}        # class int -> copy count
	var by_rarity: Dictionary = {}
	var by_faction: Dictionary = {}
	var living_vec: Array[int] = [0, 0, 0]

	var creatures: Array[CardDefinition] = []
	var gear: Array[CardDefinition] = []
	var specials: Array[CardDefinition] = []

	for card: CardDefinition in cards:
		by_class[card.card_class] = int(by_class.get(card.card_class, 0)) + 1
		by_rarity[card.rarity] = int(by_rarity.get(card.rarity, 0)) + 1
		by_faction[card.faction] = int(by_faction.get(card.faction, 0)) + 1
		match card.card_class:
			TCGConst.CardClass.ICON, TCGConst.CardClass.MINION:
				creatures.append(card)
				living_vec[card.living_type] += 1
			TCGConst.CardClass.GEAR:
				gear.append(card)
			TCGConst.CardClass.SPECIAL:
				specials.append(card)

	var row: Dictionary = {
		"file": file_name,
		"deck_name": deck.deck_name,
		"card_count": deck.card_ids.size(),
		"resolved_count": cards.size(),
		"missing_card_ids": missing,
		"unique_cards": copies.size(),
		"faction": _dominant_faction(by_faction),
		"faction_name": CoreEnums.GUILD_DISPLAY_NAMES.get(_dominant_faction(by_faction), "?"),
		"legality": _legality(deck),
		"composition": _composition(by_class, by_rarity, copies),
		"living_vector": {
			"living": living_vec[0], "undead": living_vec[1], "mech": living_vec[2],
			"undead_share": _safe_div(living_vec[1], creatures.size()),
		},
	}
	row.merge(_creature_stats(creatures))
	row.merge(_tempo(creatures))
	row.merge(_elements(creatures, specials))
	row.merge(_keywords(cards))
	row.merge(_gear_package(gear))
	row.merge(_specials_package(specials))
	row.merge(_exposure(creatures, living_vec))
	row.merge(_defense_profile(creatures))
	row.merge(_offense_profile(creatures))
	return row


func _dominant_faction(by_faction: Dictionary) -> int:
	var best: int = -1
	var best_n: int = -1
	for f: int in by_faction:
		if int(by_faction[f]) > best_n:
			best_n = int(by_faction[f])
			best = f
	return best


## Runs the shipped validator plus the deck builder's stricter caps, so a "legal" deck here is one
## a player could actually assemble in the Deck Editor.
func _legality(deck: DeckDefinition) -> Dictionary:
	var result: Dictionary = deck.validate(TCGConst.DeckMode.STANDARD, _card_db)
	var icons: int = 0
	var minions: int = 0
	for cid: StringName in deck.card_ids:
		var card: CardDefinition = _card_db.get_card(cid)
		if card == null:
			continue
		if card.card_class == TCGConst.CardClass.ICON:
			icons += 1
		elif card.card_class == TCGConst.CardClass.MINION:
			minions += 1
	var builder_errors: Array[String] = []
	# Mirrors deck_builder_controller.gd MAX_ICONS / MAX_MINIONS.
	if icons > 6:
		builder_errors.append("%d Icons exceeds the builder cap of 6" % icons)
	if minions > 20:
		builder_errors.append("%d Minions exceeds the builder cap of 20" % minions)
	return {
		"valid": bool(result["valid"]) and builder_errors.is_empty(),
		"errors": result["errors"],
		"builder_errors": builder_errors,
	}


func _composition(by_class: Dictionary, by_rarity: Dictionary, copies: Dictionary) -> Dictionary:
	var copy_hist: Dictionary = {}  # copies-of-a-card -> how many distinct cards run that many
	for cid: StringName in copies:
		var n: String = str(copies[cid])
		copy_hist[n] = int(copy_hist.get(n, 0)) + 1
	return {
		"composition": {
			"icons": int(by_class.get(TCGConst.CardClass.ICON, 0)),
			"minions": int(by_class.get(TCGConst.CardClass.MINION, 0)),
			"gear": int(by_class.get(TCGConst.CardClass.GEAR, 0)),
			"specials": int(by_class.get(TCGConst.CardClass.SPECIAL, 0)),
		},
		"rarity_mix": {
			"common": int(by_rarity.get(CoreEnums.Rarity.COMMON, 0)),
			"odd": int(by_rarity.get(CoreEnums.Rarity.ODD, 0)),
			"rare": int(by_rarity.get(CoreEnums.Rarity.RARE, 0)),
			"exotic": int(by_rarity.get(CoreEnums.Rarity.EXOTIC, 0)),
		},
		"copy_histogram": copy_hist,
	}


# ---------------------------------------------------------------------------
# Statlines
# ---------------------------------------------------------------------------

## Copy-weighted creature statlines, both printed and stance-effective.
##
## Stance-effective damage is `attack + attack_ability.damage_modifier` (what the creature swings
## for in ATTACK stance before gear/auras/buffs), and stance-effective shield is
## `defense + defense_ability.shield_modifier`. HP-scaler keywords are excluded from the damage
## figure because their contribution is board-state dependent, not printable — they are counted
## separately under keyword tech.
func _creature_stats(creatures: Array[CardDefinition]) -> Dictionary:
	var groups: Dictionary = {
		"all": creatures,
		"icons": creatures.filter(func(c: CardDefinition) -> bool: return c.card_class == TCGConst.CardClass.ICON),
		"minions": creatures.filter(func(c: CardDefinition) -> bool: return c.card_class == TCGConst.CardClass.MINION),
	}
	var out: Dictionary = {}
	for key: String in groups:
		var list: Array = groups[key]
		var hp: int = 0
		var atk: int = 0
		var dfn: int = 0
		var spd: int = 0
		var eff_dmg_total: int = 0
		var eff_shd_total: int = 0
		var eff_spd_total: int = 0
		var hit_sizes: Array[int] = []
		for card: CardDefinition in list:
			hp += card.hp
			atk += card.attack
			dfn += card.defense
			spd += card.speed
			var eff_dmg: int = card.attack + (card.attack_ability.damage_modifier if card.attack_ability else 0)
			var eff_shd: int = card.defense + (card.defense_ability.shield_modifier if card.defense_ability else 0)
			var eff_spd: int = card.speed + (card.attack_ability.speed_modifier if card.attack_ability else 0)
			eff_dmg_total += eff_dmg
			eff_shd_total += eff_shd
			eff_spd_total += eff_spd
			hit_sizes.append(eff_dmg)
		var n: int = list.size()
		out["stats_" + key] = {
			"count": n,
			"hp_total": hp, "hp_mean": _safe_div(hp, n),
			"attack_total": atk, "attack_mean": _safe_div(atk, n),
			"defense_total": dfn, "defense_mean": _safe_div(dfn, n),
			"speed_total": spd, "speed_mean": _safe_div(spd, n),
			"eff_damage_total": eff_dmg_total, "eff_damage_mean": _safe_div(eff_dmg_total, n),
			"eff_shield_total": eff_shd_total, "eff_shield_mean": _safe_div(eff_shd_total, n),
			"eff_speed_total": eff_spd_total, "eff_speed_mean": _safe_div(eff_spd_total, n),
			# Total damage output per combat phase if every body swung at its effective speed.
			"damage_per_phase": _damage_per_phase(list),
		}
		if key == "all":
			hit_sizes.sort()
			out["hit_size"] = {
				"mean": _safe_div(eff_dmg_total, n),
				"median": (float(hit_sizes[n / 2]) if n > 0 else 0.0),
				"min": (hit_sizes[0] if n > 0 else 0),
				"max": (hit_sizes[n - 1] if n > 0 else 0),
				# Defense reductions are per-step ROUNDED UP (DamagePipeline._reduce), so a hit
				# never rounds to nothing: h=1 behind two stacked 50% resists still lands for 1.
				# What survives is a rounding BONUS for small hits — the share of a hit's value
				# retained behind two 50% resists is ceil(ceil(h/2)/2)/h, which is 100% at h=1,
				# 50% at h=2 and tends to 25% as h grows. Averaged over the deck's creatures this
				# is the "how much does my damage actually keep against a resistant board" number;
				# a low value means big hits (efficient per point, but each resist step costs more),
				# a high value means the deck is wide and small and the round-up is carrying it.
				#
				# This replaced share_annihilated_by_two_resists, which measured the old
				# int()-truncating chain and is now identically zero by construction.
				"two_resist_retention": _safe_div(
					hit_sizes.reduce(func(acc: float, h: int) -> float:
						return acc + (float(int(ceil(ceil(float(h) * 0.5) * 0.5))) / float(h) if h > 0 else 0.0), 0.0), n),
			}
	return out


## Sum over creatures of (effective attack-stance damage × effective speed) — the deck's raw
## per-phase ceiling if every body were awake, in ATTACK stance, and unblocked.
func _damage_per_phase(list: Array) -> int:
	var total: int = 0
	for card: CardDefinition in list:
		var dmg: int = card.attack + (card.attack_ability.damage_modifier if card.attack_ability else 0)
		var spd: int = maxi(1, card.speed + (card.attack_ability.speed_modifier if card.attack_ability else 0))
		total += dmg * spd
	return total


# ---------------------------------------------------------------------------
# Tempo
# ---------------------------------------------------------------------------

## Spawn-point economics. Gear and Specials cost 0 spawn points, so only creatures compete for the
## 3 points a turn (SPAWN_POINTS_PER_TURN), and unspent points do not carry.
func _tempo(creatures: Array[CardDefinition]) -> Dictionary:
	var total_cost: int = 0
	var cost_hist: Dictionary = {}
	for card: CardDefinition in creatures:
		var cost: int = TCGConst.SPAWN_COST_ICON
		if card.card_class != TCGConst.CardClass.ICON:
			cost = TCGConst.SPAWN_COST_MINION_COMMON if card.rarity == CoreEnums.Rarity.COMMON \
				else TCGConst.SPAWN_COST_MINION_ODD
		total_cost += cost
		cost_hist[str(cost)] = int(cost_hist.get(str(cost), 0)) + 1
	var n: int = creatures.size()
	return {
		"tempo": {
			"total_spawn_cost": total_cost,
			"mean_spawn_cost": _safe_div(total_cost, n),
			"cost_histogram": cost_hist,
			# Turns of 3 spawn points needed to deploy the whole creature package.
			"turns_to_deploy": _safe_div(total_cost, TCGConst.SPAWN_POINTS_PER_TURN),
			# Bodies landable on an average turn at 3 points.
			"bodies_per_turn": (TCGConst.SPAWN_POINTS_PER_TURN / _safe_div(total_cost, n)) if n > 0 and total_cost > 0 else 0.0,
		}
	}


# ---------------------------------------------------------------------------
# Elements & attack types
# ---------------------------------------------------------------------------

func _elements(creatures: Array[CardDefinition], specials: Array[CardDefinition]) -> Dictionary:
	var atk_elem: Dictionary = {}
	var def_elem: Dictionary = {}
	var special_elem: Dictionary = {}
	var atk_type: Dictionary = {}
	# Expected element stacks applied per landed attack-stance hit: chance × stacks.
	var stack_pressure: Dictionary = {}
	var physical_attackers: int = 0
	var melee_attackers: int = 0

	for card: CardDefinition in creatures:
		var ab: CardAbility = card.attack_ability
		var elem: int = ab.element if ab else CoreEnums.ElementType.PHYSICAL
		var atype: int = ab.attack_type if ab else CoreEnums.AttackType.MELEE
		atk_elem[str(elem)] = int(atk_elem.get(str(elem), 0)) + 1
		atk_type[str(atype)] = int(atk_type.get(str(atype), 0)) + 1
		if elem == CoreEnums.ElementType.PHYSICAL:
			physical_attackers += 1
		if atype == CoreEnums.AttackType.MELEE:
			melee_attackers += 1
		if ab != null and ab.elemental_chance > 0:
			var expected: float = (float(ab.elemental_chance) / 100.0) * float(maxi(1, ab.stack_count))
			stack_pressure[str(elem)] = float(stack_pressure.get(str(elem), 0.0)) + expected
		var dab: CardAbility = card.defense_ability
		var delem: int = dab.element if dab else CoreEnums.ElementType.PHYSICAL
		def_elem[str(delem)] = int(def_elem.get(str(delem), 0)) + 1

	for card: CardDefinition in specials:
		var sab: CardAbility = card.get_special_ability()
		var selem: int = sab.element if sab else CoreEnums.ElementType.PHYSICAL
		special_elem[str(selem)] = int(special_elem.get(str(selem), 0)) + 1

	var n: int = creatures.size()
	return {
		"elements": {
			"attack_histogram": atk_elem,
			"defense_histogram": def_elem,
			"special_histogram": special_elem,
			"expected_stacks_per_hit": stack_pressure,
			"total_stack_pressure": _sum_values(stack_pressure),
		},
		"attack_types": {
			"histogram": atk_type,
			"melee_share": _safe_div(melee_attackers, n),
			# Undead bodies innately halve PHYSICAL damage only, so a deck's physical share is
			# exactly its exposure to that resist. RESIST_MELEE / DUELIST key off melee_share.
			"physical_share": _safe_div(physical_attackers, n),
		},
	}


# ---------------------------------------------------------------------------
# Keywords
# ---------------------------------------------------------------------------

## Copy-weighted keyword counts. Mirrors TCGCardInstance.has_intrinsic_keyword(): the card's own
## keywords array plus the keyword named by each of its attack / defense / class / gear / special
## abilities. Gear keywords count too because equipping grants them to the holder.
func _keywords(cards: Array[CardDefinition]) -> Dictionary:
	var counts: Dictionary = {}
	for card: CardDefinition in cards:
		var seen: Dictionary = {}
		for kw: StringName in card.keywords:
			seen[kw] = true
		for ab: CardAbility in [card.attack_ability, card.defense_ability, card.passive_ability,
				card.gear_ability, card.special_ability]:
			if ab != null and ab.keyword != &"":
				seen[ab.keyword] = true
		for kw: StringName in seen:
			counts[String(kw)] = int(counts.get(String(kw), 0)) + 1

	return {
		"keywords": counts,
		"keyword_tech": {
			"defensive": _count_group(counts, DEFENSIVE_KEYWORDS),
			"offensive": _count_group(counts, OFFENSIVE_KEYWORDS),
			"hp_scalers": _count_group(counts, HP_SCALER_KEYWORDS),
			"sustain": _count_group(counts, SUSTAIN_KEYWORDS),
			"auras": _count_group(counts, AURA_KEYWORDS),
		},
		"keyword_tech_totals": {
			"defensive": _sum_group(counts, DEFENSIVE_KEYWORDS),
			"offensive": _sum_group(counts, OFFENSIVE_KEYWORDS),
			"hp_scalers": _sum_group(counts, HP_SCALER_KEYWORDS),
			"sustain": _sum_group(counts, SUSTAIN_KEYWORDS),
			"auras": _sum_group(counts, AURA_KEYWORDS),
		},
	}


func _count_group(counts: Dictionary, group: Array[StringName]) -> Dictionary:
	var out: Dictionary = {}
	for kw: StringName in group:
		var n: int = int(counts.get(String(kw), 0))
		if n > 0:
			out[String(kw)] = n
	return out


func _sum_group(counts: Dictionary, group: Array[StringName]) -> int:
	var total: int = 0
	for kw: StringName in group:
		total += int(counts.get(String(kw), 0))
	return total


# ---------------------------------------------------------------------------
# Gear & specials
# ---------------------------------------------------------------------------

## What the gear package can add once equipped. Gear stats bake straight into the holder's
## current_attack / base_shield / max_hp / current_speed (TCGCardInstance._apply_gear_stat_bonuses),
## so these sum directly onto the board's statline.
func _gear_package(gear: Array[CardDefinition]) -> Dictionary:
	var hp: int = 0
	var atk: int = 0
	var dfn: int = 0
	var spd: int = 0
	var potions: int = 0
	var by_subclass: Dictionary = {}
	var elements: Dictionary = {}
	for card: CardDefinition in gear:
		hp += card.hp
		atk += card.attack
		dfn += card.defense
		spd += card.speed
		var sub: String = card.subclass.to_lower()
		by_subclass[sub] = int(by_subclass.get(sub, 0)) + 1
		if sub == "potion":
			potions += 1
		var ab: CardAbility = card.get_gear_ability()
		if ab != null and ab.element != CoreEnums.ElementType.PHYSICAL:
			elements[str(ab.element)] = int(elements.get(str(ab.element), 0)) + 1
	return {
		"gear_package": {
			"count": gear.size(),
			"potions": potions,
			"by_subclass": by_subclass,
			"stat_totals": {"hp": hp, "attack": atk, "defense": dfn, "speed": spd},
			# A non-physical weapon overrides the holder's ATTACK-stance element entirely
			# (TCGCardInstance.get_element_for_stance precedence).
			"element_granting": elements,
		}
	}


func _specials_package(specials: Array[CardDefinition]) -> Dictionary:
	var by_target: Dictionary = {}
	var dmg: int = 0
	var heal: int = 0
	var splash: int = 0
	for card: CardDefinition in specials:
		by_target[str(card.special_target_type)] = int(by_target.get(str(card.special_target_type), 0)) + 1
		if card.splash_radius > 0:
			splash += 1
		var ab: CardAbility = card.get_special_ability()
		if ab != null:
			if ab.damage_modifier > 0:
				dmg += ab.damage_modifier
			if ab.element == CoreEnums.ElementType.HEAL:
				heal += 1
	return {
		"specials_package": {
			"count": specials.size(),
			"by_target_type": by_target,
			"authored_damage_modifier_total": dmg,
			"heal_specials": heal,
			"splash_specials": splash,
		}
	}


# ---------------------------------------------------------------------------
# Matchup exposure
# ---------------------------------------------------------------------------

## Two-sided Undead accounting. An Undead body halves incoming PHYSICAL (RESIST_MULT_UNDEAD_PHYSICAL
## = 0.5) and is immune to POISON, but takes HEAL-element hits as ceil(base × 1.5) damage — doubled
## first if the attacker has CHEF_MASTERY. So a deck's Undead count is simultaneously its physical
## armour and its heal liability.
func _exposure(creatures: Array[CardDefinition], living_vec: Array[int]) -> Dictionary:
	var heal_attackers: int = 0
	var poison_attackers: int = 0
	for card: CardDefinition in creatures:
		var ab: CardAbility = card.attack_ability
		if ab == null:
			continue
		if ab.element == CoreEnums.ElementType.HEAL:
			heal_attackers += 1
		elif ab.element == CoreEnums.ElementType.POISON:
			poison_attackers += 1
	return {
		"exposure": {
			"undead_bodies": living_vec[1],
			# What this deck brings AGAINST an Undead opponent.
			"heal_element_attackers": heal_attackers,
			# Wasted entirely into an Undead opponent (they are poison-immune).
			"poison_element_attackers": poison_attackers,
		}
	}


# ---------------------------------------------------------------------------
# Element-resolved offense / defense profiles
#
# These two are the matchup-explanatory pair. `defense_profile` says, per element, what fraction
# of an incoming hit survives this deck's average body; `offense_profile` says, per element, what
# share of this deck's damage is delivered in that element. Multiplying one deck's offense profile
# against another's defense profile gives a static prediction of how much damage actually lands —
# directly comparable to the simulated win rates.
#
# Modelled statically (equipped gear cannot be known ahead of a match, so gear-granted RESIST is
# excluded and noted as an undercount) following DamagePipeline.defense_modifiers order.
# ---------------------------------------------------------------------------

const ALL_ELEMENTS: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]

## Elements ANTIDOTE covers by default when the ability narrows nothing (Constants.ANTIDOTE_ELEMENTS).
const ANTIDOTE_DEFAULT: Array[int] = [
	CoreEnums.ElementType.FIRE, CoreEnums.ElementType.POISON, CoreEnums.ElementType.FROST,
]


## Finds the first ability on this card whose keyword matches, mirroring
## TCGCardInstance.find_ability_with_keyword's search over the card's own abilities. Equipped gear
## is deliberately out of scope here — it is not knowable before a match is played.
func _find_ability(card: CardDefinition, keyword: StringName) -> CardAbility:
	for ab: CardAbility in [card.attack_ability, card.defense_ability, card.passive_ability,
			card.gear_ability, card.special_ability]:
		if ab != null and ab.keyword == keyword:
			return ab
	return null


func _has_keyword(card: CardDefinition, keyword: StringName) -> bool:
	if keyword in card.keywords:
		return true
	return _find_ability(card, keyword) != null


## Fraction of a hit of `element` that survives this creature's mitigation chain, as an exact float
## (no int truncation — that is reported separately by hit size). Values above 1.0 mean the "hit"
## is amplified, which happens when a HEAL-element attack strikes an Undead body.
func _survival_fraction(card: CardDefinition, element: int, is_melee: bool) -> float:
	var undead: bool = card.living_type == CoreEnums.LivingType.UNDEAD

	# Full immunities and reversals pre-empt the chain (TCGMatchManager steps 7-8c).
	if element == CoreEnums.ElementType.POISON:
		if _has_keyword(card, &"ROTBORN"):
			return -1.0  # transmuted into healing
		if undead:
			return 0.0
	if element == CoreEnums.ElementType.FIRE and _has_keyword(card, &"FIRE_IMMUNE"):
		return 0.0
	if element == CoreEnums.ElementType.HEAL:
		if undead:
			# Heal reverses into damage vs Undead: ceil(base * 1.5), or ×2 first vs CHEF_MASTERY.
			return 0.0 if _has_keyword(card, &"TWILIGHT_WARD") else 1.5
		return 0.0  # heals or no-ops; never damage

	var f: float = 1.0
	if element == CoreEnums.ElementType.FIRE and _has_keyword(card, &"HIGH_HEAT"):
		f *= 0.5
	if undead and element == CoreEnums.ElementType.PHYSICAL:
		f *= 0.5
	var resist: CardAbility = _find_ability(card, &"RESIST")
	# Element-matched: a RESIST naming MAGIC does nothing at all against a PHYSICAL hit.
	if resist != null and resist.element == element:
		f *= 1.0 - resist.get_resist_fraction()
	var resist_all: CardAbility = _find_ability(card, &"RESIST_ALL")
	if resist_all != null:
		f *= 1.0 - resist_all.get_resist_fraction()
	if is_melee:
		var resist_melee: CardAbility = _find_ability(card, &"RESIST_MELEE")
		if resist_melee != null:
			f *= 1.0 - resist_melee.get_resist_fraction()
		if _has_keyword(card, &"DUELIST") and _has_keyword(card, &"PARRY"):
			f *= 0.5
	var antidote: CardAbility = _find_ability(card, &"ANTIDOTE")
	if antidote != null:
		var covered: Array = antidote.elemental_resistances
		var elements: Array = ANTIDOTE_DEFAULT if covered.is_empty() else covered
		if element in elements:
			f *= 0.5
	return f


## Mean dodge chance across the deck's creatures — a flat multiplier on all expected incoming
## damage, independent of element.
func _mean_dodge(creatures: Array[CardDefinition]) -> float:
	var total: float = 0.0
	for card: CardDefinition in creatures:
		var ab: CardAbility = _find_ability(card, &"DODGE")
		if ab != null:
			total += float(ab.get_dodge_pct()) / 100.0
	return _safe_div(total, creatures.size())


func _defense_profile(creatures: Array[CardDefinition]) -> Dictionary:
	var melee: Dictionary = {}
	var ranged: Dictionary = {}
	var resist_coverage: Dictionary = {}
	var immune: Dictionary = {}
	for element: int in ALL_ELEMENTS:
		var m_total: float = 0.0
		var r_total: float = 0.0
		var immune_n: int = 0
		for card: CardDefinition in creatures:
			var mf: float = _survival_fraction(card, element, true)
			var rf: float = _survival_fraction(card, element, false)
			if mf <= 0.0:
				immune_n += 1
			m_total += maxf(mf, 0.0)
			r_total += maxf(rf, 0.0)
		melee[str(element)] = _safe_div(m_total, creatures.size())
		ranged[str(element)] = _safe_div(r_total, creatures.size())
		immune[str(element)] = immune_n

	for card: CardDefinition in creatures:
		var resist: CardAbility = _find_ability(card, &"RESIST")
		if resist != null:
			var key: String = str(resist.element)
			resist_coverage[key] = int(resist_coverage.get(key, 0)) + 1

	return {
		"defense_profile": {
			"survival_vs_melee": melee,
			"survival_vs_ranged": ranged,
			"immune_bodies": immune,
			# Which elements this deck's element-matched RESIST abilities actually name. A RESIST is
			# worth nothing against any element outside this set.
			"resist_element_coverage": resist_coverage,
			"resist_all_bodies": creatures.filter(func(c: CardDefinition) -> bool: return _find_ability(c, &"RESIST_ALL") != null).size(),
			"resist_melee_bodies": creatures.filter(func(c: CardDefinition) -> bool: return _find_ability(c, &"RESIST_MELEE") != null).size(),
			"antidote_bodies": creatures.filter(func(c: CardDefinition) -> bool: return _find_ability(c, &"ANTIDOTE") != null).size(),
			"mean_dodge": _mean_dodge(creatures),
		}
	}


## Share of the deck's attack-stance damage delivered in each element, and how much of it is melee
## (the only kind RESIST_MELEE and DUELIST answer).
func _offense_profile(creatures: Array[CardDefinition]) -> Dictionary:
	var by_element: Dictionary = {}
	var melee_damage: int = 0
	var total_damage: int = 0
	for card: CardDefinition in creatures:
		var ab: CardAbility = card.attack_ability
		var element: int = ab.element if ab else CoreEnums.ElementType.PHYSICAL
		var dmg: int = card.attack + (ab.damage_modifier if ab else 0)
		by_element[str(element)] = float(by_element.get(str(element), 0.0)) + float(dmg)
		total_damage += dmg
		if ab == null or ab.attack_type == CoreEnums.AttackType.MELEE:
			melee_damage += dmg
	var shares: Dictionary = {}
	for key: String in by_element:
		shares[key] = _safe_div(float(by_element[key]), total_damage)
	return {
		"offense_profile": {
			"damage_by_element": by_element,
			"damage_share_by_element": shares,
			"total_damage": total_damage,
			"melee_damage_share": _safe_div(melee_damage, total_damage),
		}
	}


# ---------------------------------------------------------------------------
# Cross-deck aggregation
# ---------------------------------------------------------------------------

## Scalar metrics compared across all decks: rank table + z-score so outliers self-identify.
const CROSS_METRICS: Array[Dictionary] = [
	{"key": "stats_all.hp_total", "label": "Total creature HP"},
	{"key": "stats_all.eff_damage_total", "label": "Total attack-stance damage"},
	{"key": "stats_all.eff_shield_total", "label": "Total defense-stance shield"},
	{"key": "stats_all.eff_speed_total", "label": "Total effective speed"},
	{"key": "stats_all.damage_per_phase", "label": "Damage per full combat phase"},
	{"key": "stats_all.hp_mean", "label": "Mean creature HP"},
	{"key": "stats_all.eff_damage_mean", "label": "Mean attack-stance damage"},
	{"key": "hit_size.median", "label": "Median hit size"},
	{"key": "hit_size.two_resist_retention", "label": "Damage retained behind two stacked 50% resists"},
	{"key": "tempo.total_spawn_cost", "label": "Total spawn cost"},
	{"key": "tempo.mean_spawn_cost", "label": "Mean spawn cost"},
	{"key": "elements.total_stack_pressure", "label": "Expected element stacks per hit"},
	{"key": "attack_types.melee_share", "label": "Melee share"},
	{"key": "attack_types.physical_share", "label": "Physical-element share"},
	{"key": "living_vector.undead_share", "label": "Undead share"},
	{"key": "keyword_tech_totals.defensive", "label": "Defensive keyword count"},
	{"key": "keyword_tech_totals.offensive", "label": "Offensive keyword count"},
	{"key": "keyword_tech_totals.hp_scalers", "label": "HP-scaler keyword count"},
	{"key": "keyword_tech_totals.sustain", "label": "Sustain keyword count"},
	{"key": "keyword_tech_totals.auras", "label": "Aura keyword count"},
	{"key": "gear_package.stat_totals.hp", "label": "Gear HP granted"},
	{"key": "gear_package.stat_totals.attack", "label": "Gear attack granted"},
	{"key": "gear_package.stat_totals.defense", "label": "Gear shield granted"},
]


func _cross_deck(rows: Array[Dictionary]) -> Dictionary:
	var out: Dictionary = {}
	for metric: Dictionary in CROSS_METRICS:
		var key: String = metric["key"]
		var values: Array[float] = []
		for row: Dictionary in rows:
			values.append(_dig(row, key))
		var mean: float = _mean(values)
		var sd: float = _stddev(values, mean)
		var entries: Array[Dictionary] = []
		for i: int in range(rows.size()):
			entries.append({
				"deck": rows[i]["deck_name"],
				"file": rows[i]["file"],
				"value": values[i],
				"z": (0.0 if sd == 0.0 else (values[i] - mean) / sd),
			})
		entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["value"] > b["value"])
		out[key] = {"label": metric["label"], "mean": mean, "stddev": sd, "ranked": entries}
	return out


func _faction_rollup(rows: Array[Dictionary]) -> Dictionary:
	var groups: Dictionary = {}  # faction int -> Array[Dictionary]
	for row: Dictionary in rows:
		var f: int = row["faction"]
		if not groups.has(f):
			groups[f] = []
		groups[f].append(row)
	var out: Dictionary = {}
	for f: int in groups:
		var members: Array = groups[f]
		var metrics: Dictionary = {}
		for metric: Dictionary in CROSS_METRICS:
			var key: String = metric["key"]
			var values: Array[float] = []
			for row: Dictionary in members:
				values.append(_dig(row, key))
			metrics[key] = _mean(values)
		out[str(f)] = {
			"faction_name": CoreEnums.GUILD_DISPLAY_NAMES.get(f, "?"),
			"deck_count": members.size(),
			"decks": members.map(func(r: Dictionary) -> String: return r["deck_name"]),
			"means": metrics,
		}
	return out


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

## Reads a dotted path ("stats_all.hp_total") out of a nested Dictionary as a float. Returns 0.0
## for any missing segment so a new metric can be added without crashing on older rows.
func _dig(row: Dictionary, path: String) -> float:
	var node: Variant = row
	for part: String in path.split("."):
		if typeof(node) != TYPE_DICTIONARY or not (node as Dictionary).has(part):
			return 0.0
		node = (node as Dictionary)[part]
	return float(node) if typeof(node) in [TYPE_INT, TYPE_FLOAT] else 0.0


func _safe_div(num: float, den: float) -> float:
	return 0.0 if den == 0.0 else num / den


func _sum_values(d: Dictionary) -> float:
	var total: float = 0.0
	for k: Variant in d:
		total += float(d[k])
	return total


func _mean(values: Array[float]) -> float:
	if values.is_empty():
		return 0.0
	var total: float = 0.0
	for v: float in values:
		total += v
	return total / float(values.size())


func _stddev(values: Array[float], mean: float) -> float:
	if values.size() < 2:
		return 0.0
	var acc: float = 0.0
	for v: float in values:
		acc += (v - mean) * (v - mean)
	return sqrt(acc / float(values.size()))


func _write_json(path: String, payload: Dictionary) -> void:
	var abs_dir: String = path.get_base_dir()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(abs_dir))
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		printerr("deck_stats: cannot write %s" % path)
		quit(1)
		return
	f.store_string(JSON.stringify(payload, "  "))
	f.close()

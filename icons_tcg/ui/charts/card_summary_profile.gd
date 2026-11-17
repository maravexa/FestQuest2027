## CardSummaryProfile — the presentation-layer combat overview of a creature CardDefinition: its
## per-stance effective stats, a Damage Potential and an evasion-aware Defense Rating, the elements it
## fights with, and the stat ranges it can flex between. One source of truth shared by the card-summary
## panel and the card-comparison view so both score cards identically.
##
## The per-stance BASE numbers come from the shared CardStatProfile kernel (the same gear/aura-free
## attack/shield/speed formula the Icons & Minions creature, IconsTD tower and Empire Icon unit use), so
## this never re-derives the stance math — it adds the HP/element/derived-score layer the summary needs.
## No board context is available for a static card, so auras / gear / element debuffs are excluded.
class_name CardSummaryProfile
extends RefCounted

## Reference "typical hit" used to value evasion in Defense Rating — dodging/burrowing avoids whole
## attacks, so their worth scales with a representative incoming hit rather than with raw shield (which
## is why a 0-shield, high-dodge wall must still score as defensive). Tuned to a mid attack value.
const REFERENCE_HIT: float = 4.0
const DODGE_CAP: float = 0.95
const RESIST_CAP: float = 0.9

var card_name: String = ""
var faction: int = 0
var rarity: int = 0
var living_type: int = 0
var card_class: int = 0
var subclass: String = ""

## Per-stance effective stats: { "atk", "shd", "spd", "hp" (int), "element", "attack_type" (int) }.
var attack_stance: Dictionary = {}
var defense_stance: Dictionary = {}

var damage_potential: float = 0.0      ## attack-stance atk × spd — burst output per combat phase
var defense_rating: float = 0.0        ## shield + evasion/resist mitigation (+ burrow); see _compute_defense
var defense_breakdown: String = ""     ## human-readable explanation of the rating

var atk_range: Vector2i = Vector2i.ZERO  ## min..max effective attack across the two stances
var shd_range: Vector2i = Vector2i.ZERO  ## min..max effective shield across the two stances
var spd_range: Vector2i = Vector2i.ZERO
var hp_value: int = 0                     ## max HP (base + the larger stance health_modifier)

var dodge_pct: int = 0
var resist_frac: float = 0.0
var has_burrow: bool = false

## Balance-audit metrics (TCGDeckMetrics — the same formulas the deck pillar strip / Deck Stats
## tab aggregate, so a card's numbers here sum to its deck's numbers there).
## Spawn points to play the card: Icon 3; Minion 1 (Common) / 2; Gear and Special 0 (Common) /
## 1 (Odd) / 2 (Rare, Exotic). See TCGDeckMetrics.spawn_cost.
var spawn_cost: int = 0
var two_resist_retention: float = 0.0  ## share of its attack-stance hit kept vs two stacked 50% resists
var stack_pressure: float = 0.0        ## expected element stacks applied per landed hit
var stack_element: int = -1            ## the element those stacks are, or -1 when none
## Keyword-tech bucket memberships: bucket key ("offensive"/"defensive"/"auras"/"sustain"/
## "hp_scalers") -> Array[String] of the card's matching keywords. Empty when no tech.
var keyword_buckets: Dictionary = {}
## Fraction of an incoming hit that survives this card's mitigation, per element (index = element
## enum, ×1 scale; >1 = amplified, e.g. HEAL into an Undead body). Melee and ranged separately.
var survival_vs_melee: Array[float] = []
var survival_vs_ranged: Array[float] = []

## The elements the creature fights with — attack-stance then defense-stance — each
## { "element": int, "color": Color, "label": String }. Two same-coloured chips read as a mono element.
var stance_elements: Array = []

## Builds a profile from a creature definition. Gear/Special cards have no stance pair, so callers
## should gate on is_creature(); this still returns a populated-but-degenerate profile for them.
static func from_definition(def: CardDefinition) -> CardSummaryProfile:
	var p := CardSummaryProfile.new()
	if def == null:
		return p
	p.card_name = def.card_name
	p.faction = def.faction
	p.rarity = def.rarity
	p.living_type = def.living_type
	p.card_class = def.card_class
	p.subclass = def.subclass

	p.attack_stance = p._stance_stats(def, def.attack_ability, Constants.Stance.ATTACK)
	p.defense_stance = p._stance_stats(def, def.defense_ability, Constants.Stance.DEFENSE)

	p.damage_potential = float(p.attack_stance["atk"]) * float(p.attack_stance["spd"])
	p.atk_range = p._range(p.attack_stance["atk"], p.defense_stance["atk"])
	p.shd_range = p._range(p.attack_stance["shd"], p.defense_stance["shd"])
	p.spd_range = p._range(p.attack_stance["spd"], p.defense_stance["spd"])
	p.hp_value = maxi(int(p.attack_stance["hp"]), int(p.defense_stance["hp"]))

	p._gather_defense_keywords(def)
	p._compute_defense()
	p._gather_elements(def)
	p._gather_audit_metrics(def)
	return p

## The per-card slice of the balance-audit metrics, delegated to TCGDeckMetrics so this card's
## numbers agree with every deck-level aggregate built from it.
func _gather_audit_metrics(def: CardDefinition) -> void:
	spawn_cost = TCGDeckMetrics.spawn_cost(def)
	two_resist_retention = TCGDeckMetrics.two_resist_retention(int(attack_stance.get("atk", 0)))
	stack_pressure = TCGDeckMetrics.expected_stacks_per_hit(def)
	stack_element = int(attack_stance.get("element", -1)) if stack_pressure > 0.0 else -1
	keyword_buckets = TCGDeckMetrics.keyword_buckets_for_card(def)
	survival_vs_melee = []
	survival_vs_ranged = []
	for element: int in TCGDeckMetrics.ALL_ELEMENTS:
		survival_vs_melee.append(TCGDeckMetrics.survival_fraction(def, element, true))
		survival_vs_ranged.append(TCGDeckMetrics.survival_fraction(def, element, false))

## Effective stats in one stance. The atk/shd/spd numbers come straight from the shared CardStatProfile
## kernel plus TCG authored damage limits; HP folds in the stance ability's health_modifier (max-HP raiser);
## element / attack_type come from that stance's ability.
func _stance_stats(def: CardDefinition, ability: CardAbility, stance: int) -> Dictionary:
	var hp_mod: int = ability.health_modifier if ability != null else 0
	return {
		"atk": DamagePipeline.authored_attack_damage(def, stance, CardStatProfile.attack_for_stance(def, stance)),
		"shd": CardStatProfile.shield_for_stance(def, stance),
		"spd": CardStatProfile.speed_for_stance(def, stance),
		"hp": maxi(0, def.hp + hp_mod),
		"element": ability.element if ability != null else Constants.ElementType.PHYSICAL,
		"attack_type": ability.attack_type if ability != null else Constants.AttackType.MELEE,
	}

func _range(a: int, b: int) -> Vector2i:
	return Vector2i(mini(a, b), maxi(a, b))

## Scans all three abilities for the defensive keywords (DODGE / RESIST family / UNTARGETABLE) and folds them
## into a single dodge %, resist fraction, and burrow flag. Element-gated RESIST and the
## attack-type-gated RESIST_MELEE / RESIST_SPELL only apply to SOME incoming attacks, so they count
## at half weight; RESIST_ALL (any hit) counts fully. Reads keyword_value through the CardAbility accessors, like the engine.
func _gather_defense_keywords(def: CardDefinition) -> void:
	var resist_all: float = 0.0
	var resist_elem: float = 0.0
	var resist_typed: float = 0.0
	for ability: CardAbility in [def.attack_ability, def.defense_ability, def.passive_ability]:
		if ability == null or ability.keyword == &"":
			continue
		match ability.keyword:
			&"DODGE":
				dodge_pct = maxi(dodge_pct, ability.get_dodge_pct())
			&"UNTARGETABLE":
				has_burrow = true
			&"RESIST_ALL":
				resist_all = maxf(resist_all, ability.get_resist_fraction())
			&"RESIST":
				resist_elem = maxf(resist_elem, ability.get_resist_fraction())
			&"RESIST_MELEE", &"RESIST_SPELL":
				# One bucket: the two attack-type resists cover disjoint halves of the attack space at
				# the same half weight, and no card carries both.
				resist_typed = maxf(resist_typed, ability.get_resist_fraction())
	resist_frac = clampf(resist_all + 0.5 * resist_elem + 0.5 * resist_typed, 0.0, RESIST_CAP)

## Defense Rating = (defense-stance shield + dodge-avoided + burrow bonus) ÷ (1 − resist). Evasion is
## valued against REFERENCE_HIT rather than against shield, so a low-shield dodge/burrow wall scores as
## the defensive card it is instead of being undersold by its raw shield (the explicit ask).
func _compute_defense() -> void:
	var shield: float = float(defense_stance.get("shd", 0))
	var dodge_f: float = clampf(float(dodge_pct) / 100.0, 0.0, DODGE_CAP)
	var dodge_bonus: float = dodge_f * REFERENCE_HIT
	var burrow_bonus: float = REFERENCE_HIT * 0.75 if has_burrow else 0.0
	var pre_resist: float = shield + dodge_bonus + burrow_bonus
	defense_rating = pre_resist / (1.0 - resist_frac)

	var parts: Array[String] = ["%d shield" % int(shield)]
	if dodge_pct > 0:
		parts.append("%d%% dodge (+%.1f)" % [dodge_pct, dodge_bonus])
	if has_burrow:
		parts.append("burrow (+%.1f)" % burrow_bonus)
	var line: String = " + ".join(parts)
	if resist_frac > 0.0:
		line += " ÷ %d%% resist" % int(round(resist_frac * 100.0))
	defense_breakdown = "%s = %.1f" % [line, defense_rating]

## The two elements the creature fights with (attack-stance, defense-stance), each with its display
## colour, so the panel can show them as element pips ("double yellow = pure storm").
func _gather_elements(_def: CardDefinition) -> void:
	stance_elements = []
	for entry: Array in [["ATK", attack_stance.get("element", Constants.ElementType.PHYSICAL)],
			["DEF", defense_stance.get("element", Constants.ElementType.PHYSICAL)]]:
		var elem: int = int(entry[1])
		stance_elements.append({
			"element": elem,
			"color": Constants.ELEMENT_COLORS.get(elem, Color("#947A66")),
			"label": "%s %s" % [entry[0], Constants.ElementType.keys()[elem].capitalize()],
		})

## The four windrose/comparison stat values for a stance, in [DMG, SHD, SPD, HP] order.
func stance_values(stance_dict: Dictionary) -> Array:
	return [
		float(stance_dict.get("atk", 0)),
		float(stance_dict.get("shd", 0)),
		float(stance_dict.get("spd", 0)),
		float(stance_dict.get("hp", 0)),
	]

## True for creatures (Icon / Minion) — the only classes with a meaningful two-stance profile.
func is_creature() -> bool:
	return card_class == Constants.CardClass.ICON or card_class == Constants.CardClass.MINION

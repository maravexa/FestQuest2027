## CardDefinition — immutable card template. One per unique card in the game.
## All card data is authored as .tres instances of this resource.
class_name CardDefinition
extends Resource

## The TCG constants script, preloaded DIRECTLY rather than reached through the `Constants` autoload.
##
## This file sits in the compile-time dependency chain of the headless `--script` tools (they
## preload DeckDefinition, which preloads this), and autoload names are not global identifiers while
## a `--script` tool is being compiled — the tool IS the main loop, so it compiles before the autoload
## list is applied. A runtime `Constants.foo()` call in a method body here is a COMPILE error there
## ("Identifier not found: Constants") that takes the whole simulator down with it, while
## `verify_scripts_parse` and the in-editor game both pass. Type annotations like
## `Constants.ElementType` are resolved differently and are fine; CALLS are not.
## See tools/tcg_sim/README.md → "Two gotchas when writing a --script tool".
const _TCGConst = preload("res://autoloads/constants/tcg_constants.gd")

@export_group("Identity")
@export var id: StringName
@export var card_name: String
@export var season: Constants.Season = Constants.Season.S25
@export var rarity: Constants.Rarity = Constants.Rarity.COMMON
@export var card_class: Constants.CardClass = Constants.CardClass.MINION
@export var subclass: String  ## e.g. "Arch Mage", "Pit Fighter" — display field, passive abilities tie to this
@export var faction: Constants.GuildFaction = Constants.GuildFaction.IMPERIAL_LEGION
@export var living_type: Constants.LivingType = Constants.LivingType.LIVING

@export_group("Stats")
@export var hp: int = 1
@export var attack: int = 1
@export var defense: int = 1
@export var speed: int = 1  ## Determines number of turns during combat phase

@export_group("Keywords")
@export var keywords: Array[StringName] = []
## Companion partner card IDs. Cards listed here grant the COMPANION bonus when both are on board.
## Set only on the card that has the COMPANION keyword; the pairing is automatically bidirectional.
@export var companion_partner_ids: Array[StringName] = []

@export_group("Abilities")
@export var attack_ability: CardAbility
@export var defense_ability: CardAbility
@export var passive_ability: CardAbility  ## Tied to subclass. Each subclass has one passive ability.
@export var gear_ability: CardAbility    ## Drives GEAR cards. Holds element/keyword/effect; stat boosts come from the Stats section.
@export var special_ability: CardAbility ## Drives SPECIAL cards. Holds the spell's element, targeting modifiers, and effect text.

@export_group("Collection")
@export var unlock_source: StringName  ## Empty for non-exotics. Character ID for exotics.
@export var creature_tag: StringName  ## For loot table matching: "scraphopper", "bonewraith", etc.

@export_group("Economy")
## Shop cost in doubloons (copper). 0 means "use the rarity default" — see
## get_doubloon_cost(). Set a positive value to give a card a unique price.
@export var doubloon_cost: int = 0
## Zero preserves legacy pricing; authored S25 cards explicitly use 1–5 SP.
@export_range(0, 5) var spawn_point_cost: int = 0

@export_group("Special Targeting")
@export var special_target_type: Constants.SpecialTarget = Constants.SpecialTarget.ALL_ENEMIES
@export var splash_radius: int = 0  ## 0 = no splash, 1 = 1 hop each side, 2 = 2 hops
@export var splash_decay: int = 0   ## Damage reduction per hop. 0 = equal damage to all

@export_group("Art")
@export var art_battle: Texture2D
@export var art_thumbnail: Texture2D
## Authored crop (focal point + zoom) for squared portraits. Optional; null ==
## centered identity crop (today's behavior). Resolved via ArtFocus.make_atlas().
@export var art_focus: ArtFocus

@export_group("3D Model")
## Optional 3D representation for layers that render cards as world objects (Empire Icon RTS,
## a future 3D TCG board, etc.). Both fields are optional and default to "auto": when no
## model_scene is set, shared/util/unit_model_factory.gd builds a primitive from model_shape
## (or, if AUTO, from the card_class) painted with the faction fill + rarity edge colors.
## Additive and non-breaking — every existing card stays valid with the defaults.
## 0 = AUTO (pick from card_class), 1 = CYLINDER, 2 = BOX, 3 = CAPSULE, 4 = SPHERE.
@export_enum("Auto", "Cylinder", "Box", "Capsule", "Sphere") var model_shape: int = 0
## Explicit model override. When set, the factory instances this instead of a primitive.
@export var model_scene: PackedScene
## Optional saved-character override (a CharacterDef id from CharacterRegistry — a developer's
## Save-to-Core character, a mod character, or a built-in playable rig). When set, the factory builds
## that character (base rig + cosmetics + worn loadout) through its injected character builder instead
## of a primitive / model_scene, and this field takes precedence over model_scene. Empty == no
## character. Additive — every existing card stays valid with the default empty id.
@export var model_character_id: StringName = &""

@export_group("Meta")
@export var flavor_text: String
@export var original_csv_id: String  ## Preserved from migration for cross-reference

# ---------------------------------------------------------------------------
# Helper methods
# ---------------------------------------------------------------------------

func is_exotic() -> bool:
	return rarity == Constants.Rarity.EXOTIC

## Effective shop cost in doubloons (copper). Uses the per-card doubloon_cost when set
## (> 0); otherwise falls back to a rarity- and class-based default.
##
## Common/Odd/Rare are priced off a per-rarity base (35 / 80 / 230) with a class premium:
## Minions +8%, Specials +23%, Icons +33% — Gear stays at the base. Exotic is a special
## case set as flat values: Gear is discounted to 555 while Icons (and the other classes)
## hold at 777.
func get_doubloon_cost() -> int:
	if doubloon_cost > 0:
		return doubloon_cost
	if rarity == Constants.Rarity.EXOTIC:
		return 555 if card_class == Constants.CardClass.GEAR else 777
	var base: int
	match rarity:
		Constants.Rarity.ODD:
			base = 80
		Constants.Rarity.RARE:
			base = 230
		_:
			base = 35
	match card_class:
		Constants.CardClass.MINION:
			return roundi(base * 1.08)
		Constants.CardClass.SPECIAL:
			return roundi(base * 1.23)
		Constants.CardClass.ICON:
			return roundi(base * 1.33)
		_:
			return base

func matches_season_filter(seasons: Array) -> bool:
	return season in seasons

## The ability that drives a GEAR card. Falls back to attack_ability so
## mod-authored or unmigrated cards keep working.
func get_gear_ability() -> CardAbility:
	if gear_ability != null:
		return gear_ability
	return attack_ability

## The ability that drives a SPECIAL card. Falls back to attack_ability so
## mod-authored or unmigrated cards keep working.
func get_special_ability() -> CardAbility:
	if special_ability != null:
		return special_ability
	return attack_ability

func get_attack_element() -> Constants.ElementType:
	if attack_ability:
		return attack_ability.element
	return Constants.ElementType.PHYSICAL

## The ELEMENT PROC STANDARD resolved for one of THIS card's abilities: the chance (100% per guaranteed application) that a
## hit carrying `ability`'s element also applies that element's stack.
##
## With use_proc_standard enabled, the authored chance is replaced for a status element,
## excluding STUN, by what this card's class and rarity earn — 50% for a Common Minion,
## 100% for an Odd-or-better Minion, 150% for an Icon. Everything else, gear included, keeps its authored
## number. See Constants for the table and the reasoning.
##
## Lives here rather than on CardAbility because the answer depends on the CARD, not the ability, and
## here it is reachable from a bare definition — so the deck builder, the card browser and the hover
## preview all print the number the engine will actually roll. TCGCardInstance.get_active_proc() is
## where it is combined with gear; EffectElements rolls the final percentage.
func proc_chance_for(ability: CardAbility) -> int:
	if ability == null:
		return 0
	if not ability.use_proc_standard or not _TCGConst.element_proc_is_standardized(ability.element, ability.keyword):
		return ability.elemental_chance
	var standard: int = _TCGConst.element_proc_chance_pct(card_class, rarity)
	return standard if standard >= 0 else ability.elemental_chance

func get_defense_element() -> Constants.ElementType:
	if defense_ability:
		return defense_ability.element
	return Constants.ElementType.PHYSICAL


## Maps every keyword this card prints — the three combat slots, the gear and special abilities and
## the top-level `keywords` array — through the registry's KEYWORD_ALIASES, so a definition loaded
## from a stale .tres or a mod authored under a retired id reaches the engine under the canonical
## one. CardDatabase and ModLoader call this on every card they register; the engine's keyword reads
## assume it has run and never test an alias themselves. Idempotent.
func canonicalize_keywords() -> void:
	for ability: Variant in [attack_ability, defense_ability, passive_ability, gear_ability, special_ability]:
		var ab: CardAbility = ability as CardAbility
		if ab != null and ab.keyword != &"":
			ab.keyword = _TCGConst.canonical_keyword(ab.keyword)
	if keywords.is_empty():
		return
	var out: Array[StringName] = []
	for kw: StringName in keywords:
		var canon: StringName = _TCGConst.canonical_keyword(kw)
		if canon not in out:
			out.append(canon)
	keywords = out

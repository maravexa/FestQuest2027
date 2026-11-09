class_name CardPresentationModel
extends RefCounted
## Read-only UI data. This is deliberately not a match/save/wire model.

var stable_id: StringName
var title: String
var artwork: Texture2D
## Browser metadata carries a path/generated-texture reference instead of eagerly decoded art.
var artwork_reference: Dictionary = {}
var art_focus: Variant
var costs: Array = []
var stat_rows: Array = []
var ability_sections: Array = []
var badges: Array = []
## Already-redacted shared inspection rows supplied by the ruleset adapter.
var inspection_effects: Array[Dictionary] = []
var accessibility_text: String
var hidden := false
var capabilities: Dictionary = {}
## Host-specific, already-redacted display data used by an adapter-owned widget.
var payload: Dictionary = {}

static func from_tcg(card: TCGCardInstance) -> Variant:
	# Load by path so standalone parse tools do not depend on the editor's global-class cache.
	var model: Variant = load("res://icons_tcg/scripts/presentation/card_presentation_model.gd").new()
	if card == null or card.definition == null:
		model.hidden = true
		return model
	var definition := card.definition
	model.stable_id = definition.id
	model.title = definition.card_name
	model.artwork = definition.art_battle
	var database := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("CardDatabase")
	model.artwork_reference = {"texture": model.artwork} if model.artwork != null else database.get_active_card_artwork_reference(definition.id) if database != null else {}
	model.art_focus = definition.art_focus
	model.stat_rows = [
		{"key": "hp", "label": "HP", "value": card.current_hp, "maximum": card.get_effective_max_hp()},
		{"key": "attack", "label": "ATK", "value": card.get_effective_attack()},
		{"key": "defense", "label": "SHD", "value": card.get_effective_shield()},
		{"key": "speed", "label": "SPD", "value": card.get_effective_speed()},
	]
	for section: Array in [
		["attack", definition.attack_ability], ["defense", definition.defense_ability],
		["passive", definition.passive_ability], ["gear", definition.gear_ability],
		["special", definition.special_ability],
	]:
		var ability: CardAbility = section[1]
		if ability == null:
			continue
		model.ability_sections.append({
			"role": section[0], "heading": ability.ability_name, "text": ability.description,
		})
	model.accessibility_text = model.title
	model.capabilities = {"runtime_stats": true, "costs": false, "all_ability_roles": true}
	return model

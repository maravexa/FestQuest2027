extends RefCounted
## Automatic presentation profiles for the thirteen Original quanta factions.

const TRACER_BY_ELEMENT := {
	0: "iconic_elements_chroma_beam",
	1: "iconic_elements_entropy_beam",
	2: "iconic_elements_death_beam",
	3: "iconic_elements_gravity_beam",
	4: "iconic_elements_earth_beam",
	5: "iconic_elements_life_beam",
	6: "iconic_elements_flame_beam",
	7: "iconic_elements_frost_beam",
	8: "iconic_elements_light_beam",
	9: "iconic_elements_air_beam",
	10: "iconic_elements_time_beam",
	11: "iconic_elements_darkness_beam",
	12: "iconic_elements_aether_beam",
}


static func tracer_for(element: int, authored: StringName = &"") -> StringName:
	return authored if authored != &"" else StringName(str(TRACER_BY_ELEMENT.get(element, "")))

static func impact_for(element: int, authored: StringName = &"") -> StringName:
	return authored if authored != &"" else &"common_element_impact"

## Explicit electrical identities. Fire Storm is fire damage, not electricity.
const ELECTRIC_ATTACK_CODES := [2201, 4201, 4206]
const ELECTRIC_CAST_CODES := [1905, 3905, 2202, 4202]
static func event_tracer(element: int, card: Dictionary, event: Dictionary, authored: StringName = &"") -> StringName:
	if authored != &"": return authored
	if event.get("s25_damage_element") is String:
		return preload("res://mods/iconic_elements/scripts/seasons/s25_effects.gd").tracer(event.s25_damage_element)
	var code := int(card.get("code", 0))
	if str(event.get("type", "")) == "attack_target" and code in ELECTRIC_ATTACK_CODES:
		return &"common_lightning_bolt"
	if code in ELECTRIC_CAST_CODES and str(event.get("type", "")) in ["ability_target", "ability_name", "ability_resolved"]:
		return &"common_lightning_bolt"
	return tracer_for(element)

# Direct damage remains a beam even when a shield absorbs it. Removal, poison,
# healing and stat changes use the shared ranged darts, not a zero-damage heuristic.
const DIRECT_DAMAGE := ["catapult", "devour", "dryspell", "ignite", "rage", "lightning", "snipe", "swave",
	"blackhole", "dessication", "drainlife", "firebolt", "firewall", "holylight", "icebolt",
	"storm", "thorn", "vampire", "obsession"]
static func effect_only(event: Dictionary, card: Dictionary) -> bool:
	if str(event.get("type", "")) != "ability_target": return false
	var key := preload("res://mods/iconic_elements/scripts/ability_presentation.gd").key_for(event, card)
	if int(event.get("damage", 0)) > 0: return false
	var roles: Dictionary = preload("res://mods/iconic_elements/scripts/ability_audio_policy.gd").ROLES
	return (roles.has(key) or roles.has("v_" + key)) and key not in DIRECT_DAMAGE

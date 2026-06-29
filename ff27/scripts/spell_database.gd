## SpellData — static data for the overworld player's MAGIC spells.
##
## These are the spells the player equips into a hand (like a weapon) from the CyberGIRL inventory's
## Spells tab and casts in the 3D overworld with the mouse (LEFT button = right-hand/primary spell, RIGHT
## button = left-hand/off-hand spell). Distinct from the FF27 tactical combat and from the Script Forge's
## CompiledScripts — this is a small, self-contained overworld utility-magic kit (light / heal / haste).
##
## Pure data, no scene dependencies — any script can call SpellData.get_spell("spell_heal"). The runtime
## effects live in PlayerController (the floating Magelight orb + its OmniLight3D, the Heal-over-time and
## its green body glow, the Quickstride speed buff); the held-orb visual lives in PlayerAvatar; the
## equipped state (which hand holds which spell) lives in EquipmentMgr under the SPELL_RIGHT / SPELL_LEFT
## slots. All three spells are always known — there is no ownership cost to equip one.
class_name SpellData

## The runtime behaviour a spell triggers when cast. PlayerController dispatches on this.
enum Effect { MAGELIGHT, HEAL, QUICKSTRIDE }

## The catalogue: spell_id → metadata. Common fields: name, effect, description, color (the orb /
## glow colour), rarity (for the inventory row colour), magic_cost (spent on each cast), duration
## (seconds the effect lasts). Effect-specific: potency (Heal HP/sec), speed_mult (Quickstride).
const SPELLS: Dictionary = {
	"spell_magelight": {
		"name": "Magelight",
		"effect": Effect.MAGELIGHT,
		"description": "Conjures a floating amber orb of light above you for 60 seconds — a portable lantern that follows you through the dark dungeons.",
		"color": Color(1.0, 0.72, 0.30),
		"rarity": ItemDatabase.Rarity.COMMON,
		"magic_cost": 20,
		"duration": 60.0,
	},
	"spell_heal": {
		"name": "Heal",
		"effect": Effect.HEAL,
		"description": "Wreathes you in a pulsing green light, restoring 10 health per second for 5 seconds.",
		"color": Color(0.30, 1.0, 0.45),
		"rarity": ItemDatabase.Rarity.UNCOMMON,
		"magic_cost": 25,
		"duration": 5.0,
		"potency": 10,    # health restored per second
	},
	"spell_quickstride": {
		"name": "Quickstride",
		"effect": Effect.QUICKSTRIDE,
		"description": "Quickens your step, granting 200% movement speed for 30 seconds.",
		"color": Color(0.45, 0.78, 1.0),
		"rarity": ItemDatabase.Rarity.UNCOMMON,
		"magic_cost": 30,
		"duration": 30.0,
		"speed_mult": 2.0,    # 200% movement speed
	},
}


## True when `spell_id` is a known overworld spell.
static func is_spell(spell_id: String) -> bool:
	return SPELLS.has(spell_id)


## Every spell id, in catalogue order — enumerated by the inventory Spells tab.
static func all_ids() -> Array[String]:
	var ids: Array[String] = []
	for id: String in SPELLS:
		ids.append(id)
	return ids


## The full metadata dictionary for a spell, or {} for an unknown id.
static func get_spell(spell_id: String) -> Dictionary:
	return SPELLS.get(spell_id, {})


## Display name (falls back to the raw id). NOTE: not `get_name` — that collides with the built-in
## 0-arg Object.get_name(), which shadows the static and makes `SpellData.get_name(id)` fail at runtime.
static func get_display_name(spell_id: String) -> String:
	return String(SPELLS.get(spell_id, {}).get("name", spell_id))


## The spell's signature colour (orb / glow). White for an unknown id.
static func get_color(spell_id: String) -> Color:
	return SPELLS.get(spell_id, {}).get("color", Color.WHITE)


## Magic spent on each cast.
static func get_magic_cost(spell_id: String) -> int:
	return int(SPELLS.get(spell_id, {}).get("magic_cost", 0))


## How long (seconds) the cast effect lasts.
static func get_duration(spell_id: String) -> float:
	return float(SPELLS.get(spell_id, {}).get("duration", 0.0))


## The Effect enum value the spell triggers, or -1 for an unknown id.
static func get_effect(spell_id: String) -> int:
	return int(SPELLS.get(spell_id, {}).get("effect", -1))

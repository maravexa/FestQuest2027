extends RefCounted
## The editable subset is shared by persistence, native setup and the LAN boundary.
const RANGES := {"element": [0, 12], "attack": [-99, 99], "hp": [-99, 99], "block": [-99, 99], "cost": [0, 75], "cost_element": [0, 12], "cast_cost": [0, 75], "cast_element": [0, 12]}
const Presentation = preload("res://mods/iconic_elements/scripts/ability_presentation.gd")
const PrivateHashes = preload("res://mods/iconic_elements/scripts/private_audio_fingerprints.gd")
const PRESENTATION_KEYS := ["tracer_particle_id", "impact_particle_id", "sound_effect_id", "projectile_style"]
const ParticleLibrary = preload("res://shared/util/particle_preset_library.gd")

static func valid(changes: Variant) -> bool:
	if not changes is Dictionary:
		return false
	for key: Variant in changes:
		if RANGES.has(key):
			var value: Variant = changes[key]
			if not (value is int or value is float) or not is_finite(float(value)) or float(value) != floorf(float(value)) or value < RANGES[key][0] or value > RANGES[key][1]:
				return false
		elif key == "beam_parameters":
			if not changes[key] is Dictionary:return false
			var bounds:=preload("res://shared/vfx/beam_parameters.gd").read(changes[key])
			for field in changes[key]:
				if not bounds.has(field) or changes[key][field]!=bounds[field]:return false
		elif key == "art_focus":
			var focus: Variant = changes[key]
			if not focus is Dictionary or not focus.get("focal_point", []) is Array \
					or focus.focal_point.size() != 2:
				return false
			var x := float(focus.focal_point[0])
			var y := float(focus.focal_point[1])
			var zoom := float(focus.get("zoom", 1.0))
			if not is_finite(x) or not is_finite(y) or not is_finite(zoom) \
					or x < 0.0 or x > 1.0 or y < 0.0 or y > 1.0 or zoom < 1.0 or zoom > 3.0:
				return false
		elif key == "ability_presentation":
			var scopes: Variant = changes[key]
			if not scopes is Dictionary or scopes.size() > 32: return false
			for ability: Variant in scopes:
				if not ability is String or ability.length() > 64 or ParticleLibrary.sanitise_id(ability) != ability: return false
				if not scopes[ability] is Dictionary: return false
				for field: Variant in scopes[ability]:
					if field not in PRESENTATION_KEYS and field!="beam_parameters": return false
				if not valid(scopes[ability]): return false
		elif key in PRESENTATION_KEYS:
			var id: Variant = changes[key]
			if not id is String or id.length() > 64:
				return false
			if id in ["", "__none__"]:
				continue
			if key == "sound_effect_id":
				if AudioMgr.sound_path(StringName(id)) == "" and not (id.begins_with("elements_private/") and PrivateHashes.SHA256.has(id.trim_prefix("elements_private/"))):
					return false
			# Particle IDs are presentation references rather than transported resources. Accept a
			# bounded canonical ID so a host's profile-local preset cannot invalidate the gameplay
			# catalogue on a peer that lacks that preset; the renderer safely falls back there.
			elif key == "projectile_style":
				if id not in Presentation.STYLES: return false
			elif ParticleLibrary.sanitise_id(id) != id:
				return false
		else:
			return false
	return true

static func apply(card: Dictionary, changes: Dictionary) -> void:
	for key: String in changes:
		if RANGES.has(key):
			card[key] = int(changes[key])
		elif key in PRESENTATION_KEYS:
			card[key] = str(changes[key])
		else:
			var value: Variant = changes[key]
			card[key] = value.duplicate(true) if value is Dictionary or value is Array else value
	if card.kind == "shield":
		card.hp = int(changes.get("block", card.hp))
		card.block = card.hp
static func native_overrides(cards: Dictionary) -> Array:
	var result: Array = []
	for card: Dictionary in cards.values():
		var changes: Dictionary = card.get("mod_override", {})
		var entry := {"code": int(card.code)}
		for key: String in RANGES:
			if key != "block" and (changes.has(key) or key == "hp" and changes.has("block")):
				entry[key] = int(card[key])
		if entry.size() > 1:
			result.append(entry)
	return result

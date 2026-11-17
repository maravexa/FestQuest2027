extends RefCounted
## Internal, disposable content handoff. Main reads live Resources once; only
## bounded object-disabled native bytes enter resolve() on a storage worker.
## Unknown or changed schemas decline capture so the original identity remains
## the compatibility authority. This is not a new persistence or identity format.

const Codec = preload("res://empire_icon/scripts/persistence/ei_world_codec.gd")
const BuildIdentity = preload("res://shared/persistence/recovery_build_identity.gd")
const VERSION := 1
const MAX_BYTES := 8 * 1024 * 1024
const MAX_RECORDS := 16384
const MAX_VALUES := 262144
const MAX_CONTAINER := 16384
const MAX_STRING := 65536
const MAX_POD_DEPTH := 24
const MAX_GRAPH_DEPTH := 64
const DEFINITION_DEPTH := 12
const RAW := 0
const REFERENCE := 1
const REFERENCES := 2
const POD := 3
const PATH_RECORD := -1
const CODEC_SOURCE_HASH := "88994347100d149892afffbd9e8f2fb9b6e9b9e9a0bf1529544a4ed0d380e48f"
const BUILD_SOURCE_HASH := "f9a6950747efb222240176370e9b07739f6edfb6a88398fc416c1ee027fac100"
const VISUAL := ["art_battle", "art_thumbnail", "art_focus", "model_scene", "model_character_id", "model_shape", "model_path", "thumbnail_path", "icon_path", "building_model_overrides", "building_thumb_overrides"]

# Exact source/layout baseline: 07a70b5c, with CardDefinition spawn_point_cost
# admitted from f20804e2 and checked against the current canonical identity. These guards never replace any hash
# in Codec.RULES_SOURCES. Nonempty live source text is rehashed on every capture,
# even after same-object editing/reload. Compiled text may be empty only in a
# non-editor product with freshly validated, exactly matching package provenance.
const LAYOUTS := [
	["res://shared/types/card_definition.gd", "b4b7edd6e701d8172813a8efabb37b1674b84bdf388f19c156d9648af1888c9f",
		["id", "card_name", "season", "rarity", "card_class", "subclass", "faction", "living_type", "hp", "attack", "defense", "speed", "keywords", "companion_partner_ids", "attack_ability", "defense_ability", "passive_ability", "gear_ability", "special_ability", "unlock_source", "creature_tag", "doubloon_cost", "spawn_point_cost", "special_target_type", "splash_radius", "splash_decay", "flavor_text", "original_csv_id"],
		[0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 3, 3, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0]],
	["res://shared/types/card_ability.gd", "bc51960545d6131bd60776963b814a11725f5b7ce2f601ab693a9f809165a4ae",
		["ability_name", "description", "keyword", "damage_modifier", "shield_modifier", "speed_modifier", "health_modifier", "overheals", "attack_type", "element", "elemental_chance", "use_proc_standard", "elemental_chance_bonus", "elemental_stack_immunity", "stack_count", "elemental_resistances", "damage_pattern", "area_radius", "sweep_distance", "sweep_decay", "fan_width", "projectile_shape", "vfx_scale", "beam_flow", "beam_flow_velocity", "beam_core_visible", "beam_orbit_pattern", "beam_density", "tracer_particle_id", "impact_particle_id", "sound_effect_id", "keyword_value", "cast_sound_id", "spawn_sound_id"],
		[0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]],
	["res://empire_icon/types/ei_building_def.gd", "7da05d286caa5858d5e528f8f13f716cdd2e781bcf69799c727ef3b59f053a7d",
		["id", "display_name", "cost", "build_cost", "footprint", "hp", "model_height", "pop_provided", "is_command_center", "is_barracks", "max_level", "accepts_resources", "faction_named", "is_dock", "requires_shoreline", "spawns_ships", "garrison_kind", "garrison_capacity", "attack_range", "projectile_damage", "fire_interval", "harvest_interval", "food_per_harvest"],
		[0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]],
	["res://empire_icon/types/ei_ship_def.gd", "8a99602f5931f4a47fc34c5521fcbb6eb565821b02527bd22690454e07120c81",
		["id", "display_name", "cost", "build_time", "pop_cost", "hp", "garrison_capacity", "attack_range", "projectile_damage", "fire_window", "can_fish", "fish_capacity", "fish_rate", "move_speed", "model_height", "model_radius", "length_scale"],
		[0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]],
	["res://empire_icon/types/ei_faction_def.gd", "9a4b48c8672befbe2780afc398f8824166cd0edd3ed04153539222c1215ee832",
		["faction", "display_name", "fill_color", "secondary_color", "edge_color", "art_code", "building_names", "research_items"],
		[0, 0, 0, 0, 0, 0, 3, 2]],
	["res://empire_icon/types/ei_research_item.gd", "287e3b15bc395a3aa3db63fcd6e1b321c8d1799a040e412749bb73e31f5d937f",
		["id", "subject_kind", "building_id", "building_level", "column", "display_name", "description", "source", "source_card_id", "cost", "research_seconds", "effects", "prerequisites"],
		[0, 0, 0, 0, 0, 0, 0, 0, 0, 3, 0, 2, 3]],
	["res://empire_icon/types/ei_research_effect.gd", "070f355329a41e07480f85db9c9c75f3b2790b4e6f99102d9bab9e0e746770f2",
		["effect_type", "operation", "magnitude", "element", "keyword", "target_scope", "target_card_ids", "target_rarity"],
		[0, 0, 0, 0, 0, 0, 3, 0]],
]

# Main-thread descriptor cache only. No entry or live Object is returned to a
# caller or read by resolve(); every request checks the current source again.
class CaptureState extends RefCounted:
	static var _descriptors: Dictionary = {}
	var records: Array = []
	var roots: Array = []
	var seen: Dictionary = {}
	var scripts: Dictionary = {}
	var inspection: Dictionary = {}
	var error := ""
	var values := 0
	var estimated_bytes := 0
	var fields := 0
	var allow_compiled_source := false

	static func source_matches(source: String, expected: String, allow_empty: bool) -> bool:
		return allow_empty if source.is_empty() else source.sha256_text() == expected

	func claim(value: Variant, depth: int = 0) -> bool:
		if depth > MAX_POD_DEPTH or values >= MAX_VALUES:
			error = "Content POD exceeds depth/value bounds."
			return false
		values += 1
		estimated_bytes += 32
		match typeof(value):
			TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_VECTOR3, TYPE_COLOR:
				pass
			TYPE_STRING, TYPE_STRING_NAME:
				var length := str(value).length()
				if length > MAX_STRING:
					error = "Content string exceeds bounds."
					return false
				estimated_bytes += length * 4
			TYPE_ARRAY:
				if value.size() > MAX_CONTAINER or value.is_typed() and value.get_typed_builtin() == TYPE_OBJECT:
					error = "Content POD array is oversized or object-typed."
					return false
				# Typed primitive leaves cannot contain live Objects. Account for
				# their payload without a GDScript call per integer/float element.
				if value.is_typed() and value.get_typed_builtin() in [TYPE_INT, TYPE_FLOAT, TYPE_BOOL]:
					values += value.size()
					estimated_bytes += value.size() * 16
				else:
					for item: Variant in value:
						if not claim(item, depth + 1): return false
			TYPE_DICTIONARY:
				if value.size() > MAX_CONTAINER or value.is_typed() and (value.get_typed_key_builtin() == TYPE_OBJECT or value.get_typed_value_builtin() == TYPE_OBJECT):
					error = "Content POD dictionary is oversized or object-typed."
					return false
				for key: Variant in value:
					if not claim(key, depth + 1) or not claim(value[key], depth + 1): return false
			TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_VECTOR4_ARRAY, TYPE_PACKED_COLOR_ARRAY:
				values += value.size()
				estimated_bytes += value.size() * 32
			_:
				error = "Content POD contains an unsupported native value or Object."
				return false
		if values > MAX_VALUES or estimated_bytes > MAX_BYTES:
			error = "Content POD exceeds byte/value bounds."
			return false
		return true

	func layout_for(resource: Resource) -> int:
		var script: Script = resource.get_script()
		if script == null:
			error = "Content Resource has no supported Script."
			return -1
		if scripts.has(script): return int(scripts[script])
		var index := -1
		for i: int in LAYOUTS.size():
			if script.resource_path == LAYOUTS[i][0]:
				index = i
				break
		var source := str(script.source_code)
		if index < 0 or not source_matches(source, LAYOUTS[index][1], allow_compiled_source):
			error = "Content Script source is unknown, changed or unavailable."
			return -1
		if resource.has_method("_get") or resource.has_method("_get_property_list") or resource.has_method("_validate_property"):
			error = "Content Resource has dynamic property behavior."
			return -1
		var script_id := script.get_instance_id()
		# Empty text cannot provide a generation hash: recheck runtime layout
		# every request instead of trusting a prior descriptor-cache admission.
		if source.is_empty() or not _descriptors.has(script_id):
			var names: Array = []
			var inspected: Array[int] = []
			for property: Dictionary in resource.get_property_list():
				if int(property.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE and int(property.usage) & PROPERTY_USAGE_STORAGE and str(property.name) not in VISUAL:
					names.append(str(property.name))
					var offset := names.size() - 1
					if offset >= LAYOUTS[index][3].size():
						error = "Content Script layout exceeds the packet schema."
						return -1
					if int(LAYOUTS[index][3][offset]) != RAW or int(property.type) in [TYPE_STRING, TYPE_STRING_NAME]: inspected.append(offset)
			if names != LAYOUTS[index][2]:
				error = "Content Script layout differs from the packet schema."
				return -1
			_descriptors[script_id] = {"script": weakref(script), "layout": index, "inspect": inspected}
		else:
			var cached: Dictionary = _descriptors[script_id]
			if cached.script.get_ref() != script or cached.layout != index:
				_descriptors.erase(script_id)
				return layout_for(resource)
		inspection[index] = _descriptors[script_id].inspect
		scripts[script] = index
		return index

	# Exact-source/layout admission above permits direct typed field reads.
	# Every live value is still captured; descriptor reuse never caches content.
	func read_fields(resource: Resource, layout: int) -> Array:
		match layout:
			0:
				var value: CardDefinition = resource
				return [
					value.id, value.card_name, value.season, value.rarity, value.card_class,
					value.subclass, value.faction, value.living_type, value.hp, value.attack,
					value.defense, value.speed, value.keywords, value.companion_partner_ids, value.attack_ability,
					value.defense_ability, value.passive_ability, value.gear_ability, value.special_ability, value.unlock_source,
					value.creature_tag, value.doubloon_cost, value.spawn_point_cost, value.special_target_type, value.splash_radius,
					value.splash_decay, value.flavor_text, value.original_csv_id,
				]
			1:
				var value: CardAbility = resource
				return [
					value.ability_name, value.description, value.keyword, value.damage_modifier, value.shield_modifier,
					value.speed_modifier, value.health_modifier, value.overheals, value.attack_type, value.element,
					value.elemental_chance, value.use_proc_standard, value.elemental_chance_bonus, value.elemental_stack_immunity, value.stack_count,
					value.elemental_resistances, value.damage_pattern, value.area_radius, value.sweep_distance, value.sweep_decay,
					value.fan_width, value.projectile_shape, value.vfx_scale, value.beam_flow, value.beam_flow_velocity,
					value.beam_core_visible, value.beam_orbit_pattern, value.beam_density, value.tracer_particle_id, value.impact_particle_id,
					value.sound_effect_id, value.keyword_value, value.cast_sound_id, value.spawn_sound_id,
				]
			2:
				var value: EIBuildingDef = resource
				return [
					value.id, value.display_name, value.cost, value.build_cost, value.footprint,
					value.hp, value.model_height, value.pop_provided, value.is_command_center, value.is_barracks,
					value.max_level, value.accepts_resources, value.faction_named, value.is_dock, value.requires_shoreline,
					value.spawns_ships, value.garrison_kind, value.garrison_capacity, value.attack_range, value.projectile_damage,
					value.fire_interval, value.harvest_interval, value.food_per_harvest,
				]
			3:
				var value: EIShipDef = resource
				return [
					value.id, value.display_name, value.cost, value.build_time, value.pop_cost,
					value.hp, value.garrison_capacity, value.attack_range, value.projectile_damage, value.fire_window,
					value.can_fish, value.fish_capacity, value.fish_rate, value.move_speed, value.model_height,
					value.model_radius, value.length_scale,
				]
			4:
				var value: EIFactionDef = resource
				return [
					value.faction, value.display_name, value.fill_color, value.secondary_color, value.edge_color,
					value.art_code, value.building_names, value.research_items,
				]
			5:
				var value: EIResearchItem = resource
				return [
					value.id, value.subject_kind, value.building_id, value.building_level, value.column,
					value.display_name, value.description, value.source, value.source_card_id, value.cost,
					value.research_seconds, value.effects, value.prerequisites,
				]
			6:
				var value: EIResearchEffect = resource
				return [
					value.effect_type, value.operation, value.magnitude, value.element, value.keyword,
					value.target_scope, value.target_card_ids, value.target_rarity,
				]
		return []

	func intern(resource: Resource, depth: int = 0) -> int:
		if resource == null: return -1
		var id := resource.get_instance_id()
		if seen.has(id): return int(seen[id])
		if depth > MAX_GRAPH_DEPTH or records.size() >= MAX_RECORDS:
			error = "Content Resource graph exceeds bounds."
			return -1
		if resource is Texture2D or resource is PackedScene:
			var path := resource.resource_path
			if not claim(path): return -1
			seen[id] = records.size()
			records.append([PATH_RECORD, [path]])
			return records.size() - 1
		var layout := layout_for(resource)
		if layout < 0: return -1
		var index := records.size()
		seen[id] = index
		var data: Array = read_fields(resource, layout)
		records.append([layout, data])
		var names: Array = LAYOUTS[layout][2]
		var kinds: Array = LAYOUTS[layout][3]
		fields += names.size()
		estimated_bytes += names.size() * 32
		if fields + values > MAX_VALUES or estimated_bytes > MAX_BYTES:
			error = "Content Resource fields exceed bounds."
			return -1
		for i: int in inspection[layout]:
			# Only text, containers and Resource edges need per-value admission.
			# All typed scalars were read above and counted in the field budget.
			var value: Variant = data[i]
			match int(kinds[i]):
				RAW:
					# The exact checked schema types this lane as scalar only.
					# Avoid recursively re-admitting every int/bool/float; text
					# still contributes its live length to the capture bounds.
					if value is String or value is StringName:
						var length := str(value).length()
						if length > MAX_STRING:
							error = "Content string exceeds bounds."
							return -1
						estimated_bytes += length * 4
				REFERENCE:
					data[i] = -1 if value == null else intern(value, depth + 1)
				REFERENCES:
					if value.size() > MAX_CONTAINER:
						error = "Content Resource array exceeds bounds."
						return -1
					var references: Array = []
					for child: Resource in value: references.append(intern(child, depth + 1))
					data[i] = references
				_:
					if not claim(value): return -1
					data[i] = value
			if not error.is_empty(): return -1
		if estimated_bytes > MAX_BYTES:
			error = "Content Resource bytes exceed bounds."
			return -1
		return index

static func _unsupported(message: String, phases: Dictionary) -> Dictionary:
	return {"supported": false, "bytes": PackedByteArray(), "error": message, "phases": phases}

## Pure policy seam. Production passes only the fresh, already-validated record
## returned by BuildIdentity.packaged_manifest(), never a cached or live-source
## substitute. This gate does not modify any installed-content identity value.
static func _compiled_sources_allowed(hashes: Dictionary, packaged: Dictionary, editor_mode: bool) -> bool:
	if editor_mode or packaged.is_empty() or not packaged.get("sources") is Dictionary:
		return false
	var expected: Array = [["res://empire_icon/scripts/persistence/ei_world_codec.gd", CODEC_SOURCE_HASH], [BuildIdentity.SELF_PATH, BUILD_SOURCE_HASH]]
	for layout: Array in LAYOUTS: expected.append([layout[0], layout[1]])
	for entry: Array in expected:
		if hashes.get(entry[0]) != entry[1] or packaged.sources.get(entry[0]) != entry[1]:
			return false
	return true

static func capture() -> Dictionary:
	if not Thread.is_main_thread(): return _unsupported("Content capture requires the main thread.", {})
	var began := Time.get_ticks_usec()
	var phases: Dictionary = {}
	var hashes: Dictionary = BuildIdentity.source_hashes(Codec.RULES_SOURCES)
	if hashes.is_empty(): return _unsupported("Installed content source identity is unavailable.", phases)
	var codec_script: Script = Codec
	var build_script: Script = BuildIdentity
	var editor_mode := OS.has_feature("editor")
	var packaged: Dictionary = {} if editor_mode else BuildIdentity.packaged_manifest()
	var allow_compiled := _compiled_sources_allowed(hashes, packaged, editor_mode)
	if codec_script.resource_path != "res://empire_icon/scripts/persistence/ei_world_codec.gd" or build_script.resource_path != BuildIdentity.SELF_PATH or hashes.get("res://empire_icon/scripts/persistence/ei_world_codec.gd") != CODEC_SOURCE_HASH or hashes.get(BuildIdentity.SELF_PATH) != BUILD_SOURCE_HASH or not CaptureState.source_matches(str(codec_script.source_code), CODEC_SOURCE_HASH, allow_compiled) or not CaptureState.source_matches(str(build_script.source_code), BUILD_SOURCE_HASH, allow_compiled):
		return _unsupported("Content codec/provenance policy changed or is unavailable.", phases)
	for layout: Array in LAYOUTS:
		if hashes.get(layout[0]) != layout[1]: return _unsupported("Installed content Script source changed.", phases)
	var sources: Array = []
	for path: String in Codec.RULES_SOURCES: sources.append([path, hashes[path]])
	if BuildIdentity.SELF_PATH not in Codec.RULES_SOURCES: sources.append([BuildIdentity.SELF_PATH, hashes[BuildIdentity.SELF_PATH]])
	phases.sources_usec = Time.get_ticks_usec() - began
	var state := CaptureState.new()
	state.allow_compiled_source = allow_compiled
	var maps: Array = EILibrary.maps()
	if not state.claim(maps): return _unsupported(state.error, phases)
	var collected := Time.get_ticks_usec()
	var cards: Array = CardDatabase.query([Constants.Season.S25], [], &"")
	for resource: Resource in cards: state.roots.append(state.intern(resource))
	for resource: Resource in EILibrary.building_defs(): state.roots.append(state.intern(resource))
	for resource: Resource in EILibrary.ship_defs(): state.roots.append(state.intern(resource))
	for faction: int in EILibrary.editor_faction_ids(): state.roots.append(state.intern(EILibrary.faction_def(faction)))
	phases.collect_usec = Time.get_ticks_usec() - collected
	if not state.error.is_empty(): return _unsupported(state.error, phases)
	if state.roots.size() > MAX_RECORDS: return _unsupported("Content roots exceed bounds.", phases)
	var encoded := Time.get_ticks_usec()
	var bytes := var_to_bytes([VERSION, Codec.RULES, sources, str(Engine.get_version_info().string), maps, state.records, state.roots])
	phases.encode_usec = Time.get_ticks_usec() - encoded
	if bytes.size() > MAX_BYTES: return _unsupported("Encoded content packet exceeds bounds.", phases)
	phases.capture_usec = Time.get_ticks_usec() - began
	phases.bytes = bytes.size()
	phases.records = state.records.size()
	phases.roots = state.roots.size()
	phases.fields = state.fields
	phases.cards = cards.size()
	return {"supported": true, "bytes": bytes, "error": "", "phases": phases}

static func _failure(message: String, phases: Dictionary) -> Dictionary:
	return {"ok": false, "signature": "", "error": message, "phases": phases}

static func _index(value: Variant, size: int) -> bool:
	return value is int and value >= -1 and value < size

# Pure worker-side validation. No capture cache, live Resource/Node, singleton,
# filesystem, Script loading, Engine query or object-enabled decoding is used.
static func _validate_packet(packet: Variant) -> String:
	if not packet is Array or packet.size() != 7 or packet[0] != VERSION or packet[1] != Codec.RULES:
		return "Unsupported content packet header."
	var bounded := CaptureState.new()
	if not bounded.claim(packet): return bounded.error
	if not packet[2] is Array or not packet[3] is String or packet[3].is_empty() or packet[3].length() > 256:
		return "Invalid content provenance."
	var expected: Array = Codec.RULES_SOURCES.duplicate()
	if BuildIdentity.SELF_PATH not in expected: expected.append(BuildIdentity.SELF_PATH)
	if packet[2].size() != expected.size(): return "Invalid content source count."
	for i: int in expected.size():
		var entry: Variant = packet[2][i]
		if not entry is Array or entry.size() != 2 or entry[0] != expected[i] or not BuildIdentity._sha(entry[1]):
			return "Invalid content source entry."
	if not packet[4] is Array or not packet[5] is Array or not packet[6] is Array or packet[5].size() > MAX_RECORDS or packet[6].size() > MAX_RECORDS:
		return "Invalid content records/roots."
	var records: Array = packet[5]
	for root: Variant in packet[6]:
		if not _index(root, records.size()): return "Invalid content root index."
	for row: Variant in records:
		if not row is Array or row.size() != 2 or not row[0] is int or not row[1] is Array:
			return "Invalid content Resource record."
		if row[0] == PATH_RECORD:
			if row[1].size() != 1 or not row[1][0] is String: return "Invalid canonical Resource path."
			continue
		if row[0] < 0 or row[0] >= LAYOUTS.size() or row[1].size() != LAYOUTS[row[0]][2].size():
			return "Invalid content Resource layout."
		var kinds: Array = LAYOUTS[row[0]][3]
		for i: int in kinds.size():
			if kinds[i] == REFERENCE and not _index(row[1][i], records.size()): return "Invalid content child index."
			if kinds[i] == REFERENCES:
				if not row[1][i] is Array: return "Invalid content child array."
				for child: Variant in row[1][i]:
					if not _index(child, records.size()): return "Invalid content array child index."
	var visiting: Dictionary = {}
	var heights: Dictionary = {}
	for i: int in records.size():
		if _height(i, records, visiting, heights) < 0: return "Cyclic or excessively deep content Resource graph."
	return ""

static func _height(index: int, records: Array, visiting: Dictionary, heights: Dictionary, depth: int = 0) -> int:
	if index == -1: return 0
	if depth > MAX_GRAPH_DEPTH or visiting.has(index): return -1
	if heights.has(index): return int(heights[index])
	visiting[index] = true
	var row: Array = records[index]
	var height := 1
	if row[0] != PATH_RECORD:
		var kinds: Array = LAYOUTS[row[0]][3]
		for i: int in kinds.size():
			var children: Array = [row[1][i]] if kinds[i] == REFERENCE else row[1][i] if kinds[i] == REFERENCES else []
			for child: int in children:
				var child_height := _height(child, records, visiting, heights, depth + 1)
				if child_height < 0: return -1
				height = maxi(height, child_height + 1)
	visiting.erase(index)
	if height > MAX_GRAPH_DEPTH: return -1
	heights[index] = height
	return height

static func _definition(index: int, records: Array, budget: CaptureState, depth: int = 0) -> Variant:
	if index == -1: return null
	var row: Array = records[index]
	# Canonical resource paths precede the legacy depth limit as in Codec.
	if row[0] == PATH_RECORD: return row[1][0]
	if depth > DEFINITION_DEPTH: return null
	var names: Array = LAYOUTS[row[0]][2]
	var kinds: Array = LAYOUTS[row[0]][3]
	var out: Dictionary = {}
	for i: int in names.size():
		var value: Variant = row[1][i]
		match int(kinds[i]):
			REFERENCE:
				out[names[i]] = _definition(value, records, budget, depth + 1)
			REFERENCES:
				var children: Array = []
				for child: int in value: children.append(_definition(child, records, budget, depth + 1))
				out[names[i]] = children
			_:
				if not budget.claim(value): return null
				out[names[i]] = Codec._pack(value)
		if not budget.error.is_empty(): return null
	return out

static func resolve(bytes: PackedByteArray) -> Dictionary:
	var began := Time.get_ticks_usec()
	var phases: Dictionary = {}
	# Reject obvious malformed/truncated transports before native decoding. The
	# safe decoder never permits objects, including on corrupt internal input.
	if bytes.size() < 32 or bytes.size() > MAX_BYTES or bytes.decode_u32(0) != TYPE_ARRAY or bytes.decode_u32(4) != 7:
		return _failure("Invalid native content packet bytes.", phases)
	var packet: Variant = bytes_to_var(bytes)
	phases.decode_usec = Time.get_ticks_usec() - began
	var checked := Time.get_ticks_usec()
	var error := _validate_packet(packet)
	phases.validate_usec = Time.get_ticks_usec() - checked
	if not error.is_empty(): return _failure(error, phases)
	var expanded := Time.get_ticks_usec()
	var source: String = JSON.stringify(packet[2]).sha256_text()
	var values: Array = [packet[1], source, packet[3], Codec._pack(packet[4])]
	var budget := CaptureState.new()
	for root: int in packet[6]:
		values.append(_definition(root, packet[5], budget))
		if not budget.error.is_empty(): return _failure(budget.error, phases)
	phases.expand_usec = Time.get_ticks_usec() - expanded
	var rendered := Time.get_ticks_usec()
	var json := JSON.stringify(values)
	phases.json_usec = Time.get_ticks_usec() - rendered
	if json.length() > MAX_BYTES: return _failure("Expanded content JSON exceeds bounds.", phases)
	var hashed := Time.get_ticks_usec()
	var signature := json.sha256_text()
	phases.hash_usec = Time.get_ticks_usec() - hashed
	phases.resolve_usec = Time.get_ticks_usec() - began
	phases.json_bytes = json.to_utf8_buffer().size()
	return {"ok": true, "signature": signature, "error": "", "phases": phases}

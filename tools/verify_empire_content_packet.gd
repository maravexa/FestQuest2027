extends Node
const Packet = preload("res://empire_icon/scripts/persistence/ei_content_packet.gd")
const Codec = preload("res://empire_icon/scripts/persistence/ei_world_codec.gd")
const Fast = preload("res://empire_icon/scripts/persistence/ei_content_identity.gd")
var failures := 0

func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		get_tree().quit(2)
		return
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

func _same(label: String) -> Dictionary:
	var expected := Codec.content_signature()
	var captured := Packet.capture()
	_check(captured.supported, label + " capture supported: " + str(captured.error))
	if not captured.supported: return captured
	var resolved := Packet.resolve(captured.bytes)
	_check(resolved.ok and resolved.signature == expected, label + " exact legacy JSON/hash parity: " + str(resolved.error))
	return captured

func _thread_resolve(bytes: PackedByteArray) -> Dictionary:
	var thread := Thread.new()
	_check(thread.start(Packet.resolve.bind(bytes)) == OK, "actual worker thread starts")
	return thread.wait_to_finish()

func _run() -> void:
	ModLoader.set_mod_enabled("example_ei", false)
	ModLoader.set_mod_enabled("example_td", false)
	var legacy_began := Time.get_ticks_usec()
	var baseline := Codec.content_signature()
	var legacy_usec := Time.get_ticks_usec() - legacy_began
	var fast_began := Time.get_ticks_usec()
	_check(Fast.content_signature() == baseline, "existing fast identity is still the reference-compatible fallback")
	var fast_usec := Time.get_ticks_usec() - fast_began
	var captured := _same("complete default content")
	if not captured.supported:
		_finish()
		return
	var threaded := _thread_resolve(captured.bytes)
	_check(threaded.ok and threaded.signature == baseline, "actual thread resolves full content identically")
	var cards: Array = CardDatabase.query([Constants.Season.S25], [], &"")
	_check(cards.size() == 197 and captured.phases.cards == 197, "all 197 current S25 cards captured in database order")
	_check(captured.phases.roots == cards.size() + EILibrary.building_defs().size() + EILibrary.ship_defs().size() + EILibrary.editor_faction_ids().size(), "all buildings/ships/editor factions included in original order")
	print("EMPIRE CONTENT PACKET PERFORMANCE: " + JSON.stringify({"legacy_usec": legacy_usec, "fast_identity_usec": fast_usec, "capture": captured.phases, "worker": threaded.phases, "signature": baseline, "expected_default_reference": "e262300900a333d8e3e53359090c1899fc28a1e8eba0a91bc73f0f206aa6f726"}))

	var card: CardDefinition = cards[0]
	var attack := card.attack
	card.attack += 1
	var changed := _same("direct card scalar mutation")
	_check(Packet.resolve(changed.bytes).signature != baseline, "scalar mutation does not reuse a revision/cache value")
	_check(Packet.resolve(captured.bytes).signature == baseline, "native packet remains detached after live scalar mutation")
	card.attack = attack
	var spawn_cost := card.spawn_point_cost
	card.spawn_point_cost = 5 if spawn_cost != 5 else 1
	var spawn_changed := _same("direct spawn-point cost mutation")
	_check(Packet.resolve(spawn_changed.bytes).signature != baseline, "spawn-point cost participates in fresh content admission")
	_check(Packet.resolve(captured.bytes).signature == baseline, "native packet stays detached after spawn-point cost mutation")
	card.spawn_point_cost = spawn_cost
	var faction: EIFactionDef = EILibrary.faction_def(0)
	var faction_name := faction.display_name
	faction.display_name += " live mutation"
	_same("direct faction scalar mutation")
	faction.display_name = faction_name
	faction.building_names["packet_fixture"] = {"nested": [Vector3(1, 2, 3), Color(0.2, 0.4, 0.8, 0.6), &"name", {2: 7.25}]}
	var nested := _same("nested mutable dictionary/array/vector/color values")
	faction.building_names.packet_fixture.nested[3][2] = 11.75
	var nested_changed := _same("direct nested dictionary leaf mutation")
	_check(Packet.resolve(nested.bytes).signature != Packet.resolve(nested_changed.bytes).signature, "nested mutable data is freshly read and previously encoded bytes remain detached")
	faction.building_names.erase("packet_fixture")
	var item: EIResearchItem = faction.research_items[0]
	var effect: EIResearchEffect = item.effects[0]
	var magnitude := effect.magnitude
	effect.magnitude += 2.5
	_same("nested live Resource mutation")
	effect.magnitude = magnitude
	var ability := CardAbility.new()
	var original_ability: CardAbility = card.attack_ability
	card.attack_ability = ability
	ability.elemental_resistances.append(Constants.ElementType.FIRE)
	_same("direct Resource slot and typed primitive array mutation")
	card.attack_ability = original_ability

	# Repeated children are interned once on main but expanded at each legacy
	# position, retaining property exclusions and default JSON ordering.
	var old_defense: CardAbility = card.defense_ability
	card.attack_ability = ability
	card.defense_ability = ability
	_same("shared child Resource DAG interning")
	var interned := Packet.CaptureState.new()
	var singleton := CardDefinition.new()
	singleton.attack_ability = ability
	singleton.defense_ability = ability
	var root: int = interned.intern(singleton)
	_check(interned.error.is_empty() and root == 0 and interned.records.size() == 2, "one card sharing one ability reads/stores child only once")
	card.attack_ability = original_ability
	card.defense_ability = old_defense

	var script: GDScript = ability.get_script()
	var original_source := script.source_code
	var original_id := script.get_instance_id()
	script.source_code = ""
	_check(not Packet.capture().supported, "source runtime rejects empty live layout text despite unchanged disk hashes")
	script.source_code = original_source
	var codec_script: GDScript = Codec
	var codec_source := codec_script.source_code
	codec_script.source_code = ""
	_check(not Packet.capture().supported, "source runtime rejects empty live codec text despite unchanged disk hashes")
	codec_script.source_code = codec_source
	var build_script: GDScript = Packet.BuildIdentity
	var build_source := build_script.source_code
	build_script.source_code = ""
	_check(not Packet.capture().supported, "source runtime rejects empty live provenance-owner text despite unchanged disk hashes")
	build_script.source_code = build_source
	_verify_compiled_policy(captured.bytes)
	script.source_code = original_source + "\n@export var packet_reload_fixture: int = 17\n"
	_check(not Packet.capture().supported, "unsaved source changes decline packet before reload")
	_check(script.reload(true) == OK and script.get_instance_id() == original_id, "same-object schema reload fixture succeeds")
	_check(not Packet.capture().supported, "same-object export layout reload declines packet")
	script.source_code = original_source
	_check(script.reload(true) == OK, "baseline Script source/layout restored")
	_same("restored built-in schema")

	for override: String in ["", "func _get(_property: StringName) -> Variant:\n\treturn null\n", "func _get_property_list() -> Array[Dictionary]:\n\treturn []\n", "func _validate_property(_property: Dictionary) -> void:\n\tpass\n"]:
		var unknown := GDScript.new()
		unknown.source_code = "extends CardAbility\n@export var packet_unknown: int = 7\n" + override
		_check(unknown.reload() == OK, "unknown/dynamic subclass fixture compiles")
		card.attack_ability = unknown.new()
		var declined := Packet.capture()
		_check(not declined.supported and declined.bytes.is_empty(), "unknown or property-override Resource declines to original full path")
	card.attack_ability = original_ability
	faction.building_names["unsafe_packet_fixture"] = {"resource": Resource.new()}
	_check(not Packet.capture().supported, "Object inside POD dictionary declines capture")
	faction.building_names.erase("unsafe_packet_fixture")
	var object_array: Array[Resource] = []
	faction.building_names["unsafe_packet_fixture"] = object_array
	_check(not Packet.capture().supported, "object-typed empty POD array declines before native serialization")
	faction.building_names.erase("unsafe_packet_fixture")
	EILibrary.reload()
	_same("library reload with new live definitions")
	_check(Codec.content_signature() == baseline, "all live content restored after mutation fixtures")
	_verify_malformed(captured.bytes)
	_verify_depth_and_paths(captured.bytes)
	_verify_field_read_parity()
	_finish()

func _verify_malformed(bytes: PackedByteArray) -> void:
	_check(not Packet.resolve(PackedByteArray()).ok, "empty bytes rejected")
	var garbage := PackedByteArray()
	garbage.resize(64)
	_check(not Packet.resolve(garbage).ok, "malformed native header rejected")
	_check(not Packet.resolve(bytes.slice(0, 12)).ok, "truncated native header rejected")
	_check(not Packet.resolve(var_to_bytes("unsupported root")).ok, "wrong native root rejected")
	var packet: Array = bytes_to_var(bytes)
	var wrong := packet.duplicate(true)
	wrong[6][0] = wrong[5].size()
	_check(not Packet.resolve(var_to_bytes(wrong)).ok, "out-of-range root rejected")
	wrong = packet.duplicate(true)
	wrong[5][0][0] = Packet.LAYOUTS.size()
	_check(not Packet.resolve(var_to_bytes(wrong)).ok, "unknown layout rejected")
	var ref_field: int = Packet.LAYOUTS[0][2].find("attack_ability")
	wrong = packet.duplicate(true)
	wrong[5][0][1][ref_field] = packet[5].size()
	_check(not Packet.resolve(var_to_bytes(wrong)).ok, "out-of-range child index rejected")
	wrong = packet.duplicate(true)
	wrong[5][0][1][ref_field] = -2
	_check(not Packet.resolve(var_to_bytes(wrong)).ok, "negative non-null child index rejected")
	wrong = packet.duplicate(true)
	wrong[5][0][1][ref_field] = 0
	_check(not Packet.resolve(var_to_bytes(wrong)).ok, "Resource reference cycle rejected")
	wrong = packet.duplicate(true)
	var deep: Variant = 7
	for i in 30: deep = [deep]
	wrong[4] = [deep]
	_check(not Packet.resolve(var_to_bytes(wrong)).ok, "excessively deep raw POD rejected")
	wrong = packet.duplicate(true)
	wrong[4] = [{"object": Resource.new()}]
	_check(not Packet.resolve(var_to_bytes(wrong)).ok, "object-disabled decoded Object IDs are rejected")
	wrong = packet.duplicate(true)
	var records: Array = []
	for i in Packet.MAX_GRAPH_DEPTH + 1:
		var row: Array = packet[5][0].duplicate(true)
		for j: int in Packet.LAYOUTS[0][3].size():
			if Packet.LAYOUTS[0][3][j] == Packet.REFERENCE: row[1][j] = -1
		row[1][ref_field] = i + 1 if i < Packet.MAX_GRAPH_DEPTH else -1
		records.append(row)
	wrong[5] = records
	wrong[6] = [0]
	_check(not Packet.resolve(var_to_bytes(wrong)).ok, "excessively deep Resource graph rejected")

func _verify_compiled_policy(bytes: PackedByteArray) -> void:
	var packet: Array = bytes_to_var(bytes)
	var hashes: Dictionary = {}
	for entry: Array in packet[2]: hashes[entry[0]] = entry[1]
	var record := {"schema": 1, "sources": hashes.duplicate(), "native": {}}
	var validated: Dictionary = Packet.BuildIdentity.validate({"record": record, "checksum": Packet.BuildIdentity.checksum(record)})
	_check(not validated.is_empty() and Packet._compiled_sources_allowed(hashes, validated, false), "non-editor compiled policy requires validated exact package owner/layout hashes")
	_check(not Packet._compiled_sources_allowed(hashes, validated, true), "editor/source mode rejects compiled policy even with exact package hashes")
	_check(not Packet._compiled_sources_allowed(hashes, {}, false), "missing or invalid package provenance rejects compiled policy")
	var changed: Dictionary = validated.duplicate(true)
	changed.sources[Packet.LAYOUTS[1][0]] = "0".repeat(64)
	_check(not Packet._compiled_sources_allowed(hashes, changed, false), "stale packaged layout hash rejects compiled policy")
	changed = hashes.duplicate()
	changed[Packet.BuildIdentity.SELF_PATH] = "0".repeat(64)
	_check(not Packet._compiled_sources_allowed(changed, validated, false), "fresh owner hash mismatch rejects compiled policy")
	_check(Packet.CaptureState.source_matches("", Packet.LAYOUTS[1][1], true) and not Packet.CaptureState.source_matches("changed nonempty source", Packet.LAYOUTS[1][1], true), "compiled empty permission never bypasses nonempty live-source hashing")

func _verify_depth_and_paths(bytes: PackedByteArray) -> void:
	var packet: Array = bytes_to_var(bytes)
	var state := Packet.CaptureState.new()
	var texture := GradientTexture2D.new()
	var scene := PackedScene.new()
	var texture_index := state.intern(texture)
	var scene_index := state.intern(scene)
	_check(Packet._definition(texture_index, state.records, Packet.CaptureState.new(), 13) == Codec._definition(texture, 13) and Packet._definition(scene_index, state.records, Packet.CaptureState.new(), 13) == Codec._definition(scene, 13), "Texture2D/PackedScene canonical paths precede the legacy depth limit")
	packet[5] = state.records
	packet[6] = [texture_index, scene_index]
	var expected: Array = [packet[1], JSON.stringify(packet[2]).sha256_text(), packet[3], Codec._pack(packet[4]), Codec._definition(texture), Codec._definition(scene)]
	var resolved := Packet.resolve(var_to_bytes(packet))
	_check(resolved.ok and resolved.signature == JSON.stringify(expected).sha256_text(), "native canonical Resource path packet parity")
	var shallow := Packet.CaptureState.new()
	var resource_index := shallow.intern(CardAbility.new())
	_check(Packet._definition(resource_index, shallow.records, Packet.CaptureState.new(), 13) == null, "ordinary Resource expansion retains legacy depth >12 null semantics")

func _verify_field_read_parity() -> void:
	# Distinct live values expose swapped/omitted fields that equal defaults hide.
	for layout: int in Packet.LAYOUTS.size():
		var script: Script = load(Packet.LAYOUTS[layout][0])
		var resource: Resource = script.new()
		var strings: Array[String] = []
		for property: Dictionary in resource.get_property_list():
			var name := str(property.name)
			if name not in Packet.LAYOUTS[layout][2]: continue
			var offset: int = Packet.LAYOUTS[layout][2].find(name)
			match int(property.type):
				TYPE_INT: resource.set(name, 11 + offset)
				TYPE_FLOAT: resource.set(name, 0.125 + offset)
				TYPE_BOOL: resource.set(name, not resource.get(name))
				TYPE_STRING:
					resource.set(name, "field_" + name)
					strings.append(name)
				TYPE_STRING_NAME:
					resource.set(name, StringName("field_" + name))
					strings.append(name)
				TYPE_COLOR: resource.set(name, Color(0.2, 0.3, 0.4, 0.5))
		var state := Packet.CaptureState.new()
		var root := state.intern(resource)
		_check(state.error.is_empty() and root == 0, "nondefault layout %d admits every live field" % layout)
		_check(JSON.stringify(Packet._definition(root, state.records, Packet.CaptureState.new())) == JSON.stringify(Codec._definition(resource)), "nondefault layout %d has exact reflected canonical parity" % layout)
		for name: String in strings:
			var previous: Variant = resource.get(name)
			resource.set(name, "x".repeat(Packet.MAX_STRING + 1))
			var oversized := Packet.CaptureState.new()
			oversized.intern(resource)
			_check(not oversized.error.is_empty(), "capture bounds live string " + name)
			resource.set(name, previous)

func _finish() -> void:
	print("EMPIRE CONTENT PACKET: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

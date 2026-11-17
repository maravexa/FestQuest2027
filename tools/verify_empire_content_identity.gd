extends Node
const Fast = preload("res://empire_icon/scripts/persistence/ei_content_identity.gd")
const Codec = preload("res://empire_icon/scripts/persistence/ei_world_codec.gd")
var failures := 0
func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		get_tree().quit(2)
		return
	_run.call_deferred()
func _check(ok: bool, text: String) -> void:
	print(("PASS " if ok else "FAIL ") + text)
	if not ok: failures += 1
func _same(resource: Resource, label: String) -> void:
	_check(JSON.stringify(Fast.definition(resource)) == JSON.stringify(Codec._definition(resource)), label)
func _run() -> void:
	ModLoader.set_mod_enabled("example_ei", false)
	ModLoader.set_mod_enabled("example_td", false)
	var began := Time.get_ticks_usec()
	var legacy: String = Codec.content_signature()
	var legacy_usec := Time.get_ticks_usec() - began
	began = Time.get_ticks_usec()
	_check(Fast.content_signature() == legacy, "fast complete identity matches legacy byte-for-byte")
	var fast_usec := Time.get_ticks_usec() - began
	_check(Fast.last_signature_phases.get("typed_definitions", 0) > 0, "exact built-in definitions use the typed identity path")
	_verify_nondefault_layouts()
	for card in CardDatabase.query([Constants.Season.S25], [], &""): _same(card, "card/ability descriptor parity " + str(card.id))
	var card: CardDefinition = CardDatabase.query([Constants.Season.S25], [], &"")[0]
	var attack: int = card.attack
	card.attack += 1
	_check(Fast.content_signature() == Codec.content_signature() and Fast.content_signature() != legacy, "direct in-place card mutation is freshly detected")
	card.attack = attack
	var ability := CardAbility.new()
	_same(ability, "cold built-in ability parity")
	ability.damage_modifier = 123
	ability.elemental_resistances.append(Constants.ElementType.FIRE)
	_same(ability, "live scalar and typed-array mutation parity")
	var faction: EIFactionDef = EILibrary.faction_def(0)
	var name := faction.display_name
	faction.display_name = "Changed live faction"
	_check(Fast.content_signature() == Codec.content_signature() and Fast.content_signature() != legacy, "direct faction mutation is freshly detected")
	faction.display_name = name
	EILibrary.reload()
	_check(Fast.content_signature() == Codec.content_signature(), "library reload preserves differential identity")
	# Same Script object, unsaved in-memory export-schema reload: disk hashes alone cannot detect this.
	var script: GDScript = ability.get_script()
	var original_source := script.source_code
	var original_id := script.get_instance_id()
	script.source_code = original_source + "\n@export var save_identity_reload_fixture: int = 17\n"
	var reloaded: int = script.reload(true)
	_check(reloaded == OK and script.get_instance_id() == original_id, "same-object export-schema reload succeeds")
	_same(ability, "same-object reload invalidates descriptor names")
	script.source_code = original_source
	_check(script.reload(true) == OK, "original built-in schema restored")
	_same(ability, "restored schema invalidates descriptors again")
	_check(Fast.content_signature() == Codec.content_signature(), "final full identity remains exact after reload")
	var dynamic_script := GDScript.new()
	dynamic_script.source_code = "extends Resource\nfunc _get_property_list() -> Array[Dictionary]:\n\treturn [{\"name\": str(get_meta(\"field\", \"fixture_a\")), \"type\": TYPE_INT, \"usage\": PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_SCRIPT_VARIABLE}]\nfunc _get(_property: StringName) -> Variant:\n\treturn int(get_meta(\"value\", 7))\n"
	_check(dynamic_script.reload() == OK, "dynamic custom property fixture compiles")
	var dynamic_resource := Resource.new()
	dynamic_resource.set_script(dynamic_script)
	_same(dynamic_resource, "unknown dynamic resource uses original descriptor path")
	dynamic_resource.set_meta("field", "fixture_b")
	dynamic_resource.set_meta("value", 9)
	_same(dynamic_resource, "dynamic layout/value mutation remains fresh")
	print("EMPIRE IDENTITY PERFORMANCE: " + JSON.stringify({"legacy_usec": legacy_usec, "fast_usec": fast_usec, "layouts": Fast._layouts.size()}))
	print("EMPIRE CONTENT IDENTITY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func _verify_nondefault_layouts() -> void:
	var packet = preload("res://empire_icon/scripts/persistence/ei_content_packet.gd")
	for layout: Array in packet.LAYOUTS:
		var script: Script = load(layout[0])
		var resource: Resource = script.new()
		var index := 0
		for property: Dictionary in resource.get_property_list():
			if not (int(property.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE) or not (int(property.usage) & PROPERTY_USAGE_STORAGE): continue
			var name := str(property.name)
			index += 1
			match int(property.type):
				TYPE_INT: resource.set(name, 10 + index)
				TYPE_FLOAT: resource.set(name, index + 0.125)
				TYPE_BOOL: resource.set(name, not resource.get(name))
				TYPE_STRING: resource.set(name, "field_" + name)
				TYPE_STRING_NAME: resource.set(name, StringName("field_" + name))
				TYPE_COLOR: resource.set(name, Color(float(index) / 100.0, 0.3, 0.4, 0.5))
		_check(index > 0, "nondefault fixture actually visits stored properties")
		_same(resource, "every nondefault stored scalar matches canonical reflection: " + str(layout[0]))
	var ability := CardAbility.new()
	ability.description = "x".repeat(packet.MAX_STRING + 1)
	_same(ability, "identity preserves canonical large text even when packet bounds decline it")

extends Node
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const Bridge = preload("res://mods/iconic_elements/scripts/network_bridge.gd")
const Battle = preload("res://mods/iconic_elements/scripts/battle_view.gd")
var checks := 0
var failures := 0
var capture_dir := ""

func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		get_tree().quit(2)
		return
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("Illustrated combat log: " + message)

func frames() -> void:
	for _i in 8:
		await get_tree().process_frame

func capture(label: String) -> void:
	if capture_dir.is_empty() or DisplayServer.get_name() == "headless":
		return
	await get_tree().create_timer(0.2).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(capture_dir.path_join(label + ".png"))

func run() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--ie-capture="):
			capture_dir = arg.trim_prefix("--ie-capture=")
	ProfileMgr.create_profile("Illustrated Log", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	var host := Control.new()
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(host)
	var source_image := Image.create(320, 160, false, Image.FORMAT_RGBA8)
	source_image.fill(Color.ORANGE_RED)
	var texture := ImageTexture.create_from_image(source_image)
	var focus := ArtFocus.new()
	focus.focal_point = Vector2(0.8, 0.5)
	focus.zoom = 2
	var log := CombatLogController.new()
	log.card_row_height = CombatLogController.CARD_ROW_HEIGHT
	log.card_reference_resolver = func(key: String) -> Dictionary:
		return {"name": "Illustrated Card", "texture": texture, "focus": focus} if key == "visible" else {}
	log.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	host.add_child(log)
	log.attach_overlay(host, CombatLogController.bar_height())
	var recorded: Array = []
	log.event_sink = func(prefix: String, text: String, kind: String, action: String) -> void: recorded.append([prefix, text, kind, action])
	log.set_turn_context(3, "C")
	var label := CombatLogController.fmt_creature("Illustrated Card", 0)
	var marked := CombatLogController.fmt_card_reference("visible", label)
	log.add_event(marked + " deals 4 damage to " + marked + ".", "combat", "attack")
	check(recorded[0] == ["[03:C] [attack]", label + " deals 4 damage to " + label + ".", "combat", "attack"], "replay sink retains the original named BBCode without image markers")
	check(log._all_events[0].cards.size() == 2 and not log._all_events[0].text.contains("card_ref"), "explicit repeated references are stored separately from text")
	var art: AtlasTexture = log._all_events[0].cards[0].texture
	check(art.region == ArtFocus.crop_rect(Vector2(320,160), focus) and art.get_width() == art.get_height(), "inline art is square and honors the card's authored focus")
	log.toggle_expanded()
	await frames()
	var row: RichTextLabel = log._log_rows.get_child(0)
	check(row.size.y >= 56 and row.get_meta("card_references").size() == 2 and not row.text.contains("Illustrated Card"), "expanded row doubles line height and replaces names with inline art")
	check(row.tooltip_text.contains("Illustrated Card") and row.accessibility_name.contains("Illustrated Card") and log._preview_label.text.contains("Illustrated Card"), "tooltip, accessible name and compact preview keep readable card identities")
	log.add_event("Illustrated Card says hello", "chat", "chat", [{"start":0,"length":16,"key":"visible"}])
	check(log._all_events.back().cards.is_empty(), "chat never resolves card references or matches names")
	log.add_event("Illustrated Card was mentioned without a reference.", "normal")
	check(log._all_events.back().cards.is_empty(), "unmarked matching names remain plain text")
	log.add_event(CombatLogController.fmt_card_reference("missing", "Missing art"), "warning")
	check(log._all_events.back().cards.is_empty() and log._all_events.back().text == "Missing art", "unavailable art falls back to the original card name")
	log.add_event("Wrong name", "normal", "", [{"start":0,"length":10,"key":"visible"}])
	check(log._all_events.back().cards.is_empty(), "mismatched reference metadata cannot replace unrelated prose")
	log.set_filter("Errors")
	check(log._log_rows.get_child_count() == 1 and log._log_rows.get_child(0).get_parsed_text().contains("Missing art"), "filters rebuild only matching rich rows")
	var recorded_count := recorded.size()
	log.add_event_prerendered("[01:D] [draw]", "Recorded card name", "normal")
	check(recorded.size() == recorded_count, "replayed lines never re-enter the recording sink")
	log.set_filter("All")
	check(log._log_rows.get_child_count() == 6, "legacy replay lines remain readable in tall rows")
	log.clear()
	check(log._log_rows.get_child_count() == 0 and log._all_events.is_empty(), "clear releases illustrated rows and event references")
	host.queue_free()
	await frames()
	var compact_host := Control.new()
	add_child(compact_host)
	var compact := CombatLogController.new()
	compact.game_context = DevCheats.Game.ICONS_TD
	compact_host.add_child(compact)
	compact.attach_overlay(compact_host, 42)
	compact.add_event("Tower fired", "combat")
	compact.toggle_expanded()
	check(compact._log_rows == null and compact._log_text.visible and compact._log_text.get_parsed_text().contains("Tower fired"), "other games keep their existing compact text presentation")
	compact_host.queue_free()
	await frames()

	var core := CardBattleController.new()
	add_child(core)
	await frames()
	var mik: CardDefinition = CardDatabase.get_card(&"mg_fire_mage_mik")
	var ram: CardDefinition = CardDatabase.get_card(&"mg_ice_mage_ram")
	if ram == null:
		ram = mik
	core._combat_log.set_turn_context(2, "C")
	core._combat_log.add_event(core._cdef(mik) + " × " + core._cdef(ram) + " · 5 damage", "combat", "attack")
	core._combat_log.add_event(core._cdef(ram) + " healed 3 HP.", "elements", "heal")
	core._combat_log.toggle_expanded()
	await frames()
	check(core._combat_log.card_row_height == 56 and core._combat_log._all_events[0].cards.size() == 2, "core battle formatters and resolver produce illustrated event rows")
	await capture("core-illustrated-log")
	core.queue_free()
	await frames()

	var catalog := TCGModContext.elements_catalog()
	var engine := Match.new()
	var deck: Array = []
	deck.resize(30)
	deck.fill("etg_v_1600")
	for position in 10:
		deck[position] = "etg_v_1603"
	var started := engine.start(catalog.cards, [deck,deck], [6,7], 90, 0)
	check(started, "Original native log fixture starts with its deterministic player opener")
	if not started:
		finish()
		return
	engine.players[0].name = str(catalog.cards.etg_v_1600.name)
	var pillar_index: int = engine.players[0].hand.find("etg_v_1600")
	var pillar_played := pillar_index >= 0 and engine.play(0, pillar_index)
	check(pillar_played, "native pillar play produces a public card reference")
	if not pillar_played:
		finish()
		return
	var index: int = engine.log.size() - 1
	var references: Array = engine.log_card_references(index)
	check(references.size() == 1 and references[0].start == (engine.players[0].name + " plays ").length(), "only the actual card span is marked when player and card names collide")
	if references.is_empty():
		finish()
		return
	var snapshot: Dictionary = engine.view_for_side(1)
	var bridge := Bridge.new()
	bridge._build_allowed_ids()
	check(bridge.valid_snapshot_cards(snapshot, catalog.cards), "public card sidecars satisfy LAN validation")
	var viewer := Match.new()
	viewer.cards = catalog.cards
	viewer.receive_view(snapshot)
	check(viewer.log == engine.log and viewer.log_card_references(index) == references, "LAN views retain both untouched log text and explicit public references")
	var forged := snapshot.duplicate(true)
	forged.log_refs[index][0].start = 0
	check(not bridge.valid_snapshot_cards(forged, catalog.cards), "LAN rejects a reference moved onto a colliding player name")
	forged = snapshot.duplicate(true)
	forged.log_refs[index][0].key = "mg_fire_mage_mik"
	check(not bridge.valid_snapshot_cards(forged, catalog.cards), "LAN rejects non-Original card identities in log references")
	forged = snapshot.duplicate(true)
	forged.log[index] = engine.players[0].name + " plays a card under cloak."
	check(not bridge.valid_snapshot_cards(forged, catalog.cards), "LAN rejects explicit references attached to a cloaked action")
	bridge.free()
	check(engine.end_turn(0) and engine.end_turn(1, 0 if engine.players[1].hand.size() >= 8 else -1), "native resource generation supplies the creature's play cost")
	check(engine.play(0, engine.players[0].hand.find("etg_v_1603")), "native creature play produces a focused illustration reference")
	var battle := Battle.new()
	battle.configure(catalog, engine, 0)
	add_child(battle)
	await frames()
	battle._combat_log.toggle_expanded()
	await frames()
	check(battle._combat_log.card_row_height == 56 and battle._combat_log._all_events.back().cards.size() == 1, "Elements battle consumes structured references through the shared renderer")
	await capture("elements-illustrated-log")
	battle.queue_free()
	await frames()
	finish()


func finish() -> void:
	print("ILLUSTRATED COMBAT LOG: %s (%d checks; %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

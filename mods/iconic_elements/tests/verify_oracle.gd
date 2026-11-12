extends Node
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const Oracle = preload("res://mods/iconic_elements/scripts/oracle_service.gd")
const OracleView = preload("res://mods/iconic_elements/scripts/oracle_view.gd")
const OracleWheel = preload("res://mods/iconic_elements/scripts/oracle_wheel.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const ProfileGuard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var checks := 0
var failures := 0
var audio_ids: Array[String] = []

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error("Oracle: " + message)

func _ready() -> void:
	if not ProfileGuard.require_isolated("Elements Oracle"):
		AudioMgr.request_quit(2)
		return
	run.call_deferred()

func wait_view(view:Control)->void:
	var deadline:=Time.get_ticks_msec()+15000
	while not bool(view.get_meta("menu_ready",false)) and Time.get_ticks_msec()<deadline:
		await get_tree().process_frame
	check(bool(view.get_meta("menu_ready",false)),"Oracle's visible content reaches the production ready state")

func run() -> void:
	ModLoader.set_mod_enabled("iconic_elements_s25",false) # Baseline Original pool; extension coverage has its own fixture.
	ProfileMgr.create_profile("Oracle audit", "res://icons_tcg/data/test/test_player_deck.tres")
	var profile := str(ProfileMgr.get_profile_id())
	var catalog := Catalog.new()
	catalog.rebuild(CardDatabase.get_all_cards())
	var collection := Collection.new()
	collection.configure(catalog)
	check(collection.choose_starter(6) == OK, "starter foundation")
	var oracle := Oracle.new()
	oracle.configure(catalog)
	AudioMgr.sfx_started.connect(func(id: StringName, _stream: AudioStream, _voice: AudioStreamPlayer) -> void: audio_ids.append(str(id)))
	var core_money := CurrencyMgr.get_doubloons_raw()
	var before: Dictionary = collection.owned_cards()
	var today := Oracle.utc_day()
	var claimed: Dictionary = oracle.claim(today, 2027)
	check(claimed.get("ok", false) and claimed.get("fresh", false), "first daily claim commits")
	if not claimed.get("ok", false):
		get_tree().quit(1)
		return
	var fortune: Dictionary = claimed.fortune
	check(not str(fortune.get("fortune_text", "")).is_empty(), "claim persists card-specific fortune text")
	check(not str(fortune.get("pet_id", "")).is_empty() and int(fortune.get("pet_battles", 0)) == Oracle.PET_BATTLES,
		"claim persists a concealed three-battle pet")
	var pet_card: Dictionary = catalog.cards.get(str(fortune.get("pet_id", "")), {})
	check(str(pet_card.get("kind", "")) == "creature" and not bool(pet_card.get("upgraded", false)) and not bool(pet_card.get("token", false)),
		"pet is an eligible base creature")
	collection.load_profile()
	check(collection.owned_count(str(fortune.card_id)) == int(before.get(fortune.card_id, 0)) + 1, "exact card granted once")
	var earned := CurrencyMgr.get_currency(Oracle.CURRENCY_ID)
	check(earned == int(fortune.electrum) and core_money == CurrencyMgr.get_doubloons_raw(), "Electrum isolated from doubloons")
	var restarted := Oracle.new()
	restarted.configure(catalog)
	var repeat: Dictionary = restarted.claim(today, 99)
	check(repeat.ok and not repeat.fresh and repeat.fortune == fortune, "restart cannot reroll fortune")
	check(restarted.claim(today - 1, 123).fortune == fortune and CurrencyMgr.get_currency(Oracle.CURRENCY_ID) == earned, "clock rollback cannot duplicate daily award")
	collection.load_profile()
	check(collection.owned_count(str(fortune.card_id)) == int(before.get(fortune.card_id, 0)) + 1, "duplicate claims preserve ownership")
	for element in range(1, 13):
		check(not oracle.eligible_cards(element, false).is_empty() and oracle.eligible_cards(element, true).size() == 1, "element has ordinary and nymph fortune pools %d" % element)
		for id: String in oracle.eligible_cards(element, false):
			var card: Dictionary = catalog.cards[id]
			check(not card.token and not card.upgraded and not str(card.name).begins_with("Mark of "), "Oracle excludes generated/upgraded/Mark cards")
	check(Oracle.ZODIAC[1] == "Capricorn" and Oracle.ZODIAC[12] == "Gemini" and Oracle.ZODIAC[5] == "Aries", "approved zodiac pairings")
	var view := OracleView.new()
	view.configure(catalog)
	add_child(view)
	await wait_view(view)
	check(view.wheel is IconicElementsOracleWheel and view.wheel.ELEMENT_ORDER.size() == 12,
		"Oracle uses a twelve-sector quanta and zodiac wheel")
	check(OracleWheel.ORACLE_ART.resource_path.ends_with("ie_psion_upgraded.png"),
		"Oracle wheel centers the upgraded Psion artwork")
	check(view._wheel_holder.get_parent() is BoxContainer
		and view._wheel_holder is not PanelContainer,
		"Oracle wheel floats directly over the screen background without panel chrome")
	check(view._title.position.y < ProfileBar.BAR_BOTTOM
		and absf(view._title.get_global_rect().get_center().x - view.get_global_rect().get_center().x) < 1.0,
		"Oracle title occupies the centered top band")
	check(view._reward_columns.get_child_count() == 3
		and view._reward_columns.get_child(0).name == &"ElectrumColumn"
		and view._reward_columns.get_child(1).name == &"CardColumn"
		and view._reward_columns.get_child(2).name == &"PetColumn",
		"Oracle rewards use Electrum, Card and Pet columns")
	check(view._reward_columns.get_child(1).get_child_count() == 2,
		"Oracle card column omits the redundant name label below the card")
	check(view._electrum_display._card_rect().size.is_equal_approx(view.reward_card._card_rect().size)
		and view._pet_display._card_rect().size.is_equal_approx(view.reward_card._card_rect().size),
		"Oracle reward borders use equal rectangles")
	check(view.reward_card._card_rect().size.x > 164.0
		and view.reward_card._card_rect().size.y > 232.0,
		"Oracle reward rectangles grow responsively beyond their minimum size")
	var electrum_heading := view._reward_columns.get_child(0).get_child(0) as Label
	var card_heading := view._reward_columns.get_child(1).get_child(0) as Label
	var pet_heading := view._reward_columns.get_child(2).get_child(0) as Label
	check(electrum_heading.position.y < view._electrum_display.position.y + view._electrum_display._card_rect().position.y
		and card_heading.position.y < view.reward_card.position.y + view.reward_card._card_rect().position.y
		and pet_heading.position.y < view._pet_display.position.y + view._pet_display._card_rect().position.y
		and electrum_heading.get_theme_font_size("font_size") == 20
		and card_heading.get_theme_font_size("font_size") == 20
		and pet_heading.get_theme_font_size("font_size") == 20,
		"reward headings stay at the container top above floating rectangles")
	check(view.reset_countdown_text(86399) == "One fortune per day · resets in 00:00:01"
		and view._reset_label.get_theme_font_size("font_size") == 20
		and view._reset_label.get_theme_color("font_color") == Color("e8c45d"),
		"Oracle shows a prominent live countdown to the UTC reset")
	check(OracleWheel.AETHER_CYAN == Color("3adbea")
		and OracleWheel.ZODIAC_GOLD == Color("e8c45d")
		and view._title.get_theme_color("font_color") == Color("71f5ff"),
		"Oracle menu and wheel use Aether cyan with gold zodiac glyphs")
	var back_style := view._back_button.get_theme_stylebox("normal") as StyleBoxFlat
	check(view._back_button.get_theme_color("font_color") == ExitButton.EXIT_RED
		and back_style != null and back_style.border_color == ExitButton.EXIT_RED,
		"Oracle Back button uses red text and border")
	view._pet_display.pressed.emit()
	check(view._preview.is_preview_visible(), "pet tap opens existing detail preview")
	var dismiss := InputEventKey.new()
	dismiss.keycode = KEY_ESCAPE; dismiss.pressed = true
	get_viewport().push_input(dismiss, true)
	await get_tree().process_frame
	check(not view._preview.is_preview_visible(), "pet detail Escape dismisses without leaving Oracle")
	view._pet_display.pressed.emit()
	var outside := InputEventScreenTouch.new()
	outside.index = 0; outside.position = Vector2(4, 4); outside.pressed = true
	get_viewport().push_input(outside, true)
	await get_tree().process_frame
	check(not view._preview.is_preview_visible() and not view._closed, "outside touch dismisses pet detail without closing Oracle")
	check(audio_ids.is_empty(), "saved fortune reopen does not replay spin or award audio")
	var oracle_closed: Array[bool] = [false]
	view.closed.connect(func() -> void: oracle_closed[0] = true)
	var cancel := InputEventKey.new()
	cancel.keycode = KEY_ESCAPE
	cancel.pressed = true
	get_viewport().push_input(cancel, true)
	await get_tree().process_frame
	check(oracle_closed[0], "Oracle Escape follows the Back action")
	check(view.wheel.selected_element == int(fortune.element)
		and view.reward_card.face_up
		and str(view.reward_card.card.get("id", "")) == str(fortune.card_id),
		"saved fortune aligns the wheel and awarded card")
	check(view._fortune_label.text == str(fortune.fortune_text)
		and view._status.get_theme_font_size("font_size") == view._reset_label.get_theme_font_size("font_size")
		and view._status.get_theme_color("font_color") == view._reset_label.get_theme_color("font_color")
		and view._electrum_display._electrum == int(fortune.electrum)
		and view._electrum_display._mode == IconicElementsOracleRewardCard.DisplayMode.ELECTRUM
		and view._pet_display.face_up
		and str(view._pet_display.card.get("id", "")) == str(fortune.pet_id)
		and view._pet_display.tooltip_text == str(pet_card.name),
		"right panel shows fortune, gold-framed Electrum, the named pet artwork and card")
	check(view._pet_display._card_rect().size.is_equal_approx(view.reward_card._card_rect().size)
		and view._pet_display.display_border_color() == Adapter.element_text_color(int(pet_card.element))
		and view._electrum_display.display_border_color() == Color("e8c45d")
		and view._electrum_display._currency_symbol != null
		and view._electrum_display._currency_symbol._definition == CurrencyMgr.get_currency_definition(Oracle.CURRENCY_ID),
		"pet uses its quanta border and Electrum reuses the configured profile-bar symbol")
	for element in range(1, 13):
		check(view.wheel._quanta_textures.get(element) == Adapter.pip_texture(element)
			and view.wheel._zodiac_textures.get(element) != null,
			"wheel sector reuses the active card/match quanta symbol %d" % element)
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-oracle=") and DisplayServer.get_name() != "headless":
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(arg.trim_prefix("--capture-oracle="))
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(OS.get_environment("PARITY_PCM_DIR").get_base_dir() + "/oracle-named-pet.png")
	view._reveal()
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(OS.get_environment("PARITY_PCM_DIR").get_base_dir() + "/oracle-detail.png")
	check(view._preview.is_preview_visible(), "saved reward can be inspected")
	view.queue_free()
	await get_tree().process_frame
	var pet_match := Match.new()
	var pet_deck: Array = []
	for _index in 30:
		pet_deck.append("etg_v_1600")
	check(pet_match.start(catalog.cards, [pet_deck, pet_deck.duplicate()], [6, 7], 42, 0, [str(fortune.pet_id), ""]),
		"Oracle pet enters a non-PvP native match")
	check(pet_match.players[0].creatures.any(func(unit: Dictionary) -> bool: return unit.id == str(fortune.pet_id) and int(unit.slot) == 22),
		"pet occupies the final creature slot")
	pet_match.configure_level({"id": 1, "hp": 120})
	check(pet_match.players[0].creatures.any(func(unit: Dictionary) -> bool: return unit.id == str(fortune.pet_id) and int(unit.slot) == 22),
		"pet survives campaign difficulty configuration")
	check(restarted.active_pet().battles == 3, "pet begins with three non-PvP battles")
	check(restarted.consume_pet_battle(str(fortune.pet_id)) and restarted.active_pet().battles == 2, "first pet battle persists")
	check(restarted.consume_pet_battle(str(fortune.pet_id)) and restarted.active_pet().battles == 1, "second pet battle persists")
	check(restarted.consume_pet_battle(str(fortune.pet_id)) and restarted.active_pet().is_empty(), "third pet battle expires pet")
	check(not restarted.consume_pet_battle(str(fortune.pet_id)), "expired pet cannot be consumed again")
	var next: Dictionary = restarted.claim(today + 1, 2028)
	check(next.ok and next.fresh, "next UTC day allows a claim")
	var saved_path := ProfileMgr.get_profile_path(Oracle.FILE_NAME)
	var saved := FileAccess.get_file_as_string(saved_path)
	var corrupt := FileAccess.open(saved_path, FileAccess.WRITE)
	corrupt.store_string("{invalid")
	corrupt.close()
	check(not restarted.claim(today + 2).ok and FileAccess.get_file_as_string(saved_path) == "{invalid", "malformed fortune preserved and blocks payout")
	var restore := FileAccess.open(saved_path, FileAccess.WRITE)
	restore.store_string(saved)
	restore.close()
	ProfileMgr.create_profile("Oracle second", "res://icons_tcg/data/test/test_player_deck.tres")
	check(not oracle.claim(today + 3).ok and str(ProfileMgr.get_profile_id()) != profile, "stale profile cannot claim")
	check(CurrencyMgr.get_currency(Oracle.CURRENCY_ID) == 0, "new profile Electrum independent")
	var other_collection := Collection.new()
	other_collection.configure(catalog)
	check(other_collection.choose_starter(6) == OK, "second starter")
	var other_oracle := Oracle.new()
	other_oracle.configure(catalog)
	check(other_oracle.claim(today - 1, 2029).ok, "previous day fortune")
	var tomorrow_view := OracleView.new()
	tomorrow_view.configure(catalog)
	add_child(tomorrow_view)
	await wait_view(tomorrow_view)
	audio_ids.clear()
	tomorrow_view._reveal()
	await tomorrow_view.reveal_finished
	print("ORACLE AUDIO: ", audio_ids)
	check(audio_ids.count("elements_private/2860") == 1 and audio_ids.count("elements_private/2867") == 1, "fresh reveal plays one spin and one award cue")
	check(not tomorrow_view._action.disabled and tomorrow_view._action.text == "VIEW CARD", "new UTC day completes the wheel reveal")
	check(other_oracle.current_fortune().last_day == today, "animated reveal saves today before showing reward")
	check(tomorrow_view.wheel.selected_element == int(tomorrow_view._fortune.element)
		and tomorrow_view._fortune_label.text == str(tomorrow_view._fortune.fortune_text),
		"animated wheel and fortune text match the award")
	var balance_before_failure := CurrencyMgr.get_currency(Oracle.CURRENCY_ID)
	var blocker := ProfileMgr.get_profile_path(Oracle.FILE_NAME) + ".tmp"
	check(DirAccess.make_dir_recursive_absolute(blocker) == OK, "inject Oracle participant interruption")
	check(not tomorrow_view.service.claim(today + 1, 2030).ok, "interrupted Oracle commit reports failure")
	check(DirAccess.remove_absolute(blocker) == OK, "release Oracle storage interruption")
	tomorrow_view._fortune = {}
	tomorrow_view._finished()
	var recovered_fortune: Dictionary = tomorrow_view._fortune
	check(not recovered_fortune.is_empty() and int(recovered_fortune.last_day) == today + 1, "view reloads recovered fortune rather than stale result")
	check(tomorrow_view._status.text.contains(str(catalog.cards[recovered_fortune.card_id].name)), "recovered UI names actual reward")
	check(CurrencyMgr.get_currency(Oracle.CURRENCY_ID) == balance_before_failure + int(recovered_fortune.electrum), "Oracle interrupted currency and card settle together once")
	check(not tomorrow_view.service.claim(today + 1, 999).fresh, "recovered Oracle cannot reroll")
	tomorrow_view.queue_free()
	await get_tree().process_frame
	ProfileMgr.create_profile("Oracle interrupted", "res://icons_tcg/data/test/test_player_deck.tres")
	var cancel_collection := Collection.new()
	cancel_collection.configure(catalog)
	check(cancel_collection.choose_starter(6) == OK, "interrupted reveal starter")
	var interrupted := OracleView.new()
	interrupted.configure(catalog)
	add_child(interrupted)
	await wait_view(interrupted)
	audio_ids.clear()
	interrupted._reveal()
	var committed: Dictionary = interrupted.service.current_fortune().duplicate(true)
	interrupted._close()
	check(not AudioMgr._private_sfx_voices.any(func(voice: AudioStreamPlayer) -> bool: return int(voice.get_meta("sfx_owner", 0)) == interrupted.get_instance_id()), "closing spin removes owned audio voices immediately")
	await interrupted.wheel.spin_finished
	await get_tree().process_frame
	check(audio_ids.count("elements_private/2860") == 1 and not "elements_private/2867" in audio_ids, "closing spin cancels late award audio")
	check(interrupted.service.current_fortune() == committed and not interrupted.service.claim(Oracle.utc_day()).fresh, "closing spin retains exactly one committed reward")
	interrupted.queue_free()
	await get_tree().process_frame
	print("ICONIC ELEMENTS ORACLE: %s (%d checks; %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	get_tree().quit(0 if failures == 0 else 1)

extends Control
## Entry menu owns navigation and delegates all match actions to the mod engine.
signal closed
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const Style = preload("res://mods/iconic_elements/scripts/menu_style.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const ArtMapping = preload("res://mods/iconic_elements/scripts/art_mapping.gd")
const Battle = preload("res://mods/iconic_elements/scripts/battle_view.gd")
const CollectionView = preload("res://mods/iconic_elements/scripts/collection_view.gd")
const Preview = preload("res://mods/iconic_elements/scripts/preview_controller.gd")
const Rewards = preload("res://mods/iconic_elements/scripts/reward_flow.gd")
const Loot = preload("res://mods/iconic_elements/scripts/loot_policy.gd")
const BountyVisuals = preload("res://shared/ui/bounty_poster_visuals.gd")
const MULTIPLAYER_PATH := "res://mods/iconic_elements/scripts/multiplayer_controller.gd"
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const Oracle = preload("res://mods/iconic_elements/scripts/oracle_service.gd")
const OracleView = preload("res://mods/iconic_elements/scripts/oracle_view.gd")
const CurrencySymbol = preload("res://shared/ui/currency_symbol.gd")
const RewardNotificationMarker = preload("res://shared/ui/reward_notification_marker.gd")
const ModPopup = preload("res://mods/iconic_elements/scripts/popup.gd")
const ElementGradientLabel = preload("res://mods/iconic_elements/scripts/element_gradient_label.gd")
const ScoreTracker = preload("res://mods/iconic_elements/scripts/score_tracker.gd")
const Progression = preload("res://mods/iconic_elements/scripts/progression_policy.gd")
const MUSIC_INTRO_EXTENDED: StringName = &"iconic_elements_intro_extended"
const MUSIC_FALSE_GOD: StringName = &"iconic_elements_false_god"
const LOCKED_FALSE_GOD_COLOR := Color("777777")
const MUSIC_TRACKS: Array[Dictionary] = [
	{"id": MUSIC_INTRO_EXTENDED, "path": "res://mods/iconic_elements/assets/music/etg_intro_piano_extended.mp3", "title": "Elements Intro — Piano (Extended)", "gain_db": 20.7},
	{"id": &"iconic_elements_intro_piano", "path": "res://mods/iconic_elements/assets/music/etg_intro_piano.mp3", "title": "Elements Intro — Piano", "gain_db": 1.2},
	{"id": &"iconic_elements_intro_guitar", "path": "res://mods/iconic_elements/assets/music/etg_intro_guitar.mp3", "title": "Elements Intro — Guitar", "gain_db": 8.0},
	{"id": MUSIC_FALSE_GOD, "path": "res://mods/iconic_elements/assets/music/etg_false_god.mp3", "title": "False God", "gain_db": -5.9},
]

var launch_mode := "campaign"
var quickplay_config: Dictionary = {}
var collection = Collection.new()
var catalog = Catalog.new()
var match_state = Match.new()
var selected_mark: int = 6
var selected_deck: Array = []
var selected_deck_id := "etg_starter_6"
var selected_deck_name := "Fire Starter"
var _deck_options: Array[Dictionary] = []
var level_buttons: Array[Button] = []
var _campaign_vision_remaining := 0
var _vision_admitted_match := ""
var _menu: Control
var _transition_gate: Control
var _transition_generation := 0
var _transition_last_input_ms := 0
var _menu_accepting_input := true
var _transition_touches: Dictionary = {}
var _profile_bar: ProfileBar
var _overlay: Control
var _status: Label
var _preview: Control
var _play_pending: bool = false
var _ai_generation := 0
var _reward_flow: RefCounted
var _results_shown := false
var _level_opponents: Dictionary = {}
var _quest_button: Button
var _oracle_button: Button
var _score_button: Button
var _quest_reward_marker: Control
var _oracle_reward_marker: Control

func _ready() -> void:
	var gate=preload("res://shared/ui/menu_readiness.gd").begin(self,closed.emit)
	await gate.painted()
	if not is_inside_tree() or is_queued_for_deletion():return
	if preload("res://mods/iconic_elements/scripts/semantic_av.gd").private_enabled():
		AudioMgr.require_original_sfx(self)
	if preload("res://mods/iconic_elements/scripts/semantic_av.gd").private_enabled():
		DisplayServer.window_set_title("Iconic Elements — PRIVATE AUDIO DEVELOPMENT")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var backdrop := ColorRect.new()
	backdrop.color = Color("080b12")
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	if catalog.rules.is_empty():
		var error_column := Style.column(Style.margin(self, 160, 60), 24)
		var error_label := Style.label(error_column, catalog.error, 26, MenuStyle.MOD_ORANGE)
		error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		Style.button(error_column, "BACK TO MODS", _close, Style.MUTED)
		gate.finish()
		return
	catalog.load_overrides()
	catalog.load_customizations()
	catalog.rebuild(CardDatabase.get_all_cards())
	collection.configure(catalog)
	if not TCGModContext.ensure_elements_starter(self, _finish_ready, _close):
		gate.finish()
		return
	_finish_ready()
	gate.finish()

func _finish_ready() -> void:
	if not TCGModContext.ensure_elements_starter(self, _finish_ready, _close):
		return
	collection.load_profile()
	_register_music()
	AudioMgr.play_music(MUSIC_INTRO_EXTENDED, 0.8)
	for track_id: StringName in [MUSIC_INTRO_EXTENDED, &"iconic_elements_intro_piano", &"iconic_elements_intro_guitar"]:
		AudioMgr.unlock_music(track_id)
	var active: Dictionary = collection.active_deck()
	if not active.is_empty():
		_select_deck(str(active.id))
	_build_menu()
	_profile_bar = ProfileBar.new()
	_profile_bar.game_context = DevCheats.Game.ICONIC_ELEMENTS
	_profile_bar.exit_action = _close
	_profile_bar.editor_closed.connect(_reload_profile)
	add_child(_profile_bar)
	if launch_mode == "quickplay":
		_start_quickplay.call_deferred()
	if not catalog.error.is_empty():
		_status.text = catalog.error
	# Let every shared profile control finish its signal handler before removing overlays.
	ProfileMgr.profile_switched.connect(func(_id: String, _name: String) -> void: _reload_profile.call_deferred())
	ProfileMgr.profile_created.connect(func(_name: String) -> void: _reload_profile.call_deferred())
	ProfileMgr.profile_deleted.connect(_reload_profile, CONNECT_DEFERRED)

func _reload_profile() -> void:
	if not TCGModContext.ensure_elements_starter(self, _reload_profile, _close):
		return
	if _overlay != null:
		_close_overlay()
	catalog.load_customizations()
	catalog.rebuild(CardDatabase.get_all_cards())
	collection.configure(catalog)
	_register_music()
	_deck_options = _all_decks()
	var active: Dictionary = collection.active_deck()
	_select_deck(str(active.get("id", "etg_starter_6")))
	_refresh_menu()
	_status.text = catalog.customization_error

func _begin_menu_transition() -> void:
	# Initial construction already has the shared painted/released-input gate.
	# Keep the legacy barrier for later in-place returns, without stacking two gates.
	if not bool(get_meta("menu_ready",true)):
		_menu_accepting_input=true
		return
	_menu_accepting_input = false
	_transition_generation += 1
	_transition_last_input_ms = Time.get_ticks_msec()
	if not is_instance_valid(_transition_gate):
		_transition_gate = Control.new()
		_transition_gate.name = "CampaignTransitionInputGate"
		_transition_gate.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_transition_gate.mouse_filter = Control.MOUSE_FILTER_STOP
		_transition_gate.z_index = 4095
		add_child(_transition_gate)
	_finish_menu_transition.call_deferred(_transition_generation)

func _input(event: InputEvent) -> void:
	if _menu_accepting_input: return
	if event is InputEventScreenTouch:
		if event.pressed and not event.canceled: _transition_touches[event.index] = true
		else: _transition_touches.erase(event.index)
	if event is InputEventMouseButton or event is InputEventScreenTouch or event is InputEventKey or event is InputEventJoypadButton:
		_transition_last_input_ms = Time.get_ticks_msec()
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		_transition_touches.clear()

func _finish_menu_transition(generation: int) -> void:
	# Drain input queued during synchronous construction, then require a painted
	# destination and a quiet release interval before accepting a fresh press.
	await get_tree().process_frame
	if DisplayServer.get_name() != "headless": await RenderingServer.frame_post_draw
	else: await get_tree().process_frame
	while is_inside_tree() and not is_queued_for_deletion() and generation == _transition_generation:
		if menu_content_ready() and Time.get_ticks_msec() - _transition_last_input_ms >= 180 and _transition_touches.is_empty() and not Input.is_anything_pressed():
			_menu_accepting_input = true
			if is_instance_valid(_transition_gate): _transition_gate.queue_free()
			_transition_gate = null
			return
		await get_tree().process_frame

func _build_menu() -> void:
	_begin_menu_transition()
	collection.load_profile()
	_menu = Style.margin(self, int(ProfileBar.BAR_BOTTOM + 24))
	var layout := Style.column(_menu, 18)
	var title_row := Control.new()
	title_row.custom_minimum_size.y = 72
	title_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout.add_child(title_row)
	var heading_slot := MarginContainer.new()
	heading_slot.anchor_right = 1.0 / 3.0
	heading_slot.anchor_bottom = 1.0
	title_row.add_child(heading_slot)
	var heading := ElementGradientLabel.new()
	heading.text = "ICONIC ELEMENTS"
	heading.add_theme_font_size_override("font_size", 54)
	heading.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	heading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	heading_slot.add_child(heading)
	var progress: Dictionary = collection.progression_state()
	var score_slot := MarginContainer.new()
	score_slot.anchor_left = 1.0 / 3.0
	score_slot.anchor_right = 2.0 / 3.0
	score_slot.anchor_bottom = 1.0
	title_row.add_child(score_slot)
	_score_button = Style.button(score_slot, "SCORE: %d" % int(progress.get("score", 0)), _open_score_tracker, Style.GOLD)
	_score_button.name = "ScoreTrackerButton"
	_score_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_score_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_score_button.custom_minimum_size.x = 220
	_score_button.tooltip_text = "Open your campaign score history."
	var help_slot := MarginContainer.new()
	help_slot.anchor_left = 2.0 / 3.0
	help_slot.anchor_right = 1.0
	help_slot.anchor_bottom = 1.0
	title_row.add_child(help_slot)
	var help := Style.button(help_slot, "HOW TO PLAY", _show_help, Style.GOLD)
	help.size_flags_horizontal = Control.SIZE_SHRINK_END
	help.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 24)
	layout.add_child(row)
	_build_levels(row)
	_status = Style.label(layout, "", 18, Style.MUTED)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if OS.has_feature("private_elements_audio") and not OS.has_feature("private_elements_audio_bundled"):
		Style.button(layout, "PRIVATE AUDIO", _open_private_audio, Style.GOLD)

func _build_levels(parent: Node) -> void:
	var vision := Oracle.new()
	vision.configure(catalog)
	_campaign_vision_remaining = vision.vision_remaining()
	level_buttons.clear()
	var column := Style.column(parent, 9)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var levels := HBoxContainer.new()
	levels.add_theme_constant_override("separation", 10)
	levels.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(levels)
	_level_opponents.clear()
	for level: Dictionary in catalog.level_definitions():
		var id := int(level.id)
		if id == 5:
			continue
		var campaign_tier := 5 if id == 6 else id
		var accent: Color = _level_accent(campaign_tier)
		var foe_element := randi_range(1, 12)
		var opponent: Dictionary = catalog.opponent_definition(id, foe_element, Time.get_ticks_usec() + id)
		var unlocked := collection.level_unlocked(id)
		var identity := _campaign_identity(level, opponent, unlocked)
		_level_opponents[id] = opponent.duplicate(true)
		# Resolve all RNG-dependent selections before yielding any presentation work.
		var art_id: StringName = _representative_art_id(opponent, campaign_tier) if _campaign_vision_remaining > 0 and not identity.concealed else &""
		_build_poster(levels, level, id, campaign_tier, accent, opponent, unlocked, identity, str(art_id))
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 14
	column.add_child(spacer)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	column.add_child(actions)
	var pvp := Style.button(actions, "PVP", _open_multiplayer, Color("be91ec"), 64)
	pvp.name = "PVPButton"
	pvp.disabled = not BuildProfile.has_lan_multiplayer()
	pvp.tooltip_text = "Play IconicElements on LAN." if not pvp.disabled else "LAN multiplayer is available in native builds."
	var editor := Style.button(actions, "CARD LIBRARY", _open_editor, Color("67d47a"), 64)
	editor.name = "CardEditorButton"
	_quest_button = Style.button(actions, "QUESTS", _open_quests, Style.GOLD, 64)
	_quest_button.name = "QuestsButton"
	_quest_reward_marker = RewardNotificationMarker.attach_to(_quest_button)
	_oracle_button = Style.button(actions, "ORACLE", _open_oracle, Color("61a9e8"), 64)
	_oracle_button.name = "OracleButton"
	_oracle_button.text = "%d  ORACLE" % _campaign_vision_remaining
	_oracle_button.icon = _foresight_icon()
	_oracle_button.add_theme_constant_override("icon_max_width", 38)
	_oracle_button.expand_icon = true
	_oracle_button.tooltip_text = "Foresight: %d Campaign matches remaining. A fresh daily spin refreshes it to 7." % _campaign_vision_remaining
	MenuStyle.normalize_button_fonts([pvp, editor, _quest_button, _oracle_button], 32, 24)
	MenuStyle.normalize_button_fonts([_score_button], 32, 24)
	_oracle_reward_marker = RewardNotificationMarker.attach_to(_oracle_button)
	var quest: Dictionary = collection.quest_status()
	_quest_button.tooltip_text = str(quest.get("text", ""))
	_quest_reward_marker.visible = bool(quest.get("ready", false))
	var oracle_service := Oracle.new()
	oracle_service.configure(catalog)
	_oracle_reward_marker.visible = oracle_service.available()
	if _profile_bar != null and is_instance_valid(_profile_bar):
		# A campaign refresh appends its menu after the profile bar; restore the
		# bar's draw/input priority so Deck, Shop, and Exit remain clickable.
		move_child(_profile_bar, get_child_count() - 1)

func menu_content_ready() -> bool:
	return level_buttons.size() == 6

func _build_poster(levels: Node, level: Dictionary, id: int, campaign_tier: int, accent: Color,
		opponent: Dictionary, unlocked: bool, identity: Dictionary, art_id: String) -> void:
	var button := Button.new()
	button.pressed.connect(func() -> void:
		if _menu_accepting_input:
			preload("res://mods/iconic_elements/scripts/semantic_av.gd").play_menu_click()
		_request_start_level(id, opponent.duplicate(true)))
	levels.add_child(button)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	button.custom_minimum_size = Vector2(150, UITouch.min_target(120))
	button.clip_text = true
	button.tooltip_text = str(level.description)
	button.disabled = not level.get("available", true) or opponent.is_empty() or not unlocked
	if not unlocked:
		button.tooltip_text = "Complete the seven quests to unlock False Gods."
	BountyVisuals.style_button(button, accent, not button.disabled)
	level_buttons.append(button)
	var inset := MarginContainer.new()
	inset.set_anchors_preset(Control.PRESET_FULL_RECT)
	for margin: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		inset.add_theme_constant_override(margin, 14)
	inset.clip_contents = true
	BountyVisuals.ignore_mouse(inset)
	button.add_child(inset)
	var contents := VBoxContainer.new()
	contents.add_theme_constant_override("separation", 10)
	BountyVisuals.ignore_mouse(contents)
	inset.add_child(contents)

	# The level name stands alone; the outline keeps each tier color readable on its dark band.
	var title_box := PanelContainer.new()
	title_box.add_theme_stylebox_override("panel", BountyVisuals.title_style(accent))
	BountyVisuals.ignore_mouse(title_box)
	contents.add_child(title_box)
	var title := Style.label(title_box, str(identity.title).to_upper(), 30, accent)
	title.name = "LevelTitle"
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	title.custom_minimum_size.y = 44
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.clip_text = true
	title.add_theme_color_override("font_outline_color", Color.BLACK)
	title.add_theme_constant_override("outline_size", 8)
	BountyVisuals.embolden_label(title, 0.6)

	# Rarity owns a separate band and divider, matching the campaign poster hierarchy.
	var rarity_box := PanelContainer.new()
	rarity_box.add_theme_stylebox_override("panel", BountyVisuals.title_style(accent))
	BountyVisuals.ignore_mouse(rarity_box)
	contents.add_child(rarity_box)
	var rarity := Style.label(rarity_box, str(identity.rarity), 21, accent)
	rarity.name = "RarityLabel"
	rarity.autowrap_mode = TextServer.AUTOWRAP_OFF
	rarity.custom_minimum_size.y = 32
	rarity.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rarity.clip_text = true

	# The campaign portrait component owns responsive framing and the caption; Elements requests
	# the complete uncropped source image and captions it with the rolled opponent deck name.
	var can_reveal: bool = _campaign_vision_remaining > 0 and not identity.concealed
	var border_elements: Array[int] = []
	if can_reveal: border_elements = _deck_border_elements(opponent)
	var border_colors: Array[Color] = []
	for element: int in border_elements: border_colors.append(Adapter.element_color(element))
	if border_colors.is_empty(): border_colors.append(LOCKED_FALSE_GOD_COLOR)
	var portrait_reference: Dictionary = {}
	if can_reveal:
		portrait_reference = Adapter.artwork_reference(catalog.cards.get(str(art_id), {}))
		if portrait_reference.is_empty(): portrait_reference = {"texture": Adapter.pip_texture(int(opponent.get("mark", 0)))}
	var portrait := BountyVisuals.portrait(StringName(art_id), accent, not button.disabled, button, true,
		"???", null, border_colors, can_reveal and border_elements.size() > 3, portrait_reference)
	_redact_campaign_portrait(portrait)
	var portrait_art := portrait.find_child("CardArt", true, false) as TextureRect
	if can_reveal:
		portrait_art.show()
		var portrait_ref: WeakRef = weakref(portrait)
		portrait_art.artwork_ready.connect(func() -> void:
			var current: Control = portrait_ref.get_ref()
			if current == null or not current.is_inside_tree(): return
			var image := current.find_child("CardArt", true, false) as TextureRect
			if image.texture == null: return
			current.find_child("RedactedArt", true, false).hide()
			current.find_child("RedactedCaption", true, false).hide()
			(current.get_child(current.get_child_count() - 1) as Label).text = str(identity.caption))
	else:
		portrait_art.set_process(false)
	portrait.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var portrait_holder := portrait.get_child(0) as Control
	portrait_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	contents.add_child(portrait)
	contents.add_child(_poster_divider(accent))

	# Rewards consume the poster's remaining lower third inside one translucent campaign cell.
	var reward_panel := PanelContainer.new()
	reward_panel.name = "RewardPanel"
	reward_panel.size_flags_vertical = Control.SIZE_SHRINK_END
	var reward_style := StyleBoxFlat.new()
	reward_style.bg_color = Color(0.12, 0.12, 0.14, 0.76)
	reward_style.border_color = accent
	reward_style.set_border_width_all(1)
	reward_style.set_corner_radius_all(5)
	reward_style.set_content_margin_all(10)
	reward_panel.add_theme_stylebox_override("panel", reward_style)
	BountyVisuals.ignore_mouse(reward_panel)
	contents.add_child(reward_panel)
	var button_ref: WeakRef = weakref(button)
	var reward_panel_ref: WeakRef = weakref(reward_panel)
	var size_rewards := func() -> void:
		var current_button: Button = button_ref.get_ref()
		var current_panel: PanelContainer = reward_panel_ref.get_ref()
		if current_button != null and current_panel != null:
			current_panel.custom_minimum_size.y = maxf(150.0, current_button.size.y * 0.32)
	button.resized.connect(size_rewards)
	size_rewards.call_deferred()
	var rewards := VBoxContainer.new()
	rewards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rewards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rewards.add_theme_constant_override("separation", 2)
	BountyVisuals.ignore_mouse(rewards)
	reward_panel.add_child(rewards)
	for entry: Array in [["MASTERY", str(Loot.currency(id, 100, 100)), MenuStyle.COIN_GOLD, true], ["COST", "FREE" if Loot.LEVEL_COSTS[id] == 0 else str(Loot.LEVEL_COSTS[id]), MenuStyle.COIN_GOLD, Loot.LEVEL_COSTS[id] != 0], ["SPINS", "3 ★" if id == 6 else str(Loot.LEVEL_SPINS[id]), MenuStyle.COIN_GOLD if id == 6 else Color.WHITE, false], ["HP", str(level.hp), Color("67d47a"), false]]:
		if rewards.get_child_count() > 0:
			var divider := ColorRect.new()
			divider.color = accent
			divider.custom_minimum_size.y = 1
			BountyVisuals.ignore_mouse(divider)
			rewards.add_child(divider)
		var reward_row := HBoxContainer.new()
		reward_row.name = str(entry[0])
		reward_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		reward_row.add_theme_constant_override("separation", 8)
		BountyVisuals.ignore_mouse(reward_row)
		rewards.add_child(reward_row)
		var key := Style.label(reward_row, entry[0], 21, entry[2])
		key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		key.size_flags_vertical = Control.SIZE_EXPAND_FILL
		key.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		key.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		var amount := HBoxContainer.new()
		amount.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		amount.size_flags_vertical = Control.SIZE_EXPAND_FILL
		amount.add_theme_constant_override("separation", 4)
		BountyVisuals.ignore_mouse(amount)
		reward_row.add_child(amount)
		if entry[3]:
			var coin := CurrencySymbol.new()
			coin.configure(CurrencyMgr.get_currency_definition(Collection.CURRENCY_ID))
			coin.custom_minimum_size = Vector2(21, 21)
			coin.name = "ElectrumIcon"
			coin.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			amount.add_child(coin)
		var value := Style.label(amount, entry[1], 21, entry[2])
		value.name = "Value"
		value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		value.size_flags_vertical = Control.SIZE_EXPAND_FILL
		value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		MenuStyle.autoscale_label(key, 21, 15)
		MenuStyle.autoscale_label(value, 21, 15)
	BountyVisuals.fit_content(button, inset, contents, false)

func _campaign_identity(level: Dictionary, opponent: Dictionary, unlocked: bool) -> Dictionary:
	var concealed := int(level.get("id", -1)) == 6 and not unlocked
	return {
		"concealed": concealed,
		"title": "???" if concealed else str(level.get("name", "")),
		"rarity": "???" if concealed else str(level.get("rarity", "")),
		"caption": "???" if concealed else str(opponent.get("name", "Unknown Deck")),
	}

func _redact_campaign_portrait(portrait: Control) -> void:
	var frame := portrait.find_child("ArtFrame", true, false) as PanelContainer
	var art := portrait.find_child("CardArt", true, false) as TextureRect
	var caption := portrait.get_child(portrait.get_child_count() - 1) as Label
	if frame == null:
		return
	# The shared locked treatment dims ordinary portraits; this concealment owns an opaque neutral face.
	frame.modulate = Color.WHITE
	if art != null:
		art.hide()
	if caption != null:
		# Preserve the shared caption row's minimum height so this portrait aligns with every other tier.
		caption.text = "???"
	var redaction := ColorRect.new()
	redaction.name = "RedactedArt"
	redaction.color = LOCKED_FALSE_GOD_COLOR
	redaction.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(redaction)
	var redacted_caption := Label.new()
	redacted_caption.name = "RedactedCaption"
	redacted_caption.text = "?"
	redacted_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	redacted_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	redacted_caption.add_theme_color_override("font_color", Color.BLACK)
	redacted_caption.add_theme_font_size_override("font_size", 30)
	BountyVisuals.ignore_mouse(redacted_caption)
	frame.add_child(redacted_caption)
	BountyVisuals.embolden_label(redacted_caption, 0.7)

func _level_accent(level: int) -> Color:
	match level:
		0: return Color("4f8cff") # Blue
		1: return Color("35d7e8") # Cyan
		2: return Color("67d47a") # Green
		3: return Color("f2cc4d") # Yellow
		4: return Color("f39a3c") # Orange
		5, 6: return Color("e5484d") # Red; rules ID 6 retains the omitted Top 50 slot.
	return Color.WHITE

func _poster_divider(color: Color) -> HSeparator:
	var divider := HSeparator.new()
	var line := StyleBoxFlat.new()
	line.bg_color = color
	line.content_margin_top = 1
	line.content_margin_bottom = 1
	divider.add_theme_stylebox_override("separator", line)
	BountyVisuals.ignore_mouse(divider)
	return divider

func _representative_art_id(deck: Dictionary, level_id: int = -1) -> StringName:
	var exact_name_matches: Array[String] = []
	var related_name_matches: Array[String] = []
	var illustrated_creatures: Array[String] = []
	var illustrated_others: Array[String] = []
	var creatures: Array[String] = []
	var others: Array[String] = []
	var deck_name := ArtMapping.normalized_name(str(deck.get("name", "")))
	for id: String in deck.get("cards", []):
		if not catalog.cards.has(id) or id in creatures or id in others:
			continue
		var card: Dictionary = catalog.cards[id]
		var creature := str(card.get("kind", "")) == "creature"
		var has_art := Adapter.has_card_art(card)
		if has_art and not deck_name.is_empty():
			var card_name := ArtMapping.normalized_name(str(card.get("name", "")))
			if card_name == deck_name:
				exact_name_matches.append(id)
			elif card_name.begins_with(deck_name) or deck_name.begins_with(card_name):
				related_name_matches.append(id)
		if creature:
			creatures.append(id)
			if has_art:
				illustrated_creatures.append(id)
		else:
			others.append(id)
			if has_art:
				illustrated_others.append(id)
	var candidates: Array[String] = exact_name_matches
	if candidates.is_empty():
		candidates = related_name_matches
	if candidates.is_empty():
		candidates = illustrated_creatures
	if candidates.is_empty():
		candidates = illustrated_others
	# The final two visible campaign tiers are orange and red. Prefer their
	# upgraded illustrations without inventing art when a deck has none.
	if level_id in [4, 5, 6]:
		var upgraded: Array[String] = candidates.filter(func(id: String) -> bool:
			return bool(catalog.cards.get(id, {}).get("upgraded", false)))
		if upgraded.is_empty():
			upgraded.assign(illustrated_creatures.filter(func(id: String) -> bool:
				return bool(catalog.cards.get(id, {}).get("upgraded", false))))
		if upgraded.is_empty():
			upgraded.assign(illustrated_others.filter(func(id: String) -> bool:
				return bool(catalog.cards.get(id, {}).get("upgraded", false))))
		if not upgraded.is_empty():
			candidates = upgraded
	if candidates.is_empty():
		candidates = creatures
	if candidates.is_empty():
		candidates = others
	if candidates.is_empty():
		return &""
	return StringName(catalog.source_art_id(candidates[randi_range(0, candidates.size() - 1)]))

func _campaign_portrait_texture(deck: Dictionary, art_id: StringName) -> Texture2D:
	var art := Adapter.card_art(catalog.cards.get(str(art_id), {}))
	return art if art != null else Adapter.pip_texture(int(deck.get("mark", 0)))

func _deck_border_elements(deck: Dictionary) -> Array[int]:
	var counts: Dictionary = {}
	for id: String in deck.get("cards", []):
		var element := int(catalog.cards.get(id, {}).get("element", 0))
		if element > 0:
			counts[element] = int(counts.get(element, 0)) + 1
	var result: Array[int] = []
	var mark := int(deck.get("mark", 0))
	if counts.has(mark):
		result.append(mark)
	var remaining: Array = counts.keys()
	remaining.erase(mark)
	remaining.sort_custom(func(left: Variant, right: Variant) -> bool:
		var left_count := int(counts[left])
		var right_count := int(counts[right])
		return left_count > right_count if left_count != right_count else int(left) < int(right))
	for element: Variant in remaining:
		result.append(int(element))
	if result.is_empty() and mark in range(1, 13):
		result.append(mark)
	return result

func _select_deck(id: String) -> void:
	var deck: Dictionary = {}
	collection.load_profile()
	for saved: Dictionary in collection.saved_decks():
		if str(saved.id) == id:
			deck = saved
			break
	if deck.is_empty():
		selected_deck.clear()
		return
	selected_deck_id = id
	selected_deck_name = str(deck.name)
	selected_mark = int(deck.mark)
	selected_deck = deck.cards.duplicate()


func _all_decks() -> Array[Dictionary]:
	return collection.saved_decks()

func _selected_definition() -> Dictionary:
	for deck: Dictionary in _all_decks():
		if deck.id == selected_deck_id:
			return deck
	return {}

func _start_quickplay() -> void:
	var player: Dictionary = quickplay_config.get("player_definition", {})
	var opponent: Dictionary = quickplay_config.get("opponent_definition", {})
	if player.is_empty() or opponent.is_empty():
		_status.text = "Choose two available EtG decks."
		return
	var oracle := Oracle.new()
	oracle.configure(catalog)
	var pet: Dictionary = oracle.active_pet()
	var pets: Array = [str(pet.get("id", "")), ""] if not pet.is_empty() else []
	match_state = Match.new()
	if not match_state.start(catalog.cards, [player.cards, opponent.cards], [int(player.mark), int(opponent.mark)], Time.get_ticks_usec(), -1, pets):
		_status.text = str(match_state.error)
		return
	if not pet.is_empty():
		oracle.consume_pet_battle(str(pet.id))
	for side: int in range(2):
		var deck: Dictionary = player if side == 0 else opponent
		match_state.players[side]["name"] = str(deck.name)
		match_state.players[side]["deck_name"] = str(deck.name)
		var portrait := str(deck.get("portrait_card_id", ""))
		if not portrait.is_empty():
			match_state.players[side]["portrait_card_id"] = catalog.source_art_id(portrait)
	_reward_flow = Rewards.new()
	match_state.set_meta("iconic_elements_practice", true)
	_reward_flow.configure(match_state, 0, 0, false, opponent.cards)
	_results_shown = false
	var battle := Battle.new()
	battle.configure(catalog, match_state)
	battle.action_requested.connect(_on_action)
	battle.exit_requested.connect(_on_battle_exit_requested)
	_mount_overlay(battle)
	battle.refresh()
	_begin_ai_if_needed()

func _request_start_level(level_id: int, preset_foe: Dictionary = {}) -> void:
	if not _menu_accepting_input or _overlay != null: return
	_begin_menu_transition()
	_start_level(level_id, preset_foe)

func _start_level(level_id: int, preset_foe: Dictionary = {}) -> void:
	if _overlay != null:
		return
	collection.load_profile()
	if not collection.level_unlocked(level_id):
		_status.text = "Complete the seven quests to unlock False Gods."
		return
	_select_deck(selected_deck_id)
	var legal: String = collection.validate_deck(_selected_definition())
	if not legal.is_empty():
		_status.text = legal
		return
	catalog.rebuild(CardDatabase.get_all_cards())
	var cost := Loot.LEVEL_COSTS[clampi(level_id, 0, Loot.LEVEL_COSTS.size() - 1)]
	if cost > CurrencyMgr.get_currency(Collection.CURRENCY_ID):
		_status.text = "You need %d Electrum for this challenge." % cost
		return
	_select_deck(selected_deck_id)
	var foe_element := randi_range(1, 12)
	var foe: Dictionary = preset_foe.duplicate(true) if not preset_foe.is_empty() else catalog.opponent_definition(level_id, foe_element)
	if foe.is_empty():
		_status.text = catalog.error
		return
	var foe_deck: Array = foe.cards
	var oracle := Oracle.new()
	oracle.configure(catalog)
	var pet: Dictionary = oracle.active_pet()
	var pets: Array = [str(pet.get("id", "")), ""] if not pet.is_empty() else []
	match_state = Match.new()
	if not match_state.start(catalog.cards, [selected_deck, foe_deck], [selected_mark, int(foe.mark)], Time.get_ticks_usec(), -1, pets):
		_status.text = "Unable to create an Original match. " + str(match_state.error)
		return
	match_state.players[0]["deck_name"] = selected_deck_name
	match_state.configure_level(foe.level)
	if not match_state.error.is_empty():
		_status.text = "Unable to configure an Original match. " + match_state.error
		return
	# Charge only once the native match is ready; failed setup must not consume entry.
	if cost > 0:
		var paid: Error = CurrencyMgr.apply_currency_transaction(Collection.CURRENCY_ID, "iconic_elements:entry:" + str(match_state.match_id),
			-cost, {}, ProfileMgr.get_profile_id(), true)
		if paid != OK:
			_status.text = "Unable to save challenge entry. Any interrupted charge will be refunded when storage recovers."
			return
	if not pet.is_empty():
		oracle.consume_pet_battle(str(pet.id))
	_reward_flow = Rewards.new()
	match_state.set_meta("iconic_elements_entry_cost", cost)
	_reward_flow.configure(match_state, 0, level_id, false, foe_deck, str(foe.get("name", "Unknown Deck")))
	_results_shown = false
	var battle := Battle.new()
	battle.configure(catalog, match_state)
	battle.action_requested.connect(_on_action)
	battle.exit_requested.connect(_on_battle_exit_requested)
	_mount_overlay(battle)
	if level_id == 6:
		AudioMgr.play_music(MUSIC_FALSE_GOD, 0.8)
		AudioMgr.unlock_music(MUSIC_FALSE_GOD)
	battle.refresh()
	_begin_ai_if_needed()

func _foresight_icon() -> Texture2D:
	var image := Image.new()
	image.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" width="48" height="32" viewBox="0 0 48 32"><path d="M2 16 Q24 -8 46 16 Q24 40 2 16Z" fill="none" stroke="#61a9ff" stroke-width="3"/><circle cx="24" cy="16" r="7" fill="#61a9ff"/></svg>')
	return ImageTexture.create_from_image(image)

func _admit_vision_match() -> bool:
	if launch_mode == "quickplay" or match_state == null or _overlay == null: return true
	if _vision_admitted_match == str(match_state.match_id): return true
	var oracle := Oracle.new()
	oracle.configure(catalog)
	if oracle.consume_vision_match(str(match_state.match_id)) != OK:
		if _overlay.has_method("_notice"): _overlay._notice(oracle.error)
		if _overlay.get_node_or_null("RetryForesightSave") == null:
			var retry := Button.new()
			retry.name = "RetryForesightSave"
			retry.text = "RETRY SAVE"
			retry.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
			retry.position = Vector2(-110, 80)
			retry.custom_minimum_size = Vector2(220, 56)
			_overlay.add_child(retry)
			retry.pressed.connect(_begin_ai_if_needed)
		return false
	var retry := _overlay.get_node_or_null("RetryForesightSave")
	if retry != null:
		_overlay.remove_child(retry)
		retry.queue_free()
	_vision_admitted_match = str(match_state.match_id)
	return true

func _on_action(action: Dictionary) -> void:
	if _play_pending or _results_shown or _overlay == null:
		return
	if not _admit_vision_match(): return
	if not match_state.apply_action(0, action):
		_overlay.refresh()
		_overlay._notice(match_state.error if not match_state.error.is_empty() else "That action is no longer legal. Choose a valid card or target.", "error")
		return
	_overlay.refresh()
	if match_state.winner >= 0:
		_reward_flow.settle()
		_show_results.call_deferred()
		return
	_begin_ai_if_needed()

func _begin_ai_if_needed() -> void:
	if not _admit_vision_match(): return
	if _overlay != null and not _play_pending and match_state.turn == 1 and match_state.winner < 0:
		_play_pending = true
		_ai_generation += 1
		_run_ai_turn(weakref(_overlay), match_state, ProfileMgr.get_profile_id(), _ai_generation)

func _ai_context_current(view: WeakRef, state: RefCounted, profile_id: String, generation: int) -> bool:
	return is_inside_tree() and not is_queued_for_deletion() and generation == _ai_generation \
		and state == match_state and view.get_ref() != null and view.get_ref() == _overlay \
		and not _overlay.is_queued_for_deletion() and ProfileMgr.get_profile_id() == profile_id

func _run_ai_turn(view: WeakRef, state: RefCounted, profile_id: String, generation: int) -> void:
	# One authoritative action per frame; no native state is shared with workers.
	for index: int in 256:
		var started := Time.get_ticks_msec()
		while true:
			await get_tree().process_frame
			if not _ai_context_current(view, state, profile_id, generation):
				return
			if _overlay.has_method("is_match_paused") and _overlay.is_match_paused():
				started = Time.get_ticks_msec()
				continue
			if _overlay.has_method("is_presenting_actions") and _overlay.is_presenting_actions():
				started = Time.get_ticks_msec()
				continue
			if float(Time.get_ticks_msec() - started) >= (preload("res://mods/iconic_elements/scripts/presentation_timing.gd").handoff_delay() if index == 0 else preload("res://mods/iconic_elements/scripts/presentation_timing.gd").step_delay()) * 1000.0:
				break
		if state.turn != 1 or state.winner >= 0:
			break
		if not state.ai_step(1):
			state.end_turn(1, 0 if state.players[1].hand.size() >= 8 else -1)
			_overlay.refresh()
			break
		_overlay.refresh()
		if state.turn != 1 or state.winner >= 0:
			break
		if index == 255:
			state.end_turn(1, 0 if state.players[1].hand.size() >= 8 else -1)
			_overlay.refresh()
	if _ai_context_current(view, state, profile_id, generation):
		_play_pending = false
		if state.winner >= 0:
			_reward_flow.settle()
			_show_results.call_deferred()

func _show_results() -> void:
	if _results_shown or _overlay == null or _reward_flow == null or match_state.winner < 0:
		return
	_results_shown = true
	# Native resolution is atomic, but its retained board deliberately staggers the
	# attack tracers. Keep the board mounted until the final hit (and negative HP)
	# has actually been shown.
	var result_view: Control = _overlay
	var result_state: RefCounted = match_state
	var result_rewards: RefCounted = _reward_flow
	if result_view.has_method("wait_for_presentations"):
		await result_view.wait_for_presentations()
	if not is_inside_tree() or is_queued_for_deletion() or not is_instance_valid(result_view) \
			or result_view.is_queued_for_deletion() or _overlay != result_view \
			or match_state != result_state or _reward_flow != result_rewards \
			or not result_rewards.profile_is_current():
		return
	_overlay.hide()
	_overlay.process_mode = Node.PROCESS_MODE_DISABLED
	remove_child(_overlay)
	_overlay.queue_free()
	_overlay = _reward_flow.present(self)
	if _overlay != null:
		_overlay.back_requested.connect(_close_overlay)
	else:
		_close_overlay()

func _open_editor() -> void:
	if _overlay != null:
		return
	# Reuse the production Deck/Shop shell and its in-game popup components rather
	# than the retired standalone browser's native list/dropdown controls.
	var editor := CollectionView.new()
	editor.configure(catalog, false)
	editor.closed.connect(_close_overlay)
	_mount_overlay(editor)

func _open_oracle() -> void:
	if _overlay != null:
		return
	var oracle := OracleView.new()
	oracle.configure(catalog)
	oracle.closed.connect(_close_overlay)
	_mount_overlay(oracle)

func _open_score_tracker() -> void:
	if _overlay != null:
		return
	if not collection.load_profile():
		_status.text = collection.error
		return
	var progression: Dictionary = collection.progression_state()
	var tracker := ScoreTracker.new()
	tracker.configure(Progression.chart_entries(progression), int(progression.get("score", 0)), catalog)
	tracker.closed.connect(_close_overlay)
	_mount_overlay(tracker)

func _open_quests() -> void:
	if not collection.load_profile():
		_status.text = collection.error
		return
	var scope := ProfileMgr.get_profile_dir()
	var quest: Dictionary = collection.quest_status()
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 16)
	var description := Style.label(content, str(quest.get("text", "All quests complete.")), 34, Style.GOLD)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	Style.label(content, "Score: %d" % int(collection.progression_state().get("score", 0)), 22, Style.MUTED)
	var feedback := Style.label(content, "", 20, Style.MUTED)
	feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var popup := ModPopup.open_content(self, "QUESTS", content, Vector2(880, 600))
	var claim := func(id: String = "") -> void:
		if scope != ProfileMgr.get_profile_dir():
			popup.queue_free()
			return
		if collection.claim_quest(id) != OK:
			feedback.text = collection.error
			return
		popup.queue_free()
		_refresh_menu()
	if bool(quest.get("complete", false)):
		feedback.text = "Upgrades and False Gods unlocked. Upgrade an owned card in the Shop for 1,500 Electrum."
	elif bool(quest.get("ready", false)) and int(quest.get("index", 0)) == 6:
		feedback.text = "Choose your rare weapon."
		var scroll := ScrollContainer.new()
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		content.add_child(scroll)
		var grid := GridContainer.new()
		grid.columns = 3
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.add_child(grid)
		for id: String in collection.rare_weapon_ids():
			var card: Dictionary = catalog.cards[id]
			var choose := Style.button(grid, str(card.name), claim.bind(id), Adapter.element_text_color(int(card.element)), 64)
			choose.icon = Adapter.card_art(card)
			choose.expand_icon = true
			choose.add_theme_constant_override("icon_max_width", 48)
			choose.tooltip_text = str(card.get("description", ""))
	else:
		feedback.text = "Reward: %d Electrum" % int(quest.get("reward", 0))
		var collect := Style.button(content, "CLAIM REWARD", claim, Style.GOLD, 58)
		collect.disabled = not bool(quest.get("ready", false))

func _refresh_menu() -> void:
	if _menu != null and is_instance_valid(_menu):
		remove_child(_menu)
		_menu.queue_free()
	_select_deck(selected_deck_id)
	_build_menu()

func _open_multiplayer() -> void:
	if _overlay != null:
		return
	if not BuildProfile.has_lan_multiplayer() or not ResourceLoader.exists(MULTIPLAYER_PATH):
		_status.text = "LAN multiplayer is available in native builds."
		return
	collection.load_profile()
	_select_deck(selected_deck_id)
	var legal: String = collection.validate_deck(_selected_definition())
	if not legal.is_empty():
		_status.text = legal
		return
	var script := load(MULTIPLAYER_PATH) as GDScript
	var controller: Control = script.new()
	controller.configure(catalog, selected_mark, selected_deck)
	controller.deck_identity = _selected_definition()
	controller.closed.connect(_close_overlay)
	_mount_overlay(controller)

func _mount_overlay(control: Control) -> void:
	if _overlay != null:
		control.queue_free()
		return
	if _preview != null: _preview.hide_preview()
	_menu.hide()
	_profile_bar.hide()
	_profile_bar.process_mode = Node.PROCESS_MODE_DISABLED
	_overlay = control
	add_child(control)
	control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

## Leaving a live Campaign battle is an immediate local forfeit. Use the native disconnect action
## because an ordinary concede can remain pending until the conceding side's next turn; a screen
## that is being removed cannot safely wait for that turn boundary. Practice matches retain their
## existing no-progression exit, and sandbox/profile guards remain owned by RewardFlow.
func _on_battle_exit_requested() -> void:
	if launch_mode == "campaign" and match_state != null and match_state.winner < 0 \
			and _reward_flow != null:
		if not match_state.disconnect_side(0):
			if _overlay != null and _overlay.has_method("_notice"):
				_overlay._notice("The match could not be forfeited. Try again.", "error")
			return
		_reward_flow.settle()
	_close_overlay()

func _close_overlay() -> void:
	_ai_generation += 1
	if _reward_flow != null:
		_reward_flow.cancel()
		_reward_flow = null
	if _overlay != null:
		remove_child(_overlay)
		_overlay.queue_free()
		_overlay = null
	_play_pending = false
	if launch_mode == "quickplay":
		_close()
		return
	AudioMgr.play_music(MUSIC_INTRO_EXTENDED, 0.6)
	# Match Campaign's bounty-board lifecycle: returning to the board rolls the next opponent,
	# rebuilds its shared poster, and keeps the pictured deck bound to that poster's next launch.
	if _menu != null and is_instance_valid(_menu):
		remove_child(_menu)
		_menu.queue_free()
	_build_menu()
	_menu.show()
	_profile_bar.show()
	_profile_bar.process_mode = Node.PROCESS_MODE_INHERIT
	_select_deck(selected_deck_id)

func _deck_entries() -> Array:
	collection.load_profile()
	_deck_options = _all_decks()
	var entries: Array = []
	for source: Dictionary in _deck_options:
		if not source.valid:
			continue
		var deck := DeckDefinition.new()
		deck.deck_name = source.name
		deck.set_meta("use_local_portrait", true)
		deck.set_meta("allow_any_portrait", true)
		deck.profile_card_id = StringName(catalog.source_art_id(str(source.get("portrait_card_id", ""))))
		for id: String in source.cards:
			deck.card_ids.append(StringName(catalog.source_art_id(id)))
		entries.append({"key": source.id, "deck": deck, "xl": false, "label": str(source.name) + (" (Saved)" if source.get("group", "") == "player" else ""),
			"group_key": int(source.mark), "group_label": Catalog.ELEMENTS[int(source.mark)], "accent": Adapter.element_text_color(int(source.mark))})
	return entries

func _choose_deck() -> void:
	var picker := SavedDeckPickerPopup.new()
	picker.current_key = selected_deck_id
	picker.catalog_label = ""
	picker.entries_provider = _deck_entries
	picker.entry_picked.connect(func(entry: Dictionary) -> void:
		_select_deck(str(entry.key))
		picker.queue_free())
	picker.dismissed.connect(picker.queue_free)
	add_child(picker)
	picker.configure_catalog("ELEMENTS DECKS", false, false)
	picker.set_search_context_menu_enabled(false)

func _show_deck() -> void:
	var list := ItemList.new()
	list.fixed_icon_size = Vector2i(64, 64)
	list.add_theme_font_size_override("font_size", 22)
	var counts: Dictionary = {}
	for id: String in selected_deck:
		counts[id] = int(counts.get(id, 0)) + 1
	for id: String in counts:
		var card: Dictionary = catalog.cards[id]
		var row := list.add_item("%d× %s  ·  %s" % [counts[id], card.name, Adapter.cost_text(card)], Adapter.card_art(card))
		list.set_item_custom_fg_color(row, Adapter.element_text_color(int(card.cost_element)))
		list.set_item_tooltip(row, "%s · %d %s quanta" % [card.name, card.cost, Catalog.ELEMENTS[int(card.cost_element)]])
	ModPopup.open_content(self, selected_deck_name, list, Vector2(850, 660))

func _show_help() -> void:
	ModPopup.information(self, "HOW TO PLAY", "[b]Build quanta[/b]\nYour mark and resources produce quanta. Costs use the printed element; Chroma can use any available quanta.\n\n[b]Play and activate[/b]\nGold hand titles indicate playable cards. Gold field borders indicate available activations. Click a card, then choose a highlighted target if required. Creatures and weapons attack at the end of the turn. A full hand requires a discard.\n\n[b]Win the duel[/b]\nReduce the opponent to zero health or force an empty-deck draw. Challenges use Electrum. More remaining health earns more; finishing at full health doubles your reward. Victory also refunds entry. Matching the first two prize reels earns 5 Electrum. LAN is free and grants no rewards.\n\n[b]Choose a challenger[/b]\nLevel 0 is 50-HP training; Level 1 uses a random opponent. Halfbloods have 64 cards and draw twice only with at most two cards in hand. Complete quests to unlock upgrades and False Gods. The opening player is chosen randomly.\n\n[b]Customize cards[/b]\nOpen the library and select the gear beside a card to edit its stats or artwork. Saved edits apply to new matches for this profile. In multiplayer, the host supplies the card settings.")

func _close() -> void:
	if _overlay != null:
		_close_overlay()
	elif get_parent() == get_tree().root:
		AudioMgr.play_music(&"menu", 0.6)
		get_tree().change_scene_to_file("res://icons_tcg/scenes/tcg_main.tscn")
	else:
		AudioMgr.play_music(&"menu", 0.6)
		closed.emit()

func _register_music() -> void:
	for track: Dictionary in MUSIC_TRACKS:
		AudioMgr.register_music(track.id, track.path, track.title, "Iconic Elements", true,
			float(track.get("gain_db", 0.0)))

func _open_private_audio() -> void:
	if not OS.has_feature("private_elements_audio") or OS.has_feature("private_elements_audio_bundled"):
		return
	var panel := preload("res://mods/iconic_elements/scripts/private_audio_panel.gd").new()
	add_child(panel)
	panel.close_requested.connect(panel.queue_free)
	panel.confirmed.connect(panel.queue_free)
	panel.popup_centered(Vector2i(540, 340))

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
const Recovery = preload("res://mods/iconic_elements/scripts/recovery_coordinator.gd")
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

var _menu_rebuilding:=false
var _menu_oracle:RefCounted
var _oracle_revision:=-1
var _season_id:StringName=&"original"
var _season_pages:Control
var _s25_host:Node
var _season_label:Label
var _season_arrows:Control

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
var _recovery: RefCounted
var _recovery_blocked := false
var _recovery_saved_turn := -1
var _recovery_enabled := true
var _recovery_restoring := false
var _recovery_restore_generation := 0
var _recovery_cancel: Button
var _recovery_retry: Button
var _level_opponents: Dictionary = {}
var _quest_button: Button
var _oracle_button: Button
var _score_button: Button
var _quest_reward_marker: Control
var _oracle_clock: Variant
var _oracle_tick := 0
var _oracle_reward_marker: RewardNotificationMarker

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
	preload("res://mods/iconic_elements/scripts/mod_catalog_layers.gd").rebuild(catalog, CardDatabase.get_all_cards())
	collection.configure(catalog)
	if not TCGModContext.ensure_elements_starter(self, _finish_ready, _close):
		gate.finish()
		return
	resized.connect(_layout_campaign)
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
	_recovery = Recovery.new()
	_build_menu()
	_profile_bar = ProfileBar.new()
	_profile_bar.deck_button_action = _open_season_deck
	_profile_bar.shop_button_action = _open_season_shop
	_profile_bar.game_context = DevCheats.Game.ICONIC_ELEMENTS
	_profile_bar.exit_action = _close
	_profile_bar.editor_closed.connect(_reload_profile)
	add_child(_profile_bar)
	_refresh_season_controls()
	ModLoader.mod_enabled_changed.connect(func(_id:StringName,_enabled:bool)->void:
		if _overlay==null:_refresh_menu.call_deferred())
	if launch_mode == "quickplay" and _recovery.error.is_empty() and _recovery.session.is_empty():
		_start_quickplay.call_deferred()
	if not catalog.error.is_empty():
		_status.text = catalog.error
	# Let every shared profile control finish its signal handler before removing overlays.
	ProfileMgr.profile_switched.connect(func(_id: String, _name: String) -> void: _reload_profile.call_deferred())
	ProfileMgr.profile_created.connect(func(_name: String) -> void: _reload_profile.call_deferred())
	ProfileMgr.profile_deleted.connect(_reload_profile, CONNECT_DEFERRED)

func _reload_profile() -> void:
	_menu_oracle=null
	_cancel_recovery_restore()
	if _s25_host!=null and _s25_host.owns_overlay(_overlay):_s25_host.close_overlay()
	if _s25_host!=null:_s25_host.invalidate()
	_season_id=&"original"
	if not TCGModContext.ensure_elements_starter(self, _reload_profile, _close):
		return
	if _overlay != null:
		_close_overlay()
	_recovery = Recovery.new()
	_recovery_blocked = false
	catalog.load_customizations()
	preload("res://mods/iconic_elements/scripts/mod_catalog_layers.gd").rebuild(catalog, CardDatabase.get_all_cards())
	collection.configure(catalog)
	_register_music()
	_deck_options = _all_decks()
	var active: Dictionary = collection.active_deck()
	_select_deck(str(active.get("id", "etg_starter_6")))
	_refresh_menu()
	if not catalog.customization_error.is_empty(): _status.text = catalog.customization_error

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
		if _reward_flow != null and _results_shown: _reward_flow.flush()
		if _recovery_enabled and _recovery != null and _reward_flow != null and _overlay != null and not _results_shown:
			if not _recovery.save(match_state): _on_recovery_failure()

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
	var phase_started:=Time.get_ticks_usec()
	_begin_menu_transition()
	collection.load_profile()
	_menu = Style.margin(self, int(ProfileBar.BAR_BOTTOM + 24))
	_menu.add_theme_constant_override("margin_left", int(UITouch.min_target(64) + 16))
	_menu.add_theme_constant_override("margin_right", int(UITouch.min_target(64) + 16))
	var layout := Style.column(_menu, 18)
	layout.name = "CampaignLayout"
	var title_row := Control.new()
	title_row.name = "CampaignTitle"
	title_row.custom_minimum_size.y = 72
	title_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout.add_child(title_row)
	var heading_slot := MarginContainer.new()
	heading_slot.anchor_right = 1.0 / 3.0
	heading_slot.anchor_bottom = 1.0
	title_row.add_child(heading_slot)
	var heading := ElementGradientLabel.new()
	heading.name = "CampaignHeading"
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
	if _s25_host!=null and not str(_s25_host.error).is_empty():_status.text=str(_s25_host.error)
	_build_recovery_controls(layout)
	_get_s25_host().add_recovery_controls(layout)
	_refresh_season_controls()
	_layout_campaign.call_deferred()
	if OS.has_feature("private_elements_audio") and not OS.has_feature("private_elements_audio_bundled"):
		Style.button(layout, "PRIVATE AUDIO", _open_private_audio, Style.GOLD)
	RuntimeWorkMetrics.record(&"elements.menu.build",Time.get_ticks_usec()-phase_started)

func _build_levels(parent: Node) -> void:
	var phase_started:=Time.get_ticks_usec()
	var vision := Oracle.new()
	vision.configure(catalog)
	_campaign_vision_remaining = vision.vision_remaining()
	level_buttons.clear()
	var column := Style.column(parent, 9)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var pages := preload("res://shared/ui/campaign_season_pages.gd").new()
	pages.name = "CampaignSeasonPages"
	pages.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pages.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(pages)
	_season_pages=pages
	pages.navigation_requested.connect(_cycle_season)
	pages.navigation_gate=func()->bool:return _overlay==null and _menu_accepting_input and (_s25_host==null or not is_instance_valid(_s25_host._starter_popup))
	var board=preload("res://shared/ui/campaign_board.gd").new();board.inset=0;board.gap=10;board.framed=false
	var levels:GridContainer=board.items;levels.name="OriginalLevelButtons"
	pages.add_page(&"original", board)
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
	var admission:Dictionary=_s25_admission()
	if admission.get("ok",false):
		var lazy=preload("res://shared/ui/lazy_campaign_page.gd").new()
		lazy.factory=_build_s25_page;lazy.canceled=_close;lazy.content_ready.connect(_offer_s25_starter)
		pages.add_page(&"s25",lazy)
		_season_arrows=Control.new();_season_arrows.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);_season_arrows.mouse_filter=Control.MOUSE_FILTER_IGNORE;add_child(_season_arrows)
		for direction:int in [-1,1]:
			var arrow:Button=preload("res://shared/ui/campaign_page_arrows.gd").make("◄" if direction<0 else "►",direction,direction<0,"Q" if direction<0 else "E",_cycle_season)
			arrow.name="PreviousSeason" if direction<0 else "NextSeason";_season_arrows.add_child(arrow)
		pages.resized.connect(_layout_season_arrows)
		pages.input_mode_changed.connect(func(mode:String)->void:preload("res://shared/ui/campaign_page_arrows.gd").update_hints(_season_arrows.get_children(),mode))
		preload("res://shared/ui/campaign_page_arrows.gd").update_hints(_season_arrows.get_children(),pages.input_mode())
		_layout_season_arrows.call_deferred()
		pages.page_changed.connect(_season_changed)
	else:_season_id=&"original"
	pages.show_page(_season_id,false)
	if is_instance_valid(_season_label):_season_label.text="SEASON 25" if _season_id==&"s25" else "ORIGINAL"
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 14
	column.add_child(spacer)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	column.add_child(actions)
	var pvp := Style.action_button(actions, "PVP", _open_multiplayer, Color("be91ec"), 64)
	pvp.name = "PVPButton"
	pvp.disabled = not BuildProfile.has_lan_multiplayer()
	pvp.tooltip_text = "Play IconicElements on LAN." if not pvp.disabled else "LAN multiplayer is available in native builds."
	var editor := Style.action_button(actions, "CARD LIBRARY", _open_editor, Color("67d47a"), 64)
	editor.name = "CardEditorButton"
	_quest_button = Style.action_button(actions, "QUESTS", _open_quests, Style.GOLD, 64)
	_quest_button.name = "QuestsButton"
	_quest_reward_marker = RewardNotificationMarker.attach_to(_quest_button)
	_oracle_button = Style.action_button(actions, "ORACLE", _open_oracle, Color("61a9e8"), 64)
	_oracle_button.name = "OracleButton"
	var oracle_start := HBoxContainer.new()
	oracle_start.add_theme_constant_override("separation",8)
	var eye := TextureRect.new(); eye.name="OracleEye";eye.texture=_foresight_icon();eye.custom_minimum_size=Vector2(32,32)
	eye.expand_mode=TextureRect.EXPAND_IGNORE_SIZE;eye.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	oracle_start.add_child(eye)
	var visions:=Label.new();visions.name="OracleVisions";visions.text=str(_campaign_vision_remaining);visions.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	UITextStandard.attach(visions,UITextStandard.Role.BODY,{"base_size":24,"keep_color":true})
	if admission.get("ok",false):visions.custom_minimum_size.x=32
	oracle_start.add_child(visions)
	(_oracle_button as MenuActionButton).set_start_widget(oracle_start)
	var clock_host:=Control.new();clock_host.custom_minimum_size=Vector2(44,44)
	(_oracle_button as MenuActionButton).set_end_widget(clock_host)
	_oracle_clock=preload("res://shared/ui/radial_countdown.gd").new()
	_oracle_clock.name="OracleCountdown";_oracle_clock.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	clock_host.add_child(_oracle_clock)
	_oracle_button.tooltip_text = "Foresight: %d Campaign matches remaining. A fresh daily spin refreshes it to 7." % _campaign_vision_remaining
	MenuStyle.normalize_button_fonts([_score_button], 32, 24)
	_oracle_reward_marker = RewardNotificationMarker.new()
	_oracle_reward_marker.marker_color = Color("61a9e8")
	clock_host.add_child(_oracle_reward_marker)
	_oracle_reward_marker.position = Vector2(10,10); _oracle_reward_marker.size = Vector2(24,24)
	var quest: Dictionary = collection.quest_status()
	_quest_button.tooltip_text = str(quest.get("text", ""))
	_quest_reward_marker.visible = bool(quest.get("ready", false))
	var oracle_service := Oracle.new()
	oracle_service.configure(catalog)
	_oracle_reward_marker.visible = oracle_service.available()
	_oracle_clock.deadline = (int(oracle_service.current_fortune().get("last_day",oracle_service.utc_day()))+1)*86400
	_oracle_clock.visible = not _oracle_reward_marker.visible
	_oracle_clock.tick()
	if _profile_bar != null and is_instance_valid(_profile_bar):
		# A campaign refresh appends its menu after the profile bar; restore the
		# bar's draw/input priority so Deck, Shop, and Exit remain clickable.
		move_child(_profile_bar, get_child_count() - 1)
	RuntimeWorkMetrics.record(&"elements.menu.levels",Time.get_ticks_usec()-phase_started)

func menu_content_ready() -> bool:
	return level_buttons.size() == 6

func _build_poster(levels: Node, level: Dictionary, id: int, campaign_tier: int, accent: Color,
		opponent: Dictionary, unlocked: bool, identity: Dictionary, art_id: String, options:Dictionary={}) -> Button:
	var button := Button.new()
	button.pressed.connect(func() -> void:
		if _menu_accepting_input:
			preload("res://mods/iconic_elements/scripts/semantic_av.gd").play_menu_click()
		if options.get("action") is Callable:options.action.call()
		else:_request_start_level(id, opponent.duplicate(true)))
	levels.add_child(button)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	button.custom_minimum_size = Vector2(150, UITouch.min_target(120))
	button.clip_text = true
	button.tooltip_text = str(level.description) + "\nWIN: at 100/100 player HP; entry refund and reel bonuses are additional. HP is opponent health."
	button.disabled = not level.get("available", true) or opponent.is_empty() or not unlocked
	if not unlocked:
		button.tooltip_text = "Complete the seven quests to unlock False Gods."
	BountyVisuals.style_button(button, accent, not button.disabled)
	if options.get("register",true):level_buttons.append(button)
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
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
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
		portrait_reference = Adapter.artwork_reference(options.get("cards",catalog.cards).get(str(art_id), {}))
		if portrait_reference.is_empty(): portrait_reference = {"texture": Adapter.pip_texture(int(opponent.get("mark", 0)))}
	var portrait := BountyVisuals.portrait(StringName(art_id) if can_reveal else &"", accent, not button.disabled, button, true,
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
			current_panel.custom_minimum_size.y = 112.0 if get_viewport_rect().size.y < 700 else maxf(150.0, current_button.size.y * 0.32)
	button.resized.connect(size_rewards)
	size_rewards.call_deferred()
	var rewards := VBoxContainer.new()
	rewards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rewards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rewards.add_theme_constant_override("separation", 2)
	BountyVisuals.ignore_mouse(rewards)
	reward_panel.add_child(rewards)
	for entry: Array in options.get("rewards",[["WIN", str(Loot.currency(id, 100, 100)), MenuStyle.COIN_GOLD, true], ["COST", "FREE" if Loot.LEVEL_COSTS[id] == 0 else str(Loot.LEVEL_COSTS[id]), MenuStyle.COIN_GOLD, Loot.LEVEL_COSTS[id] != 0], ["SPINS", "3 ★" if id == 6 else str(Loot.LEVEL_SPINS[id]), MenuStyle.COIN_GOLD if id == 6 else Color.WHITE, false], ["HP", str(level.hp), Color("67d47a"), false]]):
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
		key.clip_text = true
		value.clip_text = true
		key.autowrap_mode = TextServer.AUTOWRAP_OFF
		value.autowrap_mode = TextServer.AUTOWRAP_OFF
	BountyVisuals.fit_content(button, inset, contents, false)
	return button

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

func _build_recovery_controls(parent: Node) -> void:
	if _recovery == null: return
	if not _recovery.load_pending():
		_status.text = "Saved match unavailable: " + _recovery.error
		return
	if _recovery.session.is_empty(): return
	var row := HBoxContainer.new()
	parent.add_child(row)
	Style.button(row, "RESUME SAVED MATCH", _resume_saved_match, Style.GOLD)
	Style.button(row, "DISCARD SAVED MATCH", _confirm_discard_session, Style.MUTED)
	_recovery_cancel = Style.button(row, "CANCEL RESUME", _cancel_recovery_restore, Style.MUTED)
	_recovery_cancel.hide()
	_status.text = "A match is saved for this profile. Resume it or discard it before starting another."

func _can_start_recoverable_match() -> bool:
	if _recovery_restoring:
		_status.text = "Restoring the saved match. Cancel resume before starting another."
		return false
	if _recovery == null: _recovery = Recovery.new()
	if not _recovery.load_pending():
		_status.text = "Saved match unavailable: " + _recovery.error
		return false
	if not _recovery.session.is_empty():
		_status.text = "Resume or discard your saved match before starting another."
		return false
	return true

func _prepare_recovery(level: int, cost: int, pet: Dictionary, opponent_ids: Array, opponent_name: String) -> bool:
	var context := {"mode": launch_mode, "entry_cost": cost, "level": level,
		"pet_id": str(pet.get("id", "")), "opponent_ids": opponent_ids.duplicate(), "opponent_name": opponent_name}
	if match_state.get_script()==preload("res://mods/iconic_elements/scripts/seasons/mixed_match.gd"): context.engine_family="extended"
	_recovery_enabled = true
	var capability: Dictionary = match_state.recovery_capability()
	if not bool(capability.get("ok", false)):
		var launch_state: RefCounted = match_state
		var launch_recovery: RefCounted = _recovery
		var launch_binding := _capture_recovery_confirmation()
		var dialog := StyledConfirmDialog.new()
		dialog.setup("Recovery unavailable", "This build cannot safely restore a saved match. Continue without crash recovery? " + str(capability.get("error", "")), "Play Without Recovery", "Cancel")
		add_child(dialog)
		var choice := {"accepted": false}
		dialog.confirmed.connect(func() -> void:
			choice.accepted = true
			dialog.queue_free())
		dialog.canceled.connect(dialog.queue_free)
		dialog.popup()
		await dialog.tree_exited
		if not is_inside_tree() or is_queued_for_deletion() or not choice.accepted: return false
		if match_state != launch_state or _recovery != launch_recovery or not _recovery_confirmation_current(launch_binding):
			if is_instance_valid(_status): _status.text = "The profile or saved match changed. Reopen the match to continue."
			return false
		if not _recovery.admit_without_recovery(match_state, catalog, context):
			_status.text = _recovery.error
			return false
		_recovery_enabled = false
		_recovery_blocked = false
		return true
	if not _recovery.begin(match_state, context) or not _recovery.admit(match_state, catalog):
		var message: String = _recovery.error
		_rebuild_recovery_menu()
		_status.text = message
		return false
	_recovery_blocked = false
	_recovery_saved_turn=match_state.turn_number
	match_state.recovery_changed.connect(_on_recovery_changed)
	return true

func _wire_recovery_battle(battle: Control) -> void:
	if not _recovery_enabled: return
	battle.recovery_gate = func() -> bool: return _recovery_blocked
	battle.action_gate = func() -> bool: return _recovery_blocked
	battle.suspend_requested.connect(_save_and_return)

func _on_recovery_changed() -> void:
	if _recovery == null: return
	if match_state.winner<0 and match_state.turn_number==_recovery_saved_turn:return
	if not _recovery.save(match_state):
		_on_recovery_failure()
	else:_recovery_saved_turn=match_state.turn_number

func _on_recovery_failure() -> void:
	_recovery_blocked = true
	_show_recovery_failure.call_deferred()

func _show_recovery_failure() -> void:
	if not _recovery_blocked or _recovery == null: return
	if _overlay == null or not _overlay.has_method("_notice"):
		if _status != null: _status.text = _recovery.error
		return
	_overlay._notice("Progress could not be saved. Play is paused. " + _recovery.error, "error")
	if is_instance_valid(_recovery_retry): return
	_recovery_retry = Button.new()
	_recovery_retry.name = "RetrySessionSave"
	_recovery_retry.text = "RETRY SAVE"
	_recovery_retry.custom_minimum_size = Vector2(220, 56)
	_recovery_retry.z_index = 4094
	_overlay.add_child(_recovery_retry)
	_recovery_retry.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_recovery_retry.position = Vector2(-110, 80)
	_recovery_retry.pressed.connect(_retry_recovery_save)

func _retry_recovery_save() -> void:
	if _recovery == null or not _recovery.save(match_state):
		_on_recovery_failure()
		return
	_recovery_blocked = false
	if is_instance_valid(_recovery_retry): _recovery_retry.queue_free()
	_recovery_retry = null
	if match_state.winner >= 0:
		_reward_flow.settle()
		_show_results.call_deferred()
	else:
		_begin_ai_if_needed()

func _save_and_return() -> void:
	if _recovery == null or not _recovery.save(match_state):
		_on_recovery_failure()
		return
	_close_overlay()

func _cancel_recovery_restore() -> void:
	if not _recovery_restoring: return
	_recovery_restoring = false
	_recovery_restore_generation += 1
	if is_instance_valid(_recovery_cancel): _recovery_cancel.hide()
	if is_instance_valid(_status): _status.text = "Resume canceled. The saved match is unchanged."

func _resume_saved_match() -> void:
	if _overlay != null or _recovery_restoring: return
	_recovery_restoring = true
	_recovery_restore_generation += 1
	var generation := _recovery_restore_generation
	var coordinator: RefCounted = _recovery
	var owner: WeakRef = weakref(self)
	var current := func() -> bool:
		var node: Node = owner.get_ref()
		return node != null and node.is_inside_tree() and not node.is_queued_for_deletion() and node._recovery_restoring and node._recovery_restore_generation == generation and node._recovery == coordinator and node._overlay == null
	if is_instance_valid(_status): _status.text = "Restoring saved match…"
	if is_instance_valid(_recovery_cancel): _recovery_cancel.show()
	var restored = preload("res://mods/iconic_elements/scripts/seasons/mixed_match.gd").new() if coordinator.context.get("engine_family","")=="extended" else Match.new()
	var success: bool = await coordinator.restore_async(restored, catalog, current)
	if not current.call(): return
	_recovery_restoring = false
	if is_instance_valid(_recovery_cancel): _recovery_cancel.hide()
	if not success:
		_status.text = coordinator.error
		return
	match_state = restored
	_recovery_enabled = true
	launch_mode = str(_recovery.context.mode)
	_vision_admitted_match = ""
	_recovery_blocked = false
	_reward_flow = Rewards.new()
	_reward_flow.configure(match_state, 0, int(_recovery.context.level), false,
		_recovery.context.opponent_ids, str(_recovery.context.opponent_name))
	_recovery_saved_turn=match_state.turn_number
	match_state.recovery_changed.connect(_on_recovery_changed)
	_results_shown = false
	_play_pending = false
	var recovered_catalog = Catalog.new()
	recovered_catalog.cards = match_state.cards.duplicate(true)
	var battle = preload("res://mods/iconic_elements/scripts/seasons/s25_battle_view.gd").new() if match_state.get_script()==preload("res://mods/iconic_elements/scripts/seasons/mixed_match.gd") else Battle.new()
	battle.configure(recovered_catalog, match_state)
	battle.action_requested.connect(_on_action)
	battle.exit_requested.connect(_on_battle_exit_requested)
	_wire_recovery_battle(battle)
	_mount_overlay(battle)
	battle.refresh()
	if match_state.winner >= 0:
		_reward_flow.settle()
		_show_results.call_deferred()
	else:
		_begin_ai_if_needed()

func _confirm_discard_session() -> void:
	if _recovery_restoring:
		_status.text = "Cancel resume before discarding the saved match."
		return
	var binding := _capture_recovery_confirmation()
	var dialog := StyledConfirmDialog.new()
	dialog.setup("Discard saved match?", "This permanently removes the saved match. Entry fees and used Oracle pets are not refunded.", "Discard", "Keep Match")
	add_child(dialog)
	dialog.confirmed.connect(func() -> void:
		if not _recovery_confirmation_current(binding):
			if is_instance_valid(_status): _status.text = "The profile or saved match changed. Reopen Discard Saved Match to continue."
			dialog.queue_free()
			return
		if not _recovery.discard():
			_status.text = _recovery.error
		else:
			_rebuild_recovery_menu()
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup()

func _capture_recovery_confirmation() -> Dictionary:
	return {"owner": _recovery, "profile": str(_recovery.profile_id), "path": str(_recovery.profile_dir),
		"session": str(_recovery.session.get("session_id", "")), "revision": int(_recovery.revision)}

func _recovery_confirmation_current(binding: Dictionary) -> bool:
	var owner: RefCounted = binding.owner
	if _recovery != owner or not owner.is_current() or str(owner.profile_id) != binding.profile or str(owner.profile_dir) != binding.path:
		return false
	# A different writer can advance the slot while a dialog is open, even when this
	# menu still holds the same coordinator. Re-read before applying that approval.
	if not owner.load_pending(): return false
	return int(owner.revision) == int(binding.revision) and str(owner.session.get("session_id", "")) == str(binding.session)

func _rebuild_recovery_menu() -> void:
	if is_instance_valid(_menu):
		remove_child(_menu)
		_menu.queue_free()
	if is_instance_valid(_season_arrows):_season_arrows.queue_free();_season_arrows=null
	_build_menu()

func _start_quickplay() -> void:
	if not _can_start_recoverable_match(): return
	launch_mode = "quickplay"
	var player: Dictionary = quickplay_config.get("player_definition", {})
	var opponent: Dictionary = quickplay_config.get("opponent_definition", {})
	if player.is_empty() or opponent.is_empty():
		_status.text = "Choose two available EtG decks."
		return
	var oracle := Oracle.new()
	oracle.configure(catalog)
	var pet: Dictionary = oracle.active_pet()
	var pets: Array = [str(pet.get("id", "")), ""] if not pet.is_empty() else []
	var match_catalog:Dictionary=_match_catalog([player.cards,opponent.cards])
	if match_catalog.is_empty():return
	if not match_state.start(match_catalog, [player.cards, opponent.cards], [int(player.mark), int(opponent.mark)], Time.get_ticks_usec(), -1, pets):
		_status.text = str(match_state.error)
		return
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
	if not await _prepare_recovery(0, 0, pet, opponent.cards, str(opponent.name)): return
	_results_shown = false
	var battle = preload("res://mods/iconic_elements/scripts/seasons/s25_battle_view.gd").new() if match_state.get_script()==preload("res://mods/iconic_elements/scripts/seasons/mixed_match.gd") else Battle.new()
	battle.configure(catalog, match_state)
	battle.action_requested.connect(_on_action)
	battle.exit_requested.connect(_on_battle_exit_requested)
	_wire_recovery_battle(battle)
	_mount_overlay(battle)
	battle.refresh()
	_begin_ai_if_needed()

func _request_start_level(level_id: int, preset_foe: Dictionary = {}) -> void:
	if not _menu_accepting_input or _overlay != null: return
	_begin_menu_transition()
	_start_level(level_id, preset_foe)

func _start_level(level_id: int, preset_foe: Dictionary = {}) -> void:
	if not _can_start_recoverable_match(): return
	if _overlay != null:
		return
	launch_mode = "campaign"
	collection.load_profile()
	if not collection.level_unlocked(level_id):
		_status.text = "Complete the seven quests to unlock False Gods."
		return
	_select_deck(selected_deck_id)
	var legal: String = collection.validate_deck(_selected_definition())
	if not legal.is_empty():
		_status.text = legal
		return
	preload("res://mods/iconic_elements/scripts/mod_catalog_layers.gd").rebuild(catalog, CardDatabase.get_all_cards())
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
	var match_catalog:Dictionary=_match_catalog([selected_deck,foe_deck])
	if match_catalog.is_empty():return
	if not match_state.start(match_catalog, [selected_deck, foe_deck], [selected_mark, int(foe.mark)], Time.get_ticks_usec(), -1, pets):
		_status.text = "Unable to create an Original match. " + str(match_state.error)
		return
	match_state.players[0]["deck_name"] = selected_deck_name
	match_state.configure_level(foe.level)
	if not match_state.error.is_empty():
		_status.text = "Unable to configure an Original match. " + match_state.error
		return
	_reward_flow = Rewards.new()
	match_state.set_meta("iconic_elements_entry_cost", cost)
	_reward_flow.configure(match_state, 0, level_id, false, foe_deck, str(foe.get("name", "Unknown Deck")))
	if not await _prepare_recovery(level_id, cost, pet, foe_deck, str(foe.get("name", "Unknown Deck"))): return
	_results_shown = false
	var battle = preload("res://mods/iconic_elements/scripts/seasons/s25_battle_view.gd").new() if match_state.get_script()==preload("res://mods/iconic_elements/scripts/seasons/mixed_match.gd") else Battle.new()
	battle.configure(catalog, match_state)
	battle.action_requested.connect(_on_action)
	battle.exit_requested.connect(_on_battle_exit_requested)
	_wire_recovery_battle(battle)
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
	if _play_pending or _results_shown or _overlay == null or _recovery_blocked:
		return
	if not _admit_vision_match(): return
	if not match_state.apply_action(0, action):
		_overlay.refresh()
		_overlay._notice(match_state.error if not match_state.error.is_empty() else "That action is no longer legal. Choose a valid card or target.", "error")
		return
	_overlay.refresh()
	if _recovery_blocked: return
	if match_state.winner >= 0:
		_reward_flow.settle()
		_show_results.call_deferred()
		return
	_begin_ai_if_needed()

func _begin_ai_if_needed() -> void:
	if _recovery_blocked: return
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
	var result:Dictionary=await preload("res://mods/iconic_elements/scripts/native_ai_turn.gd").run(get_tree(),state,view,func()->bool:return _ai_context_current(view,state,profile_id,generation),func()->bool:return _recovery_blocked)
	if not result.current:return
	_play_pending=false
	if not str(result.error).is_empty():
		_status.text=str(result.error)
		return
	if state.winner>=0 and not _recovery_blocked:
		_reward_flow.settle()
		_show_results.call_deferred()

func _show_results() -> void:
	if _results_shown or _overlay == null or _reward_flow == null or match_state.winner < 0:
		return
	if _recovery_blocked: return
	_results_shown = true
	if _recovery != null: _recovery.retire_if_settled(match_state)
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
	if _season_id==&"s25":_get_s25_host().open_collection("library");return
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
	var progress := collection.progression_state()
	Style.label(content, "ACTIVE", 26, Style.GOLD)
	if not bool(quest.get("complete", false)):
		_quest_row(content, progress, int(quest.index), false)
	else:
		Style.label(content, "No active quests.", 22, Style.MUTED)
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
		var grid := HFlowContainer.new()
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

	Style.label(content, "COMPLETED", 26, Color("67d47a"))
	if int(quest.index) == 0:
		Style.label(content, "No completed quests yet.", 22, Style.MUTED)
	for index: int in range(int(quest.index) - 1, -1, -1):
		_quest_row(content, progress, index, true)

func _quest_row(parent: Control, progress: Dictionary, index: int, completed: bool) -> void:
	var row := VBoxContainer.new()
	row.name = "CompletedQuest%d" % index if completed else "ActiveQuest%d" % index
	parent.add_child(row)
	var text := Style.label(row, "%d. %s" % [index + 1, Progression.QUEST_TEXT[index]], 24, Color("67d47a") if completed else Style.GOLD)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var times: Dictionary = progress.get("quest_times", {}).get(str(index), {})
	var stamp := int(times.get("unlocked_at", 0))
	var unlocked := Time.get_datetime_string_from_unix_time(stamp, true) + " UTC" if stamp > 0 else "Unknown (older save)"
	var dates := "Unlocked: " + unlocked
	if completed:
		stamp = int(times.get("completed_at", 0))
		dates += " • Completed: " + (Time.get_datetime_string_from_unix_time(stamp, true) + " UTC" if stamp > 0 else "Unknown (older save)")
	var detail := Style.label(row, dates, 18, Style.MUTED)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func _refresh_menu() -> void:
	if _menu_rebuilding:return
	_menu_rebuilding=true
	var gate=preload("res://shared/ui/menu_readiness.gd").begin(self,_close)
	await gate.painted()
	if not is_inside_tree() or is_queued_for_deletion():return
	if _menu != null and is_instance_valid(_menu):
		remove_child(_menu)
		_menu.queue_free()
	if is_instance_valid(_season_arrows):_season_arrows.queue_free();_season_arrows=null
	_select_deck(selected_deck_id)
	_build_menu()
	_menu_rebuilding=false
	gate.finish()

func _open_multiplayer() -> void:
	if _season_id==&"s25":_get_s25_host().open_multiplayer();return
	if _recovery_restoring: return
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
	var controller: Control
	if selected_deck.any(func(id:String)->bool:return int(catalog.cards[id].code) in range(2500,2697)):
		var extended=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd").new()
		if not extended.error.is_empty():_status.text=extended.error;return
		controller=preload("res://mods/iconic_elements/scripts/seasons/s25_multiplayer.gd").new()
		controller.configure(extended,selected_mark,selected_deck)
	else:
		var original=Catalog.new();original.rebuild(CardDatabase.get_all_cards())
		preload("res://mods/iconic_elements/scripts/mod_catalog_layers.gd").apply(original)
		controller=script.new();controller.configure(original, selected_mark, selected_deck)
	controller.deck_identity = _selected_definition()
	controller.closed.connect(_close_overlay)
	_mount_overlay(controller)

func _mount_overlay(control: Control) -> void:
	_cancel_recovery_restore()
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
	if _recovery_blocked: return
	if launch_mode == "campaign" and match_state != null and match_state.winner < 0 \
			and _reward_flow != null:
		if not match_state.disconnect_side(0):
			if _overlay != null and _overlay.has_method("_notice"):
				_overlay._notice("The match could not be forfeited. Try again.", "error")
			return
		if _recovery_blocked: return
		_reward_flow.settle()
		if _recovery != null: _recovery.retire_if_settled(match_state)
	elif _recovery != null and not _recovery.session.is_empty():
		if not _recovery.discard():
			_on_recovery_failure()
			return
	_close_overlay()

func _close_overlay() -> void:
	var oracle_only:bool=_overlay is OracleView and _reward_flow==null
	var oracle_vision:int=int(_overlay.service.vision_remaining()) if oracle_only else -1
	if _s25_host!=null and _s25_host.owns_overlay(_overlay):_s25_host.close_overlay();return
	if _reward_flow != null and _reward_flow.profile_is_current() and not _reward_flow.flush():
		if _overlay != null and _overlay.has_method("set_rewards_note"): _overlay.set_rewards_note(_reward_flow.error)
		return
	if _recovery != null and match_state.winner >= 0: _recovery.retire_if_settled(match_state)
	_ai_generation += 1
	if match_state != null and match_state.recovery_changed.is_connected(_on_recovery_changed):
		match_state.recovery_changed.disconnect(_on_recovery_changed)
	_recovery_blocked = false
	_recovery_retry = null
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
	# Oracle inspection leaves the pictured opponents intact; an awarded vision changes them.
	if oracle_only and oracle_vision==_campaign_vision_remaining:
		_refresh_season_controls()
	else:
		_refresh_menu()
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
	if _season_id==&"s25":_get_s25_host().show_help();return
	ModPopup.information(self, "HOW TO PLAY", "[b]Build quanta[/b]\nYour mark and resources produce quanta. Costs use the printed element; Chroma can use any available quanta.\n\n[b]Play and activate[/b]\nGold hand titles indicate playable cards. Gold field borders indicate available activations. Click a card, then choose a highlighted target if required. Creatures and weapons attack at the end of the turn. A full hand requires a discard.\n\n[b]Win the duel[/b]\nReduce the opponent to zero health or force an empty-deck draw. Challenges use Electrum. WIN on each poster shows the win reward at 100/100 player HP. More remaining health earns more; finishing at or above your maximum health doubles the win reward. Overhealing can raise it further. Victory also refunds entry. Each match of the first two prize reels adds 5 Electrum. These amounts are listed separately on the results screen. LAN is free and grants no rewards.\n\n[b]Choose a challenger[/b]\nLevel 0 is 50-HP training; Level 1 uses a random opponent. Halfbloods have 64 cards and draw twice only with at most two cards in hand. Complete quests to unlock upgrades and False Gods. The opening player is chosen randomly.\n\n[b]Customize cards[/b]\nOpen the library and select the gear beside a card to edit its stats or artwork. Saved edits apply to new matches for this profile. In multiplayer, the host supplies the card settings.")

func _close() -> void:
	_cancel_recovery_restore()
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


## Short landscape screens reserve readable reward rows before decorative portrait space.
func _layout_campaign() -> void:
	if not is_instance_valid(_menu): return
	var compact := get_viewport_rect().size.y < 700
	_menu.add_theme_constant_override("margin_top", 64 if compact else int(ProfileBar.BAR_BOTTOM + 24))
	var layout := _menu.find_child("CampaignLayout", true, false) as VBoxContainer
	if layout == null: return
	layout.add_theme_constant_override("separation", 8 if compact else 18)
	var heading := _menu.find_child("CampaignHeading", true, false) as Label
	var title_row := _menu.find_child("CampaignTitle", true, false) as Control
	title_row.custom_minimum_size.y = 48 if compact else 72
	heading.add_theme_font_size_override("font_size", 28 if compact else 54)
	var posters:Array=level_buttons.duplicate()
	if _s25_host!=null:posters.append_array(_s25_host._posters)
	for button in posters:
		if not is_instance_valid(button) or button.is_queued_for_deletion():continue
		button.custom_minimum_size.x = 0 if compact else 150
		button.set_meta("portrait_height_ratio", 0.20 if compact else 0.42)
		var title := button.find_child("LevelTitle", true, false) as Label
		title.custom_minimum_size.y = 60 if compact else 88
		title.add_theme_font_size_override("font_size", 20 if compact else 30)
		var rarity := button.find_child("RarityLabel", true, false) as Label
		rarity.custom_minimum_size.y = 22 if compact else 32
		rarity.add_theme_font_size_override("font_size", 14 if compact else 21)
		var art := button.find_child("CardArt", true, false) as Control
		if art != null:
			var portrait := art.get_parent().get_parent().get_parent()
			var caption := portrait.get_child(portrait.get_child_count()-1) as Label
			if caption != null: caption.visible = not compact
		var panel := button.find_child("RewardPanel", true, false) as PanelContainer
		panel.custom_minimum_size.y = 112 if compact else maxf(150, button.size.y * 0.32)
		var style := panel.get_theme_stylebox("panel") as StyleBoxFlat
		style.set_content_margin_all(4 if compact else 10)
		for label: Label in panel.find_children("*", "Label", true, false):
			label.add_theme_font_size_override("font_size", 14 if compact else 21)


func _process(_delta: float) -> void:
	var now := int(Time.get_unix_time_from_system())
	if now == _oracle_tick or not is_instance_valid(_oracle_clock): return
	_oracle_tick = now
	_oracle_clock.tick(now)
	var ready: bool = _oracle_clock.remaining == 0
	_oracle_clock.visible = not ready
	if is_instance_valid(_oracle_reward_marker): _oracle_reward_marker.visible = ready

func _exit_tree() -> void:
	if _reward_flow != null and _reward_flow.profile_is_current(): _reward_flow.flush()

func _refresh_completed_season()->void:
	if _season_id!=&"s25" or not is_instance_valid(_season_pages) or not _season_pages.page_ids().has(&"s25") or not _s25_admission().get("ok",false):
		_refresh_menu();return
	var lazy=preload("res://shared/ui/lazy_campaign_page.gd").new()
	lazy.factory=_build_s25_page;lazy.canceled=_close;lazy.content_ready.connect(_offer_s25_starter)
	_season_pages.replace_page(&"s25",lazy)
	_refresh_season_controls()

func _build_s25_page()->Control:
	var host:Node=_get_s25_host()
	if host.ensure_loaded():return host.build_level_page()
	var message:=Label.new();message.text=host.error;message.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	UITextStandard.attach(message,UITextStandard.Role.BODY)
	return message

func _get_s25_host()->Node:
	if _s25_host==null:
		_s25_host=preload("res://mods/iconic_elements/scripts/seasons/s25_campaign_host.gd").new(self);add_child(_s25_host)
	return _s25_host
func _s25_admission()->Dictionary:
	return preload("res://mods/iconic_elements/scripts/seasons/s25_registry.gd").admission(collection.progression_state())
func _season_wallet()->Dictionary:
	return {}
func _layout_season_arrows()->void:
	if not is_instance_valid(_season_arrows) or not is_instance_valid(_season_pages):return
	var top:float=_season_pages.global_position.y-_season_arrows.global_position.y
	var ids:Array=_season_pages.page_ids();var index:int=ids.find(_season_pages.active_id())
	for i in _season_arrows.get_child_count():
		var arrow:Button=_season_arrows.get_child(i)
		arrow.anchor_top=0;arrow.anchor_bottom=0;arrow.offset_top=top;arrow.offset_bottom=top+_season_pages.size.y
		arrow.disabled=index<=0 if i==0 else index>=ids.size()-1
func _cycle_season(direction:int)->void:
	if not is_instance_valid(_season_pages) or _overlay!=null:return
	var ids:Array=_season_pages.page_ids()
	if ids.size()<2:return
	var index:int=ids.find(_season_pages.active_id())
	var target:StringName=ids[clampi(index+direction,0,ids.size()-1)]
	_season_id=target;_refresh_season_controls()
	_season_pages.show_page(target)
func _season_changed(id:StringName)->void:
	_season_id=id
	if is_instance_valid(_season_label):_season_label.text="SEASON 25" if id==&"s25" else "ORIGINAL"
	_refresh_season_controls()
	_layout_season_arrows()
	if id==&"s25":_offer_s25_starter.call_deferred()
func _refresh_season_controls()->void:
	collection.load_profile()
	var source:bool=_season_id==&"s25"
	if is_instance_valid(_score_button):_score_button.text="SCORE: %d"%int(collection.progression_state().get("score",0))
	if _menu_oracle==null or _oracle_revision!=ModLoader.content_revision:
		_menu_oracle=Oracle.new();_menu_oracle.configure(catalog);_oracle_revision=ModLoader.content_revision
	var oracle:RefCounted=_menu_oracle
	var fortune_available:bool=oracle.available()
	if is_instance_valid(_oracle_button):_oracle_button.disabled=false
	if is_instance_valid(_oracle_reward_marker):_oracle_reward_marker.visible=fortune_available
	if is_instance_valid(_oracle_clock):_oracle_clock.visible=not fortune_available
	var quest:Dictionary=collection.quest_status()
	if is_instance_valid(_quest_reward_marker):_quest_reward_marker.visible=bool(quest.get("ready",false))
	if is_instance_valid(_quest_button):_quest_button.tooltip_text=str(quest.get("text",""))
	var pvp:Button=_menu.find_child("PVPButton",true,false) as Button if is_instance_valid(_menu) else null
	if pvp!=null:
		pvp.disabled=not BuildProfile.has_lan_multiplayer()
		pvp.tooltip_text="Play S25 on LAN with matching sealed content." if source else "Play IconicElements on LAN."
	if is_instance_valid(_profile_bar):_profile_bar._refresh_doubloon_display()
func _open_season_deck()->void:
	if _season_id==&"s25":_get_s25_host().open_collection("deck")
	else:_profile_bar.open_editor(EditorNavBar.View.DECK_BUILDER)
func _open_season_shop()->void:
	if _season_id==&"s25":_get_s25_host().open_collection("shop")
	else:_profile_bar.open_editor(EditorNavBar.View.SHOP)

func _offer_s25_starter()->void:
	if _s25_host==null or _s25_host.catalog==null:return
	if _season_id==&"s25" and _overlay==null:_get_s25_host().ensure_starter()

func _match_catalog(loadouts:Array)->Dictionary:
	var uses_extension:bool=loadouts.any(func(ids:Array)->bool:return ids.any(func(id:String)->bool:return int(catalog.cards.get(id,{}).get("code",0)) in range(2500,2697)))
	if not uses_extension:match_state=Match.new();return catalog.cards
	var extended=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd").new()
	if not extended.error.is_empty() or extended.cards.size()!=675:
		_status.text="An updated extension runtime is required for this deck. "+extended.error
		return {}
	var result:Dictionary=extended.cards.duplicate(true)
	for id:String in catalog.cards:
		if not int(catalog.cards[id].code) in range(2500,2697):result[id]=catalog.cards[id].duplicate(true)
	match_state=preload("res://mods/iconic_elements/scripts/seasons/mixed_match.gd").new()
	return result

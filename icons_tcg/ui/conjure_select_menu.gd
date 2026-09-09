## ConjureSelectMenu — modal popup that lists the cards in a chosen graveyard. It has two modes:
##   • RESURRECT — opened when a RAISE_DEAD attacker (e.g. Conjurer Michael) "attacks" a graveyard;
##     lists only the conjurable minions and picking one resurrects it.
##   • VIEW — opened by simply clicking a graveyard at any other time; lists every card in it as a
##     read-only inspection view where tapping a card opens detail without changing the match.
## Reuses CardBrowserController for the card grid, seeded via set_card_source — so it never
## instantiates the full 400+ card catalogue. A Back button closes the menu (in RESURRECT mode
## without spending the attack, letting Michael switch and attack normally instead).
class_name ConjureSelectMenu
extends PanelContainer

signal creature_chosen(card_def: CardDefinition)
signal back_pressed
## Grave Robbing is the one picker that reads both piles. The controller owns the concrete
## instances; this menu only asks it to refresh from the selected local/opponent source.
signal graveyard_source_changed(source_is_player: bool)
## Re-emitted from the embedded browser so the parent controller can drive a full-viewport
## preview overlay (positioned in viewport space, never clipped) instead of one nested here.
signal card_hovered(card_instance: TCGCardInstance, hand_card: HandCard)
signal card_hover_exited
## A deliberate tap/click on a card in read-only VIEW mode requests a pinned detail panel. Desktop
## hover already exposes detail, but touch needs this explicit short-press path.
signal card_preview_requested(card_def: CardDefinition)
## Sandbox enriched-viewer resurrection of the selected card: as_undead=true → Necromancy,
## false → Regrowth (Living).
signal resurrect_requested(card_def: CardDefinition, as_undead: bool)

var _card_browser: CardBrowserController = null
var _vbox: VBoxContainer = null
var _back_btn: Button = null
var _empty_label: Label = null
var _title_label: Label = null
var _pending_defs: Array[CardDefinition] = []
## When true the popup is a read-only graveyard view: a card tap previews but performs no action.
var _view_only: bool = false
## Sandbox enriched viewer: clicking a card selects it (rather than resolving) and the
## Necromancy / Regrowth buttons resurrect that selection.
var _sandbox_mode_view: bool = false
var _selected_def: CardDefinition = null
var _button_row: HBoxContainer = null
var _necro_btn: Button = null
var _regrow_btn: Button = null
var _selected_label: Label = null
var _grave_source_row: HBoxContainer = null
var _local_grave_btn: Button = null
var _opponent_grave_btn: Button = null
var _grave_rob_mode: bool = false
var _necromancy_mode: bool = false
var _restless_mode: bool = false

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_apply_style()
	_build_layout()

func _apply_style() -> void:
	# Shared framed-popup look, but with the undead-purple border that matches the conjure
	# highlight (the sandbox spawn/hand/player popups use the gold default).
	MenuStyle.apply_popup_panel(self, Color(0.6, 0.2, 0.9, 0.85))

func _build_layout() -> void:
	set_anchors_preset(Control.PRESET_CENTER)

	_vbox = VBoxContainer.new()
	_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_vbox.add_theme_constant_override("separation", 6)
	add_child(_vbox)

	_title_label = Label.new()
	_title_label.text = "Conjure Minion — choose a creature to raise"
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.add_theme_font_size_override("font_size", UITouch.font_px(15))
	_title_label.add_theme_color_override("font_color", Color(0.78, 0.55, 0.95))
	_vbox.add_child(_title_label)

	# Grave Robbing source tabs. Hidden for Conjure, Recycle, ordinary grave views and Sandbox.
	_grave_source_row = HBoxContainer.new()
	_grave_source_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_grave_source_row.add_theme_constant_override("separation", 8)
	_grave_source_row.visible = false
	_vbox.add_child(_grave_source_row)
	_local_grave_btn = Button.new()
	_local_grave_btn.text = "Local Grave"
	MenuStyle.style_menu_button(_local_grave_btn, 14, 0, 34)
	_local_grave_btn.pressed.connect(func() -> void: graveyard_source_changed.emit(true))
	_grave_source_row.add_child(_local_grave_btn)
	_opponent_grave_btn = Button.new()
	_opponent_grave_btn.text = "Opponent Grave"
	MenuStyle.style_menu_button(_opponent_grave_btn, 14, 0, 34)
	_opponent_grave_btn.pressed.connect(func() -> void: graveyard_source_changed.emit(false))
	_grave_source_row.add_child(_opponent_grave_btn)

	# Sandbox enriched-viewer action row: resurrect the selected card as Undead or Living.
	# Hidden in every non-sandbox mode (RESURRECT / RECYCLE / VIEW).
	_button_row = HBoxContainer.new()
	_button_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_button_row.add_theme_constant_override("separation", 10)
	_button_row.visible = false
	_vbox.add_child(_button_row)

	# The buttons are enabled only while a creature is selected (see _update_sandbox_buttons),
	# so _selected_def is guaranteed non-null when either fires.
	_necro_btn = Button.new()
	_necro_btn.text = "↑ Necromancy (raise Undead)"
	_necro_btn.add_theme_font_size_override("font_size", UITouch.font_px(16))
	_necro_btn.custom_minimum_size.y = UITouch.button_height(0)
	_necro_btn.disabled = true
	_necro_btn.pressed.connect(func() -> void: resurrect_requested.emit(_selected_def, true))
	_button_row.add_child(_necro_btn)

	_regrow_btn = Button.new()
	_regrow_btn.text = "↑ Regrowth (raise Living)"
	_regrow_btn.add_theme_font_size_override("font_size", UITouch.font_px(16))
	_regrow_btn.custom_minimum_size.y = UITouch.button_height(0)
	_regrow_btn.disabled = true
	_regrow_btn.pressed.connect(func() -> void: resurrect_requested.emit(_selected_def, false))
	_button_row.add_child(_regrow_btn)

	_selected_label = Label.new()
	_selected_label.text = "Select a card to resurrect"
	_selected_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_selected_label.add_theme_font_size_override("font_size", UITouch.font_px(12))
	_selected_label.add_theme_color_override("font_color", Color(0.75, 0.75, 0.8))
	_selected_label.visible = false
	_vbox.add_child(_selected_label)

	# Shown when the graveyard somehow has no cards (defensive — the menu is normally only
	# opened when at least one exists).
	_empty_label = Label.new()
	_empty_label.text = "No minions to raise."
	_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.75))
	_empty_label.visible = false
	_vbox.add_child(_empty_label)

	# Back button stays last in the VBox; the browser is inserted above it on first open.
	_back_btn = Button.new()
	_back_btn.text = "← Back (keep attack)"
	_back_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	MenuStyle.style_menu_button(_back_btn, 16, 0, 36)
	MenuStyle.style_exit_button(_back_btn)
	_back_btn.pressed.connect(func() -> void: back_pressed.emit())
	_vbox.add_child(_back_btn)

## RESURRECT mode: (re)builds the browser seeded with the graveyard's conjurable minions, then
## shows the menu centered. defs holds the CardDefinitions of every minion in the graveyard.
func open_for_graveyard(defs: Array[CardDefinition], _source_is_player: bool) -> void:
	_view_only = false
	_sandbox_mode_view = false
	_grave_rob_mode = false
	_necromancy_mode = false
	_restless_mode = false
	_title_label.text = "Conjure Minion — choose a creature to raise"
	_empty_label.text = "No minions to raise."
	_back_btn.text = "← Back (keep attack)"
	_show_with_defs(defs)

## RECYCLE mode: (re)builds the browser seeded with the graveyard's recyclable cards, then shows
## the menu centered. include_special distinguishes the stronger Re-use (gear + special) from the
## plain Recycle (gear only) in the title text. defs holds every recyclable CardDefinition.
func open_for_recycle(defs: Array[CardDefinition], _source_is_player: bool, include_special: bool = false) -> void:
	_view_only = false
	_sandbox_mode_view = false
	_grave_rob_mode = false
	_necromancy_mode = false
	_restless_mode = false
	var verb: String = "Re-use" if include_special else "Recycle"
	_title_label.text = "%s — choose a card to return to hand" % verb
	_empty_label.text = "No cards to %s." % verb.to_lower()
	_back_btn.text = "← Back (keep attack)"
	_show_with_defs(defs)

## VIEW mode: (re)builds the browser with every card in the graveyard for read-only inspection,
## then shows the menu centered. A card tap requests detail but never changes match state.
func open_for_view(defs: Array[CardDefinition], _source_is_player: bool) -> void:
	_view_only = true
	_sandbox_mode_view = false
	_grave_rob_mode = false
	_necromancy_mode = false
	_restless_mode = false
	_title_label.text = "Graveyard — %d card%s" % [defs.size(), "" if defs.size() == 1 else "s"]
	_empty_label.text = "Graveyard is empty."
	_back_btn.text = "← Close"
	_show_with_defs(defs)

## SANDBOX mode: every card in the graveyard, with the Necromancy / Regrowth resurrect buttons
## active. Clicking a card selects it; the buttons resurrect that selection.
func open_for_sandbox(defs: Array[CardDefinition], _source_is_player: bool) -> void:
	_view_only = false
	_sandbox_mode_view = true
	_grave_rob_mode = false
	_necromancy_mode = false
	_restless_mode = false
	_selected_def = null
	_title_label.text = "Graveyard (Sandbox) — pick a card, then resurrect it"
	_empty_label.text = "Graveyard is empty."
	_back_btn.text = "← Close"
	_update_sandbox_buttons()
	_show_with_defs(defs)

## GRAVE ROBBING mode: shows GEAR from one pile at a time while retaining both source tabs.
## selected/capacity describe the staged cast, so the very small mobile header communicates how
## many more picks are required without adding another text row.
func open_for_grave_robbing(
	defs: Array[CardDefinition],
	source_is_player: bool,
	selected: int,
	capacity: int
) -> void:
	_view_only = false
	_sandbox_mode_view = false
	_grave_rob_mode = true
	_necromancy_mode = false
	_restless_mode = false
	_title_label.text = "Grave Robbing — choose GEAR (%d/%d)" % [selected, capacity]
	_empty_label.text = "No GEAR in this graveyard."
	_back_btn.text = "← Cancel"
	_local_grave_btn.disabled = source_is_player
	_opponent_grave_btn.disabled = not source_is_player
	_show_with_defs(defs)

## NECROMANCY mode: Common Minions from either graveyard, staged until the caster's open front
## slots are filled. The same source tabs and card browser as Grave Robbing keep the two-pile
## interaction consistent while the title communicates exact progress.
func open_for_necromancy(
	defs: Array[CardDefinition],
	source_is_player: bool,
	selected: int,
	capacity: int
) -> void:
	_view_only = false
	_sandbox_mode_view = false
	_grave_rob_mode = false
	_necromancy_mode = true
	_restless_mode = false
	_title_label.text = "Necromancy — choose Common Minions (%d/%d)" % [selected, capacity]
	_empty_label.text = "No Common Minions in this graveyard."
	_back_btn.text = "← Cancel"
	_local_grave_btn.disabled = source_is_player
	_opponent_grave_btn.disabled = not source_is_player
	_show_with_defs(defs)

## RESTLESS BONES mode: affordable self-respawning Skeletons from the local graveyard. The live
## discounted SP price is validated authoritatively when selected; the title makes clear that this
## is an activated purchase rather than ordinary graveyard inspection.
func open_for_restless_bones(defs: Array[CardDefinition]) -> void:
	_view_only = false
	_sandbox_mode_view = false
	_grave_rob_mode = false
	_necromancy_mode = false
	_restless_mode = true
	_title_label.text = "Restless Bones — choose a Skeleton to respawn"
	_empty_label.text = "No affordable Restless Bones."
	_back_btn.text = "← Close"
	_show_with_defs(defs)

## Shared open path: seeds the browser with defs and centers the menu over the viewport.
func _show_with_defs(defs: Array[CardDefinition]) -> void:
	_pending_defs = defs
	_empty_label.visible = defs.is_empty()
	_grave_source_row.visible = _grave_rob_mode or _necromancy_mode
	# The resurrect action row + its hint label belong to the sandbox viewer only.
	_button_row.visible = _sandbox_mode_view and not defs.is_empty()
	_selected_label.visible = _sandbox_mode_view and not defs.is_empty()
	if _card_browser == null:
		_ensure_browser()  # builds from _pending_defs (set before the browser enters the tree)
	else:
		_card_browser.set_card_source(defs)
	if _card_browser != null:
		_card_browser.visible = not defs.is_empty()

	var vp_size: Vector2 = get_viewport_rect().size
	custom_minimum_size = Vector2(vp_size.x * 0.55, vp_size.y * 0.65)
	size = custom_minimum_size
	position = (vp_size - size) * 0.5
	visible = true
	# Seed keyboard / controller focus. This menu is modal — CardBattleController._input returns
	# early while it is open — so focus is the only way into it, and Godot's directional walk needs
	# an owner before it will move anywhere. Back is the anchor: present in every mode, and the one
	# action that always applies. (Escape / ui_cancel still closes the menu from anywhere.)
	_back_btn.grab_focus.call_deferred()

func _ensure_browser() -> void:
	if _card_browser != null:
		return
	var browser_scene: PackedScene = preload("res://icons_tcg/ui/card_browser.tscn")
	_card_browser = browser_scene.instantiate()
	# Seed the source BEFORE the browser enters the tree so its pool builds from just these
	# cards instead of the full catalogue.
	_card_browser.set_card_source(_pending_defs)
	# Suppress the browser's own nested floating preview (it would be positioned relative to
	# this centered menu and clip off-screen). The hover is re-emitted instead so the parent
	# controller drives a full-viewport preview. Must be set before the browser enters the tree.
	_card_browser.set_owns_hover_preview(false)
	_card_browser.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card_browser.card_selected.connect(_on_browser_card_selected)
	_card_browser.card_hovered.connect(func(ci: TCGCardInstance, hc: HandCard) -> void: card_hovered.emit(ci, hc))
	_card_browser.card_hover_exited.connect(func() -> void: card_hover_exited.emit())
	_vbox.add_child(_card_browser)
	_vbox.move_child(_card_browser, _back_btn.get_index())  # keep Back button last
	_card_browser.set_compact_mode(true)
	_card_browser.set_filter_bar_visible(false)  # filtering a handful of cards is pointless

func _on_browser_card_selected(card_def: CardDefinition) -> void:
	if _sandbox_mode_view:
		# Sandbox viewer: clicking selects the card for the resurrect buttons (it doesn't
		# resolve anything by itself).
		_selected_def = card_def
		_update_sandbox_buttons()
		return
	if _view_only:
		card_preview_requested.emit(card_def)
		return  # read-only inspection view — preview only, never resolve an action
	creature_chosen.emit(card_def)

## Sandbox viewer: enable / disable the resurrect buttons and refresh the selection hint to match
## the currently picked card. Gear / Specials can't be raised as creatures, so the buttons stay
## disabled for them.
func _update_sandbox_buttons() -> void:
	if _necro_btn == null or _regrow_btn == null:
		return
	var is_creature: bool = _selected_def != null and (
		_selected_def.card_class == Constants.CardClass.ICON
		or _selected_def.card_class == Constants.CardClass.MINION)
	_necro_btn.disabled = not is_creature
	_regrow_btn.disabled = not is_creature
	if _selected_def == null:
		_selected_label.text = "Select a card to resurrect"
	elif is_creature:
		_selected_label.text = "Selected: %s" % _selected_def.card_name
	else:
		_selected_label.text = "%s can't be resurrected (not a creature)" % _selected_def.card_name

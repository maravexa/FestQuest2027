## EIBuildingPanel — the left-click action popup for a friendly building OR a selected ship. Extracted
## wholesale from EIMatchController (Phase 1 of the match-controller split): the controller now just owns
## one instance, opens it (open_building / open_ship), drives it each tick (tick), and closes it (close).
##
## It hosts BOTH popups because the original code shared one PanelContainer, one open/close lifecycle, and
## one refresh dispatch between the building and ship popups — keeping them together is a faithful 1:1
## relocation. (Splitting the ship popup into its own subclass over a shared base is a clean follow-up.)
##
## Dependencies are injected via setup() so the panel never references the controller: the live EIWorld,
## the HUD Control to parent the popup under, a camera getter (for screen-positioning beside the entity),
## and an `on_action` Callable the panel fires after any action so the controller can refresh the bottom
## bar. The civ Research / Level Up controls defer to the shared EICivCommands (the same logic the
## controller's always-on bottom-bar buttons use), so both surfaces drive the one default HQ.
class_name EIBuildingPanel
extends RefCounted

var world: EIWorld = null
var hud: Control = null
## () -> Camera3D, for projecting the entity's world position to screen when positioning the popup.
var _camera_getter: Callable = Callable()
var _open_research: Callable = Callable()  # () -> void  (opens the research tree popup)
## () -> void, fired after an action so the host can refresh the bottom-bar HUD (resource readout, etc.).
var _on_action: Callable = Callable()

## The popup hosts EITHER a building OR a selected ship; the other ref stays null. _sig caches the
## entity's dynamic state so the content only rebuilds on a real change (membership / level / queue / …).
var _panel: PanelContainer = null
var _building = null  # EIBuilding
var _ship = null      # EIUnit (is_ship)
var _sig: String = ""
## Cost-bearing buttons refreshed for affordability each tick: {button, cost, [enabled: Callable]}.
var _actions: Array = []
## Cost captions refreshed per-resource each tick so green/red affordability tracks the stockpile live.
var _cost_labels: Array[Dictionary] = []
## Command-center popup's Level Up + Research controls (refreshed live via EICivCommands while open).
var _cc_levelup_btn: Button = null
var _cc_levelup_cost: RichTextLabel = null
var _cc_research_btn: Button = null
var _cc_research_cost: RichTextLabel = null
## Ship popup's live "Fish: n/cap" label + Fish toggle button (refreshed without a full rebuild).
var _ship_fish_label: Label = null
var _ship_fish_btn: Button = null


func setup(p_world: EIWorld, p_hud: Control, camera_getter: Callable, on_action: Callable, open_research: Callable = Callable()) -> void:
	world = p_world
	hud = p_hud
	_camera_getter = camera_getter
	_on_action = on_action
	_open_research = open_research


func is_open() -> bool:
	return _panel != null and is_instance_valid(_panel)


## The open building when the popup is a building (null when a ship popup is open or nothing is open).
## Used by the match controller to route a producer building's rally-point right-click.
func panel_building():
	return _building


func _notify() -> void:
	if _on_action.is_valid():
		_on_action.call()


func _camera() -> Camera3D:
	return _camera_getter.call() if _camera_getter.is_valid() else null


# ---------------------------------------------------------------------------
# Lifecycle (open / close / per-tick refresh)
# ---------------------------------------------------------------------------

func open_building(building) -> void:
	close()
	if building == null or not is_instance_valid(building) or hud == null:
		return
	_building = building
	_panel = PanelContainer.new()
	MenuStyle.apply_popup_panel(_panel)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	hud.add_child(_panel)
	_sig = ""  # force the first content build
	tick()


func open_ship(ship) -> void:
	close()
	if ship == null or not is_instance_valid(ship) or hud == null:
		return
	_ship = ship
	_panel = PanelContainer.new()
	MenuStyle.apply_popup_panel(_panel)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	hud.add_child(_panel)
	_sig = ""
	_refresh_ship()


func close() -> void:
	if _panel != null and is_instance_valid(_panel):
		_panel.queue_free()
	_panel = null
	_building = null
	_ship = null
	_ship_fish_label = null
	_ship_fish_btn = null
	_sig = ""
	_actions.clear()
	_cost_labels.clear()
	_cc_levelup_btn = null
	_cc_levelup_cost = null
	_cc_research_btn = null
	_cc_research_cost = null


## Per-frame refresh, driven by the host's _process. Dispatches to the ship refresh when a ship popup is
## open; otherwise keeps the building popup's content / affordability / costs / civ controls in sync, and
## closes itself if the building is gone / fogged / no longer the player's.
func tick() -> void:
	if not is_open():
		return
	if _ship != null:
		_refresh_ship()
		return
	var b = _building
	if b == null or not is_instance_valid(b) or not b.is_alive() or not b.visible \
			or b.faction != world.player_faction:
		close()
		return
	var sig: String = _panel_signature_for(b)
	if sig != _sig:
		_sig = sig
		_rebuild_building_content()
	# Live affordability on cost-bearing buttons, ANDed with an optional per-action `enabled` predicate
	# (greys a production button while its building is busy with another timed task — one bar at a time).
	var eco := world.player_economy()
	for a in _actions:
		var btn: BaseButton = a["button"]
		if not is_instance_valid(btn):
			continue
		var ok: bool = eco != null and eco.can_afford(a["cost"])
		if ok and a.has("enabled"):
			ok = bool((a["enabled"] as Callable).call())
		btn.disabled = not ok
	_refresh_costs(eco)
	# Keep the command-center Level Up + Research buttons live (researched gate, leveling %, queue state).
	_update_cc_levelup()
	_position(b)


## Captures the panel building's dynamic state so the content only rebuilds when something changes.
func _panel_signature_for(b) -> String:
	if b == null or not is_instance_valid(b):
		return ""
	var ids := PackedStringArray()
	for u in b.garrisoned:
		ids.append(str(u.get_instance_id()) if is_instance_valid(u) else "x")
	# Include leveling state + the (civ-capped) ceiling so the Level Up section rebuilds when a level-up
	# starts/finishes or the civilization advances (raising the cap), plus the queued-task slot so the
	# Level Up button flips between "Queue"/"Queued ✓"/immediate as production starts and the queue toggles.
	# The default-HQ flag rebuilds the CC's "Set as Default HQ" control when the default changes.
	var is_default: bool = world != null and world.player_state() != null and world.player_state().hq == b
	return "%s|%d|%d|%d|%d|%s|%s|%s" % [str(b.under_construction), b.level, int(b.leveling),
		b.effective_max_level(), b.queue_size(), str(b.queued_task), str(is_default), ",".join(ids)]


## Refresh every cost caption in the open popup so each resource's green/red affordability tracks the
## stockpile live. Shared by the building + ship popups.
func _refresh_costs(eco: EIEconomy) -> void:
	for row: Dictionary in _cost_labels:
		var label: RichTextLabel = row["label"]
		if is_instance_valid(label):
			EIWidgets.set_cost_label(label, row["cost"], eco)


# ---------------------------------------------------------------------------
# Building popup content
# ---------------------------------------------------------------------------

func _rebuild_building_content() -> void:
	if _panel == null:
		return
	_actions.clear()
	_cost_labels.clear()
	for child in _panel.get_children():
		child.queue_free()
	var b = _building
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	vb.custom_minimum_size = Vector2(220, 0)
	_panel.add_child(vb)

	# Header: the building's portrait (top-left) beside its name.
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	vb.add_child(header)
	header.add_child(_portrait_rect(EIBuildingIcon.building_texture(b.def, b.faction), 52))
	var title := Label.new()
	title.text = EILibrary.display_name_for(b.def, b.faction)
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(1.0, 0.95, 0.7))
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(title)

	var hp := Label.new()
	hp.text = "HP: %d/%d" % [maxi(b.current_hp, 0), b.max_hp]
	hp.add_theme_font_size_override("font_size", 13)
	hp.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92))
	vb.add_child(hp)

	if b.under_construction:
		var c := Label.new()
		c.text = "Under construction — %d%%" % int(round(b.build_fraction() * 100.0))
		c.add_theme_font_size_override("font_size", 13)
		c.add_theme_color_override("font_color", Color(0.7, 0.85, 1.0))
		vb.add_child(c)
		return

	if b.is_command_center():
		_build_cc_default_button(vb, b)
		_add_action(vb, "Spawn Villager", EILibrary.VILLAGER_COST, Callable(self, "_cc_spawn_villager"),
			func() -> float: return b.production_fraction() if is_instance_valid(b) and b.is_producing() else 0.0)
		# Grey Spawn Villager out while the CC is researching or advancing the civ (one task at a time;
		# queueing more villagers is still fine — that's still the one production progress bar).
		_gate_last_action(func() -> bool:
			var s := world.player_state()
			return s != null and not (s.civ.is_researching() or s.civ.leveling))
		_build_cc_research(vb)
		_build_cc_levelup(vb)
	elif b.is_barracks():
		_build_barracks_panel(vb, b)
	elif b.is_dock():
		_build_dock_panel(vb, b)
	elif b.garrison_kind() != EIBuildingDef.Garrison.NONE:
		_build_garrison_panel(vb, b)

	# Every building EXCEPT the command center gains a Level Up button (the CC advances the whole
	# civilization instead, which is its own level-up). Building level is capped at the civ level.
	if not b.is_command_center():
		_build_building_levelup(vb, b)


## Dock: big square buttons (a picture per ship) to summon its water units, + a rally hint. The three
## ships are gated by dock level (light boat Lv1 → transport Lv2 → war ship Lv3), so a fresh level-1
## dock offers only the light boat; the others show as locked until the dock is levelled up.
func _build_dock_panel(vb: VBoxContainer, b) -> void:
	var hint := Label.new()
	hint.text = "Right-click the water to set rally"
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.75, 0.85, 1.0))
	vb.add_child(hint)

	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 2)
	vb.add_child(grid)
	for sdef: EIShipDef in EILibrary.ship_defs():
		var unlocked: bool = b.level >= EILibrary.ship_unlock_level(sdef.id)
		grid.add_child(_make_ship_summon_entry(sdef, b, unlocked))


## A [square picture button → summon, name, cost] entry for one ship in the dock popup. The button
## shows a translucent progress bar while THIS ship is the one the dock is currently producing. When
## `unlocked` is false (dock level too low) the entry is disabled and captioned with its unlock level.
func _make_ship_summon_entry(sdef: EIShipDef, dock, unlocked: bool) -> Control:
	var entry := VBoxContainer.new()
	entry.add_theme_constant_override("separation", 0)
	if not unlocked:
		var locked_btn := EIWidgets.make_square_button()
		locked_btn.icon = EIBuildingIcon.ship_texture(sdef, world.player_faction)
		locked_btn.disabled = true
		locked_btn.tooltip_text = "%s — unlocks at Dock Lv %d" % [sdef.display_name, EILibrary.ship_unlock_level(sdef.id)]
		entry.add_child(locked_btn)
		entry.add_child(EIWidgets.make_small_center_label(sdef.display_name))
		var ll := EIWidgets.make_cost_label()
		ll.text = "[center][color=#B3B3BF]Locked (Lv %d)[/color][/center]" % EILibrary.ship_unlock_level(sdef.id)
		entry.add_child(ll)
		return entry
	var btn := EIWidgets.make_square_button(
		func() -> float: return dock.production_fraction() if is_instance_valid(dock) and dock.producing_id() == sdef.id else 0.0)
	btn.icon = EIBuildingIcon.ship_texture(sdef, world.player_faction)
	btn.tooltip_text = "%s — garrison %d, %s" % [sdef.display_name, sdef.garrison_capacity, EILibrary.format_cost(sdef.cost)]
	btn.pressed.connect(func():
		world.player_state().try_spawn_ship(sdef, dock)
		_notify())
	entry.add_child(btn)
	entry.add_child(EIWidgets.make_small_center_label(sdef.display_name))
	var cl := EIWidgets.make_cost_label()
	EIWidgets.set_cost_label(cl, sdef.cost, world.player_economy())
	entry.add_child(cl)
	_actions.append({"button": btn, "cost": sdef.cost})
	# Track the cost label so each resource's green/red refreshes live as the stockpile changes.
	_cost_labels.append({"label": cl, "cost": sdef.cost})
	# Can't summon while the dock is mid level-up (one progress bar at a time).
	_gate_last_action(func() -> bool: return is_instance_valid(dock) and dock.can_produce())
	return entry


# ---------------------------------------------------------------------------
# Ship command popup (Fish toggle + garrison roster), opened by selecting a single ship
# ---------------------------------------------------------------------------

func _refresh_ship() -> void:
	var s = _ship
	if s == null or not is_instance_valid(s) or not s.is_alive() or not s.visible \
			or s.faction != world.player_faction or not s.is_ship:
		close()
		return
	var sig: String = _ship_panel_signature(s)
	if sig != _sig:
		_sig = sig
		_rebuild_ship_content()
	# Live fishing readout + Fish-button state (updated without a full rebuild — the spot can free up or
	# get crowded as boats move, which doesn't change the panel signature).
	if _ship_fish_label != null and is_instance_valid(_ship_fish_label):
		_ship_fish_label.text = ("Fish: %d/%d" % [int(s.carried_amount(EILibrary.ResourceKind.FOOD)), s.fish_capacity]) if s.is_fishing() else ""
	_update_fish_button(s)
	_refresh_costs(world.player_economy())
	_position(s)


## Refresh the ship popup's Fish toggle live: while fishing it reads "Stop Fishing"; otherwise it is
## greyed out until the spot is free (no other fishing boat's bubble overlaps), then enabled and GREEN
## ("good to fish"). Mirrors EIUnit.command_fish's own spot check so the button can't start a bad fish.
func _update_fish_button(s) -> void:
	if _ship_fish_btn == null or not is_instance_valid(_ship_fish_btn) or s == null or not is_instance_valid(s):
		return
	if s.is_fishing():
		_ship_fish_btn.text = "Stop Fishing"
		_ship_fish_btn.disabled = false
		_ship_fish_btn.remove_theme_color_override("font_color")
	else:
		var clear: bool = world != null and world.fishing_spot_clear(s, s.global_position, EIUnit.FISH_BUBBLE_RADIUS)
		_ship_fish_btn.text = "Fish"
		_ship_fish_btn.disabled = not clear
		if clear:
			_ship_fish_btn.add_theme_color_override("font_color", Color(0.4, 1.0, 0.45))  # green: good to fish
		else:
			_ship_fish_btn.remove_theme_color_override("font_color")


## Membership + fishing toggle drive the rebuild; the live fish count is shown by a separate label.
func _ship_panel_signature(s) -> String:
	var ids := PackedStringArray()
	for u in s.hosted:
		ids.append(str(u.get_instance_id()) if is_instance_valid(u) else "x")
	return "%d|%s" % [int(s.is_fishing()), ",".join(ids)]


func _rebuild_ship_content() -> void:
	if _panel == null:
		return
	_actions.clear()
	_cost_labels.clear()
	_ship_fish_label = null
	for child in _panel.get_children():
		child.queue_free()
	var s = _ship
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	vb.custom_minimum_size = Vector2(220, 0)
	_panel.add_child(vb)

	# Header: the ship's portrait (top-left) beside its name.
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	vb.add_child(header)
	var ship_tex: Texture2D = EIBuildingIcon.ship_texture(s.ship_def, s.faction) if s.ship_def != null else null
	header.add_child(_portrait_rect(ship_tex, 52))
	var title := Label.new()
	title.text = s.display_name()
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(1.0, 0.95, 0.7))
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(title)

	var hp := Label.new()
	hp.text = "HP: %d/%d" % [maxi(s.current_hp, 0), s.max_hp]
	hp.add_theme_font_size_override("font_size", 13)
	hp.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92))
	vb.add_child(hp)

	var cap := Label.new()
	cap.text = "Garrison: %d/%d  (%d shots/2s)" % [s.garrison_count(), s.garrison_capacity(), 1 + s.garrison_count()]
	cap.add_theme_font_size_override("font_size", 13)
	cap.add_theme_color_override("font_color", Color(0.8, 0.9, 1.0))
	vb.add_child(cap)

	# Fishing (light boat only): a toggle button + a live count label. The button is refreshed live by
	# _update_fish_button (greyed until the spot is free, then green) rather than only on rebuild.
	if s.ship_def != null and s.ship_def.can_fish:
		_ship_fish_btn = EIWidgets.make_button("Fish")
		_ship_fish_btn.custom_minimum_size = Vector2(200, 30)
		_ship_fish_btn.pressed.connect(func():
			if s.is_fishing():
				s.stop_fishing()
			else:
				s.command_fish()
			_sig = ""
			_refresh_ship())
		vb.add_child(_ship_fish_btn)
		_update_fish_button(s)
		_ship_fish_label = Label.new()
		_ship_fish_label.add_theme_font_size_override("font_size", 12)
		_ship_fish_label.add_theme_color_override("font_color", Color(0.85, 0.85, 0.6))
		vb.add_child(_ship_fish_label)

	# Garrison roster: a portrait per boarded unit, click to release.
	if s.hosted.is_empty():
		var none := Label.new()
		none.text = "No units aboard — right-click this ship with units selected to board them"
		none.add_theme_font_size_override("font_size", 11)
		none.add_theme_color_override("font_color", Color(0.7, 0.7, 0.75))
		none.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		none.custom_minimum_size = Vector2(210, 0)
		vb.add_child(none)
	else:
		var grid := GridContainer.new()
		grid.columns = 4
		grid.add_theme_constant_override("h_separation", 4)
		grid.add_theme_constant_override("v_separation", 4)
		vb.add_child(grid)
		for u in s.hosted:
			if not is_instance_valid(u):
				continue
			var p := _garrison_portrait(u)
			p.pressed.connect(_on_ungarrison.bind(s, u))
			grid.add_child(p)
		var hint := Label.new()
		hint.text = "Click a portrait to release"
		hint.add_theme_font_size_override("font_size", 11)
		hint.add_theme_color_override("font_color", Color(0.65, 0.65, 0.7))
		vb.add_child(hint)


# ---------------------------------------------------------------------------
# Command-center controls (Set as Default HQ, Research, civ Level Up)
# ---------------------------------------------------------------------------

## "Set as Default HQ" control in a command center's popup. The default HQ is the one the bottom-bar
## Research / Level Up act on, so the player can pick which command center those buttons drive. Already
## the default → shown disabled as "Default HQ ✓".
func _build_cc_default_button(vb: VBoxContainer, b) -> void:
	var st := world.player_state()
	var is_default: bool = st != null and st.hq == b
	var btn := EIWidgets.make_button("Default HQ ✓" if is_default else "Set as Default HQ")
	btn.custom_minimum_size = Vector2(200, 28)
	btn.disabled = is_default
	btn.tooltip_text = "The bottom-bar Research / Level Up act on the default command center."
	btn.pressed.connect(func() -> void:
		var s := world.player_state()
		if s != null and is_instance_valid(b):
			s.hq = b
		_sig = ""
		tick()
		_notify())
	vb.add_child(btn)


## Command-center civilization Level Up control. Its text/enabled state is refreshed live by
## _update_cc_levelup (via EICivCommands) while the popup is open.
func _build_cc_levelup(vb: VBoxContainer) -> void:
	var sep := HSeparator.new()
	vb.add_child(sep)
	var heading := Label.new()
	heading.text = "Civilization"
	heading.add_theme_font_size_override("font_size", 14)
	heading.add_theme_color_override("font_color", Color(0.8, 0.9, 1.0))
	vb.add_child(heading)

	var entry := VBoxContainer.new()
	entry.add_theme_constant_override("separation", 0)
	vb.add_child(entry)
	# The progress getter is the LAST argument (source defaults to null) so the single-line lambda closes
	# cleanly — a trailing arg after an inline lambda would get swallowed by it.
	_cc_levelup_btn = EIWidgets.make_progress_button("Level Up",
		func() -> float: return EICivCommands.levelup_fraction(world.player_state()))
	_cc_levelup_btn.custom_minimum_size = Vector2(200, 30)
	_cc_levelup_btn.pressed.connect(func():
		EICivCommands.levelup_or_queue(world.player_state())
		_notify()
		_update_cc_levelup())
	entry.add_child(_cc_levelup_btn)
	_cc_levelup_cost = EIWidgets.make_cost_label()
	entry.add_child(_cc_levelup_cost)
	_update_cc_levelup()


## The command center also hosts a Research button (mirrors the HUD's): a plain "Research" button that
## OPENS the research tree popup (keeping its progress ring), where the player browses the tree and clicks
## a node to research it.
func _build_cc_research(vb: VBoxContainer) -> void:
	var entry := VBoxContainer.new()
	entry.add_theme_constant_override("separation", 0)
	vb.add_child(entry)
	_cc_research_btn = EIWidgets.make_progress_button("Research",
		func() -> float: return EICivCommands.research_fraction(world.player_state()))
	_cc_research_btn.custom_minimum_size = Vector2(200, 30)
	_cc_research_btn.pressed.connect(func():
		if _open_research.is_valid():
			_open_research.call())
	entry.add_child(_cc_research_btn)


## Refresh the CC popup's Level Up button from civ state. No-op when the popup isn't a command center
## (the refs are null then, and EICivCommands no-ops on a null button). The Research button is a plain
## popup-opener now (its ring fills from research_fraction), so it needs no inline refresh.
func _update_cc_levelup() -> void:
	var st := world.player_state()
	var eco := world.player_economy()
	EICivCommands.update_levelup_button(_cc_levelup_btn, _cc_levelup_cost, st, eco)


## Generic per-building Level Up control shown in every non-command-center popup. Capped at the civ
## level (you must level the command center first), costs resources, and takes time — the button
## carries a translucent progress bar that fills over the level-up.
func _build_building_levelup(vb: VBoxContainer, b) -> void:
	vb.add_child(HSeparator.new())

	var lvl := Label.new()
	lvl.text = "Level %d / %d" % [b.level, b.def.max_level]
	lvl.add_theme_font_size_override("font_size", 14)
	lvl.add_theme_color_override("font_color", Color(0.8, 0.9, 1.0))
	vb.add_child(lvl)

	if b.leveling:
		var pb := EIWidgets.make_progress_button("Leveling…",
			func() -> float: return b.level_up_fraction() if is_instance_valid(b) and b.leveling else 0.0)
		pb.custom_minimum_size = Vector2(200, 30)
		pb.disabled = true
		vb.add_child(pb)
		return

	if b.at_max_level():
		var maxed := Label.new()
		maxed.text = "Fully upgraded"
		maxed.add_theme_font_size_override("font_size", 12)
		maxed.add_theme_color_override("font_color", Color(0.7, 0.7, 0.75))
		vb.add_child(maxed)
		return

	if b.level >= b.effective_max_level():
		# Capped by the civilization level — advance the civ (command center) to raise the cap.
		var gated := Label.new()
		gated.text = "Level up the Command Center to raise the cap"
		gated.add_theme_font_size_override("font_size", 11)
		gated.add_theme_color_override("font_color", Color(0.85, 0.75, 0.55))
		gated.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		gated.custom_minimum_size = Vector2(210, 0)
		vb.add_child(gated)
		return

	# A level-up is available. While the building is busy producing units it can't run a second progress
	# bar, so the button QUEUES the level-up (it fires when production ends); tapping it again cancels.
	if b.is_producing() or b.queued_task == &"level_up":
		var queued: bool = b.queued_task == &"level_up"
		var qtext: String = "Queued ✓ Level Up (tap to cancel)" if queued else "Queue Level Up → Lv %d" % (b.level + 1)
		var qb := EIWidgets.make_button(qtext)
		qb.custom_minimum_size = Vector2(200, 30)
		qb.pressed.connect(func() -> void:
			if is_instance_valid(b):
				b.queue_task(&"level_up")
			_sig = ""
			tick())
		vb.add_child(qb)
		var qcost := EIWidgets.make_cost_label()
		EIWidgets.set_cost_label(qcost, b.upgrade_cost(), world.player_economy())
		vb.add_child(qcost)
		_cost_labels.append({"label": qcost, "cost": b.upgrade_cost()})
		return

	# Free → start the level-up immediately.
	_add_action(vb, "Level Up → Lv %d" % (b.level + 1), b.upgrade_cost(), _begin_building_upgrade.bind(b),
		func() -> float: return b.level_up_fraction() if is_instance_valid(b) and b.leveling else 0.0)


## Barracks: the three Odd-minion entries (level-gated). The Level Up control is added generically
## (see _build_building_levelup), so the roster is all that's barracks-specific here.
func _build_barracks_panel(vb: VBoxContainer, b) -> void:
	var roster: Array = world.player_state().barracks_units()
	for i in range(roster.size()):
		var card = roster[i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		vb.add_child(row)
		row.add_child(_art_rect(card, Vector2(60, 44)))
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 0)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(col)
		var nm := Label.new()
		nm.text = card.card_name if card != null else "Fighter"
		nm.add_theme_font_size_override("font_size", 13)
		col.add_child(nm)
		if i < b.level:
			_add_action(col, "Summon", EILibrary.FIGHTER_COST, _summon_fighter.bind(card, b),
				func() -> float: return b.production_fraction() if is_instance_valid(b) and b.producing_id() == card.id else 0.0)
			# Can't summon while the barracks is mid level-up (one progress bar at a time).
			_gate_last_action(func() -> bool: return is_instance_valid(b) and b.can_produce())
		else:
			var locked := EIWidgets.make_button("Locked (Lv %d)" % (i + 1))
			locked.custom_minimum_size = Vector2(160, 28)
			locked.disabled = true
			col.add_child(locked)


## Garrison roster: a portrait per garrisoned unit (card art), click to ungarrison.
func _build_garrison_panel(vb: VBoxContainer, b) -> void:
	var cap := Label.new()
	cap.text = "Garrison: %d/%d" % [b.garrison_count(), b.garrison_capacity()]
	cap.add_theme_font_size_override("font_size", 14)
	cap.add_theme_color_override("font_color", Color(0.8, 0.9, 1.0))
	vb.add_child(cap)

	if b.garrisoned.is_empty():
		var none := Label.new()
		none.text = "No units garrisoned"
		none.add_theme_font_size_override("font_size", 13)
		none.add_theme_color_override("font_color", Color(0.7, 0.7, 0.75))
		vb.add_child(none)
		return

	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	vb.add_child(grid)
	for u in b.garrisoned:
		if not is_instance_valid(u):
			continue
		var p := _garrison_portrait(u)
		p.pressed.connect(_on_ungarrison.bind(b, u))
		grid.add_child(p)

	var hint := Label.new()
	hint.text = "Click a portrait to release"
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.65, 0.65, 0.7))
	vb.add_child(hint)


## Release a unit from its host (a building OR a ship — both implement release_unit) and rebuild. tick()
## dispatches the rebuild to whichever popup is open.
func _on_ungarrison(host, unit) -> void:
	if is_instance_valid(host):
		host.release_unit(unit)
	_sig = ""  # membership changed → force a rebuild
	tick()
	_notify()


# ---------------------------------------------------------------------------
# Popup-action handlers (queue production / summon / level-up), bound as Callables
# ---------------------------------------------------------------------------

## Command-center popup: queue a villager and refresh the HUD.
func _cc_spawn_villager() -> void:
	world.player_state().try_spawn_villager()
	_notify()


## Barracks popup: summon `card` at `barracks` and refresh the HUD.
func _summon_fighter(card, barracks) -> void:
	world.player_state().try_summon_fighter(card, barracks)
	_notify()


## Any building popup: begin the timed level-up for `building`, then refresh the popup + HUD.
func _begin_building_upgrade(building) -> void:
	world.player_state().try_upgrade_building(building)
	_sig = ""
	tick()
	_notify()


# ---------------------------------------------------------------------------
# Shared content helpers (actions, portraits, positioning)
# ---------------------------------------------------------------------------

## A [button + cost caption] action registered for live affordability tinting. A progress_getter
## (optional, LAST so an inline lambda closes cleanly) makes the button an EIProgressButton with a
## translucent task bar (spawn / summon / level-up). Pass on_press as a bound Callable (not a
## multi-line lambda) so the trailing progress_getter parses unambiguously.
func _add_action(parent: Control, text: String, cost: Dictionary, on_press: Callable,
		progress_getter: Callable = Callable()) -> Button:
	var entry := VBoxContainer.new()
	entry.add_theme_constant_override("separation", 0)
	parent.add_child(entry)
	var b: Button = EIWidgets.make_progress_button(text, progress_getter) if progress_getter.is_valid() else EIWidgets.make_button(text)
	b.custom_minimum_size = Vector2(200, 30)
	b.pressed.connect(on_press)
	entry.add_child(b)
	if not cost.is_empty():
		var cl := EIWidgets.make_cost_label()
		EIWidgets.set_cost_label(cl, cost, world.player_economy())
		entry.add_child(cl)
		_actions.append({"button": b, "cost": cost})
		# Track the label so its per-resource green/red refreshes live as the stockpile changes.
		_cost_labels.append({"label": cl, "cost": cost})
	return b


## Attach an extra `enabled` predicate to the most-recently-registered panel action (ANDed with
## affordability in tick()). Used to grey out a production button while its building is busy with another
## timed task, so a building never advances two progress bars at once. No-op if the last call registered
## no cost-bearing action.
func _gate_last_action(enabled: Callable) -> void:
	if not _actions.is_empty():
		_actions[-1]["enabled"] = enabled


## A fixed-size square portrait (used in the top-left of popups), guild-colored fallback when `tex` is
## null. Delegates to the shared EIWidgets so the build-button details popup uses the same builder.
func _portrait_rect(tex: Texture2D, px: float) -> Control:
	return EIWidgets.portrait_rect(tex, px, EILibrary.faction_fill_color(world.player_faction if world != null else 0))


## A non-interactive card-art thumbnail (guild-color fallback when the card has no art).
func _art_rect(card, size: Vector2) -> Control:
	var tex: Texture2D = null
	if card != null:
		tex = CardDatabase.get_card_texture(card.id)
	if tex != null:
		var tr := TextureRect.new()
		tr.texture = tex
		tr.custom_minimum_size = size
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return tr
	var cr := ColorRect.new()
	cr.color = EILibrary.faction_fill_color(world.player_faction)
	cr.custom_minimum_size = size
	cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return cr


## A clickable portrait button (card art as icon) for a garrisoned unit; click → ungarrison.
func _garrison_portrait(unit) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(72, 58)
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.tooltip_text = "%s — click to release" % unit.display_name()
	var card = unit.definition
	var tex: Texture2D = CardDatabase.get_card_texture(card.id) if card != null else null
	if tex != null:
		b.icon = tex
		b.expand_icon = true
	else:
		b.text = unit.display_name()
		b.clip_text = true
		b.add_theme_font_size_override("font_size", 11)
	return b


## Position the popup beside its entity (projected to screen), clamped on-screen; falls back to the
## top-right when the entity is behind the camera.
func _position(target) -> void:
	if _panel == null:
		return
	_panel.reset_size()
	var sz: Vector2 = _panel.size
	var vp: Vector2 = _panel.get_viewport_rect().size
	var p := Vector2(vp.x - sz.x - 16.0, 80.0)  # default: top-right
	var cam: Camera3D = _camera()
	if cam != null:
		var wp: Vector3 = target.global_position + Vector3(0.0, 1.0, 0.0)
		if not cam.is_position_behind(wp):
			p = cam.unproject_position(wp) + Vector2(22.0, -sz.y * 0.5)
	p.x = clampf(p.x, 8.0, maxf(8.0, vp.x - sz.x - 8.0))
	p.y = clampf(p.y, 8.0, maxf(8.0, vp.y - sz.y - 8.0))
	_panel.position = p

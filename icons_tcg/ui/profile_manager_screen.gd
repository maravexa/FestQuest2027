## ProfileManagerScreen — the Icons & Minions Profile Manager, opened from the Player Profile's
## Settings tab. A full-screen overlay (same shape as AboutScreen) listing every profile saved on
## this device and gathering ALL whole-profile actions in one place:
##
##   SWITCH   — make the selected profile active. A live swap: ProfileMgr repoints the storage
##              directory and re-pulls every manager, so no restart is involved.
##   NEW      — create another profile beside the ones already here (the shared
##              ProfileCreatorOverlay, the same prompt first run uses).
##   EXPORT   — write the selected profile to a portable .iconsprofile file (ProfileArchive).
##   IMPORT   — restore one from that file, either as a new profile or over an existing one.
##   REFRESH  — re-read the ACTIVE profile from disk, the manual recovery if a load ever desynced.
##   DELETE   — permanently erase the selected profile.
##
## Before this screen those four lived as loose buttons on the Settings tab and only ever acted on
## "the profile", because only one could exist. With several profiles the actions need a subject, so
## every one of them (except Refresh, which is inherently about the active profile) operates on the
## row selected in the list.
##
## Dismissed with its own Back button or Escape, emitting `back_requested` so the host frees it.
class_name ProfileManagerScreen
extends PanelContainer

## Emitted when the user backs out (Back button or Escape). The host (PlayerProfileController)
## connects this to free the overlay and return to the Settings tab underneath.
signal back_requested

## Emitted after anything that changes which profile is active or what it contains — a switch, an
## import, a deletion that handed play to another profile. The host rebuilds its data-driven tabs on
## this, since they are all showing the old profile's cards and stats.
signal active_profile_changed
## A newly-created profile chose YES on the onboarding screen. Forwarded through the Player
## Profile and ProfileBar so the Icons & Minions root can replace the profile UI with Campaign.
signal tutorial_requested

## Gold shared with the rest of the profile screens for headings and accents.
const HIGHLIGHT_GOLD: Color = Color("#FFD24A")
## Row highlight for the selected profile.
const SELECT_BLUE: Color = Color("#5FA8D3")
## Neutral row border for an unselected, non-active profile.
const ROW_BORDER: Color = Color(0.35, 0.35, 0.42, 0.9)

## Square avatar size in a list row.
const AVATAR_SIZE: int = 84

## How long a status line stays on screen before it clears itself.
const STATUS_SECONDS: float = 3.2

## ProfileMgr is reached by node path rather than its autoload identifier, matching every other
## Icons & Minions screen — see profile_manager.gd::_sibling for the cyclic-dependency rationale.
func _profile() -> Node:
	return get_node("/root/ProfileMgr")

var _list_column: VBoxContainer = null
var _status_label: Label = null
var _switch_btn: Button = null
var _export_btn: Button = null
var _delete_btn: Button = null
var _refresh_btn: Button = null

## Directory id of the row currently selected, or "" when the list is empty. Defaults to the active
## profile each time the list is rebuilt so the destructive actions start pointed at the obvious
## subject rather than at whatever happened to sort first.
var _selected_id: String = ""

## Rows by profile id, so selection can restyle them without a full rebuild.
var _rows: Dictionary = {}

## Export / import file pickers, built lazily on first use and reused afterwards.
var _export_dialog: FileDialog = null
var _import_dialog: FileDialog = null

## The creation prompt while it is open, so a second press of NEW cannot stack two of them.
var _creator: ProfileCreatorOverlay = null

## Token identifying the newest status message. A message that has been superseded must not be
## cleared by its predecessor's expiring timer, or the newer line would vanish early.
var _status_token: int = 0

func _ready() -> void:
	MenuStyle.apply_black_background(self)
	_build_ui()
	_rebuild_list()
	# The roster changes from under this screen whenever a profile is created, imported or deleted.
	# Connected before the decorative top bar is built so the list can never end up live on screen
	# but unsubscribed if constructing the bar ever fails.
	_profile().profile_list_changed.connect(_rebuild_list)
	# Identical top bar to the profile screen, but it must NOT navigate anywhere from here.
	var bar: ProfileBar = ProfileBar.new()
	bar.navigation_enabled = false
	# The bar's red ✕ is this screen's back control (there is no bottom bar) — see ExitButton.
	bar.exit_action = func() -> void: back_requested.emit()
	add_child(bar)

## Escape backs out exactly like the Back button, consuming the event so it does not bubble down to
## the Player Profile underneath (which would otherwise close the whole profile). Q/E are swallowed
## too so the tab paging beneath the overlay stays put while this is open.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		# Consumed before the emit: closing this overlay can free it, after which get_viewport()
		# is null.
		get_viewport().set_input_as_handled()
		back_requested.emit()
	elif event.is_action_pressed("cybergirl_tab_left") or event.is_action_pressed("cybergirl_tab_right"):
		get_viewport().set_input_as_handled()

# ---------------------------------------------------------------------------
# Layout
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 56)
	margin.add_theme_constant_override("margin_right", 56)
	# Clears the ProfileBar, which floats over the top of this screen at BAR_BOTTOM.
	margin.add_theme_constant_override("margin_top", int(ProfileBar.BAR_BOTTOM + 16))
	margin.add_theme_constant_override("margin_bottom", 32)
	add_child(margin)

	var root: VBoxContainer = VBoxContainer.new()
	root.add_theme_constant_override("separation", 16)
	margin.add_child(root)

	var title: Label = Label.new()
	MenuStyle.style_heading(title, "Profile Manager", 48)
	root.add_child(title)

	# List on the left, actions on the right. The list takes the larger share: it is the thing being
	# read, and the buttons only need to be wide enough for their labels.
	var body: HBoxContainer = HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 28)
	root.add_child(body)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_stretch_ratio = 3.0
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)

	_list_column = VBoxContainer.new()
	_list_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_column.add_theme_constant_override("separation", 12)
	scroll.add_child(_list_column)

	body.add_child(_build_action_column())

	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", 22)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.add_theme_color_override("font_color", HIGHLIGHT_GOLD)
	_status_label.custom_minimum_size = Vector2(0, 30)
	root.add_child(_status_label)

func _build_action_column() -> Control:
	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_stretch_ratio = 2.0
	column.add_theme_constant_override("separation", 14)

	_switch_btn = _make_action_button("SWITCH TO PROFILE")
	_switch_btn.pressed.connect(_on_switch)
	column.add_child(_switch_btn)

	var new_btn: Button = _make_action_button("NEW PROFILE")
	new_btn.pressed.connect(_on_new_profile)
	column.add_child(new_btn)

	_export_btn = _make_action_button("EXPORT PROFILE")
	_export_btn.pressed.connect(_on_export_profile)
	column.add_child(_export_btn)

	var import_btn: Button = _make_action_button("IMPORT PROFILE")
	import_btn.pressed.connect(_on_import_profile)
	column.add_child(import_btn)

	# Refresh is the odd one out: it always acts on the ACTIVE profile, never on the selection,
	# because "re-read what the game is currently playing" is the recovery it exists for.
	_refresh_btn = _make_action_button("REFRESH ACTIVE")
	_refresh_btn.pressed.connect(_on_refresh)
	column.add_child(_refresh_btn)

	var gap: Control = Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(gap)

	# Delete last and visually apart from the rest: a red button with thick black text, below the
	# spacer so it can never be hit by a mis-aimed click meant for the button above it.
	_delete_btn = _make_action_button("DELETE PROFILE")
	MenuStyle.style_exit_button(_delete_btn)
	for state: String in ["font_color", "font_hover_color", "font_pressed_color"]:
		_delete_btn.add_theme_color_override(state, Color.BLACK)
	_delete_btn.add_theme_constant_override("outline_size", 4)
	_delete_btn.add_theme_color_override("font_outline_color", Color.BLACK)
	_delete_btn.pressed.connect(_on_delete)
	column.add_child(_delete_btn)

	return column

## A full-width action button sharing the settings-button shape.
func _make_action_button(text: String) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	MenuStyle.style_menu_button(btn, 26, 0, 68)
	btn.size_flags_horizontal = Control.SIZE_FILL
	btn.custom_minimum_size = Vector2(0, 68)
	btn.clip_text = true
	return btn

# ---------------------------------------------------------------------------
# The profile list
# ---------------------------------------------------------------------------

## Rebuilds the roster from ProfileMgr.list_profiles(). Called on open and on every
## profile_list_changed, so the list is never stale after a create / import / delete.
func _rebuild_list() -> void:
	if not is_inside_tree() or is_queued_for_deletion(): return
	if _list_column == null:
		return
	for child: Node in _list_column.get_children():
		child.queue_free()
	_rows.clear()

	var profiles: Array[Dictionary] = _profile().list_profiles()
	if profiles.is_empty():
		var empty: Label = Label.new()
		empty.text = "No profiles on this device yet.\nUse NEW PROFILE to create one."
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.add_theme_font_size_override("font_size", 24)
		empty.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
		_list_column.add_child(empty)
		_selected_id = ""
		_refresh_action_state()
		return

	# Keep the selection across a rebuild when that profile still exists (deleting a different one
	# must not silently re-aim DELETE), otherwise fall back to the active profile.
	var still_there: bool = false
	for info: Dictionary in profiles:
		if str(info["id"]) == _selected_id:
			still_there = true
			break
	if not still_there:
		_selected_id = str(profiles[0]["id"])

	for info: Dictionary in profiles:
		var row: PanelContainer = _build_row(info)
		_rows[str(info["id"])] = row
		_list_column.add_child(row)
	_refresh_row_styles()
	_refresh_action_state()

func _build_row(info: Dictionary) -> PanelContainer:
	var id: String = str(info["id"])
	var row: PanelContainer = PanelContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.gui_input.connect(_on_row_input.bind(id))
	# Selecting a profile was mouse-only: the row is a PanelContainer and _on_row_input reads only
	# InputEventMouseButton. Focusing it also makes the keyboard walk land on a visible ring, so the
	# player can see which profile they are about to pick.
	PanelButtonFocus.attach(row, _select_row.bind(id))

	var content: HBoxContainer = HBoxContainer.new()
	content.add_theme_constant_override("separation", 18)
	row.add_child(content)

	var avatar: TextureRect = TextureRect.new()
	avatar.custom_minimum_size = Vector2(AVATAR_SIZE, AVATAR_SIZE)
	avatar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	avatar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	avatar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pic_id: StringName = StringName(str(info["picture"]))
	if pic_id != &"":
		# Resolved through ProfileMgr so both card art and achievement photos render, and cropped
		# with the profile's own framing — the row should look like that player's avatar does in game.
		avatar.texture = ArtFocus.make_atlas(
			_profile().get_picture_source_texture(pic_id), _profile().get_picture_focus(pic_id))
	content.add_child(avatar)

	var text_col: VBoxContainer = VBoxContainer.new()
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	text_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(text_col)

	var name_label: Label = Label.new()
	name_label.text = str(info["username"])
	name_label.add_theme_font_size_override("font_size", 30)
	name_label.add_theme_color_override("font_color", Color.WHITE)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_col.add_child(name_label)

	var detail: Label = Label.new()
	detail.text = _row_detail(info)
	detail.add_theme_font_size_override("font_size", 20)
	detail.add_theme_color_override("font_color", Color(0.65, 0.65, 0.75))
	detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_col.add_child(detail)

	if bool(info["is_active"]):
		var badge: Label = Label.new()
		badge.text = "ACTIVE"
		badge.add_theme_font_size_override("font_size", 22)
		badge.add_theme_color_override("font_color", HIGHLIGHT_GOLD)
		badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_child(badge)

	return row

## The grey sub-line under a profile's name: when it was last played, plus its directory id — the id
## is what actually distinguishes two profiles that share a username, so it has to be visible before
## the player can safely pick one to delete.
func _row_detail(info: Dictionary) -> String:
	var when: String = str(info["last_played"])
	# The stored stamp is ISO-8601 ("2026-08-14T09:12:03"); only the date is worth the row's width.
	var played: String = "Never played"
	if when != "":
		played = "Last played %s" % when.split("T")[0]
	return "%s  ·  id: %s" % [played, str(info["id"])]

func _on_row_input(event: InputEvent, profile_id: String) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_select_row(profile_id)

## Selects a profile row. Split out of _on_row_input so the mouse path and the keyboard / pad path
## (PanelButtonFocus, wired in _build_row) select through exactly the same code.
func _select_row(profile_id: String) -> void:
	_selected_id = profile_id
	_refresh_row_styles()
	_refresh_action_state()

## Repaints every row's frame for the current selection: the selected row wears a thick blue border,
## the rest their own banner colour so the list still reads as a shelf of that player's profiles.
func _refresh_row_styles() -> void:
	for id: Variant in _rows.keys():
		var row: PanelContainer = _rows[id]
		if not is_instance_valid(row):
			continue
		var selected: bool = (str(id) == _selected_id)
		var border: Color = SELECT_BLUE if selected else ROW_BORDER
		var fill: Color = Color(0.12, 0.14, 0.20, 0.9) if selected else Color(0.07, 0.07, 0.10, 0.85)
		var style: StyleBoxFlat = StyleBoxFlat.new()
		style.bg_color = fill
		style.border_color = border
		style.set_border_width_all(4 if selected else 2)
		style.set_corner_radius_all(8)
		style.content_margin_left = 14
		style.content_margin_right = 14
		style.content_margin_top = 10
		style.content_margin_bottom = 10
		row.add_theme_stylebox_override("panel", style)

## Enables/disables the actions for what is currently selected. Switching to the profile already
## being played, or exporting/deleting nothing, are the states this rules out.
func _refresh_action_state() -> void:
	var has_selection: bool = _selected_id != ""
	var is_active: bool = has_selection and _selected_id == str(_profile().get_profile_id())
	_switch_btn.disabled = not has_selection or is_active
	_export_btn.disabled = not has_selection
	_delete_btn.disabled = not has_selection
	_refresh_btn.disabled = not _profile().has_profile()

## Shows a line under the list for a few seconds. Used for every action's result — a list that
## rebuilds under the buttons makes the "flash the button's own label" trick unreliable here.
func _flash(message: String) -> void:
	if _status_label == null:
		return
	_status_label.text = message
	_status_token += 1
	var token: int = _status_token
	await get_tree().create_timer(STATUS_SECONDS).timeout
	# Only clear if no newer message has replaced this one in the meantime.
	if is_instance_valid(_status_label) and token == _status_token:
		_status_label.text = ""

## The selected profile's display name, for prompts and status lines.
func _selected_username() -> String:
	var info: Dictionary = _profile().describe_profile(_selected_id)
	return str(info.get("username", _selected_id))

# ---------------------------------------------------------------------------
# Actions
# ---------------------------------------------------------------------------

## SWITCH: makes the selected profile active. ProfileMgr re-points storage and re-pulls every
## manager, then profile_list_changed rebuilds this list with the ACTIVE badge in its new place.
func _on_switch() -> void:
	var name: String = _selected_username()
	if not _profile().switch_profile(_selected_id):
		_flash("Could not switch to that profile.")
		return
	active_profile_changed.emit()
	_flash("Now playing as '%s'." % name)

## NEW PROFILE: the same username + faction prompt as first run, cancellable here. Creating one
## makes it active immediately, matching what the player just asked for.
func _on_new_profile() -> void:
	if _creator != null:
		return
	_creator = ProfileCreatorOverlay.new()
	_creator.allow_cancel = true
	_creator.heading = "New Profile"
	_creator.blurb = ("Add another profile to this device. It starts fresh — its own cards, decks, "
		+ "doubloons and progress — and becomes the one you are playing.")
	_creator.created.connect(_on_creator_confirmed)
	_creator.canceled.connect(_close_creator)
	add_child(_creator)

func _on_creator_confirmed(username: String, starter_deck_path: String, start_tutorial: bool) -> void:
	_close_creator()
	_profile().create_profile(username, starter_deck_path)
	# The new profile is now active and empty; whatever the host is showing describes the old one.
	active_profile_changed.emit()
	if start_tutorial:
		tutorial_requested.emit()
	_flash("Created '%s' and switched to it." % username)

func _close_creator() -> void:
	if _creator != null:
		_creator.queue_free()
		_creator = null

## EXPORT: asks for a destination on the real filesystem, then writes the SELECTED profile there as
## one portable file. Exporting a profile you are not playing is deliberately allowed — backing up
## an old account should not mean switching to it first.
func _on_export_profile() -> void:
	if _selected_id == "":
		_flash("Select a profile to export.")
		return
	if _export_dialog == null:
		_export_dialog = _make_file_dialog(FileDialog.FILE_MODE_SAVE_FILE, "Export Profile")
	_export_dialog.current_file = ProfileArchive.default_filename(_selected_username())
	_reconnect(_export_dialog.file_selected, _on_export_path_chosen.bind(_selected_id))
	_export_dialog.popup_centered()

func _on_export_path_chosen(path: String, profile_id: String) -> void:
	var result: Dictionary = ProfileArchive.export_archive(path, profile_id)
	if not bool(result.get("ok", false)):
		push_warning("Profile export failed: %s" % result.get("message", ""))
	_flash(str(result.get("message", "")))

## IMPORT: picks an exported file, reads its manifest, and — only after the player says where it
## should land — restores it and switches to it.
func _on_import_profile() -> void:
	if _import_dialog == null:
		_import_dialog = _make_file_dialog(FileDialog.FILE_MODE_OPEN_FILE, "Import Profile")
	_reconnect(_import_dialog.file_selected, _on_import_path_chosen)
	_import_dialog.popup_centered()

func _on_import_path_chosen(path: String) -> void:
	# Validate BEFORE prompting, so a wrong file is reported as such rather than asked about.
	var manifest: Dictionary = ProfileArchive.read_manifest(path)
	if not bool(manifest.get("ok", false)):
		_flash(str(manifest.get("message", "")))
		return

	var username: String = str(manifest["username"])
	# Since profiles can coexist, an archive whose name is already here has two sensible landings:
	# replace that profile (restoring a backup) or add a second one (moving a save between accounts).
	# Only the player knows which, so the clash becomes a three-way question rather than an
	# assumption that silently overwrites a save.
	var clash_id: String = _profile().find_profile_by_username(username)
	var body: String = "Restore the profile '%s'?" % username
	if str(manifest.get("exported_at", "")) != "":
		body += "\nSaved %s (build %s)." % [manifest["exported_at"], manifest.get("build_version", "unknown")]
	body += "\n\n"
	if clash_id != "":
		body += ("A profile called '%s' is already on this device. REPLACE overwrites its cards, "
			+ "decks, doubloons and progress and cannot be undone; ADD AS NEW leaves it alone and "
			+ "imports a second profile beside it.") % username
	else:
		body += "This adds '%s' to this device. Nothing already saved here is changed." % username
	body += "\n\nThe game will switch to the imported profile."

	var dialog := StyledConfirmDialog.new()
	if clash_id != "":
		dialog.setup("Import Profile", body, "Replace", "Cancel")
		dialog.setup_alt("Add as New")
		dialog.confirmed.connect(_do_import.bind(path, clash_id))
		dialog.alt_chosen.connect(_do_import.bind(path, ""))
		dialog.alt_chosen.connect(dialog.queue_free)
	else:
		dialog.setup("Import Profile", body, "Import", "Cancel")
		dialog.confirmed.connect(_do_import.bind(path, ""))
	add_child(dialog)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup()

func _do_import(path: String, replace_profile_id: String) -> void:
	var result: Dictionary = ProfileArchive.import_archive(path, replace_profile_id)
	if bool(result.get("ok", false)):
		# The restored files are already loaded into every manager, and the imported profile is now
		# active — whatever the host is showing describes the profile it replaced.
		active_profile_changed.emit()
	else:
		push_warning("Profile import failed: %s" % result.get("message", ""))
	_flash(str(result.get("message", "")))

## REFRESH: re-reads all saved data for the ACTIVE profile from disk. Gives the player a manual
## recovery if a load ever desynced.
func _on_refresh() -> void:
	var ok: bool = _profile().reload_all_profile_data()
	if not ok:
		_flash("No active profile to reload.")
		return
	active_profile_changed.emit()
	_rebuild_list()
	_flash("Reloaded '%s' from disk." % _profile().get_username())

## DELETE: confirms, then permanently erases the selected profile. Deleting the active one hands
## play to the most recently played profile that remains; deleting the last one returns the game to
## its first-run state, which closes this screen along with the profile screen behind it.
func _on_delete() -> void:
	if _selected_id == "":
		_flash("Select a profile to delete.")
		return
	var name: String = _selected_username()
	var is_active: bool = _selected_id == str(_profile().get_profile_id())
	var body: String = ("Permanently delete '%s'?\n\nThis erases its unlocked cards, custom decks, "
		+ "custom cards, doubloons, stats and achievements.\nThis cannot be undone.") % name
	if is_active:
		if _profile().profile_count() > 1:
			body += "\n\nIt is the profile you are playing; the next most recent one takes over."
		else:
			body += "\n\nIt is your only profile. The game returns to its first-run prompt."

	var dialog := StyledConfirmDialog.new()
	dialog.setup("Delete Profile", body, "Delete Forever", "Cancel")
	add_child(dialog)
	dialog.confirmed.connect(_do_delete.bind(_selected_id, name, is_active))
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup()

func _do_delete(profile_id: String, name: String, was_active: bool) -> void:
	var manager := _profile()
	if not manager.delete_profile(profile_id):
		_flash("That profile could not be deleted.")
		return
	if not is_inside_tree() or is_queued_for_deletion(): return
	if was_active:
		active_profile_changed.emit()
		if not is_inside_tree() or is_queued_for_deletion(): return
		# With no profile left the game is at first run; this screen (and the profile screen under
		# it) has nothing to describe, so it closes itself rather than showing an empty roster over
		# the first-run prompt the ProfileBar has just raised.
		if not manager.has_profile():
			back_requested.emit()
			return
	_flash("Deleted '%s'." % name)

# ---------------------------------------------------------------------------
# Internal
# ---------------------------------------------------------------------------

## A filesystem file picker in the given mode, filtered to profile archives.
func _make_file_dialog(mode: FileDialog.FileMode, title: String) -> FileDialog:
	var dialog := FileDialog.new()
	dialog.file_mode = mode
	# ACCESS_FILESYSTEM, not ACCESS_USERDATA: the whole point is putting the backup somewhere the
	# player can reach it from another device (a USB stick, a synced folder).
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.filters = PackedStringArray([ProfileArchive.FILE_FILTER])
	dialog.title = title
	dialog.size = Vector2i(720, 520)
	add_child(dialog)
	return dialog

## Rebinds a one-shot dialog signal, dropping any handler left from a previous press (each press
## binds a fresh profile id, so stale connections would import/export the wrong profile).
func _reconnect(sig: Signal, callable: Callable) -> void:
	for c: Dictionary in sig.get_connections():
		sig.disconnect(c["callable"])
	sig.connect(callable)

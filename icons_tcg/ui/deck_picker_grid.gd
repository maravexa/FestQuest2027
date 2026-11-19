## Deck catalogue with a scrollable art grid, compact search, and optional full faction filters.
extends VBoxContainer

signal entry_picked(entry: Dictionary)
signal entry_edit_requested(entry: Dictionary)
var core_filter_enabled := false
var edit_enabled := false
var show_core := false
var _core_toggle: CheckBox
signal tiles_rebuilt
const DeckPicture = preload("res://icons_tcg/ui/deck_profile_picture.gd")
const COLUMN_COUNT: int = 4
const TILE_MIN_SIZE := Vector2(90, 90)
var current_key: String = ""
var catalog_label: String = ""
var show_catalog_heading := true
var show_group_headings := true
var preserve_entry_order := false
var empty_caption := "No decks match these filters."
var catalog_filters_visible := true
var search_context_menu_enabled := true
var _entries: Array = []
var _search: LineEdit
var _scroll: ScrollContainer
var _filters: VBoxContainer
var _filter_toolbar: GridContainer
var _filter_toggle: Button
var _filters_expanded: bool = false
var footer: BoxContainer
var _filter_scroll: ScrollContainer
var _faction_grids: Array[GridContainer] = []
var _size_buttons: Array[Button] = []
var _deck_size: int = -1
const FILTER_FONT_SIZE: int = 18
var _season: int = -1
var _guild: int = -1
var _buttons: Array[Button] = []
# Bound visible/overscan tiles only. Complete selection data remains in _virtual_entries.
var _deck_tiles: Array[Button] = []
var _tile_pool:Array[Button]=[]
var _heading_pool:Array[Label]=[]
var _virtual_entries:Array=[]
var _rows:Array[Dictionary]=[]
var _entry_rects:Dictionary={}
var _surface:Control
var _columns:=4
var _side:=90.0
var _last_scroll:=-1
var _filter_dirty:=true
var _rebuild_queued:=false

func _ready() -> void:
	add_theme_constant_override("separation", 8)
	_filter_toggle = Button.new()
	MenuStyle.style_menu_button(_filter_toggle, FILTER_FONT_SIZE, 0, 36)
	_filter_toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_filter_toggle.clip_text = true
	_filter_toggle.pressed.connect(func() -> void: set_filters_expanded(not _filters_expanded))
	add_child(_filter_toggle)
	_filter_scroll = ScrollContainer.new()
	_filter_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_filter_scroll.visible = false
	add_child(_filter_scroll)
	_filters = VBoxContainer.new()
	_filters.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_filters.add_theme_constant_override("separation", 8)
	_filter_scroll.add_child(_filters)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	footer = BoxContainer.new()
	footer.resized.connect(func() -> void: footer.vertical = minf(size.x, get_viewport_rect().size.x) < 480)
	footer.add_theme_constant_override("separation", 8)
	add_child(footer)
	move_child(footer, 0)
	_search = LineEdit.new()
	_search.context_menu_enabled = search_context_menu_enabled
	_search.placeholder_text = "Search decks…"
	preload("res://shared/ui/design/compatibility.gd").field(_search)
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.text_changed.connect(func(_text: String) -> void: _rebuild_grid())
	_search.text_submitted.connect(func(_text: String) -> void:
		if not bool(get_meta("loading", false)) and not _virtual_entries.is_empty():
			entry_picked.emit(_virtual_entries[0]))
	footer.add_child(_search)
	_core_toggle=CheckBox.new();_core_toggle.text="Core decks";_core_toggle.button_pressed=show_core
	preload("res://shared/ui/editor_field_row.gd").style_checkbox(_core_toggle)
	_core_toggle.visible=core_filter_enabled;footer.add_child(_core_toggle)
	_core_toggle.toggled.connect(func(value):show_core=value;_rebuild_grid())
	DevTools.button_visible_changed.connect(func(_v):_rebuild_grid())
	DevTools.deck_editor_enabled_changed.connect(func(_v):_rebuild_grid())
	DevTools.card_editor_enabled_changed.connect(func(_v):_rebuild_grid())

	preload("res://shared/ui/design/compatibility.gd").action(_filter_toggle)
	_filter_toggle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_filter_toggle.visible = catalog_filters_visible
	resized.connect(_layout_filters)
	_scroll.resized.connect(_layout_catalog)
	refresh_filters()
	_rebuild_grid()

func set_entries(entries: Array, metadata_ready: bool = false) -> void:
	_entries.clear()
	for source: Dictionary in entries:
		var entry: Dictionary = source.duplicate()
		var deck: DeckDefinition = entry.get("deck")
		if deck == null:
			continue
		entry["xl"] = bool(entry.get("xl", deck.card_ids.size() > 40))
		if not entry.has("key"):entry["key"]=deck.deck_name
		# Dictionary.get evaluates its default before the call, which would run the core CardDatabase
		# fallback even for detached catalogues that supplied an explicit group.
		entry["guild"] = int(entry.group_key) if entry.has("group_key") else guild_of(deck)
		entry["seasons"] = source["seasons"].duplicate() if metadata_ready and source.has("seasons") else deck.get_season_set(CardDatabase)
		_entries.append(entry)
	if is_node_ready():
		refresh_filters()
		_rebuild_grid()

func configure_catalog(title: String, show_heading: bool = true, filters_visible: bool = true) -> void:
	catalog_label = title
	show_catalog_heading = show_heading
	catalog_filters_visible = filters_visible
	if _filter_toggle != null:
		_filter_toggle.visible = filters_visible
		if not filters_visible:
			set_filters_expanded(false)

func focus_search() -> void:
	if _search != null:
		_search.grab_focus.call_deferred()

func set_search_context_menu_enabled(enabled: bool) -> void:
	search_context_menu_enabled = enabled
	if _search != null:
		_search.context_menu_enabled = enabled

func get_visible_entry_buttons() -> Array[Button]:
	return _deck_tiles.duplicate()

func refresh_catalog() -> void:
	_rebuild_grid()

func refresh_filters() -> void:
	_filter_dirty=true
	if not _filters_expanded:
		_update_filter_highlights()
		return
	_filter_dirty=false
	for child: Node in _filters.get_children():
		_filters.remove_child(child)
		child.queue_free()
	_buttons.clear()
	_size_buttons.clear()
	_faction_grids.clear()
	var toolbar := GridContainer.new()
	_filter_toolbar = toolbar
	toolbar.columns = 4
	toolbar.add_theme_constant_override("h_separation", 8)
	toolbar.add_theme_constant_override("v_separation", 8)
	_filters.add_child(toolbar)
	var all := Button.new()
	all.text = "ALL FACTIONS"
	MenuStyle.style_menu_button(all, FILTER_FONT_SIZE, 0, 40)
	all.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	all.pressed.connect(func() -> void: _set_filter(-1, -1))
	toolbar.add_child(all)
	for mode: int in ([-1, 0, 1] if catalog_label.is_empty() else []):
		var button := Button.new()
		button.text = "ALL DECKS" if mode < 0 else ("STANDARD" if mode == 0 else "XL")
		MenuStyle.style_menu_button(button, FILTER_FONT_SIZE, 0, 40)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.set_meta("mode", mode)
		button.pressed.connect(_set_size_filter.bind(mode))
		toolbar.add_child(button)
		_size_buttons.append(button)
	for season: int in [Constants.Season.S25, Constants.Season.S26, Constants.Season.S27]:
		if not _entries.any(func(entry: Dictionary) -> bool: return season in entry["seasons"]):
			continue
		var section := HBoxContainer.new()
		section.add_theme_constant_override("separation", 16)
		_filters.add_child(section)
		var title := Button.new()
		title.text = str(Constants.Season.keys()[season])
		MenuStyle.style_menu_button(title, FILTER_FONT_SIZE, 80, 40)
		title.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		title.set_meta("season", season)
		title.set_meta("guild", -1)
		title.pressed.connect(func() -> void: _set_filter(season, -1))
		section.add_child(title)
		_buttons.append(title)
		var factions := GridContainer.new()
		factions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		factions.add_theme_constant_override("h_separation", 8)
		factions.add_theme_constant_override("v_separation", 8)
		section.add_child(factions)
		_faction_grids.append(factions)
		for guild: int in Constants.GUILD_LOAD_ORDER:
			if Constants.GUILD_SEASON_MAP.get(guild, -1) != season:
				continue
			var button: Button = preload("res://icons_tcg/ui/faction_filter_button.gd").create(guild)
			button.add_theme_font_size_override("font_size", FILTER_FONT_SIZE)
			button.custom_minimum_size.y = UITouch.button_height(40)
			button.set_meta("season", season)
			button.set_meta("guild", guild)
			button.pressed.connect(func() -> void: _set_filter(season, guild))
			factions.add_child(button)
			_buttons.append(button)
	_update_filter_highlights()
	_layout_filters.call_deferred()

func set_filters_expanded(expanded: bool) -> void:
	_filters_expanded = expanded
	_filter_scroll.visible = expanded
	if expanded and _filter_dirty:refresh_filters()
	_update_filter_highlights()
	_layout_filters.call_deferred()


func _layout_filters() -> void:
	if _filter_scroll == null or _filter_toolbar==null:
		return
	_filter_toolbar.columns = 4 if size.x >= 680 else 2
	var cell_width: float = 140
	for button: Button in _buttons:
		if int(button.get_meta("guild")) >= 0:
			cell_width = maxf(cell_width, button.get_theme_font("font").get_string_size(
				button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, FILTER_FONT_SIZE).x + 24)
	var usable: float = maxf(1, size.x - 132)
	var columns: int = maxi(1, floori((usable + 8) / (cell_width + 8)))
	for grid: GridContainer in _faction_grids:
		for child: Node in grid.get_children():
			if not child is Button:
				grid.remove_child(child)
				child.queue_free()
		grid.columns = columns
		for button: Button in grid.get_children():
			button.custom_minimum_size.x = cell_width
		while grid.get_child_count() < columns:
			var spacer := Control.new()
			spacer.custom_minimum_size.x = cell_width
			spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(spacer)
	_filter_scroll.custom_minimum_size.y = minf(
		maxf(100, size.y * 0.35), _filters.get_combined_minimum_size().y)

func _set_size_filter(mode: int) -> void:
	_deck_size = mode
	_update_filter_highlights()
	_rebuild_grid()

func _update_filter_highlights() -> void:
	for button: Button in _buttons:
		var active: bool = int(button.get_meta("season")) == _season and int(button.get_meta("guild")) == _guild
		# Keep text at full contrast; indicate the selected filter with its border.
		var style: StyleBoxFlat = button.get_theme_stylebox("normal").duplicate() as StyleBoxFlat
		if style != null:
			style.set_border_width_all(3 if active else 1)
			style.border_color = Color.WHITE if active else button.get_meta("alt_color", MenuStyle.POPUP_BORDER_GOLD)
			button.add_theme_stylebox_override("normal", style)
	for button: Button in _size_buttons:
		button.add_theme_color_override("font_color", MenuStyle.ACTIVE_TAB_GOLD if int(button.get_meta("mode")) == _deck_size else Color.WHITE)
	var active: PackedStringArray = []
	if _season >= 0:
		active.append(str(Constants.Season.keys()[_season]))
	if _guild >= 0:
		active.append(str(Constants.GUILD_DISPLAY_NAMES.get(_guild, "Unknown faction")))
	if _deck_size >= 0:
		active.append("Standard" if _deck_size == 0 else "XL")
	_filter_toggle.text = "Hide filters" if _filters_expanded else "Show filters"
	if not active.is_empty():
		_filter_toggle.text += " · " + " · ".join(active)
	_filter_toggle.tooltip_text = _filter_toggle.text

func _set_filter(season: int, guild: int) -> void:
	_season = season
	_guild = guild
	_update_filter_highlights()
	_rebuild_grid()

func filtered_entries() -> Array:
	var query: String = _search.text.strip_edges().to_lower() if _search != null else ""
	return _entries.filter(func(entry: Dictionary) -> bool:
		var deck: DeckDefinition = entry["deck"]
		if core_filter_enabled and not show_core and bool(entry.get("is_core",deck.resource_path.begins_with("res://"))):return false
		var text: String = str(entry.get("label", deck.deck_name)) + " " + str(entry.get("group_label", Constants.GUILD_DISPLAY_NAMES.get(entry["guild"], "")))
		return (_deck_size < 0 or int(entry["xl"]) == _deck_size) and (query.is_empty() or text.to_lower().contains(query)) and (_guild < 0 or entry["guild"] == _guild) and (_season < 0 or _season in entry["seasons"]))

func set_selection(key: String) -> void:
	current_key = key
	for tile: Button in _deck_tiles:
		var entry: Dictionary = tile.get_meta("entry")
		var selected: bool = str(entry["key"]) == key
		var label: Label = tile.get_child(1).get_child(0)
		label.text = ("✓ " if selected else "") + str(entry.get("label", entry["deck"].deck_name))
		label.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD if selected else UITextStandard.COLOR_PRIMARY)

const Artwork = preload("res://shared/ui/artwork_service.gd")
var _art_records:Array[Dictionary]=[]
var _art_tick:=0.0
var _build_generation:=0

## Hosts may choose a different semantic portrait without bypassing visibility/cancellation.
func set_picture_reference(picture:TextureRect, reference:Dictionary)->void:
	for record in _art_records:
		if record.picture==picture:
			Artwork.shared().cancel(int(record.token))
			record.token=0;record.active=false;record.reference=reference;picture.texture=null
			return

func _clear_art()->void:
	for record in _art_records:Artwork.shared().cancel(int(record.token))
	_art_records.clear()

func _exit_tree()->void:
	_build_generation+=1
	_clear_art()

func _process(delta:float)->void:
	if _scroll!=null and _scroll.scroll_vertical!=_last_scroll:
		_last_scroll=_scroll.scroll_vertical;_update_virtual_window()
	_art_tick+=delta
	if _art_tick<0.075 or bool(get_meta("loading",false)):return
	_art_tick=0.0
	if _scroll==null:return
	var window:Rect2=_scroll.get_global_rect()
	for record in _art_records:
		var picture:TextureRect=record.picture
		if not is_instance_valid(picture):continue
		var visible:bool=is_visible_in_tree() and window.intersects(picture.get_global_rect())
		if not visible:
			if record.active:
				Artwork.shared().cancel(int(record.token));record.token=0;record.active=false;picture.texture=null
			continue
		if record.active:continue
		var weak_picture:WeakRef=weakref(picture)
		var generation:int=_build_generation
		var token:int=Artwork.shared().subscribe(record.reference,picture,func(texture:Texture2D)->void:
			var current:TextureRect=weak_picture.get_ref()
			if current!=null and current.is_inside_tree() and generation==_build_generation:current.texture=texture,10)
		record.token=token;record.active=token>=0


func _rebuild_grid() -> void:
	if not is_inside_tree() or _rebuild_queued:return
	_rebuild_queued=true;set_meta("loading",true)
	_rebuild_now.call_deferred()

func _rebuild_now()->void:
	_rebuild_queued=false
	if _scroll==null or not is_inside_tree():return
	_build_generation+=1
	set_meta("loading",true)
	_virtual_entries=filtered_entries()
	if not preserve_entry_order:
		_virtual_entries.sort_custom(func(a:Dictionary,b:Dictionary)->bool:
			if a.xl!=b.xl:return not a.xl
			if a.guild!=b.guild:return Constants.GUILD_LOAD_ORDER.find(a.guild)<Constants.GUILD_LOAD_ORDER.find(b.guild)
			return str(a.get("label",a.deck.deck_name)).naturalnocasecmp_to(str(b.get("label",b.deck.deck_name)))<0)
	if _surface==null:
		_surface=Control.new();_surface.size_flags_horizontal=Control.SIZE_EXPAND_FILL;_scroll.add_child(_surface)
	_scroll.scroll_vertical=0
	_layout_catalog()
	set_meta("loading",false)

func _layout_catalog()->void:
	if _surface==null or _scroll==null:return
	var width:float=maxf(180,_scroll.size.x-16)
	_columns=clampi(int((width+10)/150),2,COLUMN_COUNT)
	var visible_side:float=maxf(TILE_MIN_SIZE.y,_scroll.size.y-60)
	_columns=clampi(maxi(_columns,ceili(width/(visible_side+10))),2,COLUMN_COUNT)
	_side=maxf(90,(width-10*(_columns-1))/_columns)
	_rows.clear();_entry_rects.clear()
	var y:=0.0;var last_guild:=-999;var last_size:=-1;var column:=0
	for entry:Dictionary in _virtual_entries:
		var group_changed:bool=int(entry.xl)!=last_size or int(entry.guild)!=last_guild
		if group_changed:
			if column>0:y+=_side+10;column=0
			if int(entry.xl)!=last_size and show_catalog_heading:
				_rows.append({"y":y,"height":36.0,"text":catalog_label if not catalog_label.is_empty() else ("XL DECKS" if entry.xl else "STANDARD DECKS"),"color":MenuStyle.POPUP_BORDER_GOLD});y+=40
			if show_group_headings:
				_rows.append({"y":y,"height":30.0,"text":str(entry.get("group_label",Constants.GUILD_DISPLAY_NAMES.get(entry.guild,"Other"))),"color":ColorUtil.readable_on_dark(entry.get("accent",Constants.GUILD_ALT_COLORS.get(entry.guild,Color.WHITE)))});y+=34
			last_size=int(entry.xl);last_guild=int(entry.guild)
		if column==0:_rows.append({"y":y,"height":_side,"entries":[]})
		_rows.back().entries.append(entry)
		_entry_rects[str(entry.key)]=Rect2(column*(_side+10),y,_side,_side)
		column+=1
		if column==_columns:y+=_side+10;column=0
	if column>0:y+=_side+10
	if _virtual_entries.is_empty():
		_rows.append({"y":0.0,"height":40.0,"text":empty_caption,"color":Color.WHITE});y=40
	_surface.custom_minimum_size=Vector2(0,y)
	_update_virtual_window()

func _update_virtual_window()->void:
	if _surface==null or not is_inside_tree():return
	var top:float=maxf(0,_scroll.scroll_vertical-_side-10)
	var bottom:float=_scroll.scroll_vertical+_scroll.size.y+_side+10
	var visible_entries:Array=[];var headings:Array=[]
	for row:Dictionary in _rows:
		if float(row.y)+float(row.height)<top:continue
		if float(row.y)>bottom:break
		if row.has("entries"):visible_entries.append_array(row.entries)
		else:headings.append(row)
	_deck_tiles.clear()
	for i:int in visible_entries.size():
		var entry:Dictionary=visible_entries[i]
		var tile:Button
		if i>=_tile_pool.size():
			tile=_make_deck_tile(entry);_surface.add_child(tile);_tile_pool.append(tile)
			tile.gui_input.connect(_tile_key.bind(tile))
		else:tile=_tile_pool[i]
		if str(tile.get_meta("entry",{}).get("key",""))!=str(entry.key) or int(tile.get_meta("binding_generation",-1))!=_build_generation:
			_bind_virtual_tile(tile,entry)
		var rect:Rect2=_entry_rects[str(entry.key)]
		tile.custom_minimum_size.y=90;tile.position=rect.position;tile.size=rect.size;tile.show();_deck_tiles.append(tile)
	for i:int in range(visible_entries.size(),_tile_pool.size()):
		_tile_pool[i].hide()
	# Shrink the pool after a narrower window/filter, retaining only the bounded overscan set.
	while _tile_pool.size()>visible_entries.size():
		var tile:Button=_tile_pool.pop_back()
		for record in _art_records.duplicate():
			if record.picture==tile.get_child(0):Artwork.shared().cancel(int(record.token));_art_records.erase(record)
		tile.queue_free()
	for i:int in headings.size():
		if i>=_heading_pool.size():
			var label:=Label.new();label.add_theme_font_size_override("font_size",20);label.mouse_filter=Control.MOUSE_FILTER_IGNORE;_surface.add_child(label);_heading_pool.append(label)
		var label:Label=_heading_pool[i];var row:Dictionary=headings[i]
		label.text=row.text;label.add_theme_color_override("font_color",row.color);label.position=Vector2(0,row.y);label.size=Vector2(_scroll.size.x-16,row.height);label.show()
	while _heading_pool.size()>headings.size():_heading_pool.pop_back().queue_free()
	tiles_rebuilt.emit()

func _bind_virtual_tile(tile:Button,entry:Dictionary)->void:
	if tile.has_focus():tile.release_focus()
	tile.set_meta("entry",entry);tile.set_meta("binding_generation",_build_generation)
	tile.tooltip_text=str(entry.get("label",entry.deck.deck_name))
	var guild:int=entry.guild;var alt:Color=entry.get("accent",Constants.GUILD_ALT_COLORS.get(guild,Color.WHITE))
	var dark:Color=Constants.GUILD_COLORS.get(guild,Color(0.1,0.1,0.1));var selected:bool=str(entry.key)==current_key
	tile.add_theme_stylebox_override("normal",_tile_style(dark,alt,5 if selected else 2))
	var fill:Color=Constants.GUILD_FILL_COLORS.get(guild,Color.GRAY)
	tile.add_theme_stylebox_override("hover",_tile_style(fill.darkened(0.5),Color.WHITE,4))
	tile.add_theme_stylebox_override("pressed",_tile_style(fill.darkened(0.7),alt,3))
	tile.add_theme_stylebox_override("focus",_tile_style(fill.darkened(0.55),Color.WHITE,6))
	var label:Label=tile.get_child(1).get_child(0)
	label.text=("✓ " if selected else "")+str(entry.get("label",entry.deck.deck_name))
	label.add_theme_color_override("font_color",MenuStyle.POPUP_BORDER_GOLD if selected else UITextStandard.COLOR_PRIMARY)
	var reference:Dictionary={}
	if entry.deck.has_meta(DeckPicture.TEXTURE_META):reference={"texture":entry.deck.get_meta(DeckPicture.TEXTURE_META)}
	else:
		var id:StringName=DeckPicture.card_id(entry.deck,bool(entry.xl))
		if id!=&"":reference=CardDatabase.get_card_artwork_reference(id)
	set_picture_reference(tile.get_child(0),reference)
	if tile.get_child_count()>2:tile.get_child(2).visible=edit_enabled and DevTools.is_dev_tools_enabled()

func _tile_key(event:InputEvent,tile:Button)->void:
	if not (event is InputEventKey or event is InputEventJoypadButton) or not event.is_pressed():return
	var step:=0
	if event.is_action_pressed("ui_left"):step=-1
	elif event.is_action_pressed("ui_right"):step=1
	elif event.is_action_pressed("ui_up"):step=-_columns
	elif event.is_action_pressed("ui_down"):step=_columns
	if step==0:return
	tile.accept_event()
	var key:String=str(tile.get_meta("entry").key);var index:=-1
	for i:int in _virtual_entries.size():
		if str(_virtual_entries[i].key)==key:index=i;break
	if index<0:return
	index=clampi(index+step,0,_virtual_entries.size()-1);key=str(_virtual_entries[index].key)
	var rect:Rect2=_entry_rects[key]
	if rect.position.y<_scroll.scroll_vertical:_scroll.scroll_vertical=int(rect.position.y)
	elif rect.end.y>_scroll.scroll_vertical+_scroll.size.y:_scroll.scroll_vertical=int(rect.end.y-_scroll.size.y)
	_update_virtual_window()
	for candidate in _deck_tiles:
		if str(candidate.get_meta("entry").key)==key:candidate.grab_focus();break

static func guild_of(deck: DeckDefinition) -> int:
	var counts: Dictionary = {}
	for id: StringName in deck.card_ids:
		var card: CardDefinition = CardDatabase.get_card(id)
		if card != null:
			counts[card.faction] = int(counts.get(card.faction, 0)) + 1
	var best: int = Constants.GuildFaction.IMPERIAL_LEGION
	for guild: int in counts:
		if int(counts[guild]) > int(counts.get(best, 0)):
			best = guild
	return best

func _make_deck_tile(entry: Dictionary) -> Button:
	var deck: DeckDefinition = entry["deck"]
	var guild: int = int(entry["guild"]) if entry.has("guild") else DeckPicture.guild(deck)
	var fill: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
	var alt: Color = Constants.GUILD_ALT_COLORS.get(guild, Color.WHITE)
	var dark: Color = Constants.GUILD_COLORS.get(guild, Color(0.1, 0.1, 0.1))
	alt = entry.get("accent", alt)
	var selected: bool = str(entry.get("key", deck.deck_name)) == current_key

	var tile := Button.new()
	tile.set_meta("entry", entry)
	tile.tooltip_text = str(entry.get("label", deck.deck_name))
	if not deck.resource_path.is_empty():
		tile.tooltip_text += "\n" + deck.resource_path.trim_prefix("res://shared/data/decks/")
	tile.text = ""
	tile.clip_contents = true
	tile.custom_minimum_size = TILE_MIN_SIZE
	tile.resized.connect(func() -> void:
		var side: float = maxf(TILE_MIN_SIZE.y, tile.size.x)
		if not is_equal_approx(tile.custom_minimum_size.y, side):
			tile.custom_minimum_size.y = side)
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tile.add_theme_stylebox_override("normal", _tile_style(dark, alt, 5 if selected else 2))
	tile.add_theme_stylebox_override("hover", _tile_style(fill.darkened(0.5), Color.WHITE, 4))
	tile.add_theme_stylebox_override("pressed", _tile_style(fill.darkened(0.7), alt, 3))
	tile.add_theme_stylebox_override("focus", _tile_style(fill.darkened(0.55), Color.WHITE, 6))

	var picture := TextureRect.new()
	picture.set_anchors_preset(Control.PRESET_FULL_RECT)
	picture.offset_left = 4
	picture.offset_top = 4
	picture.offset_right = -4
	picture.offset_bottom = -4
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Metadata is cheap; only visible portraits subscribe to the shared bounded loader.
	# This avoids re-decoding the complete core catalogue on every filter toggle.
	var reference:Dictionary={}
	if deck.has_meta(DeckPicture.TEXTURE_META):
		reference={"texture":deck.get_meta(DeckPicture.TEXTURE_META)}
	else:
		var id:StringName=DeckPicture.card_id(deck,bool(entry.get("xl",deck.card_ids.size()>40)))
		if id!=&"":reference=CardDatabase.get_card_artwork_reference(id)
	_art_records.append({"picture":picture,"reference":reference,"token":0,"active":false})
	tile.add_child(picture)

	var band := Panel.new()
	band.clip_contents = true
	band.anchor_left = 0.0
	band.anchor_right = 1.0
	band.anchor_top = 0.8
	band.anchor_bottom = 1.0
	band.offset_left = 4
	band.offset_right = -4
	band.offset_top = 0
	band.offset_bottom = -4
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var band_style := StyleBoxFlat.new()
	band_style.bg_color = Color(0, 0, 0, 0.72)
	band.add_theme_stylebox_override("panel", band_style)
	tile.add_child(band)

	var label := Label.new()
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	label.text = ("✓ " if selected else "") + str(entry.get("label", deck.deck_name))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD if selected else UITextStandard.COLOR_PRIMARY)
	UITextStandard.attach(label, UITextStandard.Role.HEADER, {"context": &"tcg_menu", "keep_color": true, "outlined": true})
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_child(label)
	tile.resized.connect(_fit_caption_band.bind(tile, band, label))
	label.minimum_size_changed.connect(func() -> void: _fit_caption_band.call_deferred(tile, band, label))

	if true:
		var gear:=Button.new();gear.icon=preload("res://shared/ui/deck_edit_icon.gd").texture();gear.tooltip_text="Edit "+str(entry.get("label",deck.deck_name))
		gear.set_anchors_preset(Control.PRESET_TOP_RIGHT);gear.offset_left=-56;gear.offset_bottom=56
		gear.custom_minimum_size=Vector2(56,56);gear.visible=edit_enabled and DevTools.is_dev_tools_enabled();tile.add_child(gear)
		gear.pressed.connect(func():
				if not bool(get_meta("loading",false)):entry_edit_requested.emit(tile.get_meta("entry")))
	tile.pressed.connect(func() -> void:
		if not bool(get_meta("loading",false)):entry_picked.emit(tile.get_meta("entry")))
	return tile


## Small tiles still need one complete caption line; larger art keeps the bottom-fifth band.
func _fit_caption_band(tile: Button, band: Panel, label: Label) -> void:
	if not is_instance_valid(tile) or not is_instance_valid(label):
		return
	var caption_height: float = label.get_combined_minimum_size().y + 8.0
	band.offset_top = minf(0.0, tile.size.y * 0.2 - caption_height - 4.0)


func _tile_style(fill: Color, border: Color, width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(6)
	return style

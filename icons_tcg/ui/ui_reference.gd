extends Control
const Kit = preload("res://shared/ui/design/kit.gd")
const Tile = preload("res://shared/ui/design/faction_tile.gd")
const Metrics = preload("res://shared/ui/design/metrics.gd")
const FactionTheme = preload("res://icons_tcg/scripts/faction_theme.gd")
const OldTile = preload("res://icons_tcg/ui/faction_filter_button.gd")
var metrics = Metrics.new()
var canvas: Control
var grid: GridContainer
var summary: Label
var search: LineEdit
var tiles: Array[Button] = []
var saved_size: Vector2i
var saved_mode: int
var saved_aspect: int
var selected := -1
var expanded_labels := false
var selected_only := false
var preview: CardDetailCreaturePanel
var preview_open := false
var scope_tabs: Array[Button] = []
func _ready() -> void:
 saved_size = get_window().content_scale_size; saved_mode = get_window().content_scale_mode; saved_aspect = get_window().content_scale_aspect
 get_window().content_scale_size = Vector2i.ZERO
 get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
 get_window().size_changed.connect(_layout)
 _build()
func _exit_tree() -> void:
 get_window().content_scale_size = saved_size; get_window().content_scale_mode = saved_mode; get_window().content_scale_aspect = saved_aspect
func _build() -> void:
 var query := search.text if is_instance_valid(search) else ""
 scope_tabs.clear()
 if is_instance_valid(canvas):
  remove_child(canvas); canvas.queue_free()
 tiles.clear()
 canvas = Control.new(); add_child(canvas)
 var bg := ColorRect.new(); bg.color = Kit.T.BACKGROUND; bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); bg.mouse_filter = Control.MOUSE_FILTER_IGNORE; canvas.add_child(bg)
 var margin := MarginContainer.new(); margin.name = "SafeContent"; canvas.add_child(margin)
 var page := VBoxContainer.new(); page.add_theme_constant_override("separation",16); margin.add_child(page)
 var header := HBoxContainer.new(); header.add_theme_constant_override("separation",16); page.add_child(header)
 var title := Kit.label("Choose a faction","heading",metrics.text_scale); header.add_child(title)
 header.add_child(Kit.icon_button("×","Close reference",_close))
 var scroll := ScrollContainer.new(); scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL; scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED; page.add_child(scroll)
 var body := VBoxContainer.new(); body.size_flags_horizontal = Control.SIZE_EXPAND_FILL; body.add_theme_constant_override("separation",16); scroll.add_child(body)
 search = LineEdit.new(); search.placeholder_text = "Search factions"; search.text = query; search.text_changed.connect(func(_v): _filter()); body.add_child(Kit.field("Faction name",search,metrics.text_scale))
 var controls := HFlowContainer.new(); controls.add_theme_constant_override("h_separation",8); controls.add_theme_constant_override("v_separation",8); body.add_child(controls)
 scope_tabs.append(Kit.tab("All factions",func(): selected_only = false; _filter(),not selected_only,metrics.text_scale)); controls.add_child(scope_tabs[0])
 scope_tabs.append(Kit.tab("Selected",func(): selected_only = true; _filter(),selected_only,metrics.text_scale)); controls.add_child(scope_tabs[1])
 controls.add_child(Kit.button("Clear search",func(): search.clear(); _filter(),metrics.text_scale))
 var sizing := OptionButton.new()
 for value in ["100% text","150% text","200% text"]: sizing.add_item(value)
 sizing.selected = [1.0,1.5,2.0].find(metrics.text_scale)
 sizing.item_selected.connect(func(index): metrics.text_scale = [1.0,1.5,2.0][index]; _build())
 controls.add_child(Kit.field("Text size",sizing,metrics.text_scale))
 summary = Kit.label("Select a faction to inspect its card count.","body",metrics.text_scale); body.add_child(summary)
 var preview_toggle := Kit.button("Card preview",func(): preview_open = not preview_open; preview.visible = preview_open,metrics.text_scale)
 body.add_child(preview_toggle)
 preview = CardDetailCreaturePanel.new(); preview.custom_minimum_size = Vector2(0,420); preview.asynchronous_artwork = true
 body.add_child(preview); preview.visible = preview_open
 grid = GridContainer.new(); grid.add_theme_constant_override("h_separation",16); grid.add_theme_constant_override("v_separation",16); body.add_child(grid)
 var group := ButtonGroup.new()
 for id in Constants.GUILD_LOAD_ORDER:
  var tile := Tile.new(); tile.text_scale = metrics.text_scale; tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL; tile.button_group = group
  var value: String = OldTile.split_name(str(Constants.GUILD_DISPLAY_NAMES.get(id,"Unknown")))
  if expanded_labels: value += " extended faction"
  tile.configure(id,value,FactionTheme.texture(id),Constants.GUILD_FILL_COLORS.get(id,Color.GRAY))
  tile.pressed.connect(func(): _select(id)); grid.add_child(tile); tiles.append(tile)
 _filter(); _select(selected)
func _select(id: int) -> void:
 selected = id
 if id < 0: return
 var count := 0
 for card in CardDatabase.get_all_cards():
  if card.faction == id:
   count += 1
   if count == 1:
    preview.apply_guild_style(id)
    preview.update_card(TCGCardInstance.create_from_definition(card,true),false,null,true)
 summary.text = "%s · %d cards" % [Constants.GUILD_DISPLAY_NAMES.get(id,"Unknown"),count]
 for tile in tiles: tile.set_pressed_no_signal(tile.faction_id == id)
func _filter() -> void:
 scope_tabs[0].set_pressed_no_signal(not selected_only); scope_tabs[1].set_pressed_no_signal(selected_only)
 for tile in tiles: tile.visible = (not selected_only or tile.faction_id == selected) and (search.text.is_empty() or search.text.to_lower() in tile.title.to_lower().replace("\n"," "))
 _layout()
func _layout() -> void:
 if not is_instance_valid(canvas): return
 var ppu: float = metrics.pixels_per_unit(); canvas.scale = Vector2.ONE*ppu; canvas.size = Vector2(get_window().size)/ppu
 var content: Control = canvas.get_node("SafeContent")
 var pad := 16.0 if canvas.size.x < 840 else 24.0
 var usable := canvas.size - Vector2(metrics.insets_px.x+metrics.insets_px.z,metrics.insets_px.y+metrics.insets_px.w)/ppu
 var width := minf(1440,usable.x-2*pad)
 content.position = Vector2(metrics.insets_px.x/ppu+(usable.x-width)/2, pad+metrics.insets_px.y/ppu); content.size = Vector2(width,usable.y-2*pad)
 grid.columns = maxi(1,mini(3,floori((width+16)/(360*metrics.text_scale+16))))
 call_deferred("_fit")
func _fit() -> void:
 if tiles.is_empty(): return
 var common := roundi(32*metrics.text_scale)
 for tile in tiles:
  if tile.visible: common = mini(common,tile.preferred_font())
 for tile in tiles:
  tile.common_font = common; tile.arrange()
func _unhandled_key_input(event: InputEvent) -> void:
 if event.is_action_pressed("ui_cancel"):
  if not search.text.is_empty(): search.clear(); _filter(); search.grab_focus()

  else: _close()
func _close() -> void:
 if get_tree().current_scene == self: AudioMgr.request_quit(0)
 else: queue_free()

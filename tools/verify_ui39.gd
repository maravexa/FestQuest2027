extends Node
var failures:=0
var checks:=0
func check(ok: bool,label: String) -> void:
 checks+=1
 if not ok:failures+=1;push_error(label)
func settle(n:=14) -> void:
 for i in n:await get_tree().process_frame
func section(accordion: Node,title: String) -> void:
 for r in accordion.sections:
  if r.title==title and not r.open:r.header.pressed.emit()
 await settle()
func headers(a: Node) -> void:
 for r in a.sections:
  check(r.caption.text==r.caption.text.to_upper(),"uppercase "+r.title)
  check(r.detail.horizontal_alignment==HORIZONTAL_ALIGNMENT_RIGHT,"right summary "+r.title)
  check(r.caption.get_theme_font_size("font_size")>=20,"readable header "+r.title)
  if r.header.size.x>=600 and not a._landscape_rail:check(r.caption.get_theme_font_size("font_size")==32,"large header grows")
  check(r.labels.offset_right==-r.labels.offset_left,"symmetric header padding")
func _ready() -> void:
 if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("UI39"):AudioMgr.request_quit(2);return
 TCGRulesetHost.launch_identity=&"core_tcg"
 ProfileMgr.create_profile("UI39 test", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
 run.call_deferred()
func run() -> void:
 var view=load("res://icons_tcg/scenes/deck_builder.tscn").instantiate();add_child(view);await settle(40)
 for extent in [Vector2i(3824,1880),Vector2i(1920,1080),Vector2i(915,412),Vector2i(3824,1880)]:
  get_window().size=extent;get_window().content_scale_size=Vector2i(1920,1080)
  for tab in [0,1,2]:
   view._set_active_tab(tab);await settle()
   var b=view._inventory_browser;var a=b._filter_accordion
   await section(a,"Guilds");headers(a)
   if extent==Vector2i(3824,1880):check(b._guild_row_s25.columns==3,"Xena three columns tab"+str(tab))
   for tile in b._guild_row_s25.get_children():
    check(tile.title_label.get_theme_font_size("font_size")>=20,"faction readable floor")
    for line in tile.title_label.text.split("\n"):
     check(tile.title_label.get_theme_font("font").get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,tile.title_label.get_theme_font_size("font_size")).x<=tile.title_label.size.x+1,"complete faction name")
   b._guild_row_s25.get_child(2).pressed.emit();await settle()
   var selected=b._filter_guild
   a.toggle(4);await settle();a.queue_fit();await settle()
   check(not a.sections[4].open and b._filter_guild==selected,"manual collapse retains guild")
   await section(a,"Sort")
   var sort_button=b._sort_row.get_child(0)
   var sort_width:float=sort_button.size.x
   var sort_columns:int=b._sort_row.columns
   await section(a,"Display")
   check(b._toggle_row.columns==sort_columns,"display shares sort columns")
   check(absf(b._group_toggle.size.x-sort_width)<=2,"display shares sort cell width")
   check(b._group_toggle.size.y==sort_button.size.y,"display shares sort height")
   var x=b._group_toggle.get_theme_stylebox("normal");var y=sort_button.get_theme_stylebox("normal")
   check(x.content_margin_left==y.content_margin_left and x.corner_radius_top_left==y.corner_radius_top_left,"shared style geometry")
   check(b._group_toggle.get_theme_font_size("font_size")==sort_button.get_theme_font_size("font_size"),"shared choice font")
   var prior:bool=b._grouped;b._group_toggle.pressed.emit();await settle();check(b._grouped!=prior,"display callback remains")
 get_window().size=Vector2i(3824,1880);get_window().content_scale_factor=1.3;await settle()
 for tab in [0,1,2]:
  view._set_active_tab(tab);await settle();await section(view._inventory_browser._filter_accordion,"Guilds")
  check(view._inventory_browser._guild_row_s25.columns==3,"Xena130percent three readable columns tab"+str(tab))
 get_window().content_scale_factor=1.0
 view.queue_free();await settle()
 # Elements owns its own filter model but uses the same headers in both shop/deck modes.
 var cat=preload("res://mods/iconic_elements/scripts/catalog.gd").new();cat.rebuild(CardDatabase.get_all_cards())
 var service=preload("res://mods/iconic_elements/scripts/collection_service.gd").new();service.configure(cat);service.choose_starter(6)
 for shop in [false,true]:
  var elements=preload("res://mods/iconic_elements/scripts/collection_view.gd").new();elements.configure(cat,shop);add_child(elements);await settle(30)
  for extent in [Vector2i(3824,1880),Vector2i(915,412)]:
   get_window().size=extent;await settle();var a=elements._filter_accordion
   await section(a,"Elements");elements.set_filter("element",6);headers(a)
   a.toggle(0);await settle();check(elements._element==6 and not a.sections[0].open,"Elements retained collapse")
  await section(elements._filter_accordion,"Display")
  check(elements._group_button.has_meta("shared_filter_choice"),"Elements Display shared component")
  check(elements._upgraded_button.custom_minimum_size.y==56,"Elements Display height")
  elements.queue_free();await settle()
 # Card-editor Load/Compare uses the shared production modal and lifted filter owner.
 var picker=preload("res://icons_tcg/ui/card_picker_popup.gd").new();add_child(picker);await settle();picker.open();await settle()
 await section(picker._browser._filter_accordion,"Guilds");headers(picker._browser._filter_accordion)
 picker.queue_free();await settle()
 get_window().size=Vector2i(3824,1880);await settle()
 for kind in ["spawn","hand","player","conjure"]:
  var popup: Control
  match kind:
   "spawn":popup=preload("res://icons_tcg/ui/sandbox/debug_spawn_menu.gd").new()
   "hand":popup=preload("res://icons_tcg/ui/sandbox/debug_hand_add_menu.gd").new()
   "player":popup=preload("res://icons_tcg/ui/sandbox/debug_player_editor.gd").new()
   "conjure":popup=preload("res://icons_tcg/ui/conjure_select_menu.gd").new()
  add_child(popup)
  match kind:
   "spawn":popup.open_for_slot(0,true,true)
   "hand":popup.open()
   "player":popup.open_for_player("Isolated",100,100)
   "conjure":
    var defs: Array[CardDefinition]=[]
    for card in CardDatabase.get_all_cards().slice(0,4):defs.append(card)
    popup.open_for_view(defs,true)
  await settle()
  var browser=popup._card_browser
  await section(browser._filter_accordion,"Guilds");headers(browser._filter_accordion)
  popup.hide();popup.show();await settle()
  check(browser._filter_accordion.sections[4].open,"popup reopen retains manual section "+kind)
  popup.queue_free();await settle()
 print("UI39: ",checks," checks, ",failures," failures")
 AudioMgr.request_quit(1 if failures else 0)

extends Node
var failures := 0
var checks := 0
var metrics: Array = []
var output := ""
func check(ok: bool, label: String) -> void:
 checks+=1
 if not ok:failures+=1;push_error(label)
func settle(n := 24) -> void:
 for i in n:await get_tree().process_frame
func capture(view: Control, key: String, accordion: Node, grid: GridContainer) -> void:
 await settle()

 metrics.append({"key":key,"physical":str(get_window().size),"logical":str(get_viewport().get_visible_rect().size),"panel":str(accordion._scroll.size),"grid_width":grid.size.x,"columns":grid.columns,"open":accordion.sections.map(func(r):return r.open),"manual":accordion.manual_mode})
func _ready() -> void:
 if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("UI38"):AudioMgr.request_quit(2);return
 output=OS.get_user_data_dir()
 TCGRulesetHost.launch_identity=&"core_tcg"
 ProfileMgr.create_profile("UI38 landscape", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
 run.call_deferred()
func run() -> void:
 var catalog=preload("res://mods/iconic_elements/scripts/catalog.gd").new();catalog.rebuild(CardDatabase.get_all_cards())
 var service=preload("res://mods/iconic_elements/scripts/collection_service.gd").new();service.configure(catalog);service.choose_starter(6)
 for game in ["tcg","elements"]:
  get_window().size=Vector2i(800,360);get_window().content_scale_size=Vector2i(1920,1080)
  var view: Control
  if game=="tcg":view=load("res://icons_tcg/scenes/deck_builder.tscn").instantiate()
  else:
   view=preload("res://mods/iconic_elements/scripts/collection_view.gd").new();view.configure(catalog,false)
  add_child(view);await settle(40)
  var browser=view._inventory_browser
  var accordion: Node=browser._filter_accordion if game=="tcg" else view._filter_accordion
  var index := 4 if game=="tcg" else 0
  var grid: GridContainer=browser._guild_row_s25 if game=="tcg" else view._element_buttons[1].get_parent()
  check(accordion.sections.all(func(r):return not r.open),game+" short physical default collapsed")
  get_window().size=Vector2i(3824,1880);await settle(40)
  var automatic: Array=accordion.sections.map(func(r):return r.open)
  await settle(60)
  check(automatic==accordion.sections.map(func(r):return r.open),game+" automatic expansion settles")
  check(automatic.any(func(value):return value),game+" spare desktop height opens useful controls")
  await capture(view,game+"-xena-auto",accordion,grid)
  if accordion.sections[index].open:accordion.toggle(index)
  accordion.sections[index].header.pressed.emit();await settle()
  check(accordion.sections[index].open,game+" header expands")
  if game=="tcg":browser._set_guild_filter(Constants.GuildFaction.TRASHFIGHTERS)
  else:view.set_filter("element",6)
  await settle()
  for entry in [[Vector2i(3824,1880),false],[Vector2i(1920,1080),false],[Vector2i(915,412),false],[Vector2i(800,360),false],[Vector2i(915,412),true],[Vector2i(800,360),true],[Vector2i(360,800),true]]:
   get_window().size=entry[0];get_window().content_scale_size=entry[0] if entry[1] else Vector2i(1920,1080)
   view._shell._compact_page=0;view._shell._show_compact_page()
   await settle(40)
   check(accordion.sections[index].open,game+" manual expansion survives resize")
   var key: String="%s-%s-%dx%d"%[game,"logical" if entry[1] else "production",entry[0].x,entry[0].y]
   await capture(view,key+"-expanded",accordion,grid)
   accordion.sections[index].header.pressed.emit();await settle()
   check(not accordion.sections[index].open,game+" header collapses")
   check(not accordion.sections[index].detail.text.begins_with("All"),game+" active summary remains visible")
   accordion.queue_fit();await settle()
   check(accordion.sections.all(func(r):return not r.open),game+" manual collapse blocks automatic reopening")
   if game=="tcg":check(browser._filter_guild==Constants.GuildFaction.TRASHFIGHTERS,"guild persists")
   else:check(view._element==6,"element persists")
   await capture(view,key+"-collapsed",accordion,grid)
   accordion.sections[index].header.pressed.emit();await settle()
  if game=="tcg":
   browser._set_guild_filter(-1);browser._set_season_filter(Constants.Season.S25);await settle()
   check("S25" in accordion.sections[index].detail.text,"season-only filter has visible summary")
  view.queue_free();await settle()
 var file=FileAccess.open(output.path_join("accordion-metrics.json"),FileAccess.WRITE);file.store_string(JSON.stringify(metrics,"  "));file.close()
 print("UI38: ",checks," checks, ",failures," failures")
 AudioMgr.request_quit(1 if failures else 0)

extends Node
var failures := 0
var checks := 0
func check(ok: bool, label: String) -> void:
 checks += 1
 if not ok:
  failures += 1
  push_error(label)
func settle() -> void:
 for i in 24: await get_tree().process_frame
func viewport(extent: Vector2i) -> void:
 get_window().size = extent
 get_window().content_scale_size = extent
 await settle()
func label_fits(button: Button) -> bool:
 var style := button.get_theme_stylebox("normal")
 var glyph := button.get_theme_font("font").get_string_size(button.text,HORIZONTAL_ALIGNMENT_LEFT,-1,button.get_theme_font_size("font_size"))
 return glyph.x <= button.size.x-style.get_content_margin(SIDE_LEFT)-style.get_content_margin(SIDE_RIGHT)+1
func _ready() -> void:
 if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("UI37"): AudioMgr.request_quit(2);return
 TCGRulesetHost.launch_identity = &"core_tcg"
 ProfileMgr.create_profile("UI37 tests", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
 run.call_deferred()
func show_section(accordion: Node, title: String) -> void:
 for record in accordion.sections:
  if record.title==title:
   if not record.open:record.header.pressed.emit()
   await settle()
   return
func run() -> void:
 print("UI37 stage: menu")
 var main = load("res://icons_tcg/scenes/tcg_main.tscn").instantiate();add_child(main)
 for extent in [Vector2i(360,800),Vector2i(800,360),Vector2i(1280,720),Vector2i(1920,1080),Vector2i(2560,1440),Vector2i(360,800)]:
  await viewport(extent)
  for button in main.get_node("DesignMainLayout").column.get_children():
   if button is Button and button.is_visible_in_tree():
    check(label_fits(button),"main label fits "+button.text)
    check(button.get_global_rect().position.x >= 0 and button.get_global_rect().end.x <= extent.x+1,"main horizontal bounds "+button.text)
    if extent.x >= 1920:check(button.get_theme_font_size("font_size") >= button.size.y*0.45,"main proportional title "+button.text)
 main._quickplay_btn.pressed.emit();await settle()
 check(is_instance_valid(main._guild_select_instance),"menu action opens Quickplay")
 main._guild_select_instance.back_requested.emit();await settle()
 check(not is_instance_valid(main._guild_select_instance),"Quickplay back closes")
 main.queue_free();await settle()
 print("UI37 stage: filters")
 var deck=load("res://icons_tcg/scenes/deck_builder.tscn").instantiate();add_child(deck);await settle()
 var browser=deck._inventory_browser
 for width in [759,760,761,999,1000,1001,1279,1280,1599,1600,1601,1920,2560,360]:
  await viewport(Vector2i(width,800))
  deck._shell._compact_page=0;deck._shell._show_compact_page();await settle()
  for grid in [browser._type_row,browser._rarity_row,browser._sort_row]:
   await show_section(browser._filter_accordion,"Type" if grid==browser._type_row else ("Rarity" if grid==browser._rarity_row else "Sort"))
   for button in grid.get_children():
    if button is Button and button.visible:check(label_fits(button),"filter label fits "+button.text+" at "+str(width))
  await show_section(browser._filter_accordion,"Guilds")
  if width >= 1920:check(browser._guild_row_s25.columns>=2,"desktop faction density")
  for tile in browser._guild_row_s25.get_children():
   for line in tile.title_label.text.split("\n"):
    var measured: float=tile.title_label.get_theme_font("font").get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,tile.title_label.get_theme_font_size("font_size")).x
    check(measured<=tile.title_label.size.x+1,"faction full line")
  await show_section(browser._filter_accordion,"Type")
  browser._type_row.get_child(1).pressed.emit();await settle()
  check(browser._filter_type==Constants.CardClass.MINION,"filter selection retained")
  browser._type_title.pressed.emit()
  await show_section(browser._filter_accordion,"Sort")
  browser._sort_row.get_child(3).pressed.emit();await settle()
  check(label_fits(browser._sort_row.get_child(3)),"sort arrow fits")
 deck.queue_free();await settle()
 print("UI37 stage: bounty")
 var campaign=load("res://icons_tcg/scenes/campaign_main.tscn").instantiate();add_child(campaign)
 for width in [360,800,1280,1920,2560]:
  await viewport(Vector2i(width,800))
  for grid in campaign._live_boards.values():
   check(grid.columns<=grid.get_child_count(),"no empty bounty columns")
 if campaign._season_pages.size()>1:
  var target: int=(campaign._active_page+1)%campaign._season_pages.size()
  campaign._change_season(target)
  await get_tree().create_timer(0.6).timeout
  check(campaign._active_page==target and not campaign._season_sliding,"bounty page navigation")
 campaign.queue_free();await settle()
 print("UI37: ",checks," checks, ",failures," failures")
 AudioMgr.request_quit(1 if failures else 0)

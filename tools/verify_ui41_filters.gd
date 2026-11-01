extends Node
var output:String
var failures:=0
func settle(n:=20)->void:
 for i in n:await get_tree().process_frame
func click(control:Control)->void:
 var point=control.get_global_rect().get_center()
 var event=InputEventMouseButton.new();event.position=point;event.button_index=MOUSE_BUTTON_LEFT;event.pressed=true
 get_viewport().push_input(event,true)
 event=InputEventMouseButton.new();event.position=point;event.button_index=MOUSE_BUTTON_LEFT;event.pressed=false
 get_viewport().push_input(event,true)
 await settle()
func _ready()->void:
 if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("UI41 interaction"):AudioMgr.request_quit(2);return
 output=OS.get_environment("PARITY_PCM_DIR").get_base_dir()
 TCGRulesetHost.launch_identity=&"core_tcg";ProfileMgr.create_profile("UI41 input", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
 run.call_deferred()
func run()->void:
 get_window().mode=Window.MODE_WINDOWED;get_window().size=Vector2i(3824,1880);get_window().content_scale_size=Vector2i(1920,1080)
 var view=load("res://icons_tcg/scenes/deck_builder.tscn").instantiate();view.start_tab=1;add_child(view);await settle(45)
 var browser=view._inventory_browser;var a=browser._filter_accordion
 for index in [3,5]:
  if a.sections[index].open:a.toggle(index);await settle()
  a._scroll.ensure_control_visible(a.sections[index].header);await settle()
  await click(a.sections[index].header)
  if not a.sections[index].open:failures+=1;push_error("GUI click did not expand section")
  var button:Button=browser._sort_row.get_child(0) if index==3 else browser._group_toggle
  print("CHOICE ",a.sections[index].title," size=",button.size," font=",button.get_theme_font_size("font_size")," columns=",button.get_parent().columns)
  if index==5:
   a._scroll.ensure_control_visible(button);await settle();var previous:bool=browser._grouped;await click(button)
   if browser._grouped==previous:failures+=1;push_error("GUI Display click failed")
 get_window().content_scale_factor=1.3;await settle()
 if not a.sections[4].open:a.toggle(4)
 await settle();a._scroll.ensure_control_visible(browser._guild_row_s25);await settle()
 await RenderingServer.frame_post_draw
 get_viewport().get_texture().get_image().save_png(output.path_join("xena-130-percent-guilds-scrolled.png"))
 # Two logical short-landscape screens explicitly separate from production keep-height scaling.
 for extent in [Vector2i(915,412),Vector2i(800,360)]:
  get_window().content_scale_factor=1;get_window().mode=Window.MODE_WINDOWED;get_window().size=extent;get_window().content_scale_size=extent;await settle(40)
  view._shell._compact_page=0;view._shell._show_compact_page();await settle()
  if not a.sections[4].open:a.toggle(4)
  await settle();await RenderingServer.frame_post_draw
  get_viewport().get_texture().get_image().save_png(output.path_join("logical-%dx%d-guilds.png"%[extent.x,extent.y]))
  print("VISIBLE FILTER ",extent," panel=",view._shell.filter_wrap.size.x," grid=",browser._guild_row_s25.size.x," columns=",browser._guild_row_s25.columns)
 view.queue_free();await settle()
 var cat=preload("res://mods/iconic_elements/scripts/catalog.gd").new();cat.rebuild(CardDatabase.get_all_cards())
 var service=preload("res://mods/iconic_elements/scripts/collection_service.gd").new();service.configure(cat);service.choose_starter(6)
 for shop in [false,true]:
  var elements=preload("res://mods/iconic_elements/scripts/collection_view.gd").new();elements.configure(cat,shop);add_child(elements);await settle()
  elements._shell._compact_page=0;elements._shell._show_compact_page();await settle()
  var accordion=elements._filter_accordion
  if not accordion.sections[0].open:accordion.toggle(0)
  await settle();await RenderingServer.frame_post_draw
  get_viewport().get_texture().get_image().save_png(output.path_join("elements-visible-filters-%s.png"%str(shop)))
  print("VISIBLE ELEMENTS FILTER shop=",shop," panel=",elements._shell.filter_wrap.size.x)
  elements.queue_free();await settle()
 print("UI41 GUI INTERACTION: ",failures," failures")
 AudioMgr.request_quit(1 if failures else 0)

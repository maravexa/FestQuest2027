extends Node
var rows: Array=[]
var output: String
func settle(n:=30) -> void:
 for i in n:await get_tree().process_frame
func _ready() -> void:
 if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("UI41"):AudioMgr.request_quit(2);return
 output=OS.get_environment("PARITY_PCM_DIR").get_base_dir()
 TCGRulesetHost.launch_identity=&"core_tcg"
 ProfileMgr.create_profile("UI41 isolated", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
 run.call_deferred()
func run() -> void:
 var view=load("res://icons_tcg/scenes/deck_builder.tscn").instantiate();add_child(view);await settle(45)
 for extent in [Vector2i(3824,1880),Vector2i(915,412)]:
  get_window().mode=Window.MODE_WINDOWED;get_window().size=extent;get_window().content_scale_size=Vector2i(1920,1080) if extent.x>1000 else extent
  for tab in [0,1,2]:
   view._set_active_tab(tab);await settle()
   var browser=view._inventory_browser;var accordion=browser._filter_accordion
   if not accordion.sections[4].open:accordion.toggle(4)
   await settle()
   var grid=browser._guild_row_s25
   var key="%dx%d-tab%d-step%d"%[extent.x,extent.y,tab,rows.size()]
   rows.append({"summary_font":accordion.sections[4].detail.get_theme_font_size("font_size"),"padding":accordion.sections[4].labels.offset_left,"title_summary_gap":accordion.sections[4].labels.get_theme_constant("separation"),"key":key,"logical":str(get_viewport().get_visible_rect().size),"actual_window":str(get_window().size),"mode":get_window().mode,"panel":view._shell.filter_wrap.size.x,"grid":grid.size.x,"columns":grid.columns,"font":grid.get_child(0).title_label.get_theme_font_size("font_size"),"header_font":accordion.sections[4].caption.get_theme_font_size("font_size")})
   await RenderingServer.frame_post_draw
   get_viewport().get_texture().get_image().save_png(output.path_join(key+".png"))
   if extent==Vector2i(3824,1880) and tab==1:
    for index in [3,5]:
     accordion.toggle(index);await settle()
     await RenderingServer.frame_post_draw
     get_viewport().get_texture().get_image().save_png(output.path_join("xena-shop-"+str(accordion.sections[index].title)+".png"))
    accordion.toggle(5);await settle()
    await RenderingServer.frame_post_draw
    get_viewport().get_texture().get_image().save_png(output.path_join("xena-shop-collapsed.png"))
 view.queue_free();await settle()
 var cat=preload("res://mods/iconic_elements/scripts/catalog.gd").new();cat.rebuild(CardDatabase.get_all_cards())
 var service=preload("res://mods/iconic_elements/scripts/collection_service.gd").new();service.configure(cat);service.choose_starter(6)
 for shop in [false,true]:
  var elements=preload("res://mods/iconic_elements/scripts/collection_view.gd").new();elements.configure(cat,shop);add_child(elements);await settle(30)
  for extent in [Vector2i(3824,1880),Vector2i(915,412),Vector2i(915,412)]:
   get_window().mode=Window.MODE_WINDOWED;get_window().size=extent;get_window().content_scale_size=Vector2i(1920,1080) if extent.x>1000 else extent;await settle()
   var a=elements._filter_accordion
   if not a.sections[4].open:a.toggle(4)
   await settle();rows.append({"key":"elements-%s-%d"%["shop" if shop else "deck",extent.x],"panel":elements._shell.filter_wrap.size.x});await RenderingServer.frame_post_draw
   get_viewport().get_texture().get_image().save_png(output.path_join("elements-%s-display-%dx%d.png"%["shop" if shop else "deck",extent.x,extent.y]))
  elements.queue_free();await settle()
 # Actual editor scenes, separately from catalogue/editor tab.
 var editor=load("res://icons_tcg/scenes/card_editor.tscn").instantiate();add_child(editor);await settle()
 var definition:=CardDefinition.new();definition.card_name="UI41 fixture";definition.attack_ability=CardAbility.new()
 editor._load_core_card_for_editing(definition);await settle()
 for extent in [Vector2i(3824,1880),Vector2i(915,412)]:
  get_window().mode=Window.MODE_WINDOWED;get_window().size=extent;get_window().content_scale_size=Vector2i(1920,1080) if extent.x>1000 else extent;await settle()
  await RenderingServer.frame_post_draw
  get_viewport().get_texture().get_image().save_png(output.path_join("tcg-editor-%d.png"%extent.x))
  for mode in [0,3]:
   editor._workspace.section_selected.emit(mode);await settle()
   if mode==3:
    var row=editor._atk_data.sound_effect.get_parent()
    var parent=row.get_parent()
    while parent!=null:
     if parent is ScrollContainer:parent.ensure_control_visible(row);break
     parent=parent.get_parent()
    await settle()
   await RenderingServer.frame_post_draw
   get_viewport().get_texture().get_image().save_png(output.path_join("tcg-editor-%d-section%d.png"%[extent.x,mode]))
 editor.queue_free();await settle()
 var elements_editor=preload("res://mods/iconic_elements/scripts/card_settings_editor.gd").new()
 var id: String=""
 for key in cat.cards:
  if cat.cards[key].kind=="creature":id=key;break
 elements_editor.configure(cat,id);elements_editor.set_anchors_preset(Control.PRESET_FULL_RECT);add_child(elements_editor);await settle()
 for extent in [Vector2i(3824,1880),Vector2i(915,412)]:
  get_window().mode=Window.MODE_WINDOWED;get_window().size=extent;get_window().content_scale_size=Vector2i(1920,1080) if extent.x>1000 else extent;await settle()
  await RenderingServer.frame_post_draw
  get_viewport().get_texture().get_image().save_png(output.path_join("elements-editor-%d.png"%extent.x))
  elements_editor._shell.section_selected.emit(1);await settle()
  var field=elements_editor._fields.sound_effect_id
  var parent=field.get_parent()
  while parent!=null:
   if parent is ScrollContainer:parent.ensure_control_visible(field);break
   parent=parent.get_parent()
  await settle();await RenderingServer.frame_post_draw
  get_viewport().get_texture().get_image().save_png(output.path_join("elements-audio-%d.png"%extent.x))
  elements_editor._shell.section_selected.emit(0);await settle()
 elements_editor.queue_free();await settle()
 for extent in [Vector2i(3824,1880),Vector2i(915,412)]:
  get_window().mode=Window.MODE_WINDOWED;get_window().size=extent;get_window().content_scale_size=Vector2i(1920,1080) if extent.x>1000 else extent
  var radio=preload("res://shared/ui/radio_dropdown.gd").new();add_child(radio);await settle()
  radio._radio._step_track(1);await settle();radio._radio._toggle_music();await settle();radio._radio._toggle_music()
  await RenderingServer.frame_post_draw
  get_viewport().get_texture().get_image().save_png(output.path_join("radio-%d.png"%extent.x))
  radio._close();await settle()
 var file=FileAccess.open(output.path_join("metrics.json"),FileAccess.WRITE);file.store_string(JSON.stringify(rows,"  "));file.close()
 print("UI41 PRODUCTION ROUTES COMPLETE")
 AudioMgr.request_quit(0)

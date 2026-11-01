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
 var cat=preload("res://mods/iconic_elements/scripts/catalog.gd").new();cat.rebuild(CardDatabase.get_all_cards())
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
   if mode==0:rows.append({"key":"tcg-stats-%d"%extent.x,"font":editor._hp_spin.spin.get_line_edit().get_theme_font_size("font_size"),"height":editor._hp_spin.spin.size.y,"width":editor._hp_spin.container.size.x})
   if mode==3:
    var row=editor._atk_data.sound_effect.get_parent()
    rows.append({"key":"tcg-audio-%d"%extent.x,"font":editor._atk_data.sound_effect.get_theme_font_size("font_size"),"dropdown_width":editor._atk_data.sound_effect.size.x,"other_dropdown_width":editor._atk_data.impact_particle.size.x,"dropdown_height":editor._atk_data.sound_effect.size.y,"checkbox_height":editor._atk_data.beam_controls.fields.beam_core_visible.size.y,"play_size":str(row.play_button.size)})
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
  var beam=elements_editor._fields.beam_controls
  var sound=elements_editor._fields.sound_effect_id
  var flow=beam.fields.beam_flow
  var core=beam.fields.beam_core_visible
  rows.append({"key":"elements-controls-%d"%extent.x,"flow_height":flow.size.y,"core_height":core.size.y,"sound_height":sound.size.y,"flow_width":flow.size.x,"sound_width":sound.size.x,"flow_x":flow.global_position.x,"sound_x":sound.global_position.x})
  if absf(flow.size.y-core.size.y)>1 or absf(flow.size.y-sound.size.y)>1:push_error("Elements control heights differ")
  if absf(flow.size.x-sound.size.x)>1 or absf(flow.global_position.x-sound.global_position.x)>1:push_error("Elements dropdown columns differ")
  var core_parent=core.get_parent()
  while core_parent!=null:
   if core_parent is ScrollContainer:core_parent.ensure_control_visible(core);break
   core_parent=core_parent.get_parent()
  await settle();await RenderingServer.frame_post_draw
  get_viewport().get_texture().get_image().save_png(output.path_join("elements-checkbox-%d.png"%extent.x))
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
  var escape:=InputEventKey.new();escape.keycode=KEY_ESCAPE;escape.pressed=true
  get_viewport().push_input(escape,true);await settle()
  if is_instance_valid(radio):push_error("Escape failed to retire radio");radio._close();await settle()
 var file=FileAccess.open(output.path_join("editor-metrics.json"),FileAccess.WRITE);file.store_string(JSON.stringify(rows,"  "));file.close()
 print("UI41 PRODUCTION ROUTES COMPLETE")
 AudioMgr.request_quit(0)

extends Node
var failures:=0
var checks:=0
var output:String
func check(value:bool,label:String)->void:
 checks+=1
 if not value:failures+=1;push_error(label)
func settle(n:=20)->void:
 for i in n:await get_tree().process_frame
func capture(label:String)->void:
 await settle();await RenderingServer.frame_post_draw
 get_viewport().get_texture().get_image().save_png(output.path_join(label+".png"))
func _ready()->void:
 if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("UI42"):AudioMgr.request_quit(2);return
 output=OS.get_environment("PARITY_PCM_DIR").get_base_dir()
 TCGRulesetHost.launch_identity=&"core_tcg";ProfileMgr.create_profile("UI42 isolated","res://shared/data/decks/s25_starter_decks/trashfighters.tres")
 run.call_deferred()
func run()->void:
 DevTools.set_dev_tools_enabled(true)
 get_window().mode=Window.MODE_WINDOWED;get_window().size=Vector2i(3824,1880);get_window().content_scale_size=Vector2i(1920,1080)
 var editor=load("res://icons_tcg/scenes/card_editor.tscn").instantiate();add_child(editor);await settle(40)
 var definition:=CardDefinition.new();definition.card_name="UI42 fixture";definition.attack_ability=CardAbility.new()
 editor._load_core_card_for_editing(definition);await settle()
 var hp=editor._hp_spin
 var old:float=hp.spin.value;hp.increment.pressed.emit();check(hp.spin.value==old+1,"stat increment");hp.decrement.pressed.emit();check(hp.spin.value==old,"stat decrement")
 for extent in [Vector2i(3824,1880),Vector2i(915,412),Vector2i(800,360)]:
  get_window().size=extent;get_window().content_scale_size=Vector2i(1920,1080) if extent.x>1000 else extent;await settle()
  editor._workspace.section_selected.emit(0);await capture("tcg-stats-%d"%extent.x)
  print("TCG STAT ",extent," columns=",hp.container.get_parent().columns," width=",hp.container.size.x)
  check(hp.container.get_parent().columns==4 if extent.x>1000 else hp.container.get_parent().columns>=1,"stat responsive columns")
  editor._workspace.section_selected.emit(3);await capture("tcg-presentation-%d"%extent.x)
 var numeric=editor._atk_data.vfx_scale
 var slider=numeric.get_parent().get_child(0)
 slider.value=2.5;check(numeric.value==2.5,"VFX slider to numeric")
 numeric.value=1.75;check(slider.value==1.75,"VFX numeric to slider")
 numeric.value=99;check(numeric.value==4,"VFX upper bound")
 var dropdown=preload("res://shared/ui/themed_dropdown.gd").new();dropdown.position=Vector2(30,130);dropdown.size=Vector2(400,62)
 for i in 100:dropdown.add_item("Search item %d"%i)
 add_child(dropdown);await settle();dropdown.show_popup();await settle()
 dropdown._search.text="item";dropdown._search.text_changed.emit("item");dropdown._search.grab_focus();await settle()
 var wheel:=InputEventMouseButton.new();wheel.button_index=MOUSE_BUTTON_WHEEL_DOWN;wheel.pressed=true;wheel.position=dropdown._search.get_global_rect().get_center()
 get_viewport().push_input(wheel,true);await settle()
 check(dropdown._custom_popup_open,"search wheel keeps dropdown open");check(dropdown._scroll.scroll_vertical>0,"search wheel scrolls results")
 dropdown.queue_free();await settle()
 var choice=editor._atk_data.impact_particle
 var preview=choice.get_parent();check(preview.has_method("open_preview"),"particle preview wired")
 preview.get_child(1).pressed.emit();await settle();check(is_instance_valid(preview.popup),"particle popup opens")
 check(GameplayInputGuard.blocked(editor),"particle popup blocks gameplay shortcuts")
 var viewer=preview.popup.get_child(1).get_child(0).get_child(1)
 check(viewer.preset!=null,"automatic particle preview resolves a real preset")
 if viewer.preset!=null and viewer.preset.inherit_element_color:check(viewer.preset.base_color==Constants.ELEMENT_COLORS.get(editor._atk_data.element.get_selected_id(),Color.WHITE),"automatic preview inherits selected element color")
 await capture("particle-popup")
 preview.close_preview();await settle();check(not is_instance_valid(preview.popup),"particle cleanup")
 editor.queue_free();await settle()
 var view=load("res://icons_tcg/scenes/deck_builder.tscn").instantiate();add_child(view);await settle(45)
 var entries:Array=view._unified_entries();check(not entries.is_empty(),"unified entries available")
 for extent in [Vector2i(3824,1880),Vector2i(915,412),Vector2i(800,360)]:
  get_window().size=extent;get_window().content_scale_size=Vector2i(1920,1080) if extent.x>1000 else extent;await settle()
  view._open_unified_config(false);await settle();await capture("tcg-config-%d"%extent.x)
  view._open_unified_saved(false);await settle();var picker=view._unified_config.picker
  check(picker.core_filter_enabled and not picker.show_core,"saved-only default")
  for e in picker.filtered_entries():check(not e.is_core,"core excluded")
  picker._core_toggle.button_pressed=true;await settle();check(picker.filtered_entries().size()>=1,"core toggle populated")
  await capture("tcg-picker-%d"%extent.x)
  view._close_unified_config();await settle()
 var saved:Dictionary={}
 for entry in entries:
  if not entry.is_core:saved=entry;break
 if not saved.is_empty():
  view._choose_unified(saved,true);await settle();check(view._editor_saved_source.deck_name==saved.deck.deck_name,"gear selects exact saved identity")
  check(view._editor_deck_card_ids==saved.deck.card_ids,"gear loads exact saved cards")
  var card=CardDatabase.get_card(view._editor_deck_card_ids[0]);var count:int=view._editor_deck_card_ids.size()
  view._add_card_to_editor_deck(card);check(view._editor_deck_card_ids.size()==count+1,"saved deck accepts edits")
  view._choose_unified(saved,true);await settle()
  var confirms:Array=[]
  for child in view.get_children():
   if child is StyledConfirmDialog:confirms.append(child)
  check(confirms.size()==1,"dirty switch prompts")
  if not confirms.is_empty():confirms[0].canceled.emit();await settle()
  check(view._editor_deck_card_ids.size()==count+1,"cancel preserves draft")
  view._on_editor_reload_pressed();check(view._editor_deck_card_ids==saved.deck.card_ids,"reload restores saved draft")
 DevTools.set_dev_tools_enabled(false);view._open_unified_config(false);view._open_unified_saved(false);await settle()
 check(not DevTools.is_dev_tools_enabled(),"devtools disabled")
 for tile in view._unified_config.picker._deck_tiles:
  check(tile.get_child_count()==2,"gears hidden with devtools off")
 view._close_unified_config();view.queue_free();await settle()
 var cat=preload("res://mods/iconic_elements/scripts/catalog.gd").new();cat.rebuild(CardDatabase.get_all_cards())
 var service=preload("res://mods/iconic_elements/scripts/collection_service.gd").new();service.configure(cat);service.choose_starter(6)
 var elements=preload("res://mods/iconic_elements/scripts/collection_view.gd").new();elements.configure(cat,false);add_child(elements);await settle()
 for extent in [Vector2i(3824,1880),Vector2i(915,412),Vector2i(800,360)]:
  get_window().size=extent;get_window().content_scale_size=Vector2i(1920,1080) if extent.x>1000 else extent;await settle()
  check(elements._pinned_deck_header.get_parent()==elements._deck_section,"Elements pinned outside card scroll")
  elements._open_deck_config();await capture("elements-config-%d"%extent.x)
  elements._open_saved_config();await settle();check(elements._config_popup.picker.core_filter_enabled,"Elements core filter")
  await capture("elements-picker-%d"%extent.x);elements._close_deck_config();await settle()
 elements.queue_free();await settle()
 var e=preload("res://mods/iconic_elements/scripts/card_settings_editor.gd").new()
 for id in cat.cards:
  if cat.cards[id].kind=="creature":e.configure(cat,id);break
 add_child(e);await settle()
 for extent in [Vector2i(3824,1880),Vector2i(915,412),Vector2i(800,360)]:
  get_window().size=extent;get_window().content_scale_size=Vector2i(1920,1080) if extent.x>1000 else extent;await settle()
  e._shell.section_selected.emit(0);await capture("elements-stats-%d"%extent.x)
  e._shell.section_selected.emit(1);await capture("elements-presentation-%d"%extent.x)
 e.queue_free();await settle()
 print("UI42: ",checks," checks, ",failures," failures")
 AudioMgr.request_quit(1 if failures else 0)

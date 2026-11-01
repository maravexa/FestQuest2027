extends Node
var failures:=0
var checks:=0
func check(ok:bool,label:String)->void:
 checks+=1
 print("PASS " if ok else "FAIL ",label)
 if not ok:failures+=1
func frames(n:=15)->void:
 for i in n:await get_tree().process_frame
func _ready()->void:
 if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("UI42 core"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run()->void:
 ProfileMgr.create_profile("UI42 core isolated","res://shared/data/decks/s25_starter_decks/trashfighters.tres")
 DevTools.set_dev_tools_enabled(true)
 var Catalog=preload("res://mods/iconic_elements/scripts/catalog.gd")
 var cat=Catalog.new();cat.load_customizations();cat.rebuild(CardDatabase.get_all_cards())
 var source_hash:=FileAccess.get_sha256(Catalog.DATA_PATH)
 var service=preload("res://mods/iconic_elements/scripts/collection_service.gd").new();service.configure(cat);service.choose_starter(6)
 var players_before:String=JSON.stringify(service.saved_decks())
 var id:String="etg_starter_6"
 var original:Dictionary=cat.deck_definition(id)
 var view=preload("res://mods/iconic_elements/scripts/collection_view.gd").new();view.configure(cat,false);add_child(view);await frames()
 var entry:Dictionary={"key":"core:"+id,"is_core":true,"source_record":original}
 view._open_deck_config();view._open_saved_config();await frames()
 check(not FileAccess.file_exists(cat.deck_customization_path()),"browsing does not create override file")
 view._close_deck_config();view._edit_config_deck(entry);await frames()
 check(view._core_deck_id==id,"gear preserves core identity")
 check(not FileAccess.file_exists(cat.deck_customization_path()),"opening core editor does not write")
 view._name_edit.text="Edited Fire Core";view._name_edit.text_changed.emit(view._name_edit.text)
 view._change_mark(7);view.selected_id=original.cards[0];view._add_selected();await frames()
 check(cat.deck_definition(id)==original,"draft does not mutate catalogue")
 view._edit_config_deck(entry);await frames()
 var dialog:StyledConfirmDialog
 for child in view.get_children():
  if child is StyledConfirmDialog:dialog=child
 check(dialog!=null,"dirty core selection asks before discarding")
 if dialog!=null:dialog.canceled.emit();await frames()
 check(view.working_deck.mark==7,"cancel retains unsaved draft")
 view._save_deck();await frames()
 check(not view._dirty and cat.deck_definition(id).mark==7,"explicit save commits core override")
 check(cat.deck_definition(id).cards.size()==original.cards.size()+1,"edited composition persisted")
 check(cat.deck_definition(id).codes.size()==cat.deck_definition(id).cards.size(),"native codes agree with edited cards")
 check(cat.deck_definition(id).group==original.group,"campaign identity metadata preserved")
 check(JSON.stringify(service.saved_decks())==players_before,"player decks unchanged")
 var reopened=Catalog.new();check(reopened.load_deck_customizations(),"reopen reads overlay")
 check(reopened.deck_definition(id).name=="Edited Fire Core" and reopened.deck_definition(id).mark==7,"reopened core has authored identity")
 var other_id:String="etg_starter_7"
 var other:Dictionary=reopened.deck_definition(other_id);other.name="Other authored core"
 check(reopened.save_core_deck(other_id,other)==OK,"second core override saves")
 check(cat.save_core_deck(id,cat.deck_definition(id))==OK,"stale catalogue merges explicit save")
 var merged=Catalog.new();merged.load_deck_customizations()
 check(merged.deck_definition(other_id).name=="Other authored core","unrelated core override survives merge")
 var saved_hash:=FileAccess.get_sha256(cat.deck_customization_path())
 DevTools.set_dev_tools_enabled(false)
 var rejected:Dictionary=original.duplicate(true);rejected.name="Rejected"
 check(cat.save_core_deck(id,rejected)==ERR_UNAUTHORIZED,"DevTools disabled rejects core persistence")
 view._edit_config_deck(entry);view._save_deck()
 check(FileAccess.get_sha256(cat.deck_customization_path())==saved_hash,"disabled UI paths cannot change override file")
 DevTools.set_dev_tools_enabled(true)
 view._select_config_deck(entry);await frames()
 check(view._core_deck_id.is_empty() and view.working_deck.id=="","ordinary core selection remains template-copy")
 check(FileAccess.get_sha256(cat.deck_customization_path())==saved_hash,"template-copy browse does not write core")
 check(FileAccess.get_sha256(Catalog.DATA_PATH)==source_hash,"shipped core data untouched")
 # Corrupt data is preserved, never silently replaced by Save.
 var path:String=cat.deck_customization_path();var file=FileAccess.open(path,FileAccess.WRITE);file.store_string("invalid fixture");file.close()
 check(cat.save_core_deck(id,original)==ERR_FILE_CORRUPT,"malformed override blocks save")
 check(FileAccess.get_file_as_string(path)=="invalid fixture","malformed fixture preserved")
 # Restore only disposable test data for rendered core form evidence.
 DirAccess.remove_absolute(path);cat.load_deck_customizations();view._dirty=false;view._edit_config_deck(entry);await frames()
 if DisplayServer.get_name()!="headless":
  for extent in [Vector2i(3824,1880),Vector2i(915,412),Vector2i(800,360)]:
   get_window().mode=Window.MODE_WINDOWED;get_window().size=extent;get_window().content_scale_size=Vector2i(1920,1080) if extent.x>1000 else extent
   view._open_deck_config();await frames();await RenderingServer.frame_post_draw
   get_viewport().get_texture().get_image().save_png(OS.get_environment("PARITY_PCM_DIR").get_base_dir().path_join("elements-core-%d.png"%extent.x))
   view._close_deck_config();await frames()
 view.queue_free();await frames()
 print("UI42 CORE: ",checks," checks, ",failures," failures")
 AudioMgr.request_quit(1 if failures else 0)

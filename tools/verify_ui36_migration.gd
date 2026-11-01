extends Control
## Regression for resize queue exhaustion, narrow shop navigation and authored-map preservation.
var failures := 0
func check(condition:bool,label:String) -> void:
 print(("PASS " if condition else "FAIL ")+label)
 if not condition: failures+=1
func frames(n:=20) -> void:
 for i in n: await get_tree().process_frame
func _ready() -> void:
 if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("UI36 migration"):
  AudioMgr.request_quit(2);return
 TCGRulesetHost.launch_identity=&"core_tcg"
 ProfileMgr.create_profile("UI36 migration fixture","res://shared/data/decks/s25_starter_decks/trashfighters.tres")
 var shop=load("res://icons_tcg/scenes/deck_builder.tscn").instantiate();shop.start_tab=1;add_child(shop);await frames(40)
 var identity:int=shop._shop_preview.get_instance_id()
 for repetition in 3:
  for extent in [Vector2i(360,800),Vector2i(800,360),Vector2i(1440,900)]:
   get_window().size=extent;get_window().content_scale_size=extent;await frames()
   check(shop._shop_preview.get_instance_id()==identity,"resize preserves shop preview identity")
   check(shop._shop_preview.size.x < 1000 and shop._shop_preview.size.y < 1400,"card canvas stays bounded")
   check(not shop._shop_scroll.is_queued_for_deletion(),"detail actions survive resize")
 shop.queue_free();await frames()
 var editor=TDMapEditor.open_for(self);await frames()
 var before:=editor._document_snapshot()
 for extent in [Vector2i(360,800),Vector2i(800,360),Vector2i(1440,900)]:
  get_window().size=extent;get_window().content_scale_size=extent;await frames()
  editor._sidebars[0].set_collapsed(true);editor._sidebars[1].set_collapsed(false);await frames()
  check(editor._document_snapshot()==before,"TD responsive layout does not edit map/waves")
  check(editor._wave_editor.is_visible_in_tree(),"wave controls reopen from compact drawer")
 editor.queue_free();await frames()
 print("UI36 MIGRATION: %s (%d failures)"%["PASS" if failures==0 else "FAIL",failures])
 AudioMgr.request_quit(0 if failures==0 else 1)

extends Node
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Pages=preload("res://shared/ui/campaign_season_pages.gd")
const Contract=preload("res://mods/iconic_elements/scripts/seasons/season_content_contract.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
 checks+=1;print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func frames(n:=10)->void:
 for i in n:await get_tree().process_frame
func _ready()->void:
 if not Guard.require_isolated("Season page region"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run()->void:
 ProfileMgr.create_profile("Season page region","res://icons_tcg/data/test/test_player_deck.tres")
 var catalog=preload("res://mods/iconic_elements/scripts/catalog.gd").new();catalog.rebuild(CardDatabase.get_all_cards())
 var collection=preload("res://mods/iconic_elements/scripts/collection_service.gd").new();collection.configure(catalog);check(collection.choose_starter(6)==OK,"native starter prepared")
 var host:Control=load("res://mods/iconic_elements/scenes/main_menu.tscn").instantiate();add_child(host);await frames(30)
 var pages:Control=host.find_child("CampaignSeasonPages",true,false)
 check(pages!=null and pages.page_ids()==[&"original"],"production exposes only complete Original content")
 var layout:Control=host.find_child("CampaignLayout",true,false)
 var title:Control=host.find_child("CampaignTitle",true,false)
 var actions:Control=host.find_child("OracleButton",true,false).get_parent()
 var title_rect:=title.get_global_rect();var actions_rect:=actions.get_global_rect()
 # Layout fixture only: these six labels are not a native catalogue, reward tier or playable season.
 var preview:=HBoxContainer.new();preview.add_theme_constant_override("separation",10)
 for label:String in Contract.S25_LEVELS:
  var button:=MenuActionButton.make(label,Callable(),{"font_size":22,"min_height":64});preview.add_child(button)
 check(pages.add_page(&"s25_layout_fixture",preview),"owned parentless layout fixture admitted to rotating region")
 var rejected:=Control.new()
 check(not pages.add_page(&"original",rejected),"duplicate page identity rejected");rejected.free()
 var foreign:=Control.new();host.add_child(foreign)
 check(not pages.add_page(&"foreign",foreign) and foreign.get_parent()==host,"foreign page ownership preserved")
 var focus:Button=host.find_child("Level0Button",true,false)
 if focus==null:
  for button:Button in host.level_buttons:
   focus=button;break
 if focus!=null:focus.grab_focus()
 check(pages.show_page(&"s25_layout_fixture") and pages.transition_active(),"level-region transition starts")
 check(title.get_global_rect()==title_rect and actions.get_global_rect()==actions_rect,"header and action row do not move with page")
 await get_tree().create_timer(.25).timeout;await frames()
 check(not pages.transition_active() and pages.active_id()==&"s25_layout_fixture","transition settles to selected level region")
 check(title.get_global_rect()==title_rect and actions.get_global_rect()==actions_rect,"fixed controls retain their final rectangles")
 check(preview.is_ancestor_of(get_viewport().gui_get_focus_owner()),"focus moves from old page into incoming controls")
 for extent:Vector2i in [Vector2i(1280,720),Vector2i(1920,1080),Vector2i(1024,600),Vector2i(1024,768)]:
  get_window().size=extent;get_window().content_scale_size=Vector2i(roundi(float(extent.x)/extent.y*1080),1080);get_window().content_scale_aspect=Window.CONTENT_SCALE_ASPECT_KEEP_HEIGHT;await frames(25)
  var bounds:=get_viewport().get_visible_rect()
  check(bounds.grow(1).encloses(pages.get_global_rect()) and pages.size.x>=bounds.size.x-2*(UITouch.min_target(64)+16)-1,"level region respects actual campaign aspect "+str(extent))
  check(pages.show_page(&"original",false) and pages.active_id()==&"original","Original restores without rebuilding opponent definitions")
  if DisplayServer.get_name()!="headless":
   for arg:String in OS.get_cmdline_user_args():
    if arg.begins_with("--capture-dir="):
     var directory:=arg.trim_prefix("--capture-dir=");DirAccess.make_dir_recursive_absolute(directory)
     await RenderingServer.frame_post_draw;get_viewport().get_texture().get_image().save_png(directory.path_join("original-region-%dx%d.png"%[extent.x,extent.y]))
  var identities:Dictionary=host._level_opponents.duplicate(true)
  pages.show_page(&"s25_layout_fixture",false);pages.show_page(&"original",false)
  check(host._level_opponents==identities,"presentation-only rotation preserves rolled opponent identities "+str(extent))
 if focus!=null:focus.grab_focus()
 pages.show_page(&"s25_layout_fixture");get_window().size=Vector2i(1280,720);await frames()
 check(not pages.transition_active(),"aspect resize cancels and settles an in-flight transition")
 check(preview.is_ancestor_of(get_viewport().gui_get_focus_owner()),"resize settlement restores incoming page focus")
 pages.show_page(&"original",false)
 var oracle:Button=host.find_child("OracleButton",true,false);oracle.grab_focus()
 pages.show_page(&"s25_layout_fixture");await get_tree().create_timer(.25).timeout;await frames()
 check(get_viewport().gui_get_focus_owner()==oracle,"external header/footer navigation focus is not stolen")
 host.queue_free();await frames()
 print("ELEMENTS SEASON PAGES: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(1 if failures else 0)

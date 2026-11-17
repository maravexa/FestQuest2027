extends Node
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var failures := 0
var records: Array = []
func check(ok: bool, label: String) -> void:
 print(("PASS " if ok else "FAIL ")+label)
 if not ok: failures += 1
func frames(count := 20) -> void:
 for _i: int in count: await get_tree().process_frame
func _ready() -> void:
 if not Guard.require_isolated("Core achievement rendering") or DisplayServer.get_name()=="headless": AudioMgr.request_quit(2); return
 run.call_deferred()
func accept(button: Button) -> void:
 button.grab_focus()
 var event := InputEventAction.new()
 event.action=&"ui_accept"
 event.pressed=true
 Input.parse_input_event(event)
 await frames(2)
 event=InputEventAction.new()
 event.action=&"ui_accept"
 event.pressed=false
 Input.parse_input_event(event)
 await frames(2)
func capture(name: String) -> void:
 await RenderingServer.frame_post_draw
 var output := OS.get_environment("TCG_CONFORMANCE_CAPTURE_DIR")
 get_viewport().get_texture().get_image().save_png(output.path_join(name+".png"))
func run() -> void:
 ProfileMgr.create_profile("Achievement art review", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
 for id: StringName in [&"first_blood", &"bewitched", &"core_earn_1000", &"arena_campaign_win"]: AchievementMgr.force_unlock(id)
 ProfileMgr.set_profile_picture(&"achievement:sabrina")
 check(ProfileMgr.get_picture_source_texture(&"achievement:sabrina")==AchievementMgr.get_icon_texture(&"bewitched"),"legacy avatar alias resolves replacement art")
 for dimensions: Vector2i in [Vector2i(1920,1080),Vector2i(1280,720),Vector2i(1024,768),Vector2i(1024,600),Vector2i(915,412)]:
  get_window().size=dimensions
  get_window().content_scale_size=Vector2i(1920,1080)
  for enlarged: bool in [false,true]:
   UITextStandard._min_physical_px_cache=24.0 if enlarged else 12.0
   var view: PlayerProfileController = load("res://icons_tcg/scenes/player_profile.tscn").instantiate()
   add_child(view)
   await frames()
   view._tab_buttons[2].pressed.emit()
   await frames(35)
   var panel: ProfileAchievementsPanel = view._tab_pages[2]
   check(panel.is_visible_in_tree() and panel._tab_buttons.has(&"core"),"production profile exposes Core filter")
   check(panel._tab_buttons.has(&"mod:iconic_elements"),"Elements retains a separate category")
   await accept(panel._tab_buttons[&"core"])
   await frames()
   check(panel._filter==&"core" and panel._list_column.get_child_count()==10,"Core filter has precisely its own milestones")
   check(get_viewport().get_visible_rect().encloses(panel.get_global_rect()),"achievement page stays in production viewport")
   var first: Button = panel._list_column.get_child(0)
   var labels := first.find_children("*", "Label", true, false)
   var description: Label = labels[-1]
   check(description.get_theme_font_size("font_size")==UITextStandard.size_for(UITextStandard.Role.BODY,description,1.0,20),"achievement prose follows responsive BODY role")
   check(first.get_global_rect().grow(1).encloses(description.get_global_rect()),"wrapped description fits its row")
   var tab: Button = panel._tab_buttons[&"core"]
   tab.grab_focus()
   var scroll: ScrollContainer = tab.get_parent().get_parent()
   check(scroll.follow_focus,"controller focus follows the filter strip")
   records.append({"window":str(dimensions),"logical":str(get_viewport().get_visible_rect().size),"enlarged":enlarged,"panel":str(panel.size),"row":str(panel._list_column.get_child(0).size)})
   var key := "%dx%d_%s"%[dimensions.x,dimensions.y,"large" if enlarged else "normal"]
   await capture("core-profile-"+key)
   panel._tab_buttons[&"icons_tcg"].pressed.emit()
   await frames()
   await capture("tcg-profile-"+key)
   var popup := AchievementPopup.new()
   add_child(popup)
   var milestone: Dictionary = AchievementMgr._roster_entry(&"core_earn_1000")
   popup._enqueue({"kind":"achievement","title":milestone.title,"description":milestone.description,"texture":AchievementMgr.get_icon_texture(&"core_earn_1000")})
   await frames(30)
   check(popup._active_wrapper != null and get_viewport().get_visible_rect().encloses(popup._active_wrapper.get_global_rect()),"actual popup reserves wrapped role text within viewport")
   var popup_labels := popup._active_wrapper.find_children("*","Label",true,false)
   var popup_description: Label = popup_labels[-1]
   check(popup._active_wrapper.get_global_rect().grow(1).encloses(popup_description.get_global_rect()),"production long milestone description fits popup")
   if dimensions==Vector2i(915,412) and enlarged: check(popup_description.get_line_count()>=2,"long milestone wraps in handheld popup")
   await capture("achievement-popup-"+key)
   popup.queue_free()

   view.queue_free()
   await frames(4)
 # Actual display-size review surface, using production row and profile-picture texture resolvers.
 get_window().size=Vector2i(1280,720)
 get_window().content_scale_size=Vector2i(1280,720)
 var surface := VBoxContainer.new()
 surface.set_anchors_preset(Control.PRESET_FULL_RECT)
 add_child(surface)
 surface.add_child(AchievementButton.build("Pocket Change","Earn 1,000 copper in Doubloons from qualified gameplay",true,110,AchievementMgr.get_icon_texture(&"core_earn_1000"),"Core"))
 var row := HBoxContainer.new()
 surface.add_child(row)
 for side: int in [32,48,72,90,160,512]:
  var icon := TextureRect.new()
  icon.texture=ProfileMgr.get_picture_source_texture(&"achievement:sabrina")
  icon.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
  icon.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
  icon.custom_minimum_size=Vector2(side,side)
  row.add_child(icon)
 await frames()
 await capture("achievement-actual-sizes")
 surface.queue_free()
 var file := FileAccess.open(OS.get_environment("TCG_CONFORMANCE_CAPTURE_DIR").path_join("layout.json"),FileAccess.WRITE)
 file.store_string(JSON.stringify(records,"\t"));file.close()
 print("CORE ACHIEVEMENTS RENDERED: %s (%d failures)"%["PASS" if failures==0 else "FAIL",failures])
 AudioMgr.request_quit(0 if failures==0 else 1)

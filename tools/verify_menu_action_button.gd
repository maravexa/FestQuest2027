extends Node
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var checks := 0
var failures := 0
var activations: Array = []
var sounds: Array = []
func check(ok: bool, label: String) -> void:
 checks += 1; print(("PASS " if ok else "FAIL ")+label)
 if not ok: failures += 1
func frames(n := 5) -> void:
 for i in n: await get_tree().process_frame
func mouse(at: Vector2, down: bool) -> void:
 var motion := InputEventMouseMotion.new(); motion.position=at; motion.global_position=at; get_viewport().push_input(motion,true)
 var event := InputEventMouseButton.new(); event.button_index=MOUSE_BUTTON_LEFT; event.position=at; event.global_position=at; event.pressed=down
 get_viewport().push_input(event, true)
 await frames(2)
func click(button: Button) -> void:
 var at := button.get_global_rect().get_center()
 await mouse(at,true); await mouse(at,false)
func _ready() -> void:
 if not Guard.require_isolated("Menu action button"): AudioMgr.request_quit(2); return
 run.call_deferred()
func run() -> void:
 var host := Control.new(); host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); add_child(host)
 var button := MenuActionButton.make("ACTION",func():activations.append("action"),{"click_handler":func(id):sounds.append(id),"min_width":380})
 host.add_child(button); button.position=Vector2(100,100); button.size=Vector2(460,64)
 await frames()
 check(button.alignment==HORIZONTAL_ALIGNMENT_CENTER and button.focus_mode==Control.FOCUS_ALL,"native centered focusable defaults")
 var badge := Label.new(); badge.text="12345"; var icon := ColorRect.new(); icon.custom_minimum_size=Vector2(24,24)
 check(button.set_start_widget(badge) and button.set_end_widget(icon),"fresh end widgets transfer ownership")
 await frames()
 var normal := button.get_theme_stylebox("normal")
 check(normal.content_margin_left==normal.content_margin_right and normal.content_margin_left>badge.get_combined_minimum_size().x,"unequal widgets reserve symmetric text margins")
 check(badge.mouse_filter==Control.MOUSE_FILTER_IGNORE and badge.focus_mode==Control.FOCUS_NONE,"passive badges cannot steal touch or focus")
 var owned := Label.new(); host.add_child(owned)
 check(not button.set_start_widget(owned) and owned.get_parent()==host and button._start_widget==badge,"foreign-owned widget rejection preserves both owners")
 await click(button)
 check(activations.size()==1 and sounds==[&"ui_click"],"native mouse release activates once with one resolved click")
 await mouse(button.get_global_rect().get_center(),true); await mouse(Vector2(900,900),false)
 check(activations.size()==1 and sounds.size()==1,"release outside cancels action and audio")
 button.disabled=true; await click(button)
 check(activations.size()==1 and sounds.size()==1,"disabled native button has no action or sound")
 button.disabled=false; button.grab_focus(); await frames()
 var event := InputEventAction.new(); event.action=&"ui_accept"; event.pressed=true; get_viewport().push_input(event,true)
 event=InputEventAction.new(); event.action=&"ui_accept"; event.pressed=false; get_viewport().push_input(event,true); await frames()
 check(activations.size()==2 and sounds.size()==2,"controller accept follows native activation and single audio hook")
 button.configure({"sound_enabled":false}); await click(button)
 check(activations.size()==3 and sounds.size()==2,"runtime sound opt-out keeps action")
 button.configure({"sound_enabled":true}); var other:=Control.new();host.add_child(other);button.reparent(other);await frames(); await click(button)
 check(activations.size()==4 and sounds.size()==3,"re-enable and reparent do not duplicate audio hook")
 button.text="CLOSE"; await frames(); await click(button)
 check(button.effective_intent()==MenuActionButton.Intent.CLOSE and sounds.back()==&"ui_back","close label refreshes red semantic and back sound")
 var red:Color=(button.get_theme_stylebox("normal") as StyleBoxFlat).bg_color
 check(red.r>red.g*2 and red.r>red.b*2,"close action retains red fill")
 button.text="MOD SETTINGS"; await frames()
 var orange:Color=(button.get_theme_stylebox("normal") as StyleBoxFlat).border_color
 check(button.effective_intent()==MenuActionButton.Intent.MOD and orange.r>orange.g and orange.g>orange.b,"mod words select orange semantic")
 var changed:=UIThemeMgr.get_theme(&"tcg_menu").duplicate(true) as UITheme
 changed.bg_cell=Color(0,0,1);UIThemeMgr.preview_theme(changed);await frames()
 check((button.get_theme_stylebox("normal") as StyleBoxFlat).border_color==MenuStyle.MOD_ORANGE,"live context theme preserves orange semantics")
 UIThemeMgr.revert_to_committed(&"tcg_menu");await frames()
 button.text="MODE";await frames()
 check(button.effective_intent()==MenuActionButton.Intent.CONTEXT,"mode label is not mistaken for a mod action")
 button.configure({"alignment":HORIZONTAL_ALIGNMENT_LEFT,"click_sound":&"ui_confirm"});await click(button)
 check(button.alignment==HORIZONTAL_ALIGNMENT_LEFT and sounds.back()==&"ui_confirm","alignment and audio overrides work")
 # Default route also reaches the real sound owner, without custom-handler duplication.
 var heard:Array=[];var listener:=func(id,_stream,_voice):heard.append(id)
 AudioMgr.sfx_started.connect(listener)
 button.configure({"click_handler":Callable(),"click_sound":&"ui_back"});await get_tree().create_timer(.15).timeout;await click(button)
 check(heard==[&"ui_back"],"default adapter dispatches one real SFX")
 AudioMgr.sfx_started.disconnect(listener)
 button.configure({"click_handler":func(id):sounds.append(id),"click_sound":&"ui_click"})
 var before_actions:=activations.size();var before_sounds:=sounds.size()
 Input.emulate_mouse_from_touch=true
 var at:=get_viewport().get_final_transform()*button.get_global_rect().get_center()
 var tap:=InputEventScreenTouch.new();tap.index=0;tap.pressed=true;tap.position=at;Input.parse_input_event(tap);await frames(2)
 tap=InputEventScreenTouch.new();tap.index=0;tap.pressed=false;tap.position=at;Input.parse_input_event(tap);await frames(3)
 check(activations.size()==before_actions+1 and sounds.size()==before_sounds+1,"emulated native finger tap activates once with one sound")
 before_actions=activations.size();before_sounds=sounds.size()
 button.grab_focus();await frames()
 var pad:=InputEventJoypadButton.new();pad.button_index=JOY_BUTTON_A;pad.pressed=true;Input.parse_input_event(pad);await frames(2)
 pad=InputEventJoypadButton.new();pad.button_index=JOY_BUTTON_A;pad.pressed=false;Input.parse_input_event(pad);await frames()
 check(activations.size()==before_actions+1 and sounds.size()==before_sounds+1,"joypad accept button follows the native focus path")
 var mapped:=InputMap.action_get_events(&"ui_accept").size()
 preload("res://shared/ui/menu_input_defaults.gd").ensure_pad_defaults()
 check(InputMap.action_get_events(&"ui_accept").size()==mapped,"pad fallback initialization is idempotent")
 var prior:=InputMap.action_get_events(&"ui_accept");InputMap.action_erase_events(&"ui_accept")
 var custom:=InputEventJoypadButton.new();custom.button_index=JOY_BUTTON_X;custom.device=-1;InputMap.action_add_event(&"ui_accept",custom)
 preload("res://shared/ui/menu_input_defaults.gd").ensure_pad_defaults()
 check(InputMap.action_get_events(&"ui_accept").size()==1 and InputMap.action_has_event(&"ui_accept",custom),"explicit pad binding is preserved without fallback A")
 InputMap.action_erase_events(&"ui_accept")
 for saved:InputEvent in prior:InputMap.action_add_event(&"ui_accept",saved)
 var late:=Button.new();badge.add_child(late);await frames()
 check(late.mouse_filter==Control.MOUSE_FILTER_IGNORE and late.focus_mode==Control.FOCUS_NONE,"late widget descendants stay passive")
 late.queue_free();button.configure({"max_widget_width":80});badge.text="A very long counter and detail label";await frames()
 check(button._start.size.x<=80 and button.get_theme_stylebox("normal").content_margin_left==button.get_theme_stylebox("normal").content_margin_right,"long widget content stays bounded and keeps text centered")
 host.queue_free();await frames()
 print("MENU ACTION BUTTON: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(1 if failures else 0)

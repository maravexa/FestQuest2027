extends Node
## Propagate real tree notifications: direct handler calls miss Node's child lock.
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const Battle = preload("res://mods/iconic_elements/scripts/battle_view.gd")
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
class Owner:
 extends "res://mods/iconic_elements/scripts/menu.gd"
 func _ready() -> void: pass
var failures := 0
var checks := 0
var catalog
var deck: Array = []
func check(ok: bool, label: String) -> void:
 checks += 1
 if not ok:
  failures += 1
  push_error(label)
func _ready() -> void:
 if not Guard.require_isolated("Resume lifecycle"):
  AudioMgr.request_quit(2)
  return
 run.call_deferred()
func settle(view) -> void:
 var until := Time.get_ticks_msec() + 10000
 while view.is_presenting_actions() and Time.get_ticks_msec() < until:
  await get_tree().process_frame
 check(not view.is_presenting_actions(), "causal presentation completes without dropping events")
func state(side: int):
 var m = Match.new()
 m.start(catalog.cards, [deck, deck], [6, 6], 97, side)
 for i in 3:
  m.sandbox_edit({"operation":"spawn", "side":side, "zone":"creature", "slot":i, "code":1901})
 return m
func mount(m, side: int):
 var view = Battle.new()
 view.configure(catalog, m, side, true)
 add_child(view)
 return view
func cycle(view, paused_only: bool = false) -> void:
 var hash_before: int = view.engine.state_hash
 var rev_before: int = view.engine.revision
 if not paused_only:
  get_tree().root.propagate_notification(NOTIFICATION_WM_GO_BACK_REQUEST)
  check(view.is_match_paused(), "Android Back closes the pause gate synchronously")
  get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
 get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_PAUSED)
 check(view.is_match_paused(), "pause gate closes before deferred modal mount")
 get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_RESUMED)
 get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_IN)
 await get_tree().process_frame
 await get_tree().process_frame
 var pause = view._pause_overlay
 check(is_instance_valid(pause) and view.is_ancestor_of(pause) and pause.is_visible_in_tree(), "resumed menu is mounted and visible")
 if not is_instance_valid(pause) or not pause.is_inside_tree():
  return
 if DisplayServer.get_name() != "headless":
  await RenderingServer.frame_post_draw
  get_viewport().get_texture().get_image().save_png(OS.get_environment("PARITY_PCM_DIR").get_base_dir() + "/resumed-menu.png")
 check(pause.get_global_rect().size.x > 0 and pause.get_global_rect().size.y > 0, "pause menu has an input surface")
 var count := 0
 for child in view.find_children("*", "PauseOverlay", true, false):
  if child is PauseOverlay: count += 1
 check(count == 1, "focus and pause notifications coalesce to one menu")
 view._combat_log._exit_btn.pressed.emit()
 check(view._pause_overlay == pause, "X retains the accessible menu without stacking")
 check(view.engine.state_hash == hash_before and view.engine.revision == rev_before, "background/resume does not mutate rules or RNG")
 pause._resume_btn.pressed.emit()
 await get_tree().process_frame
 check(not view.is_match_paused(), "Resume releases the local AI gate")
func run() -> void:
 ProfileMgr.create_profile("Resume foresight", "res://icons_tcg/data/test/test_player_deck.tres")
 catalog = Catalog.new()
 catalog.rebuild(CardDatabase.get_all_cards())
 var collection = preload("res://mods/iconic_elements/scripts/collection_service.gd").new()
 collection.configure(catalog)
 check(collection.choose_starter(6) == OK, "profile-backed resume fixture")
 var oracle = preload("res://mods/iconic_elements/scripts/oracle_service.gd").new()
 oracle.configure(catalog)
 check(oracle.claim().get("fresh", false), "resume fixture earns vision")
 deck.resize(40)
 deck.fill("etg_v_1600")
 for side in [0, 1]:
  for quality in [0, 3]:
   MiniGameSettings.set_video(&"iconic_elements", &"particle_quality", quality)
   var m = state(side)
   var v = mount(m, side)
   await get_tree().process_frame
   await settle(v)
   check(m.end_turn(side, -1), "natural attack turn resolves")
   v.refresh()
   await get_tree().process_frame
   for repeat in 3:
    await cycle(v, repeat == 1)
   await settle(v)
   check(v._last_event_id == m.event_sequence, "resume retains the native event watermark")
   # Explicit escape and orphan recovery are independent of turn ownership.
   v._pause_overlay = PauseOverlay.new()
   check(not v.is_match_paused(), "an orphan is never an AI pause gate")
   v._combat_log._exit_btn.pressed.emit()
   check(v._pause_overlay.is_inside_tree(), "X replaces an orphan menu")
   v._pause_overlay._resume_btn.pressed.emit()
   await get_tree().process_frame
   var escape := InputEventAction.new()
   escape.action = &"ie_pause"
   escape.pressed = true
   v._input(escape)
   check(is_instance_valid(v._pause_overlay) and v._pause_overlay.is_inside_tree(), "escape opens after resume")
   var exits: Array = []
   v.exit_requested.connect(func(): exits.append(true))
   v._pause_overlay.quit_requested.emit()
   check(exits.size() == 1, "Quit remains reachable after lifecycle cycles")
   v.queue_free()
   await get_tree().process_frame
 # Real owner AI coroutine, repeated matches, identical native final state to control.
 for repeat in 2:
  var control = state(1)
  control.ai_turn()
  var m = state(1)
  var owner = Owner.new()
  add_child(owner)
  owner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
  var v = Battle.new()
  v.configure(catalog, m, 0, true)
  owner.catalog = catalog
  owner.match_state = m
  owner._overlay = v
  owner.add_child(v)
  await get_tree().process_frame
  await settle(v)
  owner._begin_ai_if_needed()
  await cycle(v)
  check(oracle.vision_remaining() == 6 - repeat, "pause/resume consumes no additional foresight")
  var until := Time.get_ticks_msec() + 15000
  while owner._play_pending and Time.get_ticks_msec() < until:
   await get_tree().process_frame
  check(not owner._play_pending and m.turn == 0, "opponent coroutine completes after background/resume")
  check(m.state_hash == control.state_hash, "resumed AI preserves uninterrupted final state and RNG")
  await settle(v)
  # Pending notification work must not attach a modal after scene exit.
  get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
  owner.queue_free()
  await get_tree().process_frame
  await get_tree().process_frame
 print("RESUME LIFECYCLE: %d checks, %d failures" % [checks, failures])
 AudioMgr.request_quit(0 if failures == 0 else 1)

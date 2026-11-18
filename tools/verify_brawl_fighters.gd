extends RefCounted
const Catalog=preload("res://icon_brawl/data/ib_fighter_catalog.gd")
const Library=preload("res://icon_brawl/data/ib_fighter_library.gd")
var failures:=0
var checks:=0
func check(ok: bool, label: String) -> void:
 checks+=1
 if not ok:failures+=1;push_error(label)
func run(host: Node) -> int:
 ProfileMgr.create_profile("Fighter authoring fixture","res://shared/data/decks/s25_starter_decks/trashfighters.tres")
 var card: CardDefinition
 for candidate: CardDefinition in CardDatabase.get_all_cards():
  if candidate.card_class==Constants.CardClass.ICON and candidate.season==Constants.Season.S25:card=candidate;break
 check(card!=null,"Source Icon available")
 CardCollectionMgr.add_card(card.id,"verification")
 IconBrawlSaveManager.set_deck([card.id])
 for archetype: String in Catalog.ARCHETYPES:
  var data:=Catalog.create(str(card.id),archetype)
  check(Catalog.errors(data).is_empty(),"Complete preset " + archetype)
  for slot: String in Catalog.slots():
   var move:=Catalog.resolve(data,slot)
   check(IBMoveLibrary.validation_errors(move).is_empty(),"Valid contextual preset " + slot)
 var data:=Catalog.create(str(card.id),"zoner")
 data.id="fixture_zoner";data.name="Fixture Zoner";data.ability="extra_jump"
 check(Library.save(data),"Save profile fighter")
 var loaded:=Library.get_definition(data.id)
 check(loaded==data,"Reload exact fighter definition")
 var saved_bytes:=FileAccess.get_file_as_bytes(Library.path())
 var broken:=FileAccess.open(Library.path(),FileAccess.WRITE);broken.store_string("{broken");broken.close()
 check(not Library.save(data) and FileAccess.get_file_as_string(Library.path())=="{broken","Corrupt save is preserved instead of overwritten")
 var restore:=FileAccess.open(Library.path(),FileAccess.WRITE);restore.store_buffer(saved_bytes);restore.close()
 check(Library.save(data) and FileAccess.file_exists(Library.path()+".bak"),"Successful replacement preserves last-good backup")
 loaded.name="Changed caller copy"
 check(Library.get_definition(data.id).name==data.name,"Library returns detached snapshots")
 var imported:=Library.import_json(JSON.stringify(data))
 check(not imported.is_empty() and imported.id!=data.id,"Import collision produces fresh ID")
 check(not Library.import_json("{oops").size(),"Malformed import rejected")
 var invalid:=data.duplicate(true);invalid.moves["0:0:0"].preset="projectile"
 check(not Catalog.errors(invalid).is_empty(),"Incompatible slot rejected")
 invalid=data.duplicate(true);invalid.run_scale=INF
 check(not Library.save(invalid),"Nonfinite tuning rejected")
 invalid=data.duplicate(true);invalid.moves["0:0:0"].hit_sound="../../bad"
 check(not Catalog.errors(invalid).is_empty(),"Cue paths rejected")
 check(not Library.import_json(" ".repeat(Library.MAX_BYTES+1)).size(),"Oversized import rejected")
 var m:=IBMatchController.new();host.add_child(m)
 m.setup({"training":true,"fighter_id":card.id,"opponent_id":card.id,"fighter_definition":data})
 m.set_physics_process(false)
 var player: IBFighter=m._fighters[0]
 var foe: IBFighter=m._fighters[1]
 check(player.fighter_definition.id==data.id and player._max_jumps==3,"Runtime applies definition/passive")
 var configured_speed:=player._run_speed
 check(not player.configure_fighter(data) and player._run_speed==configured_speed,"Reconfiguration cannot compound fighter modifiers")
 data.moves["1:2:0"].preset="burst"
 check(player.fighter_definition.moves["1:2:0"].preset=="charge_shot","Match definition immutable from editor changes")
 player.set_physics_process(false);foe.set_physics_process(false)
 player.global_position=Vector3(0,1,0);foe.global_position=Vector3(5,1,0)
 foe._iframe_time=0
 player._set_facing(1);player.add_meter(100)
 await host.get_tree().physics_frame
 player._begin_attack(IBFighter.AttackKind.SPECIAL,IBFighter.AttackDir.SIDE)
 player._update_charge(0.016)
 player._update_attack_state(0.19)
 check(m._projectiles.size()==1 and player.live_hitbox.is_empty(),"Projectile move creates authoritative projectile only")
 for i: int in 24:await host.get_tree().physics_frame
 check(foe.damage_model.damage_percent>0,"Projectile resolves damage on contact")
 var before:=foe.damage_model.damage_percent
 for i: int in 8:await host.get_tree().physics_frame
 check(foe.damage_model.damage_percent==before,"Projectile connects once")
 var hb: Dictionary={"world_pos":Vector3.ZERO,"radius":0.5,"strength":5.0,"knock_dir":Vector3.RIGHT,"knock_scale":1.0,"kind":2,"element":5,"priority":1}
 for i: int in 8:m.spawn_projectile(player,hb)
 check(m._projectiles.size()<=4,"Projectile workload capped per fighter")
 m._reset_training();await host.get_tree().process_frame
 check(m._projectiles.is_empty(),"Training reset clears projectile ownership")
 var multi:=Catalog.create(str(card.id),"rushdown")
 var second:=IBFighter.new();m._vp.add_child(second);second.setup(card,false,m,m._stage);second.configure_fighter(multi);second.set_physics_process(false)
 second._start_swing(Catalog.resolve(multi,"0:2:0"),0,0)
 second._update_attack_state(0.16);second.mark_hit(foe)
 check(second.has_hit_this_swing(foe),"Pulse records victim")
 second._update_attack_state(second._current_move.active / float(second._current_move.hit_count) + 0.01)
 check(not second.has_hit_this_swing(foe),"Next authored pulse re-arms hit registry")
 var speed:=player._run_speed
 var heavy:=IBFighter.new();m._vp.add_child(heavy);heavy.setup(card,false,m,m._stage);heavy.configure_fighter(Catalog.create(str(card.id),"heavy"));heavy.set_physics_process(false)
 check(heavy._run_speed<speed and heavy.damage_model._weight>player.damage_model._weight,"Heavy differs in mobility and weight")
 var editor = load("res://icon_brawl/scripts/ui/ib_fighter_editor.gd").new()
 host.add_child(editor)
 editor.draft=Library.get_definition("fixture_zoner")
 for page: int in 4:editor._page=page;editor._render();await host.get_tree().process_frame
 check(editor.draft.moves.size()==18,"Editor retains complete slots across pages")
 for i: int in 7:
  var extra:=Library.get_definition("fixture_zoner");extra.id="extra_"+str(i);extra.name="Saved variant "+str(i)
  check(Library.save(extra),"Save paged library entry")
 editor._saved_page=0;editor._reload_saved()
 check(editor._saved.item_count==7,"Saved-fighter page is bounded")
 editor._saved_page=1;editor._reload_saved()
 check(editor._saved.item_count==3,"Remaining saved fighters reachable without scrolling")
 # Particle variants reuse both shared companion visuals and CPU emitters, with Off gating allocation.
 var previous_quality: Variant=MiniGameSettings._video[&"brawl"][&"particle_quality"]
 MiniGameSettings._video[&"brawl"][&"particle_quality"]=0
 var particle_count:=m._particle_layer.get_child_count()
 m._present_particle(Vector3(0,1,0),5,"common_dust_impact")
 check(m._particle_layer.get_child_count()==particle_count,"Particle Off does not allocate authored effects")
 MiniGameSettings._video[&"brawl"][&"particle_quality"]=3
 for preset_id: String in ["common_dust_impact","common_lightning_bolt"]:
  m._present_particle(Vector3(0,1,0),5,preset_id)
 check(m._particle_layer.get_child_count()>=particle_count+2,"Emitter and lightning companion presets supported")
 MiniGameSettings._video[&"brawl"][&"particle_quality"]=previous_quality
 editor._test();await host.get_tree().physics_frame
 check(editor._match!=null and editor._match._run.practice,"Unsaved preview uses practice runtime")
 editor._end_test();editor.queue_free();m.queue_free()
 await host.get_tree().process_frame
 # Proposed two-finger acceptance regression: release orders, cancellation, pause/focus reset.
 var touch = load("res://icon_brawl/scripts/input/ib_touch_controls.gd").new()
 host.add_child(touch);touch.setup([],{});touch.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT);touch.size=Vector2(960,540);touch.visible=true
 for order: bool in [false,true]:
  _touch(touch,10,true,Vector2(260,450));_touch(touch,11,true,Vector2(720,385))
  check(Input.is_action_pressed(&"brawl_move_right") and Input.is_action_pressed(&"brawl_attack_weak"),"Movement and attack have separate fingers")
  _touch(touch,11 if order else 10,false,Vector2.ZERO)
  check(Input.is_action_pressed(&"brawl_move_right") if order else Input.is_action_pressed(&"brawl_attack_weak"),"First release preserves other finger")
  _touch(touch,10 if order else 11,false,Vector2.ZERO)
  check(not Input.is_action_pressed(&"brawl_move_right") and not Input.is_action_pressed(&"brawl_attack_weak"),"Both release orders clear input")
 _touch(touch,10,true,Vector2(260,450));_touch(touch,11,true,Vector2(720,385))
 var canceled:=InputEventScreenTouch.new();canceled.index=11;canceled.pressed=false;canceled.canceled=true;touch._input(canceled)
 check(not Input.is_action_pressed(&"brawl_attack_weak") and Input.is_action_pressed(&"brawl_move_right"),"Canceled attack preserves movement owner")
 touch.set_enabled(false)
 check(not Input.is_action_pressed(&"brawl_move_right"),"Pause clears interrupted movement")
 touch.visible=true;touch._enabled=true
 _touch(touch,10,true,Vector2(260,450));_touch(touch,11,true,Vector2(720,385))
 touch._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
 check(not Input.is_action_pressed(&"brawl_move_right") and not Input.is_action_pressed(&"brawl_attack_weak"),"Focus interruption clears both fingers")
 for canceled_finger: int in [10,11]:
  touch.visible=true;touch._enabled=true
  _touch(touch,10,true,Vector2(260,450));_touch(touch,11,true,Vector2(720,385))
  var cancel:=InputEventScreenTouch.new();cancel.index=canceled_finger;cancel.pressed=false;cancel.canceled=true;touch._input(cancel)
  check(not Input.is_action_pressed(&"brawl_move_right") if canceled_finger==10 else not Input.is_action_pressed(&"brawl_attack_weak"),"Canceled finger releases its own action")
  check(Input.is_action_pressed(&"brawl_attack_weak") if canceled_finger==10 else Input.is_action_pressed(&"brawl_move_right"),"Canceled finger preserves other owner")
  touch.reset()
 _touch(touch,10,true,Vector2(260,450));_touch(touch,11,true,Vector2(720,385))
 touch.queue_free();await host.get_tree().process_frame
 check(not Input.is_action_pressed(&"brawl_move_right") and not Input.is_action_pressed(&"brawl_attack_weak"),"Teardown releases both interrupted fingers")
 var original_path:=Library.path()
 ProfileMgr.create_profile("Other fighter fixture","res://shared/data/decks/s25_starter_decks/trashfighters.tres")
 check(Library.path()!=original_path and Library.definitions().is_empty(),"Fighters isolated by profile")
 print("BRAWL FIGHTERS: %d checks; %d failures" % [checks,failures])
 return failures

func _touch(control: Control, finger: int, pressed: bool, pos: Vector2) -> void:
 var event:=InputEventScreenTouch.new();event.index=finger;event.pressed=pressed;event.position=pos
 control._input(event)

extends Node
const AV = preload("res://mods/iconic_elements/scripts/semantic_av.gd")
const Policy = preload("res://mods/iconic_elements/scripts/ability_audio_policy.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const Battle = preload("res://mods/iconic_elements/scripts/battle_view.gd")
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var checks := 0
var failures := 0
var heard: Array = []
func check(ok: bool, label: String) -> void:
 checks += 1
 if not ok:
  failures += 1
  push_error("Ability audio coverage: " + label)
func started(id, stream, voice):
 heard.append({"id":str(id),"offset":stream.get_meta("original_placement",0),"owner":voice.get_meta("sfx_owner",0)})
func _ready():
 if not Guard.require_isolated("Ability audio coverage"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run():
 check(AV.private_enabled(), "private-only fixture")
 AudioMgr.sfx_started.connect(started)
 var catalog := Catalog.new();catalog.rebuild(CardDatabase.get_all_cards())
 var skills := {};var offsets := {};var bindings := 0
 for card: Dictionary in catalog.cards.values():
  for group: Dictionary in card.get("skills", []):
   for skill: Dictionary in group.get("skills", []):
    bindings += 1;skills[skill.id] = true
    var offset := Policy.donor(str(skill.id),int(card.element))
    check(offset > 0, "%s/%s has deliberate donor" % [card.id,skill.id])
    offsets[offset] = true
 check(bindings == 477 and skills.size() == 143, "finite catalog denominator")
 for offset in offsets:
  var row := {}
  for candidate: Dictionary in AV.Placements.ROWS:
   if int(candidate.offset) == int(offset):row = candidate
  check(not row.is_empty(), "placement exists %s" % offset)
  var stream := AV.placement_stream(row)
  check(stream != null and stream.get_meta("original_sha256", "") == AV.HASHES.SHA256[str(row.sound_id)], "verified original segment %s" % offset)
  check(stream != null and stream.get_length() > 0, "nonempty prepared segment")
 var card := {"element":4,"code":1401}
 var resolved := {"type":"ability_resolved","skill_id":"platearmor","source_uid":40,"audio_span_start":0,"observation_sequence":2,"audio_changed":true,"presentation_id":"9:1"}
 check(AV.enhancement_offset(resolved,card,[],{}) > 0,"silent effective buff enhanced")
 var authored := {"type":"semantic_av","semantic":"cure","observation_sequence":1,"source_uid":40}
 check(AV.enhancement_offset(resolved,card,[authored],{}) == 0,"authored related cue suppresses duplicate")
 resolved.audio_changed=false
 check(AV.enhancement_offset(resolved,card,[],{}) == 0,"guarded passive no-op silent")
 check(AV.enhancement_offset(resolved,card,[{"type":"ability_used","source_uid":40}],{}) > 0,"accepted no-op cast acknowledged")
 var nova: Dictionary = catalog.cards["etg_v_1107"]
 var nova_resolution := {"type":"ability_resolved","skill_id":"nova","source_uid":40,"audio_span_start":0,"observation_sequence":12,"audio_changed":true,"presentation_id":"9:1"}
 check(AV.enhancement_offset(nova_resolution,nova,[{"type":"play","source_uid":40}],catalog.cards)==0,"authored global spell-play sequence suppresses borrowed cue")
 var deck: Array=[];deck.resize(40);deck.fill("etg_v_1600")
 for side in [0,1]:
  var model:=Match.new();check(model.start(catalog.cards,[deck,deck],[6,6],97,side),"native start")
  check(model.sandbox_edit({"operation":"spawn","side":side,"zone":"creature","slot":0,"code":1901}),"generator fixture")
  var board:=Battle.new();board.configure(catalog,model,side,true);add_child(board)
  await get_tree().process_frame;await board.wait_for_presentations();heard.clear()
  check(model.end_turn(side),"real turn resolution")
  board.refresh();await get_tree().process_frame;await board.wait_for_presentations()
  var boundaries:=model.events.filter(func(e):return str(e.get("type",""))=="ability_resolved")
  check(not boundaries.is_empty(),"native completion boundaries survive model")
  check(boundaries.any(func(e):return str(e.get("skill_id",""))=="quanta"),"generator actual trigger captured")
  check(not heard.is_empty(),"turn dispatch starts real original voices")
  var count:=heard.size()
  for ignored in 4:board.refresh();await get_tree().process_frame
  check(heard.size()==count,"refresh does not repeat sounds")
  var owner:=board.get_instance_id()
  for index in 24:
   AV.play_enhancement({"enhancement_offset":6157595,"audio_owner":owner,"presentation_id":"cap:%d"%index,"source_uid":40,"skill_id":"platearmor"})
  check(AV._enhancement_voices[owner].size()<=16,"borrowed voices bounded independently")
  AV.cancel_owner(owner)
  check(not AV._enhancement_voices.has(owner),"cancel clears enhancement voices")
  board.queue_free();await get_tree().process_frame
 print("ABILITY AUDIO COVERAGE: ",checks," checks; ",failures," failures; ",bindings," bindings / ",skills.size()," skills")
 AudioMgr.request_quit(0 if failures==0 else 1)

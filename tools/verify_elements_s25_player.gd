extends Node
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Catalog=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd")
const Collection=preload("res://mods/iconic_elements/scripts/seasons/s25_collection.gd")
const View=preload("res://mods/iconic_elements/scripts/seasons/s25_collection_view.gd")
const Code=preload("res://mods/iconic_elements/scripts/seasons/s25_deck_code.gd")
const Draft=preload("res://mods/iconic_elements/scripts/seasons/s25_deck_draft.gd")
const Battle=preload("res://mods/iconic_elements/scripts/seasons/s25_battle_view.gd")
const Match=preload("res://mods/iconic_elements/scripts/seasons/s25_match.gd")
const Effects=preload("res://mods/iconic_elements/scripts/seasons/s25_effects.gd")
const Adapter=preload("res://mods/iconic_elements/scripts/card_adapter.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
 checks+=1
 print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func _ready()->void:
 if not Guard.require_isolated("S25 player controls"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run()->void:
 ProfileMgr.create_profile("S25 Player Test","res://icons_tcg/data/test/test_player_deck.tres")
 var catalog:=Catalog.new()
 if not catalog.error.is_empty():check(false,catalog.error);finish();return
 catalog.attach_checked_artwork()
 check(catalog.cards.values().all(func(card:Dictionary)->bool:return Adapter.has_card_art(card)),"all 197 source identities resolve packaged artwork, including Giant Skeleton")
 var collection:=Collection.new();collection.configure(catalog)
 check(collection.choose_starter(4)==OK,"own starter before editing")
 var deck:Dictionary=collection.active_deck();var clean:Dictionary={"id":str(deck.id),"name":str(deck.name),"mark":int(deck.mark),"cards":deck.cards.duplicate()}
 var encoded:String=Code.encode(catalog,clean);var decoded:Dictionary=Code.decode(catalog,encoded)
 check(encoded.begins_with("S25:1:") and decoded.get("ok",false) and decoded.deck.cards==clean.cards,"season deck code round trip")
 for malformed:String in ["", "!===", "A===", "AB==", "////", "7aCA", "8ICA", "9YCAgA=="]:
  check(not Code.decode(catalog,Code.PREFIX+malformed).get("ok",false),"malformed code rejected without native/parser errors: "+malformed)
 var unicode:Dictionary=clean.duplicate(true);unicode.name="Guild · 雪 🎵"
 check(Code.decode(catalog,Code.encode(catalog,unicode)).get("deck",{}).get("name")==unicode.name,"valid Unicode names survive strict deck code decoding")
 check(not Code.decode(catalog,"010v011g0").get("ok",false),"Original code never enters S25 by guessing its season")
 var foreign:Dictionary=JSON.parse_string(Marshalls.base64_to_utf8(encoded.trim_prefix(Code.PREFIX)));foreign.content_digest="0".repeat(64)
 check(not Code.decode(catalog,Code.PREFIX+Marshalls.utf8_to_base64(JSON.stringify(foreign))).get("ok",false),"different content digest rejects import")
 var draft:=Draft.new();check(draft.configure(catalog).get("ok",false),"new draft is read-only until editing")
 var incomplete:Dictionary=clean.duplicate(true);incomplete.cards=incomplete.cards.slice(0,3)
 check(draft.write(incomplete) and collection.active_deck().cards==clean.cards,"incomplete draft preserves owned playable deck")
 var reload:=Draft.new();var restored:Dictionary=reload.configure(catalog)
 check(restored.get("pending",false) and restored.deck==incomplete,"incomplete draft survives JSON reload")
 check(reload.write(clean,false),"clear pending draft without changing ownership")
 check(not draft.write(incomplete),"stale draft cannot overwrite a newer draft revision")
 for raw:Dictionary in catalog.cards.values():
  var definition:CardDefinition=Adapter.make_definition(raw,false)
  if raw.has("special_profile"):check(definition.get_attack_element()==Effects.ELEMENTS[raw.special_profile.damage_element],"Special wrapper preserves typed element "+str(raw.source_id))
  if raw.has("gear_profile"):check(definition.gear_ability!=null and definition.get_attack_element()==Effects.ELEMENTS[raw.gear_profile.element],"Gear wrapper preserves typed element "+str(raw.source_id))
  if raw.has("body_profile"):
   for role:String in ["attack_ability","defense_ability","passive_ability"]:
    var ability:CardAbility=definition.get(role);var expected:Variant=raw.body_profile.get(role)
    check(ability==null if expected==null else ability!=null and ability.element==Effects.ELEMENTS[expected.element] and ability.keyword_value==int(expected.keyword_value) and ability.damage_modifier==int(expected.damage_modifier),"compiled stance/passive wrapper "+str(raw.source_id)+" "+role)
  if raw.source_class=="RESOURCE":continue
  check(definition.rarity==int(raw.source_rarity) and definition.living_type=={"LIVING":Constants.LivingType.LIVING,"UNDEAD":Constants.LivingType.UNDEAD,"MECH":Constants.LivingType.MECH}[raw.life],"presentation preserves source rarity and life "+str(raw.source_id))
  check(definition.card_class=={"ICON":Constants.CardClass.ICON,"MINION":Constants.CardClass.MINION,"GEAR":Constants.CardClass.GEAR,"SPECIAL":Constants.CardClass.SPECIAL}[raw.source_class],"presentation preserves source class "+str(raw.source_id))
 var counters:Array=Adapter.status_entries({"season":"s25","elements_adaptation":true,"kind":"creature","poison":2,"frozen":3,"delayed":1,"s25":{"pips":{"Fire":3}}}).map(func(row:Dictionary)->String:return str(row.key))
 check(counters.has("poison") and counters.has("frozen") and counters.has("delayed") and counters.has("s25_fire") and not counters.has("s25_poison") and not counters.has("s25_frost"),"canonical counters and red Burn appear without duplicate source pips")
 var ui:=View.new();ui.configure(catalog,collection,"library");add_child(ui)
 for frame in 20:await get_tree().process_frame
 check(ui._inventory_browser!=null and ui._detail!=null and ui._bar!=null,"shared S25 collection components mounted")
 if ui._inventory_browser==null:ui.queue_free();finish();return
 check(ui._inventory_browser._source_cards.size()==210,"library exposes all 197 compiled base cards and 13 resources")
 ui.set_filter("kind","GEAR")
 check(ui._inventory_browser._source_cards.size()==45,"Gear filter includes all 45 authored Gear")
 ui.set_filter("kind","");ui.set_mode("deck")
 ui._select_card(str(clean.cards[0]));var before:int=ui.working_deck.cards.size();ui._remove_selected()
 check(ui.working_deck.cards.size()==before-1 and ui._dirty and collection.active_deck().cards.size()==48,"shared deck editing changes only a draft")
 ui._add_selected();ui._save_deck()
 check(collection.active_deck().cards.size()==48 and not ui._dirty,"save restores a legal owned S25 deck")
 ui._open_deck_config();await get_tree().process_frame
 check(ui._config_popup!=null and ui._controls.get_parent()==ui._config_popup.controls,"shared deck config contains S25 controls")
 ui._close_deck_config();ui.set_mode("shop");ui._select_card(str(clean.cards[0]))
 check(not ui._buy.get_meta("enabled",false) and ui._bar._doubloon_count_label.text=="0","shop and fixed header read the shared Elements balance")
 ui.queue_free();await get_tree().process_frame
 var engine:=Match.new();check(engine.start(catalog.cards,[clean.cards,catalog.starter_deck(2)],[0,0],73,0),"native battle fixture")
 engine.configure_level(catalog.level_definitions()[0])
 for step in 80:
  if engine.turn==0 and not engine.players[0].creatures.is_empty() and engine.players[0].creatures.any(func(unit:Dictionary)->bool:return true):break
  if engine.winner>=0:break
  engine.ai_step()
 var battle:=Battle.new();battle.configure(catalog,engine,0);add_child(battle)
 battle.action_requested.connect(func(action:Dictionary)->void:
  check(engine.apply_action(0,action),"production battle typed action: "+engine.error);battle.refresh())
 await get_tree().create_timer(3.4).timeout
 check(battle._sandbox!=null and not battle._sandbox.handles_ctrl_click(),"sealed battle never enters Original live-edit controls")
 check(engine.players[0].hand_cards.all(func(card:Dictionary)->bool:return card.description==catalog.cards[card.id].description),"live hand inspection keeps complete compiled rules rather than a stat summary")
 var before_state:Dictionary=engine.native_state()
 battle._sandbox.toggle_sandbox_mode()
 check(not engine.get_meta("iconic_elements_sandbox_used",false) and engine.native_state()==before_state,"debug shortcut preserves sealed rules and recovery eligibility")
 check(engine.turn==0 and not engine.players[0].creatures.is_empty(),"normal play supplies a local creature for action UI")
 if engine.turn==0 and not engine.players[0].creatures.is_empty():
  var unit:Dictionary=engine.players[0].creatures[0]
  battle._board_selected(0,int(unit.uid));await get_tree().process_frame
  check(is_instance_valid(battle._choice_popup),"selecting a creature opens the exact-action popup")
  var close_fill:Color=(battle._choice_popup._ok_button.get_theme_stylebox("normal") as StyleBoxFlat).bg_color
  check(close_fill.r>close_fill.g and close_fill.r>close_fill.b,"new S25 modal uses shared red Close treatment")
  var stance_buttons:Array=battle._choice_popup.find_children("*","Button",true,false).filter(func(button:Button)->bool:return button.text in ["ATTACK STANCE","DEFENSE STANCE"])
  check(stance_buttons.is_empty(),"refined Elements creatures have no duplicated stance controls")
  if not stance_buttons.is_empty():
   var revision:int=engine.revision;stance_buttons[0].pressed.emit();await get_tree().process_frame
   check(engine.revision==revision+1,"stance button commits exactly one native action")
  battle._navigation.active=true;battle._navigation.rebuild(battle)
  check(not battle._navigation.entries.is_empty(),"controller navigation owns current legal controls")
 battle._close_choices()
 for element:String in Effects.ELEMENTS:
  var sound:StringName=Effects.sound(element)
  check(sound==&"" if element=="NONE" else not AudioMgr.sound_path(sound).is_empty(),"typed element sound mapping: "+element)
 var view:Dictionary=engine.view_for_side(0);var remote:=Match.new();remote.receive_view(view)
 check(not remote.recovery_capability().get("ok",false) and remote.native_state().is_empty(),"remote presentation cannot become an authoritative save")
 check(not view.has("setup") and not view.has("journal") and view.players[1].hand.all(func(id:Variant)->bool:return str(id).is_empty()),"public battle view contains no opponent hand or authoritative replay input")
 battle.queue_free();await get_tree().process_frame
 await verify_grave_target(catalog)
 finish()
func verify_grave_target(catalog:RefCounted)->void:
 var regrowth_id:=""
 for card:Dictionary in catalog.cards.values():
  if card.source_id=="tf_special_regrowth":regrowth_id=card.id
 var deck:Array=[]
 for source_id:String in ["il_legion_recruit","sl_special_blood_ritual"]:
  for copy in 6:deck.append(catalog.id_for_source(source_id))
 for copy in 6:deck.append(regrowth_id)
 for copy in 6:deck.append("etg_v_1400")
 for copy in 6:deck.append("etg_v_2100")
 var engine:=Match.new()
 check(engine.start(catalog.cards,[deck,catalog.starter_deck(2)],[5,11],1,0),"grave target fixture starts with a legal base deck")
 engine.configure_level(catalog.level_definitions()[0])
 var index:=-1
 for step in 100:
  if engine.winner>=0:break
  if engine.turn==0:
   for candidate in engine.players[0].hand_cards.size():
    var card:Dictionary=engine.players[0].hand_cards[candidate]
    if card.id==regrowth_id and card.get("can_play",false) and not card.get("legal_targets",[]).is_empty():index=candidate;break
  if index>=0:break
  if not engine.ai_step():break
 check(index>=0 and not engine.players[0].graveyard.is_empty(),"ordinary native play supplies paid Regrowth and an actual owned corpse")
 if index<0:return
 var battle:=Battle.new();battle.configure(catalog,engine,0);add_child(battle)
 battle.action_requested.connect(func(action:Dictionary)->void:
  check(engine.apply_action(0,action),"grave chooser submits a valid native action: "+engine.error);battle.refresh())
 await get_tree().create_timer(3.4).timeout
 var before:int=engine.revision;var hand:Dictionary=engine.players[0].hand_cards[index];var legal:Array=hand.legal_targets.duplicate()
 battle._hand_selected(index);await get_tree().process_frame
 check(is_instance_valid(battle._choice_popup) and engine.revision==before,"selecting Regrowth opens grave choices without spending quanta or a card")
 battle._navigation.active=true;battle._navigation.rebuild(battle)
 check(battle._navigation.entries.any(func(entry:Dictionary)->bool:return entry.kind=="graveyard" and entry.side==0),"armed grave targeting remains reachable by controller")
 battle._close_choices();battle._navigation.key="graveyard:0:-1:-1";battle._select_device_entry(false);await get_tree().process_frame
 var choices:Array=battle._choice_popup.find_children("*","Button",true,false).filter(func(button:Button)->bool:return button.text.begins_with("CHOOSE · "))
 check(choices.size()==legal.size(),"grave chooser offers exactly native legal UIDs")
 if not choices.is_empty():
  var corpse:Dictionary=engine.players[0].graveyard.filter(func(card:Dictionary)->bool:return int(card.uid) in legal)[0]
  var uid:int=int(corpse.uid);var target_button:Button=choices.filter(func(button:Button)->bool:return button.text=="CHOOSE · "+str(corpse.name))[0]
  target_button.grab_focus();var select:=InputEventAction.new();select.action=&"ie_select";select.pressed=true;battle._input(select);await get_tree().process_frame
  var raised:Dictionary=engine.find_unit(0,uid)
  check(engine.revision==before+1 and not raised.is_empty() and raised.s25.life=="Living" and raised.s25.sleeping,"controller grave choice revives the exact UID once as sleeping Living")
  check(not engine.players[0].graveyard.any(func(card:Dictionary)->bool:return int(card.uid)==uid),"raised UID leaves its owned grave")
  var exported:Dictionary=engine.export_recovery();var restored:Dictionary=Match.new().restore_recovery(exported.payload)
  check(restored.get("ok",false) and restored.match.match_id==engine.match_id and Match._digest(restored.match.native_state())==Match._digest(engine.native_state()),"grave choice preserves exact replay, RNG and match identity")
 battle.queue_free();await get_tree().process_frame
func finish()->void:
 print("ELEMENTS S25 PLAYER: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(1 if failures else 0)

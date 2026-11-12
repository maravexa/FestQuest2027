extends Node
const Catalog=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd")
const Match=preload("res://mods/iconic_elements/scripts/seasons/s25_match.gd")
const Bridge=preload("res://mods/iconic_elements/scripts/seasons/s25_network_bridge.gd")
const Multiplayer=preload("res://mods/iconic_elements/scripts/seasons/s25_multiplayer.gd")
const Collection=preload("res://mods/iconic_elements/scripts/seasons/s25_collection.gd")
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
 checks+=1;print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func _ready()->void:
 if not Guard.require_isolated("S25 transport boundary"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run()->void:
 ProfileMgr.create_profile("S25 Transport","res://icons_tcg/data/test/test_player_deck.tres")
 var catalog:=Catalog.new();catalog.attach_checked_artwork()
 check(catalog.error.is_empty(),"sealed catalogue loads")
 var collection:=Collection.new();collection.configure(catalog);check(collection.choose_starter(4)==OK,"owned loadout")
 var owned:Dictionary=collection.active_deck();owned.mark=0;var entry:Dictionary=collection.deck_picker_entry(owned)
 var session:=MultiplayerSession.new();session.mod_identity=Bridge.identity(catalog)
 check(session.select_mod_deck_entry(entry) and session.mod_loadout.mark==0,"shared picker accepts S25 Chroma without changing Original mark contract")
 var identity:Dictionary={"mod":Bridge.identity(catalog)}
 check(MultiplayerSession.BuildIdentity.same_mod(identity,JSON.parse_string(JSON.stringify(identity))),"full identity survives registration JSON")
 for field:String in ["content_digest","source_digest","rules_revision","protocol_version"]:
  var bad:Dictionary=identity.duplicate(true);bad.mod[field]="bad"
  check(not MultiplayerSession.BuildIdentity.same_mod(identity,bad),"identity rejects mismatch: "+field)
  check(not MultiplayerSession.BuildIdentity.same_mod({"mod":{}},bad),"malformed S25 never becomes standard: "+field)
 var engine:=Match.new();check(engine.start(catalog.cards,[owned.cards,catalog.starter_deck(2)],[0,0],12),"sealed transport fixture")
 var bridge:=Bridge.new();bridge.catalog=catalog;bridge.engine=engine;bridge._build_allowed_ids();bridge.local_side=1
 check(engine.revision==0 and bridge.valid_snapshot_cards(bridge.recipient_view(1),catalog.cards),"native revision-zero view is admissible")
 for viewer in [-1,0,1]:
  bridge.local_side=viewer
  check(bridge.valid_snapshot_cards(bridge.recipient_view(viewer),catalog.cards),"exact view accepted for viewer %d"%viewer)
 bridge.local_side=1
 var bad:Dictionary=bridge.recipient_view(1);bad.s25_identity.content_digest="0".repeat(64)
 check(not bridge.valid_snapshot_cards(bad,catalog.cards),"foreign content view rejected")
 bad=bridge.recipient_view(1);bad.players[1].hand[0]="etg_v_1601"
 check(not bridge.valid_snapshot_cards(bad,catalog.cards),"inconsistent public hand identity is rejected")
 bad=bridge.recipient_view(1);bad.players[0].deck[0]=owned.cards[0]
 check(not bridge.valid_snapshot_cards(bad,catalog.cards),"deck order cannot enter recipient view")
 bad=bridge.recipient_view(1);bad.players[1].hand_cards[0].body_profile={"invented":true}
 check(not bridge.valid_snapshot_cards(bad,catalog.cards),"host cannot upload a replacement printed rule profile")
 bad=bridge.recipient_view(1);bad.players[1].hand_cards[0].bundled_art_path="res://unexpected.gd"
 check(not bridge.valid_snapshot_cards(bad,catalog.cards),"peer resource paths never enter S25 presentation")
 check(not Bridge._has_cosmetics(bridge.recipient_view(1)),"real wire view strips local paths/focus before transport")
 var revision:int=engine.revision
 check(not engine.apply_action(engine.turn,{"type":"play","index":0,"override":{}}) and engine.revision==revision,"extra rule fields reject before native action")
 var controller:=Multiplayer.new();controller.configure(catalog,0,owned.cards)
 check(controller._ruleset_identity()==Bridge.identity(catalog) and controller._deck_entries().size()==1,"shared browser receives only owned S25 saved decks")
 # Natural casts, end turns, summons and combat must remain admissible, not only an empty opener.
 var all_views:=true
 for step in 60:
  for viewer in [-1,0,1]:
   bridge.local_side=viewer
   if not bridge.valid_snapshot_cards(bridge.recipient_view(viewer),catalog.cards):all_views=false;print("Rejected native view at step %d, viewer %d"%[step,viewer])
  if engine.winner>=0:break
  if not engine.ai_step():all_views=false;break
 check(all_views,"sixty ordinary native actions retain valid player/spectator views, including source-zero summons")
 # Presentation-only mixed-hand fixture; native visibility/steal authority is checked in Rust.
 var privacy:=Match.new();check(privacy.start(catalog.cards,[owned.cards,catalog.starter_deck(2)],[4,11],73,0),"visibility fixture starts")
 var revealed:Dictionary=privacy.players[1].hand_cards[0]
 revealed.flags.append("precognition")
 var mixed:Dictionary=privacy.visible_player(1,0)
 check(not mixed.hand_cards[0].get("hidden",false) and mixed.hand_cards.slice(1).all(func(card:Dictionary)->bool:return card.get("hidden",false)),"one revealed card does not disclose the rest of a mixed hand")
 check(privacy.visible_player(1,-1).hand_cards.all(func(card:Dictionary)->bool:return card.get("hidden",false)),"spectators receive backs even for an opponent-only reveal")
 privacy.players[0].precognition=true
 check(privacy.visible_player(1,0).hand_cards.all(func(card:Dictionary)->bool:return not card.get("hidden",false)),"Precognition reveals the hand to its owner")
 privacy.players[1].cloaked=true
 check(privacy.visible_player(1,0).hand_cards.all(func(card:Dictionary)->bool:return card.get("hidden",false)),"Cloak suppresses both whole-hand and card-local visibility")
 # Submit and replay a real native hidden-card choice, without trusting UI visibility assertions.
 var bandits:Array=[]
 for copy in 6:bandits.append(catalog.id_for_source("sl_bandit_chris"))
 for copy in 24:bandits.append("etg_v_2100")
 var pick:=Match.new();check(pick.start(catalog.cards,[bandits,catalog.starter_deck(4)],[11,4],41,0),"Pickpocket native action fixture")
 var quote:Dictionary={}
 for step in 100:
  if pick.winner>=0:break
  if pick.turn==0 and not pick.choices().get("pickpocket",[]).is_empty():quote=pick.choices().pickpocket[0];break
  if not pick.ai_step():break
 check(not quote.is_empty(),"ordinary native play offers Pickpocket while a hand slot is free")
 if not quote.is_empty():
  var hidden_uid:int=int(pick.players[1].hand_cards[0].uid)
  var state:Dictionary=pick.native_state()
  check(not pick.apply_action(0,{"type":"choose_pickpocket","source_uid":int(quote.source_uid),"target_uid":hidden_uid,"visible":true}) and pick.native_state()==state,"a client cannot claim a hidden card is visible")
  check(pick.apply_action(0,{"type":"choose_pickpocket","source_uid":int(quote.source_uid),"target_uid":hidden_uid}),"clicking a hidden card is a valid native random-theft choice")
  check(pick.choices().selected_pickpocket.is_empty() and pick.players[0].hand_cards.size()==state.players[0].hand.size()+1,"paid hidden-card theft resolves immediately without a private pending choice")
  check(pick.view_for_side(-1).s25_choices.is_empty() and pick.view_for_side(1).s25_choices.is_empty(),"pending hand choices stay private to the acting seat")
  var exported:Dictionary=pick.export_recovery()
  var restored:Dictionary=Match.new().restore_recovery(JSON.parse_string(JSON.stringify(exported.payload)))
  check(restored.get("ok",false) and restored.match._digest(restored.match.native_state())==pick._digest(pick.native_state()),"Pickpocket target selection survives exact typed JSON replay")
 var classic=preload("res://mods/iconic_elements/scripts/catalog.gd").new();classic.rebuild(CardDatabase.get_all_cards())
 var mixed_engine:=Match.new();check(mixed_engine.start(catalog.cards,[owned.cards,classic.starter_deck(6)],[4,6],89,1),"mixed-season transport fixture")
 bridge.engine=mixed_engine
 for viewer in [-1,0,1]:
  bridge.local_side=viewer
  check(bridge.valid_snapshot_cards(bridge.recipient_view(viewer),catalog.cards),"mixed Classic/S25 hand and recipient view validates for seat "+str(viewer))
 controller.free();bridge.free();session.free()
 print("ELEMENTS S25 TRANSPORT: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(1 if failures else 0)

extends "res://mods/iconic_elements/scripts/multiplayer_controller.gd"
## Shared browser/lobby and host transport. Friendly S25 matches never settle campaign receipts.
const SeasonBridge=preload("res://mods/iconic_elements/scripts/seasons/s25_network_bridge.gd")
const SeasonCatalog=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd")
const SeasonCollection=preload("res://mods/iconic_elements/scripts/seasons/s25_collection.gd")
func configure(source_catalog:RefCounted,mark:int=0,deck:Array=[])->void:
 catalog=source_catalog;_mark=clampi(mark,0,12);_deck=deck.duplicate()
 collection=SeasonCollection.new();collection.configure(catalog)
 if not collection.validate_owned_deck(_deck).is_empty():_deck.clear()
func _ready()->void:
 if _deck.is_empty() or not collection.error.is_empty():_finish.call_deferred();return
 ModLoader.mod_enabled_changed.connect(func(id:StringName,enabled:bool)->void:
  if str(id)=="iconic_elements_s25" and not enabled:_finish.call_deferred())
 super._ready()
func _ruleset_identity()->Dictionary:return SeasonBridge.identity(catalog)
func _new_bridge()->Node:return SeasonBridge.new()
func _default_deck_name()->String:return "Season 25 Deck"
func _deck_entries()->Array:
 var result:Array=[]
 for deck:Dictionary in collection.deck_entries():result.append(collection.deck_picker_entry(deck))
 return result
func _battle_script()->GDScript:return preload("res://mods/iconic_elements/scripts/seasons/s25_battle_view.gd")
func _mount_battle()->void:
 super._mount_battle()
 if is_instance_valid(bridge):_acknowledge_presentation(bridge.engine.revision)
func _show_results()->void:
 if _closing or is_instance_valid(post_game) or not is_instance_valid(bridge) or bridge.engine.winner<0:return
 if is_instance_valid(battle):
  await battle.wait_for_presentations()
  if _closing or not is_instance_valid(battle):return
  battle.hide();battle.process_mode=Node.PROCESS_MODE_DISABLED
 post_game=PostGameController.new();post_game.viewer_mode=true
 post_game.configure_reward_source({"guard":func()->bool:return not _closing,"finish":func()->bool:return not _closing,"filter":func(_card:CardDefinition)->bool:return false,"spins":0})
 add_child(post_game);post_game.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
 var outcome:String="spectator" if bridge.local_side<0 else "victory" if bridge.engine.winner==bridge.local_side else "defeat"
 post_game.show_results(outcome,Constants.GuildFaction.MAGES_GUILD,Constants.GuildFaction.MAGES_GUILD,int(bridge.engine.turn_number),null,{},0,false)
 post_game.set_subtitle_rich("");post_game.set_note("Friendly S25 match · no Electrum, score or progression rewards.");post_game.set_spoils_note("");post_game.set_match_currency_credit(0)
 post_game.back_requested.connect(_finish)

var _collection_overlay:Control
func _replace_screen(next:Control)->void:
 if next is MultiplayerBrowserController or next is MultiplayerLobbyController:next.profile_bar_factory=_new_profile_bar
 super._replace_screen(next)
func _new_profile_bar()->ProfileBar:
 var bar:=preload("res://mods/iconic_elements/scripts/seasons/s25_profile_bar.gd").new()
 bar.show_dev_console_button=false;bar.wallet_provider=func()->Dictionary:return {"amount":collection.balance(),"score":collection.score()}
 bar.deck_button_action=func()->void:_open_owned_collection("deck")
 bar.shop_button_action=func()->void:_open_owned_collection("shop")
 return bar
func _open_owned_collection(mode:String)->void:
 if _closing or is_instance_valid(_collection_overlay) or is_instance_valid(battle):return
 var view:=preload("res://mods/iconic_elements/scripts/seasons/s25_collection_view.gd").new();view.configure(catalog,collection,mode)
 _collection_overlay=view;view.z_index=100;add_child(view)
 view.closed.connect(func()->void:
  if is_instance_valid(view):view.queue_free()
  _collection_overlay=null
  if _closing or not is_instance_valid(session):return
  var entries:Array=_deck_entries().filter(func(entry:Dictionary)->bool:return entry.playable)
  session.mod_loadout.deck_entries=entries
  var active:Dictionary=collection.active_deck()
  if not active.is_empty():session.select_mod_deck_entry(collection.deck_picker_entry(active),session.role in [MultiplayerSession.Role.HOST,MultiplayerSession.Role.PLAYER])
  if is_instance_valid(browser):browser._refresh_action_state()
  if is_instance_valid(lobby):lobby._update_deck_caption())

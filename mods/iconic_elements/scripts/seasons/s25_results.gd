extends RefCounted
## Results present an already committed receipt; this presenter has no payout authority.
static func present(parent:Node,engine:RefCounted,session:RefCounted,collection:RefCounted)->Control:
 if session.document.get("status")!="settled" or session.document.get("match_id")!=engine.match_id:return null
 var receipt:Dictionary=session.document.reward.duplicate(true)
 var screen:=PostGameController.new();screen.name="S25Results";screen.viewer_mode=true
 screen.configure_reward_source({"guard":session.current,"finish":session.current,"filter":func(_card:CardDefinition)->bool:return false,"spins":0,"currency":{"name":"S25 Electrum","symbol_overlay":"e"},"status":func()->String:return "S25 ELECTRUM: %d"%collection.balance()})
 parent.add_child(screen);screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
 screen.show_results("victory" if receipt.won else "defeat",Constants.GuildFaction.MAGES_GUILD,Constants.GuildFaction.MAGES_GUILD,int(engine.turn_number),null,{},int(receipt.electrum),false)
 screen.set_subtitle_rich("");screen.set_note("");screen.set_spoils_note("Challenge payout is recorded in Rewards.")
 screen.set_match_currency_credit(int(receipt.electrum))
 var mastery:String=" (full health ×2)" if receipt.mastery else ""
 screen.set_rewards_note("%s%s · Credit: %d S25 Electrum\nEntry spent: %d · Score change: %+d"%[str(receipt.label),mastery,int(receipt.electrum),preload("res://mods/iconic_elements/scripts/seasons/s25_policy.gd").entry_cost(int(receipt.tier)),int(receipt.score_delta)])
 var player:Dictionary=engine.players[0];var foe:Dictionary=engine.players[1]
 screen.set_summary_rows([{"label":"Turns","player":str(engine.turn_number),"opponent":"—"},{"label":"Final HP","player":str(player.hp),"opponent":str(foe.hp)},{"label":"Cards remaining","player":str(player.deck.size()),"opponent":str(foe.deck.size())},{"label":"Creatures","player":str(player.creatures.size()),"opponent":str(foe.creatures.size())}])
 AudioMgr.play_sfx(&"victory" if receipt.won else &"defeat")
 return screen

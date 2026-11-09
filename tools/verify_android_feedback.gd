extends Node
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const JSONStore = preload("res://shared/util/profile_json.gd")
const Settlement = preload("res://icons_tcg/scripts/persistence/tcg_match_settlement.gd")
const Coordinator = preload("res://icons_tcg/scripts/persistence/tcg_session_coordinator.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const ElementsMatch = preload("res://mods/iconic_elements/scripts/match.gd")
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const Rewards = preload("res://mods/iconic_elements/scripts/reward_flow.gd")
class CountingCollection extends Collection:
 var reads := 0
 func load_profile() -> bool:
  reads += 1
  return super.load_profile()
var failures := 0
var checks := 0
func check(ok: bool, label: String) -> void:
 checks += 1
 print(("PASS " if ok else "FAIL ")+label)
 if not ok: failures += 1
func frames(n := 12) -> void:
 for i in n: await get_tree().process_frame
func _ready() -> void:
 if not Guard.require_isolated("Android feedback"): AudioMgr.request_quit(2); return
 run.call_deferred()
func run() -> void:
 ProfileMgr.create_profile("Android feedback", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
 var profile := str(ProfileMgr.get_profile_id())
 var scope := ProfileMgr.get_profile_dir()
 var terminal := {"version":1,"result":"victory","reward":20,"eligible":true,"currency_id":"doubloons","stats":{},"campaign":{"tier":"rare","season":Constants.Season.S25,"faction":0,"multiplier":1.5},"spins":[]}
 for i in 3: terminal.spins.append({"kind":"card","card":"tf_scraphopper","faces":["tf_scraphopper","tf_scraphopper","tf_scraphopper"]})
 var session := Coordinator.new()
 session.profile_id=profile; session.session_id="android-batch"; session.context={"terminal":terminal}
 var before := CurrencyMgr.get_currency("doubloons")
 var count := CardCollectionMgr.get_owned_count(&"tf_scraphopper")
 var revision := JSONStore.revision(scope)
 var awarded: Array[StringName]=[]
 var on_award := func(id: StringName, _source: String): awarded.append(id)
 CardCollectionMgr.card_added.connect(on_award)
 check(session.stage_terminal().error==OK,"TCG stages terminal result")
 for i in 3: check(session.claim_spin().faces.size()==3,"TCG presents frozen spin %d"%i)
 check(JSONStore.revision(scope)==revision and CurrencyMgr.get_currency("doubloons")==before and CardCollectionMgr.get_owned_count(&"tf_scraphopper")==count,"no TCG profile transaction between match and final spin")
 check(awarded.is_empty(),"no card acquisition publishes before batch commit")
 check(session.flush_rewards(),"TCG final batch commits")
 check(awarded.size()==3,"committed batch publishes every acquisition")
 check(JSONStore.revision(scope)==revision+1 and CurrencyMgr.get_currency("doubloons")==before+20 and CardCollectionMgr.get_owned_count(&"tf_scraphopper")==count+3,"one TCG transaction contains match and all cards")
 check(session.flush_rewards() and CardCollectionMgr.get_owned_count(&"tf_scraphopper")==count+3,"TCG batch retry is idempotent")
 CardCollectionMgr.card_added.disconnect(on_award)
 var catalog := Catalog.new(); catalog.rebuild(CardDatabase.get_all_cards())
 var collection := Collection.new(); collection.configure(catalog); check(collection.choose_starter(6)==OK,"Elements starter")
 var engine := ElementsMatch.new()
 check(engine.start(catalog.cards,[catalog.starter_deck(6),catalog.starter_deck(7)],[6,7],128,0),"Elements fixture starts")
 engine.winner=0
 var rewards := Rewards.new(); rewards.configure(engine,0,6,false,["etg_v_3620"])
 revision=JSONStore.revision(scope); before=CurrencyMgr.get_currency(Collection.CURRENCY_ID)
 var staged := rewards.settle()
 check(staged.fresh and staged.spins==3,"Elements stages match and three spins")
 for i in 3: check(rewards.roll_spin().faces.size()==3,"Elements presents spin %d without writing"%i)
 check(JSONStore.revision(scope)==revision and CurrencyMgr.get_currency(Collection.CURRENCY_ID)==before,"Elements keeps profile unchanged throughout all spins")
 var blocker := ProfileMgr.get_profile_path(Collection.FILE_NAME)+".tmp"
 DirAccess.make_dir_recursive_absolute(blocker)
 check(not rewards.flush(),"failed Elements batch stays retryable")
 DirAccess.remove_absolute(blocker)
 check(rewards.flush(),"Elements batch retries same pending results")
 collection.load_profile()
 check(collection.owned_count(preload("res://mods/iconic_elements/scripts/loot_policy.gd").RELIC_ID)>=3 and CurrencyMgr.get_currency(Collection.CURRENCY_ID)==before+int(staged.doubloons)+15,"Elements persists every card and pair payout")
 before=CurrencyMgr.get_currency(Collection.CURRENCY_ID)
 check(rewards.flush() and CurrencyMgr.get_currency(Collection.CURRENCY_ID)==before,"Elements batch retry does not duplicate payout")
 var continued_engine := ElementsMatch.new()
 check(continued_engine.start(catalog.cards,[catalog.starter_deck(6),catalog.starter_deck(7)],[6,7],129,0),"continued batch fixture starts")
 continued_engine.winner=0
 var continued := Rewards.new();continued.configure(continued_engine,0,3,false,["etg_v_1603"])
 var continued_result := continued.settle()
 collection.load_profile();var continued_cards := collection.owned_count("etg_v_1603")
 before=CurrencyMgr.get_currency(Collection.CURRENCY_ID)
 check(continued.roll_spin().faces.size()==3,"first spin stages before background failure")
 DirAccess.make_dir_recursive_absolute(blocker)
 check(not continued.flush(),"background flush interruption is retained")
 DirAccess.remove_absolute(blocker)
 check(continued.roll_spin().faces.size()==3 and continued.roll_spin().faces.size()==3,"continuing resolves interrupted batch before extending it")
 check(continued.flush(),"continued spin sequence commits")
 collection.load_profile()
 check(collection.owned_count("etg_v_1603")==continued_cards+3 and CurrencyMgr.get_currency(Collection.CURRENCY_ID)==before+int(continued_result.doubloons)+15,"failed background flush loses and duplicates no later rewards")
 var popup := preload("res://shared/ui/radio_dropdown.gd").new()
 AudioMgr.play_music(&"menu",0)
 add_child(popup); await frames()
 check(popup._radio._now_playing.text.contains(AudioMgr.music_title(&"menu")),"radio opens with current theme metadata")
 for channel in ["master","music","sfx"]:
  var slider := popup.find_child(channel+"_volume",true,false) as HSlider
  check(slider!=null,"radio has "+channel+" slider")
  slider.value=0.37
  check(is_equal_approx(AudioMgr.get_volume(StringName(channel)),0.37),channel+" slider controls correct bus")
 popup._radio.play_entry(&"battle"); await frames()
 check(AudioMgr.current_music()==&"battle" and popup._radio._now_playing.text.contains(AudioMgr.music_title(&"battle")),"radio selection overrides current music and metadata")
 popup.queue_free();await frames()
 check(AudioMgr.current_music()==&"battle","selected radio track survives closing")
 var board := load("res://icons_tcg/scenes/campaign_main.tscn").instantiate() as Control
 add_child(board); await frames(100)
 for extent in [Vector2i(1024,600),Vector2i(960,540),Vector2i(1920,1080)]:
  get_window().size=extent;get_window().content_scale_size=extent;await frames(30)
  var grid: GridContainer=board._live_boards[board._visible_seasons[board._active_page]]
  check(grid.columns==5,"all five bounty posters share landscape row at "+str(extent))
  var scroll := grid.get_parent() as ScrollContainer
  check(scroll.get_v_scroll_bar().max_value<=scroll.size.y+2,"landscape board uses full height without vertical scroll at "+str(extent))
  for child: Control in grid.get_children():
   check(child.size.y>300,"bounty poster stays readable at "+str(extent))
 board.hide();StatsMgr.record_campaign_win("common",0);board.show();await frames(50)
 var grid: GridContainer=board._live_boards[board._visible_seasons[board._active_page]]
 check(grid.get_child(0).size.y>300,"rebuilt campaign posters retain height after match progress")
 check(grid.get_child(0).get_child(0).scale.y>=0.5,"rebuilt campaign content avoids tiny whole-poster scaling")
 board.queue_free();await frames()
 var browser := CardBrowserController.new();browser.set_filter_bar_vertical(true);browser.set_card_source([CardDatabase.get_card(&"tf_scraphopper")]);add_child(browser);await frames(40)
 var sections: Array=browser._filter_accordion.sections
 check(sections[0].title=="Source" and sections[1].title=="Guilds","guilds immediately follow source")
 browser._guild_row_s25.size.x=220;await frames()
 check(browser._guild_row_s25.columns>=2,"guild filter remains at least two columns")
 browser.queue_free();await frames()

 var elements_menu := load("res://mods/iconic_elements/scenes/main_menu.tscn").instantiate() as Control
 add_child(elements_menu);await frames(80)
 for extent in [Vector2i(1920,1080),Vector2i(960,540)]:
  get_window().size=extent;get_window().content_scale_size=extent;await frames(40)
  for button in elements_menu.level_buttons:
   var rewards_panel := button.find_child("RewardPanel",true,false) as Control
   check(rewards_panel!=null and rewards_panel.is_visible_in_tree(),"Elements campaign reward panel visible at "+str(extent))
   for label: Label in rewards_panel.find_children("*","Label",true,false):
    var rect := label.get_global_rect()
    var scale: float=label.get_global_transform().get_scale().y
    check(rect.size.y>8 and label.get_theme_font_size("font_size")*scale>=10,"Elements reward detail remains readable: "+label.text)
 elements_menu.queue_free();await frames(20)
 var view := preload("res://mods/iconic_elements/scripts/collection_view.gd").new()
 view.configure(catalog,false)
 var counted := CountingCollection.new(); counted.configure(catalog); view.service=counted
 add_child(view);await frames(100)
 var saved: Dictionary=JSONStore.read(ProfileMgr.get_profile_path(Collection.FILE_NAME)).data
 var id: String=str(view.working_deck.cards[0])
 counted.reads=0
 view._remove_card(id);view.selected_id=id;view._add_selected();await frames()
 check(counted.reads==0,"Elements deck mutations do not reload the profile for hidden shop actions")
 check(view._dirty and JSONStore.read(ProfileMgr.get_profile_path(Collection.FILE_NAME)).data==saved,"Elements card mutations leave disk unchanged")
 view._switch_mode(true);await frames()
 check(view._autosave_deck() and not view._dirty,"Elements exit through Shop commits edited deck")
 view.working_deck.cards.resize(1);view._dirty=true
 check(view._autosave_deck() and FileAccess.file_exists(ProfileMgr.get_profile_path(view.DRAFT_FILE)),"unfinished Elements deck is preserved as draft")
 view.queue_free();await frames()
 view=preload("res://mods/iconic_elements/scripts/collection_view.gd").new();view.configure(catalog,false);add_child(view);await frames(100)
 check(view.working_deck.cards.size()==1 and view._dirty and view._name_edit.text==str(view.working_deck.name),"unfinished Elements deck and form restore after reopening")
 view.queue_free();await frames()
 var builder := load("res://icons_tcg/scenes/deck_builder.tscn").instantiate() as Control
 add_child(builder);await frames(150)
 check(not builder._shell.filters_button.visible and not builder._shell.controls_button.visible and builder._shell.filter_scroll.visible,"deck builder has only filters without controls tabs")
 var old_decks: Dictionary=DeckMgr.serialize()
 builder._player_deck_session.replace([&"tf_scraphopper"] as Array[StringName]);builder._deck_name_edit.text="Unfinished Android draft";builder._refresh_deck_grid()
 check(DeckMgr.serialize()==old_decks and not FileAccess.file_exists(ProfileMgr.get_profile_path(builder.PLAYER_DRAFT_FILE)),"TCG card edits stay in memory")
 check(builder._autosave_player_deck(),"TCG exit saves unfinished draft")
 builder.queue_free();await frames()
 builder=load("res://icons_tcg/scenes/deck_builder.tscn").instantiate();add_child(builder);await frames(150)
 check(builder._deck_card_ids==[&"tf_scraphopper"] and builder._deck_name_edit.text=="Unfinished Android draft","TCG unfinished draft restores after reopening")
 builder.queue_free();await frames()

 var launcher := load("res://icons_mini/scenes/mini_main.tscn").instantiate() as Control
 add_child(launcher);await frames(100)
 var selected := -1
 for i in launcher._games.size():
  if launcher._games[i].game_id==&"iconic_elements": selected=i
 check(selected>=0,"IconsMini includes the Elements entry")
 if selected>=0:
  launcher._active_page=selected;launcher._refresh_progress()
  var total := 0
  var earned := 0
  for entry: Dictionary in AchievementMgr.get_roster():
   if AchievementMgr.game_for(entry.id)==&"mod:iconic_elements":
    total+=1
    if AchievementMgr.is_unlocked(entry.id):earned+=1
  check(total>0 and earned>0 and launcher._achievements.text=="Achievements: %d / %d"%[earned,total],"IconsMini shows actual unlocked Elements achievements")
 launcher.queue_free();await frames()
 print("ANDROID FEEDBACK: %d checks; %d failures"%[checks,failures])
 AudioMgr.request_quit(0 if failures==0 else 1)

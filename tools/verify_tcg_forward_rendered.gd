extends Node
const Geometry = preload("res://icons_tcg/scripts/effects/area_geometry.gd")
var failures := 0
var checks := 0
func check(label: String, ok: bool) -> void:
 checks += 1
 print(("PASS " if ok else "FAIL ") + label)
 if not ok: failures += 1
func frames(count := 8) -> void:
 for frame in count: await get_tree().process_frame
func live(id: StringName, side: bool) -> TCGCardInstance:
 var card := TCGCardInstance.create_from_definition(CardDatabase.get_card(id), side)
 card.creature_state = Constants.CreatureState.AWAKE
 card.stance = Constants.Stance.ATTACK
 card.current_hp = 30
 card.max_hp = 30
 card.current_shield = 0
 card.prepare_for_combat()
 return card
func _ready() -> void:
 var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
 if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
  get_tree().quit(2)
  return
 run.call_deferred()
func capture(name: String) -> void:
 if DisplayServer.get_name() != "headless":
  await RenderingServer.frame_post_draw
  get_viewport().get_texture().get_image().save_png(OS.get_environment("TCG_CONFORMANCE_CAPTURE_DIR").path_join(name+".png"))
func run() -> void:
 var battle: CardBattleController = load("res://icons_tcg/scenes/card_battle.tscn").instantiate()
 battle.opening_presentation_overrides = {"spin_duration": 0.0, "result_duration": 0.0}
 add_child(battle)
 battle.setup_match(load("res://shared/data/decks/exotic/named_rachel.tres"), load("res://shared/data/decks/exotic/named_ram.tres"), AIPersonality.new(), [], Constants.GuildFaction.IMPERIAL_LEGION, Constants.GuildFaction.MAGES_GUILD, "cyber", &"mg_ice_mage_ram", true, 77, false)
 battle.match_manager.player_goes_first = true
 await frames(20)
 battle._close_pause_overlay()
 battle.set_hand_expanded(false)
 var board: TCGBoardState = battle.match_manager.board_state
 var commander := live(&"il_empress_rachel", true)
 var beast := live(&"tf_trashcat_litter", true)
 var observer := live(&"il_legion_recruit", true)
 var guard := live(&"il_sellsword", false)
 var icon := live(&"mg_arch_mage_mara", false)
 var flank := live(&"il_legion_recruit", false)
 board.place_creature(commander, Constants.BoardRow.BACK, 0, true)
 board.place_creature(beast, Constants.BoardRow.FRONT, 2, true)
 board.place_creature(observer, Constants.BoardRow.FRONT, 0, true)
 board.place_creature(guard, Constants.BoardRow.FRONT, 2, false)
 board.place_creature(icon, Constants.BoardRow.BACK, 0, false)
 board.place_creature(flank, Constants.BoardRow.FRONT, 8, false)
 battle._game_board.refresh_full_board()
 var random_state: int = board.match_rng.state
 for size: Vector2i in [Vector2i(1280,720), Vector2i(1920,1080), Vector2i(1024,600), Vector2i(1024,768), Vector2i(600,900)]:
  get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
  get_window().content_scale_size = Vector2i(roundi(float(size.x) / size.y * 1080),1080)
  get_window().content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP_HEIGHT
  get_window().size = size
  await frames(10)
  battle._close_pause_overlay()
  await frames(2)
  battle._game_board.refresh_full_board()
  battle._select_attacker(observer)
  battle._hover._update_hover_damage_preview(icon)
  check("production diagonal target is selectable despite front guard at %s" % size, icon in board.get_valid_targets(observer, true))
  await capture("los-%dx%d" % [size.x,size.y])
  battle._select_attacker(commander)
  battle._hover._update_hover_damage_preview(commander)
  check("production Command confirms through self target at %s" % size, board.get_valid_targets(commander, true) == [commander])
  await capture("command-%dx%d" % [size.x,size.y])
  battle._hover._update_special_hover_preview(guard, TCGCardInstance.create_from_definition(CardDatabase.get_card(&"tf_special_forest_stampede"), true), board, true)
  await capture("stampede-%dx%d" % [size.x,size.y])
 check("rendered previews and layout consume no gameplay RNG", board.match_rng.state == random_state)
 var order_count := [0]
 battle.match_manager.forward_order_started.connect(func(_source, _kind, _count): order_count[0] += 1)
 battle._cancel_current_selection()
 battle._handle_combat_idle_click(0, false, true)
 battle._handle_combat_attacker_click(0, false, true)
 await frames(8)
 check("production two-confirm gesture executes exactly one Command", order_count[0] == 1 and commander.combat_turns_remaining == 0)
 check("bonus Beast keeps its ordinary allowance in the live controller", beast.combat_turns_remaining > 0)
 battle.queue_free()
 await frames(4)
 print("TCG FORWARD RENDERED: %d checks; %d failures" % [checks, failures])
 get_tree().quit(0 if failures == 0 else 1)

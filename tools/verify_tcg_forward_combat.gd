extends Node
const Geometry = preload("res://icons_tcg/scripts/effects/area_geometry.gd")
const Actions = preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd")
const Codec = preload("res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd")
var failures := 0
var checks := 0
func check(label: String, value: bool) -> void:
 checks += 1
 print(("PASS " if value else "FAIL ") + label)
 if not value: failures += 1
func body(side := true, hp := 30, damage := 5, beast := false) -> TCGCardInstance:
 var definition := CardDefinition.new()
 definition.id = &"forward_fixture"
 definition.card_name = "Forward fixture"
 definition.hp = hp
 definition.attack = damage
 definition.subclass = "Beast" if beast else "Soldier"
 var card := TCGCardInstance.create_from_definition(definition, side)
 card.creature_state = Constants.CreatureState.AWAKE
 card.stance = Constants.Stance.ATTACK
 card.prepare_for_combat()
 card.current_shield = 0
 return card
func actual(id: StringName, side := true) -> TCGCardInstance:
 var card := TCGCardInstance.create_from_definition(CardDatabase.get_card(id), side)
 card.creature_state = Constants.CreatureState.AWAKE
 card.stance = Constants.Stance.ATTACK
 card.prepare_for_combat()
 card.current_hp = 30
 card.max_hp = 30
 card.current_shield = 0
 return card
func match_fixture() -> TCGMatchManager:
 var deck := DeckDefinition.new()
 for index in 40: deck.card_ids.append(&"il_legion_recruit")
 var manager := TCGMatchManager.new()
 manager.setup_match(deck, deck, AIPersonality.new(), [], true, 772, true)
 manager.player_goes_first = true
 manager.start_match()
 manager.active_spawn_points = 30
 return manager
func place(board: TCGBoardState, card: TCGCardInstance, slot: int, back := false) -> void:
 board.place_creature(card, Constants.BoardRow.BACK if back else Constants.BoardRow.FRONT, slot, card.controller_is_player)
func _ready() -> void:
 var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
 if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
  push_error("Disposable profile required")
  get_tree().quit(2)
  return
 run.call_deferred()
func run() -> void:
 for side: bool in [true, false]:
  var board := TCGBoardState.new()
  var attacker := body(side)
  var icon := body(not side)
  var guard := body(not side)
  place(board, attacker, 2)
  place(board, icon, 0, true)
  place(board, guard, 7)
  var state: int = board.match_rng.state
  check("unrelated front bodies do not globally wall Icons side %s" % side, icon in board.get_valid_targets(attacker, side))
  board.remove_from_board(guard)
  place(board, guard, 2)
  check("straight occupied ray blocks back Icon side %s" % side, icon not in board.get_valid_targets(attacker, side))
  board.remove_from_board(attacker)
  place(board, attacker, 0)
  check("clear diagonal can reach an Icon behind another-column guard side %s" % side, icon in board.get_valid_targets(attacker, side))
  var diagonal_guard := body(not side)
  place(board, diagonal_guard, 1)
  check("occupied diagonal intersection blocks side %s" % side, icon not in board.get_valid_targets(attacker, side))
  attacker.temp_keywords[&"DIRECT"] = -1
  check("DIRECT bypasses ray cover side %s" % side, icon in board.get_valid_targets(attacker, side))
  attacker.temp_keywords.clear()
  board.remove_from_board(diagonal_guard)
  guard.temp_keywords[&"TAUNT"] = -1
  check("visible TAUNT still intercepts clear rays side %s" % side, board.get_valid_targets(attacker, side) == [guard])
  guard.temp_keywords.clear()
  board.remove_from_board(attacker)
  place(board, attacker, 1)
  board.remove_from_board(guard)
  place(board, guard, 1)
  check("one open half of an exact cell boundary permits diagonal side %s" % side, icon in board.get_valid_targets(attacker, side))
  place(board, diagonal_guard, 2)
  check("both occupied boundary cells block diagonal side %s" % side, icon not in board.get_valid_targets(attacker, side))
  check("geometry and target queries consume no RNG side %s" % side, board.match_rng.state == state)

 var back_board := TCGBoardState.new()
 var back_source := body()
 var back_target := body(false)
 var intervening := body(false)
 place(back_board, back_source, 0, true)
 place(back_board, back_target, 2, true)
 place(back_board, intervening, 4)
 check("back-source ray uses both opposing rank depths", back_target not in back_board.get_valid_targets(back_source, true))
 back_board.remove_from_board(intervening)
 place(back_board, intervening, 3)
 check("back-source off-ray body does not block", back_target in back_board.get_valid_targets(back_source, true))
 place(back_board, body(), 4)
 check("friendly outgoing bodies do not provide enemy cover", back_target in back_board.get_valid_targets(back_source, true))
 var momentum := match_fixture()
 var charger := body()
 charger.temp_keywords[&"MOMENTUM"] = -1
 var defender := body(false)
 var rear := body(false)
 place(momentum.board_state, charger, 2)
 place(momentum.board_state, defender, 2)
 place(momentum.board_state, rear, 0, true)
 var chain_count := [0]
 momentum.momentum_chain.connect(func(_a, _b, _c, _d): chain_count[0] += 1)
 momentum._resolve_attack(charger, defender)
 check("Momentum continues through an ordinary survivor in the same column", defender.current_hp == 25 and rear.current_hp == 25 and chain_count[0] == 1)
 var state: int = momentum.board_state.match_rng.state
 var before: int = rear.current_hp
 var preview := EffectMomentum.preview_chain(charger, defender, 5, momentum.board_state, {}, true)
 check("straight-back preview matches and is pure", preview.size() == 1 and preview[0].damage == 5 and rear.current_hp == before and momentum.board_state.match_rng.state == state)
 momentum.board_state.remove_from_board(defender)
 var recruit := actual(&"il_legion_recruit", false)
 place(momentum.board_state, recruit, 2)
 var left := body(false)
 var right := body(false)
 place(momentum.board_state, left, 1)
 place(momentum.board_state, right, 3)
 momentum._resolve_attack(charger, recruit)
 check("formed surviving Recruit cancels Momentum", recruit.is_alive() and rear.current_hp == before and Geometry.cancels_momentum(momentum.board_state, recruit))
 check("inspection exposes active Momentum Cancel from the live board", ActiveEffectCollector.collect(recruit, momentum.board_state, false).any(func(row: Dictionary) -> bool: return row.label == "Momentum Cancel" and str(row.detail).begins_with("Active:")))
 check("preview honors a surviving formed Recruit", EffectMomentum.preview_chain(charger, recruit, 5, momentum.board_state, {}, true).is_empty())
 recruit.current_hp = 1
 recruit.current_shield = 0
 momentum._resolve_attack(charger, recruit)
 check("dead formed Recruit permits follow-through", not recruit.is_alive() and rear.current_hp < before)
 momentum.board_state.remove_from_board(left)
 momentum.board_state.remove_from_board(right)
 # Formation is sampled before independent Splash kills adjacent friends.
 var simultaneous := match_fixture()
 var splash_charger := body()
 splash_charger.temp_keywords[&"MOMENTUM"] = -1
 splash_charger.temp_keywords[&"SPLASH"] = -1
 var splash_recruit := actual(&"il_legion_recruit", false)
 var splash_rear := body(false)
 var splash_left := body(false, 1)
 var splash_right := body(false, 1)
 place(simultaneous.board_state, splash_charger, 2)
 place(simultaneous.board_state, splash_recruit, 2)
 place(simultaneous.board_state, splash_rear, 0, true)
 place(simultaneous.board_state, splash_left, 1)
 place(simultaneous.board_state, splash_right, 3)
 var simultaneous_chains := [0]
 simultaneous.momentum_chain.connect(func(_a, _b, _c, _d): simultaneous_chains[0] += 1)
 simultaneous._resolve_attack(splash_charger, splash_recruit)
 check("formation cancels current Momentum even when independent Splash kills its neighbours", splash_recruit.is_alive() and not splash_left.is_alive() and not splash_right.is_alive() and simultaneous_chains[0] == 0 and splash_rear.current_hp < 30)
 simultaneous._resolve_attack(splash_charger, splash_recruit)
 check("later attack resamples the now broken formation", simultaneous_chains[0] == 1)
 simultaneous.free()
 var center := body(false, 1)
 var center_left := body(false)
 var center_right := body(false)
 place(momentum.board_state, center, 4)
 place(momentum.board_state, center_left, 1, true)
 place(momentum.board_state, center_right, 2, true)
 state = momentum.board_state.match_rng.state
 momentum._resolve_attack(charger, center)
 check("center Momentum never chooses a diagonal Icon or uses selection RNG", center_left.current_hp == 30 and center_right.current_hp == 30 and momentum.board_state.match_rng.state == state)
 var orders := match_fixture()
 var rachel := actual(&"il_empress_rachel")
 var ally := body(true, 30, 2)
 ally.current_speed = 3
 ally.prepare_for_combat()
 var spent := body(true, 30, 2)
 spent.combat_turns_remaining = 0
 place(orders.board_state, rachel, 0, true)
 place(orders.board_state, ally, 2)
 place(orders.board_state, spent, 5)
 var near := body(false, 50)
 var farther := body(false, 50)
 place(orders.board_state, near, 2)
 place(orders.board_state, farther, 5)
 var attacks: Array = []
 var commands := [0]
 orders.attack_resolved.connect(func(actor, target, result): attacks.append([actor, target, result]))
 orders.forward_order_started.connect(func(_source, _kind, _count): commands[0] += 1)
 var allowance: int = ally.combat_turns_remaining
 var command_result: Dictionary = orders._commit_attack(true, rachel, Constants.Stance.ATTACK, rachel, false)
 check("Rachel self-confirmation is admitted", command_result.ok)
 check("one command gives one strike per eligible creature including Rachel", attacks.size() == 3 and commands[0] == 1)
 check("multi-attack ally gets one bonus, spent ally can act, normal allowances remain", ally.combat_turns_remaining == allowance and spent.combat_turns_remaining == 0 and rachel.combat_turns_remaining == 0)
 check("command never damages player identity", orders.board_state.opponent_hp == 100)
 check("empty or unavailable command is rejected without revision", not orders.validate_attack(true, rachel, Constants.Stance.ATTACK, rachel).ok)
 var public_source := actual(&"il_legion_recruit")
 public_source.combat_turns_remaining = 0
 var public_spent := TCGCardInstance.from_net_view(public_source.to_net_view(55), true)
 check("public bonus readiness survives spent ordinary allowance", not public_spent.can_attack() and Geometry.can_take_order(public_spent))
 var legacy_view: Dictionary = public_source.to_net_view(56)
 legacy_view.erase("order_ready")
 check("old presentation view defaults bonus readiness conservatively", not Geometry.can_take_order(TCGCardInstance.from_net_view(legacy_view, true)))
 var stampede := match_fixture()
 var beast := body(true, 30, 4, true)
 beast.combat_turns_remaining = 0
 var back_beast := body(true, 30, 4, true)
 var nonbeast := body(true, 30, 4)
 var sleeping := body(true, 30, 4, true)
 sleeping.creature_state = Constants.CreatureState.SLEEPING
 var frozen := body(true, 30, 4, true)
 frozen.is_frozen = true
 place(stampede.board_state, beast, 2)
 place(stampede.board_state, back_beast, 0, true)
 place(stampede.board_state, nonbeast, 3)
 place(stampede.board_state, sleeping, 5)
 place(stampede.board_state, frozen, 6)
 var doomed := body(false, 3)
 var icon := body(false, 30)
 var off_lane := body(false, 30)
 place(stampede.board_state, doomed, 2)
 place(stampede.board_state, icon, 0, true)
 off_lane.stance = Constants.Stance.DEFENSE
 place(stampede.board_state, off_lane, 3)
 var strikes: Array = []
 stampede.attack_resolved.connect(func(actor, _target, _result):
  if actor != null and actor.definition.card_class != Constants.CardClass.SPECIAL: strikes.append(actor))
 stampede.board_state.get_hand(true).clear()
 stampede.board_state.get_hand(true).append(TCGCardInstance.create_from_definition(CardDatabase.get_card(&"tf_special_forest_stampede"), true))

 var cast_ok := stampede.request_play_special(0, null)
 check("Stampede flat wave commits and kills before bonus targeting", cast_ok and not doomed.is_alive() and icon.current_hp == 19)
 check("Stampede strikes once per ready friendly Beast and never non-Beasts/sleepers/frozen", strikes == [beast, back_beast] and off_lane.current_hp == 27)
 check("Stampede does not flip surviving enemy stance", off_lane.stance == Constants.Stance.DEFENSE)
 check("Stampede leaves normal actions and spends its live SP price", beast.combat_turns_remaining == 0 and back_beast.combat_turns_remaining == 1 and stampede.active_spawn_points == 28)
 stampede.board_state.get_hand(true).append(TCGCardInstance.create_from_definition(CardDatabase.get_card(&"tf_special_forest_stampede"), true))
 var second_cast := stampede.request_play_special(0, null)
 check("each paid Stampede grants exactly one fresh wave even to a spent Beast", second_cast and strikes == [beast, back_beast, beast, back_beast] and icon.current_hp == 8 and off_lane.current_hp == 24 and stampede.active_spawn_points == 26 and beast.combat_turns_remaining == 0)
 check("shared TD profile keeps its independent old stance effect", preload("res://icons_tcg/scripts/effects/special_effect_catalog.gd").profile(CardDatabase.get_card(&"tf_special_forest_stampede")).get("force_attack_stance", false) and not SpecialResolver.effect_profile(CardDatabase.get_card(&"tf_special_forest_stampede")).has("force_attack_stance"))
 var frozen_hp := icon.current_hp
 SpecialResolver.resolve_special(TCGCardInstance.create_from_definition(CardDatabase.get_card(&"mg_special_arcane_barrier"), false), null, stampede.board_state, false)
 stampede._resolve_forward_order(TCGCardInstance.create_from_definition(CardDatabase.get_card(&"tf_special_forest_stampede"), true), true)
 check("Barrier blocks all ordered damage on protected side", icon.current_hp == frozen_hp)

 # Two actors in one column acquire the rear target only after the first kills its guard.
 var succession := match_fixture()
 var front_beast := body(true, 30, 4, true)
 var rear_beast := body(true, 30, 4, true)
 place(succession.board_state, front_beast, 2)
 place(succession.board_state, rear_beast, 0, true)
 var screen := body(false, 3)
 var behind := body(false)
 place(succession.board_state, screen, 2)
 place(succession.board_state, behind, 0, true)
 succession._resolve_forward_order(front_beast, true)
 check("orders recompute after guard death without diagonal retargeting", not screen.is_alive() and behind.current_hp == 26)
 succession.free()
 # A counter can kill an actor before its scheduled turn. Revalidate the snapshot, not just IDs.
 var reactions := match_fixture()
 var captain := actual(&"il_empress_rachel")
 var sacrificial := body(true, 1, 1)
 var enemy_parrier := body(false, 30, 50)
 enemy_parrier.temp_keywords[&"SPLASH"] = -1
 var queued := body(true, 1, 1)
 var reaction_hits: Array = []
 reactions.attack_resolved.connect(func(actor, _target, result):
  if actor.controller_is_player and not result.get("counterattack", false): reaction_hits.append(actor))
 enemy_parrier.temp_keywords[&"PARRY"] = -1
 place(reactions.board_state, captain, 0, true)
 place(reactions.board_state, sacrificial, 2)
 place(reactions.board_state, queued, 3)
 place(reactions.board_state, enemy_parrier, 2)
 reactions._resolve_forward_order(captain, false)
 check("ordered ordinary attacks retain lethal counterattacks", not sacrificial.is_alive())
 check("queued actor killed by earlier counter Splash never strikes", not queued.is_alive() and queued not in reaction_hits)
 reactions.free()

 var solo := match_fixture()
 var braced_commander := actual(&"il_empress_rachel")
 braced_commander.switch_stance(Constants.Stance.DEFENSE)
 place(solo.board_state, braced_commander, 0, true)
 place(solo.board_state, body(false), 2)
 var braced_shield: int = braced_commander.current_shield
 var before_rng: int = solo.board_state.match_rng.state
 check("AI values a sole braced Rachel's ATTACK command without changing pools or RNG", Actions.command_value(braced_commander, solo.board_state) > 0.0 and braced_commander.stance == Constants.Stance.DEFENSE and braced_commander.current_shield == braced_shield and solo.board_state.match_rng.state == before_rng)
 solo.free()
 var nested := match_fixture()
 var first_rachel := actual(&"il_empress_rachel")
 var second_rachel := actual(&"il_empress_rachel")
 place(nested.board_state, first_rachel, 0, true)
 place(nested.board_state, second_rachel, 1, true)
 place(nested.board_state, body(false, 100), 2)
 place(nested.board_state, body(false, 100), 3)
 var order_events := [0]
 var own_hits := [0]
 nested.forward_order_started.connect(func(_a, _b, _c): order_events[0] += 1)
 nested.attack_resolved.connect(func(actor, _target, result):
  if actor.controller_is_player and not result.get("counterattack", false): own_hits[0] += 1)
 nested._commit_attack(true, first_rachel, Constants.Stance.ATTACK, first_rachel, false)
 check("another Rachel receives one ordinary bonus strike without recursive orders", order_events[0] == 1 and own_hits[0] == 2 and second_rachel.combat_turns_remaining == 1)
 nested.free()
 # An order that only heals an enemy must remain held through the ordinary AI fallback.
 var harmful := match_fixture()
 var harmful_commander := actual(&"il_empress_rachel")
 var enemy_healer := body(true, 30, 20)
 var heal_ability := CardAbility.new()
 heal_ability.element = Constants.ElementType.HEAL
 enemy_healer.definition.attack_ability = heal_ability
 var injured_enemy := body(false)
 injured_enemy.current_hp = 1
 place(harmful.board_state, harmful_commander, 0, true)
 place(harmful.board_state, enemy_healer, 5)
 place(harmful.board_state, injured_enemy, 5)
 var harmful_orders := [0]
 harmful.forward_order_started.connect(func(_a, _b, _c): harmful_orders[0] += 1)
 check("AI recognizes a purely harmful forward order", Actions.can_command(harmful_commander, harmful.board_state) and Actions.command_value(harmful_commander, harmful.board_state) < 0.0)
 await harmful._run_ai_combat([harmful_commander], true)
 check("AI ordinary fallback cannot bypass a rejected Command", harmful_orders[0] == 0 and injured_enemy.current_hp == 1)
 harmful.free()
 # Capture a real installed-card local match, not unregistered synthetic definitions.
 var factory = preload("res://tools/verify_tcg_match_checkpoint.gd").new()
 var persistent: TCGMatchManager = factory.fixture()
 var saved_actor: TCGCardInstance = persistent.board_state.player_front_row[2]
 saved_actor.switch_stance(Constants.Stance.ATTACK)
 saved_actor.current_hp = 30
 saved_actor.max_hp = 30
 saved_actor.mesmerized_by = null
 var saved_commander := actual(&"il_empress_rachel")
 var saved_rear := actual(&"mg_arch_mage_mara", false)
 place(persistent.board_state, saved_commander, 0, true)
 place(persistent.board_state, saved_rear, 0, true)
 var codec := Codec.new()
 var captured: Dictionary = codec.snapshot(persistent)
 check("real command checkpoint captures", captured.ok)
 if captured.ok:
  var restored: Dictionary = codec.restore(JSON.parse_string(JSON.stringify(captured.state)))
  check("real command checkpoint restores", restored.ok)
  if restored.ok:
   var resumed: TCGMatchManager = restored.manager
   var resumed_commander: TCGCardInstance = resumed.board_state.player_back_row[0]
   var original_result: Dictionary = persistent._commit_attack(true, saved_commander, Constants.Stance.ATTACK, saved_commander, false)
   var resumed_result: Dictionary = resumed._commit_attack(true, resumed_commander, Constants.Stance.ATTACK, resumed_commander, false)
   var original_state: Dictionary = codec.snapshot(persistent)
   var resumed_state: Dictionary = codec.snapshot(resumed)
   check("command continuation preserves complete state and RNG", original_result.ok and resumed_result.ok and original_state.ok and resumed_state.ok and factory.comparable(original_state.state) == factory.comparable(resumed_state.state))
   var records := CombatEventRecorder.new()
   records.setup(resumed)
   resumed._resolve_forward_order(resumed_commander, false)
   var order_record := records.events.filter(func(event: CombatEvent) -> bool: return event.kind == &"forward_order")
   check("typed replay records order as primitive data without Aura alias fires", order_record.size() == 1 and order_record[0].keyword == &"" and order_record[0].data.order_kind == "COMMAND" and JSON.stringify(records.to_dicts()).contains("forward_order"))
   resumed.free()
 persistent.free()
 factory.free()
 momentum.free()
 orders.free()
 stampede.free()
 print("TCG FORWARD COMBAT: %d checks; %d failures" % [checks, failures])
 get_tree().quit(0 if failures == 0 else 1)

#![cfg(feature = "iconic-s25-development")]
use etg::{
    card::CardSet,
    game::{Game, Kind, Stat},
    iconic_s25::{
        self as s25, BuffKind, Element, Life, actions, creatures,
        equipment::{self as gear, AttackType, DamageElement},
        grave, lifecycle as life, special_actions as sa, upkeep,
    },
};
fn game() -> Game {
    game_seed(73)
}
fn game_seed(seed: u32) -> Game {
    let mut g = Game::new(seed, CardSet::Original, 2, 0);
    g.use_iconic_s25_development();
    for side in 1..=2 {
        g.set_leader(side, side);
        g.init_player(side, 100, 100, 5, 1, 1, 1, vec![1500; 90]);
        g.get_player_mut(side).quanta = [40; 12];
        g.get_player_mut(side).hand = [0; 8];
    }
    g
}
fn code(name: &str) -> i16 {
    s25::DEFINITIONS
        .iter()
        .find(|d| d.source_id == name)
        .unwrap()
        .code
}
fn field(g: &mut Game, name: &str, side: i16, slot: usize) -> i16 {
    let id = g.new_thing(code(name), side);
    g.set_kind(id, Kind::Creature);
    g.get_player_mut(side).creatures[slot] = id;
    id
}
fn bare(g: &mut Game, side: i16, slot: usize) -> i16 {
    let id = g.new_thing(1502, side);
    g.set_kind(id, Kind::Creature);
    g.set(id, Stat::hp, 30);
    g.set(id, Stat::maxhp, 30);
    g.get_player_mut(side).creatures[slot] = id;
    id
}
fn hand(g: &mut Game, name: &str, side: i16) -> i16 {
    let id = g.new_thing(code(name), side);
    assert!(g.addCard(side, id) >= 0);
    id
}

use iconic_elements_native::backend::NativeEngine;
use serde_json::json;
use std::rc::Rc;
fn equipment(g: &mut Game, name: &str, holder: i16) -> i16 {
    let uid = g.new_thing(code(name), g.get_owner(holder));
    gear::equip(g, uid, holder);
    uid
}
#[test]
fn the_full_season_has_exactly_one_explicit_program_per_source_and_all_104_body_profiles() {
    assert_eq!(s25::DEFINITIONS.len(), 197);
    assert_eq!(
        s25::DEFINITIONS.iter().filter(|d| d.body.is_some()).count(),
        104
    );
    let mut codes: Vec<_> = s25::DEFINITIONS.iter().map(|d| d.code).collect();
    codes.sort();
    codes.dedup();
    assert_eq!(codes.len(), 197);
}
#[test]
fn both_conjurers_raise_exact_creatures_from_either_grave_with_printed_fee_undead_life_sleep_and_shared_budget()
 {
    for caster in ["mg_conjurer_michael", "sl_mushroom_spirit_taylor"] {
        for owner in [1, 2] {
            for corpse in [
                "il_legion_recruit",
                "sl_skeleton_warrior",
                "il_royal_guard",
                "tf_armored_wolf",
            ] {
                let mut g = game();
                let actor = field(&mut g, caster, 1, 7);
                let slot = if corpse == "tf_armored_wolf" { 8 } else { 0 };
                let target = field(&mut g, corpse, owner, slot);
                g.die(target);
                let fee = sa::raise_cost(&g, target);
                let bank = g.get_player(1).quanta;
                let element = g.get(actor, Stat::costele) as usize - 1;
                assert!(sa::can_raise(&g, actor, target));
                g.next(12, actor, target, true);
                assert!(!grave::contains(&g, target));
                assert_eq!(g.get_owner(target), 1);
                assert!(s25::life(&g, target) == Life::Undead);
                assert!(g.s25.awakening.contains(&target));
                assert_eq!(actions::spent(&g, actor), 1);
                assert_eq!(g.get_player(1).quanta[element], bank[element] - fee as u8);
                assert!(!sa::can_raise(&g, actor, target));
            }
        }
    }
}
#[test]
fn raise_rejections_are_atomic_for_wrong_stance_sleep_stale_gear_space_and_funds() {
    let mut g = game();
    let actor = field(&mut g, "mg_conjurer_michael", 1, 7);
    let target = field(&mut g, "mg_conjurer_michael", 2, 7);
    g.die(target);
    for problem in 0..6 {
        let mut x = g.clonegame();
        match problem {
            0 => actions::set_stance(&mut x, actor, false),
            1 => Rc::make_mut(&mut x.s25).awakening.push(actor),
            2 => x.get_player_mut(1).quanta = [0; 12],
            3 => {
                for slot in 8..23 {
                    field(&mut x, "tf_armored_wolf", 1, slot);
                }
            }
            4 => x.turn = 2,
            _ => {
                assert!(grave::raise(&mut x, 2, target, Life::Living));
            }
        }
        let before = x.hash();
        assert!(!sa::can_raise(&x, actor, target), "problem={problem}");
        x.next(12, actor, target, true);
        assert_eq!(x.hash(), before);
    }
    let gear = g.new_thing(code("tf_stamina_potion"), 2);
    grave::record(&mut g, gear);
    assert!(!sa::can_raise(&g, actor, gear));
}
#[test]
fn launch_is_an_exact_selected_payload_then_a_validated_single_action_with_two_total_recoil() {
    let mut g = game();
    let trebuchet = field(&mut g, "il_imperial_trebuchet", 1, 7);
    actions::set_stance(&mut g, trebuchet, false);
    let ally = bare(&mut g, 1, 0);
    g.set(ally, Stat::hp, 4);
    let target = bare(&mut g, 2, 0);
    let base = g.trueatk(trebuchet);
    assert!(!sa::can_launch(&g, trebuchet, target));
    let before = g.hash();
    g.next(14, trebuchet, target, true);
    assert_eq!(g.hash(), before);
    g.next(13, trebuchet, ally, true);
    assert_eq!(actions::spent(&g, trebuchet), 0);
    assert_eq!(g.truehp(ally), 4);
    assert!(sa::can_launch(&g, trebuchet, target));
    g.next(14, trebuchet, target, true);
    assert!(grave::contains(&g, ally));
    assert_eq!(g.truehp(target), 30 - base - 4);
    assert_eq!(actions::spent(&g, trebuchet), 1);
    assert_eq!(g.get(trebuchet, Stat::delayed), 2);
    assert!(sa::launch_payload(&g, trebuchet).is_none());
    assert_eq!(g.trueatk(trebuchet), base);
}
#[test]
fn stale_launch_payload_incarnation_and_invalid_friendly_target_never_sacrifice_or_spend() {
    let mut g = game();
    let actor = field(&mut g, "il_imperial_trebuchet", 1, 7);
    actions::set_stance(&mut g, actor, false);
    let ally = bare(&mut g, 1, 0);
    let enemy = bare(&mut g, 2, 0);
    assert!(!sa::can_choose_launch(&g, actor, actor));
    assert!(!sa::can_choose_launch(&g, actor, enemy));
    g.next(13, actor, ally, true);
    assert!(!sa::can_launch(&g, actor, ally));
    let before = g.hash();
    g.next(14, actor, ally, true);
    assert_eq!(g.hash(), before);
    g.die(ally);
    assert!(grave::raise(&mut g, 1, ally, Life::Living));
    assert!(!sa::can_launch(&g, actor, enemy));
    let before = g.hash();
    g.next(14, actor, enemy, true);
    assert_eq!(g.hash(), before);
    assert_eq!(actions::spent(&g, actor), 0);
}
#[test]
fn recoil_is_charged_on_a_fully_immune_hit_and_repair_only_restores_a_defending_mech() {
    let mut g = game();
    let actor = field(&mut g, "il_imperial_trebuchet", 1, 7);
    actions::set_stance(&mut g, actor, false);
    let enemy = field(&mut g, "mg_fire_mage_mik", 2, 7);
    equipment(&mut g, "gg_emberheart_amulet", enemy);
    let hp = g.truehp(enemy);
    g.next(8, actor, enemy, true);
    assert_eq!(g.truehp(enemy), hp);
    assert_eq!(g.get(actor, Stat::delayed), 1);
    for kind in [Life::Living, Life::Undead, Life::Mech] {
        let mut x = game();
        let id = field(&mut x, "il_imperial_trebuchet", 1, 7);
        s25::set_life(&mut x, id, kind);
        x.set(id, Stat::hp, 3);
        upkeep::owner_start(&mut x, 1);
        assert_eq!(x.truehp(id), if kind == Life::Mech { 4 } else { 3 });
        actions::set_stance(&mut x, id, false);
        upkeep::owner_start(&mut x, 1);
        assert_eq!(x.truehp(id), if kind == Life::Mech { 4 } else { 3 });
    }
}
#[test]
fn dispel_destroys_every_slot_and_bonus_but_preserves_stacks_stance_sleep_life_and_spent_actions_without_healing()
 {
    let mut g = game();
    let target = field(&mut g, "tf_wild_beast_crispy", 2, 7);
    actions::set_stance(&mut g, target, false);
    life::primary_kill(&mut g, target);
    equipment(&mut g, "il_imperial_sword", target);
    equipment(&mut g, "tf_scrap_shield", target);
    equipment(&mut g, "tf_jagged_armor", target);
    equipment(&mut g, "gg_emberheart_amulet", target);
    equipment(&mut g, "tf_stamina_potion", target);
    let items = gear::pieces(&g, target, false);
    assert_eq!(items.len(), 5);
    s25::apply_stacks(&mut g, target, Element::Poison, 2);
    s25::apply_buff(&mut g, target, BuffKind::Attack, 3, 2);
    life::add_shield(&mut g, target, 3);
    s25::overheal(&mut g, target, 4);
    g.set(target, Stat::hp, 2);
    g.set(target, Stat::delayed, 2);
    g.set(target, Stat::frozen, 2);
    s25::set_life(&mut g, target, Life::Undead);
    s25::apply_stacks(&mut g, target, Element::Fire, 3);
    Rc::make_mut(&mut g.s25).awakening.push(target);
    actions::spend(&mut g, target);
    sa::dispel(&mut g, target);
    assert_eq!(g.truehp(target), 2);
    assert_eq!(
        g.get(target, Stat::atk),
        creatures::profile(&g, target).unwrap().attack
    );
    assert_eq!(
        (
            life::permanent_attack(&g, target),
            life::overshield(&g, target),
            s25::overheal_value(&g, target)
        ),
        (0, 0, 0)
    );
    assert_eq!(s25::stacks(&g, target, Element::Fire), 3);
    assert!(s25::life(&g, target) == Life::Undead);
    assert!(!actions::defending(&g, target));
    assert!(g.s25.awakening.contains(&target));
    assert_eq!(actions::spent(&g, target), 1);
    assert!(gear::pieces(&g, target, false).is_empty());
    assert!(items.into_iter().all(|id| grave::contains(&g, id)));
    assert_eq!(
        (g.get(target, Stat::frozen), g.get(target, Stat::delayed)),
        (0, 0)
    );
}
#[test]
fn a_landed_dispel_hits_through_armor_removes_bonus_attack_and_clamps_growth_down_without_healing()
{
    for caster in ["mg_enchanter_luke", "mg_spellweaver_jess"] {
        let mut g = game();
        let actor = field(&mut g, caster, 1, 7);
        actions::set_stance(&mut g, actor, false);
        let target = field(&mut g, "tf_armored_wolf", 2, 7);
        s25::apply_buff(&mut g, target, BuffKind::Armor, 100, 3);
        s25::apply_buff(&mut g, target, BuffKind::Attack, 10, 3);
        s25::overheal(&mut g, target, 10);
        let cap = g.get(target, Stat::maxhp);
        g.next(8, actor, target, true);
        assert_eq!(g.truehp(target), cap);
        assert!(g.s25.buffs.iter().all(|b| b.target != target));
        assert!(s25::stacks(&g, target, Element::Hex) > 0);
    }
}
#[test]
fn cleanse_spends_only_tokens_in_insertion_order_and_double_ability_doubles_count_without_heal_or_damage()
 {
    for kind in [Life::Living, Life::Undead, Life::Mech] {
        for doubled in [false, true] {
            let mut g = game();
            let actor = field(&mut g, "mg_spellweaver_jess", 1, 7);
            let target = bare(&mut g, 1, 0);
            s25::set_life(&mut g, target, kind);
            s25::apply_stacks(&mut g, target, Element::Fire, 3);
            s25::apply_stacks(&mut g, target, Element::Frost, 3);
            g.set(target, Stat::hp, 10);
            g.delay(target, 2);
            if doubled {
                Rc::make_mut(&mut g.s25).weaving.push(actor);
            }
            g.next(8, actor, target, true);
            assert_eq!(g.truehp(target), 10);
            assert_eq!(g.get(target, Stat::delayed), 2);
            assert_eq!(
                s25::stacks(&g, target, Element::Fire),
                if doubled { 0 } else { 1 }
            );
            assert_eq!(
                s25::stacks(&g, target, Element::Frost),
                if doubled { 2 } else { 3 }
            );
            assert_eq!(actions::spent(&g, actor), 1);
        }
    }
    let mut g = game();
    let actor = field(&mut g, "mg_spellweaver_jess", 1, 7);
    let hurt = bare(&mut g, 1, 0);
    g.set(hurt, Stat::hp, 1);
    assert!(actions::automatic_target(&g, actor).is_none());
    s25::apply_stacks(&mut g, hurt, Element::Hex, 1);
    assert_eq!(actions::automatic_target(&g, actor), Some(hurt));
}
#[test]
fn all_thieves_take_only_permanent_gear_with_authored_chance_in_defense_and_home_or_discard_the_same_uid()
 {
    for name in [
        "sl_bandit_chris",
        "sl_bandit_morel",
        "sl_bandit_neal",
        "sl_gray_fox_cadi",
        "mg_luna_starpaw",
    ] {
        let mut taken = 0;
        for seed in 0..100 {
            let mut g = game_seed(seed);
            let actor = field(&mut g, name, 1, 7);
            let target = bare(&mut g, 2, 0);
            let item = equipment(&mut g, "tf_stamina_potion", target);
            let permanent = equipment(&mut g, "il_imperial_sword", target);
            g.next(8, actor, target, true);
            assert!(gear::attached(&g, item));
            if !gear::attached(&g, permanent) {
                taken += 1;
                assert!(g.get_player(1).hand_iter().any(|id| id == permanent));
                assert_eq!(g.get_owner(permanent), 1);
            }
        }
        if name == "mg_luna_starpaw" {
            assert_eq!(taken, 100)
        } else {
            assert!((25..75).contains(&taken), "{name}: {taken}");
        }
    }
    let mut g = game();
    let actor = field(&mut g, "mg_luna_starpaw", 1, 7);
    let target = bare(&mut g, 2, 0);
    let item = equipment(&mut g, "il_imperial_sword", target);
    for _ in 0..8 {
        let id = g.new_thing(1502, 1);
        g.addCard(1, id);
    }
    g.next(8, actor, target, true);
    assert!(grave::contains(&g, item));
    assert_eq!(g.get_owner(item), 1);
    assert_eq!(g.get_player(1).hand_len(), 8);
}
#[test]
fn disable_uses_exact_selected_piece_or_fixed_best_policy_and_keeps_the_other_slots_and_potion() {
    let mut g = game();
    let actor = field(&mut g, "tf_recycler_julia", 1, 7);
    actions::set_stance(&mut g, actor, false);
    let target = bare(&mut g, 2, 0);
    let sword = equipment(&mut g, "il_imperial_sword", target);
    let shield = equipment(&mut g, "tf_scrap_shield", target);
    let potion = equipment(&mut g, "tf_stamina_potion", target);
    assert!(sa::can_choose_disable(&g, actor, shield));
    g.next(15, actor, shield, true);
    g.next(8, actor, target, true);
    assert!(grave::contains(&g, shield));
    assert!(gear::attached(&g, sword));
    assert!(gear::attached(&g, potion));
    assert!(g.s25.disable_choices.is_empty());
    assert_eq!(actions::spent(&g, actor), 1);
    let mut g = game();
    let actor = field(&mut g, "tf_recycler_julia", 1, 7);
    actions::set_stance(&mut g, actor, false);
    let target = bare(&mut g, 2, 0);
    let item = equipment(&mut g, "il_imperial_sword", target);
    g.next(15, actor, item, true);
    gear::discard(&mut g, item);
    let before = g.hash();
    g.next(8, actor, target, true);
    assert_eq!(g.hash(), before);
    assert!(sa::can_choose_disable(&g, actor, 0));
    g.next(15, actor, 0, true);
    assert!(actions::can_attack(&g, actor, target));
}
#[test]
fn julias_gear_discount_is_a_turn_snapshot_and_all_other_hand_costs_stay_unchanged() {
    let mut g = game();
    let actor = field(&mut g, "tf_recycler_julia", 1, 7);
    let item = hand(&mut g, "tf_stamina_potion", 1);
    let body = hand(&mut g, "tf_armored_wolf", 1);
    assert_eq!(creatures::cost(&g, item), 1);
    s25::owner_start(&mut g, 1);
    assert_eq!(creatures::cost(&g, item), 0);
    assert_eq!(creatures::cost(&g, body), 2);
    actions::set_stance(&mut g, actor, false);
    assert_eq!(creatures::cost(&g, item), 0);
    s25::owner_start(&mut g, 1);
    assert_eq!(creatures::cost(&g, item), 1);
}
#[test]
fn momentum_carries_only_primary_overkill_to_one_native_back_rank_body_without_extra_riders_or_face_damage()
 {
    let mut g = game();
    let actor = field(&mut g, "bc_skydancer", 1, 7);
    actions::set_stance(&mut g, actor, false);
    let target = bare(&mut g, 2, 0);
    g.set(target, Stat::hp, 1);
    let rear_a = bare(&mut g, 2, 7);
    let rear_b = bare(&mut g, 2, 15);
    let captured = sa::momentum_capture(&g, actor, target);
    assert_eq!(captured.len(), 2);
    let face = g.truehp(2);
    g.next(8, actor, target, true);
    assert!(grave::contains(&g, target));
    assert_eq!((30 - g.truehp(rear_a)) + (30 - g.truehp(rear_b)), 3);
    assert_eq!(g.truehp(2), face);
    assert_eq!(actions::spent(&g, actor), 1);
    assert_eq!(s25::stacks(&g, rear_a, Element::Hex), 0);
}
#[test]
fn momentum_rechecks_captured_incarnation_hiding_and_fixed_parry_before_own_armor() {
    let mut g = game();
    let actor = field(&mut g, "bc_skydancer", 1, 7);
    actions::set_stance(&mut g, actor, false);
    let target = bare(&mut g, 2, 0);
    let guard = field(&mut g, "il_royal_guard", 2, 7);
    let captured = sa::momentum_capture(&g, actor, target);
    let hp = g.truehp(guard);
    sa::momentum(
        &mut g,
        actor,
        &captured,
        6,
        DamageElement::Magic,
        AttackType::Spell,
    );
    assert_eq!(
        g.truehp(guard),
        hp - 2,
        "six minus fixed Parry two minus armor two"
    );
    g.die(guard);
    assert!(grave::raise(&mut g, 2, guard, Life::Living));
    let before = g.hash();
    sa::momentum(
        &mut g,
        actor,
        &captured,
        10,
        DamageElement::Magic,
        AttackType::Spell,
    );
    assert_eq!(g.hash(), before);
}
#[test]
fn slider_attack_adds_half_hp_in_attack_and_defense_growth_is_stance_scoped() {
    for name in ["tf_sliding_christian", "tf_slippin_cyd"] {
        let mut g = game();
        let id = field(&mut g, name, 1, 7);
        let def = g.trueatk(id);
        actions::set_stance(&mut g, id, false);
        assert_eq!(g.trueatk(id), def + 1 + 2);
        g.set(id, Stat::hp, 3);
        assert_eq!(g.trueatk(id), def + 1 + 1);
        let hp = g.truehp(id);
        upkeep::owner_start(&mut g, 1);
        assert_eq!(g.truehp(id), hp);
        actions::set_stance(&mut g, id, true);
        upkeep::owner_start(&mut g, 1);
        assert_eq!(g.truehp(id), hp + 2);
    }
}
#[test]
fn standing_drain_reduces_only_fresh_income_without_clawing_back_banked_resources() {
    let mut g = game();
    let spirit = field(&mut g, "sl_mushroom_spirit_taylor", 2, 7);
    actions::set_stance(&mut g, spirit, false);
    assert_eq!(sa::fresh_income(&g, 1, 3), 2);
    assert_eq!(sa::fresh_income(&g, 1, 0), 0);
    assert_eq!(g.get_player(1).quanta, [40; 12]);
    let before = g.get_player(1).quanta[4];
    g.next(0, 0, 0, true);
    assert_eq!(
        g.get_player(1).quanta[4],
        before,
        "one fresh mark income is taxed, the old bank survives"
    );
    actions::set_stance(&mut g, spirit, true);
    assert_eq!(sa::fresh_income(&g, 1, 3), 3);
    g.die(spirit);
    assert_eq!(sa::fresh_income(&g, 1, 3), 3);
}
#[test]
fn soul_trap_pays_only_confirmed_primary_kills_immediately_in_the_actors_faction() {
    for caster in ["mg_conjurer_michael", "mg_enchanter_luke"] {
        for victim in [
            "il_legion_recruit",
            "il_royal_guard",
            "tf_armored_wolf",
            "mg_conjurer_michael",
        ] {
            let mut g = game();
            let actor = field(&mut g, caster, 1, 7);
            actions::set_stance(&mut g, actor, false);
            let target = field(
                &mut g,
                victim,
                2,
                if victim == "tf_armored_wolf" { 7 } else { 0 },
            );
            g.set(target, Stat::hp, 1);
            let cost = g.get(target, Stat::cost);
            let element = g.get(actor, Stat::costele) as usize - 1;
            let before = g.get_player(1).quanta[element];
            g.next(8, actor, target, true);
            assert!(grave::contains(&g, target));
            assert_eq!(g.get_player(1).quanta[element], before + cost as u8);
        }
    }
}
#[test]
fn spellweave_rolls_once_per_owner_start_and_doubles_only_ability_modifiers_and_landed_tokens() {
    let mut hits = 0;
    for seed in 0..80 {
        let mut g = game_seed(seed);
        let id = field(&mut g, "mg_spellweaver_jess", 1, 7);
        let plain = s25::armor_value(&g, id);
        sa::owner_start(&mut g, 1);
        let woven = sa::woven(&g, id);
        assert_eq!(s25::armor_value(&g, id), plain + if woven { 4 } else { 0 });
        if woven {
            hits += 1;
        }
        actions::set_stance(&mut g, id, false);
        let extra = if woven { 4 } else { 0 };
        assert_eq!(g.trueatk(id), 2 + 4 + extra);
        let target = bare(&mut g, 2, 0);
        g.next(8, id, target, true);
        let stacks = s25::stacks(&g, target, Element::Hex);
        assert!(if woven {
            stacks == 2 || stacks == 4
        } else {
            stacks == 1 || stacks == 2
        });
        g.die(id);
        assert!(!sa::woven(&g, id));
    }
    assert!(
        (20..60).contains(&hits),
        "deterministic 80-seed weave outcomes: {hits}"
    );
}
#[test]
fn explicit_choice_wire_values_are_appended_and_new_queries_or_invalid_wrong_mode_actions_are_pure()
{
    use etg::game::GameMove;
    for (opcode, movement) in [
        (12, GameMove::S25Raise(3, 4)),
        (13, GameMove::S25ChooseLaunch(3, 4)),
        (14, GameMove::S25Launch(3, 4)),
        (15, GameMove::S25ChooseDisable(3, 4)),
    ] {
        let raw: [i16; 3] = movement.into();
        assert_eq!(raw, [opcode, 3, 4]);
        let roundtrip: [i16; 3] = GameMove::from(raw).into();
        assert_eq!(roundtrip, raw);
    }
    let mut e = NativeEngine::default();
    let start = json!({"cmd":"start","decks":[vec![1502;40],vec![1502;40]],"marks":[3,3],"seed":73,"starting_side":0});
    assert_eq!(e.request(start)["ok"], true);
    let before = e.request(json!({"cmd":"state"}));
    for cmd in [
        json!({"cmd":"s25_choices"}),
        json!({"cmd":"action","side":0,"type":"raise","source_uid":3,"target_uid":4}),
        json!({"cmd":"action","side":0,"type":"choose_launch","source_uid":3,"payload_uid":4}),
        json!({"cmd":"action","side":0,"type":"launch","source_uid":3,"target_uid":4}),
        json!({"cmd":"action","side":0,"type":"choose_disable","source_uid":3,"gear_uid":0}),
    ] {
        assert_eq!(e.request(cmd)["ok"], false);
        assert_eq!(e.request(json!({"cmd":"state"})), before);
    }
    let start = json!({"cmd":"start","catalog_id":"iconic_s25_development_v1","decks":[vec![code("il_imperial_trebuchet");40],vec![code("il_imperial_trebuchet");40]],"marks":[4,4],"seed":73,"starting_side":0});
    assert_eq!(e.request(start)["ok"], true);
    let before = e.request(json!({"cmd":"state"}));
    for cmd in ["s25_choices", "s25_grave_actions"] {
        assert_eq!(e.request(json!({"cmd":cmd}))["ok"], true);
        assert_eq!(e.request(json!({"cmd":"state"})), before);
    }
}
#[test]
fn combined_new_actions_preserve_copy_on_write_observation_and_rng_parity() {
    let mut g = game();
    let actor = field(&mut g, "il_imperial_trebuchet", 1, 7);
    actions::set_stance(&mut g, actor, false);
    let payload = bare(&mut g, 1, 0);
    let target = bare(&mut g, 2, 0);
    let original = g.clonegame();
    let oldhash = original.hash();
    let mut quiet = g.clonegame();
    for (op, c, t) in [(13, actor, payload), (14, actor, target), (0, 0, 0)] {
        g.next(op, c, t, true);
        quiet.next(op, c, t, false);
    }
    assert_eq!(g.hash(), quiet.hash());
    assert_eq!(g.next32(), quiet.next32());
    assert_eq!(original.hash(), oldhash);
}
fn trace_request(
    e: &mut NativeEngine,
    commands: &mut Vec<serde_json::Value>,
    command: serde_json::Value,
) {
    let out = e.request(command.clone());
    assert_eq!(out["ok"], true, "{command}: {out}");
    commands.push(command);
}
fn trace_end(e: &mut NativeEngine, commands: &mut Vec<serde_json::Value>, prefer: i16) {
    let state = e.request(json!({"cmd":"state"}));
    let side = state["state"]["turn"].as_u64().unwrap() as usize;
    let hand = state["state"]["players"][side]["hand"].as_array().unwrap();
    let uid = if hand.len() == 8 {
        hand.iter()
            .find(|c| c["code"] == prefer)
            .unwrap_or(&hand[0])["uid"]
            .as_i64()
            .unwrap()
    } else {
        0
    };
    trace_request(
        e,
        commands,
        json!({"cmd":"action","side":side,"type":"end_turn","discard_uid":uid}),
    );
}
#[test]
fn normal_draw_fund_spawn_sleep_and_raise_trace_replays_without_sandbox_or_hidden_state_injection()
{
    let mut cards = vec![code("mg_conjurer_michael"); 20];
    cards.extend(vec![code("il_legion_recruit"); 20]);
    let start = json!({"cmd":"start","catalog_id":"iconic_s25_development_v1","decks":[cards.clone(),cards],"marks":[6,6],"seed":73,"starting_side":0});
    let mut e = NativeEngine::default();
    assert_eq!(e.request(start.clone())["ok"], true);
    let mut commands = Vec::new();
    let mut acted = false;
    for _ in 0..36 {
        let snapshot = e.request(json!({"cmd":"state"}));
        let side = snapshot["state"]["turn"].as_u64().unwrap() as usize;
        let legal = e.request(json!({"cmd":"s25_grave_actions"}));
        if let Some(row) = legal["raise"].as_array().unwrap().first() {
            trace_request(
                &mut e,
                &mut commands,
                json!({"cmd":"action","type":"raise","side":side,"source_uid":row["source_uid"],"target_uid":row["target_uid"]}),
            );
            acted = true;
            break;
        }
        if side == 0 {
            if let Some(c) = snapshot["state"]["players"][side]["hand"]
                .as_array()
                .unwrap()
                .iter()
                .find(|r| r["code"] == code("mg_conjurer_michael") && r["can_activate"] == true)
            {
                trace_request(
                    &mut e,
                    &mut commands,
                    json!({"cmd":"action","side":side,"type":"cast","source_uid":c["uid"]}),
                );
                continue;
            }
        }
        trace_end(&mut e, &mut commands, code("il_legion_recruit"));
    }
    assert!(acted);
    let final_state = e.request(json!({"cmd":"state"}));
    let mut replay = NativeEngine::default();
    assert_eq!(replay.request(start)["ok"], true);
    for cmd in commands {
        assert_eq!(replay.request(cmd)["ok"], true);
    }
    assert_eq!(replay.request(json!({"cmd":"state"})), final_state);
}
#[test]
fn normal_launch_selection_and_final_action_trace_replays_the_exact_uid_choice_and_effects() {
    let mut cards = vec![code("il_imperial_trebuchet"); 20];
    cards.extend(vec![code("il_legion_recruit"); 20]);
    let start = json!({"cmd":"start","catalog_id":"iconic_s25_development_v1","decks":[cards.clone(),cards],"marks":[4,4],"seed":73,"starting_side":0});
    let mut e = NativeEngine::default();
    assert_eq!(e.request(start.clone())["ok"], true);
    let mut commands = Vec::new();
    let mut acted = false;
    for _ in 0..50 {
        let state = e.request(json!({"cmd":"state"}));
        let side = state["state"]["turn"].as_u64().unwrap() as usize;
        let choices = e.request(json!({"cmd":"s25_choices"}));
        if let Some(row) = choices["launch"].as_array().unwrap().first() {
            let actor = row["source_uid"].clone();
            trace_request(
                &mut e,
                &mut commands,
                json!({"cmd":"action","side":side,"type":"choose_launch","source_uid":actor,"payload_uid":row["payload_uid"]}),
            );
            trace_request(
                &mut e,
                &mut commands,
                json!({"cmd":"action","side":side,"type":"launch","source_uid":actor,"target_uid":2}),
            );
            acted = true;
            break;
        }
        if side == 0 {
            let creatures = state["state"]["players"][side]["creatures"]
                .as_array()
                .unwrap();
            for c in state["state"]["players"][side]["hand"].as_array().unwrap() {
                if c["can_activate"] == true && !creatures.iter().any(|r| r["code"] == c["code"]) {
                    trace_request(
                        &mut e,
                        &mut commands,
                        json!({"cmd":"action","side":side,"type":"cast","source_uid":c["uid"]}),
                    );
                    break;
                }
            }
        }
        trace_end(&mut e, &mut commands, code("il_legion_recruit"));
    }
    assert!(acted);
    let final_state = e.request(json!({"cmd":"state"}));
    let mut replay = NativeEngine::default();
    assert_eq!(replay.request(start)["ok"], true);
    for cmd in commands {
        let out = replay.request(cmd);
        assert_eq!(out["ok"], true, "{out}");
    }
    assert_eq!(replay.request(json!({"cmd":"state"})), final_state);
}

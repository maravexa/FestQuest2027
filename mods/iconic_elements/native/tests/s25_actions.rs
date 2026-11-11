#![cfg(feature = "iconic-s25-development")]
use etg::{
    card::CardSet,
    game::{Game, GameMove, Stat},
    iconic_s25::{self, actions, BuffKind},
};
use iconic_elements_native::backend::NativeEngine;
use serde_json::{json, Value};
fn game() -> Game {
    let mut g = Game::new(41, CardSet::Original, 2, 0);
    g.use_iconic_s25_development();
    for side in 1..=2 {
        g.set_leader(side, side);
        g.init_player(side, 100, 100, 5, 1, 1, 1, vec![1500; 40]);
    }
    g
}
fn place(g: &mut Game, side: i16) -> i16 {
    let id = g.new_thing(1502, side);
    g.addCrea(side, id);
    id
}
#[test]
fn stance_opcode_appends_to_the_unchanged_original_wire_values_and_mutates_no_action_budget_or_rng()
{
    assert_eq!(<[i16; 3]>::from(GameMove::Cast(9, 11)), [1, 9, 11]);
    assert_eq!(<[i16; 3]>::from(GameMove::Resign(2)), [6, 2, 0]);
    assert_eq!(<[i16; 3]>::from(GameMove::S25Stance(9, true)), [7, 9, 1]);
    let mut a = game();
    let id = place(&mut a, 1);
    let mut b = a.clonegame();
    let casts = a.get(id, Stat::casts);
    let quanta = a.get_player(1).quanta;
    let hash = a.hash();
    a.next(7, id, 1, true);
    assert!(actions::defending(&a, id));
    assert_ne!(a.hash(), hash);
    assert_eq!(a.get(id, Stat::casts), casts);
    assert_eq!(a.get_player(1).quanta, quanta);
    assert_eq!(a.next32(), b.next32());
    assert!(!actions::can_change(&a, id, true));
}
#[test]
fn stance_admission_rejects_wrong_side_sleep_freeze_and_non_board_objects() {
    let mut g = game();
    let own = place(&mut g, 1);
    let enemy = place(&mut g, 2);
    let hand = g.new_thing(1502, 1);
    g.addCard(1, hand);
    assert!(actions::can_change(&g, own, true));
    assert!(!actions::can_change(&g, enemy, true));
    assert!(!actions::can_change(&g, hand, true));
    std::rc::Rc::make_mut(&mut g.s25).awakening.push(own);
    assert!(!actions::can_change(&g, own, true));
    std::rc::Rc::make_mut(&mut g.s25).awakening.clear();
    g.set(own, Stat::frozen, 1);
    assert!(!actions::can_change(&g, own, true));
}
#[test]
fn temporary_dodge_adds_and_resistance_keeps_the_strongest_while_both_renew_the_longest_window() {
    let mut g = game();
    let id = place(&mut g, 1);
    iconic_s25::apply_buff(&mut g, id, BuffKind::Dodge, 50, 3);
    iconic_s25::apply_buff(&mut g, id, BuffKind::Dodge, 30, 1);
    assert_eq!(iconic_s25::dodge_chance(&g, id), 80);
    iconic_s25::apply_buff(&mut g, id, BuffKind::Resist, 30, 3);
    iconic_s25::apply_buff(&mut g, id, BuffKind::Resist, 50, 1);
    for _ in 0..2 {
        iconic_s25::begin_handoff(&mut g);
    }
    iconic_s25::owner_start(&mut g, 1);
    assert_eq!(iconic_s25::dodge_chance(&g, id), 80);
    assert_eq!(iconic_s25::buff_value(&g, id, BuffKind::Resist), 50);
    for _ in 0..4 {
        iconic_s25::begin_handoff(&mut g);
    }
    iconic_s25::owner_start(&mut g, 1);
    assert_eq!(iconic_s25::dodge_chance(&g, id), 0);
    assert_eq!(iconic_s25::buff_value(&g, id, BuffKind::Resist), 0);
}
fn ok(value: Value) -> Value {
    assert_eq!(value["ok"], true, "{value}");
    value
}
#[test]
fn native_stance_actions_are_owned_atomic_and_unavailable_to_original_content() {
    for dev in [false, true] {
        let mut e = NativeEngine::default();
        let mut start = json!({"cmd":"start","decks":[vec![1500;40],vec![1500;40]],"marks":[5,5],"seed":41,"starting_side":0});
        if dev {
            start["catalog_id"] = json!(iconic_s25::CATALOG_ID);
        }
        ok(e.request(start));
        let spawn=ok(e.request(json!({"cmd":"sandbox","operation":"spawn","zone":"creature","side":0,"code":1502,"slot":0})));
        let id = spawn["state"]["players"][0]["creatures"][0]["uid"]
            .as_i64()
            .unwrap();
        let before = ok(e.request(json!({"cmd":"state"})))["state"].clone();
        let result =
            e.request(json!({"cmd":"action","type":"stance","side":0,"source_uid":id,"stance":1}));
        assert_eq!(result["ok"], dev);
        if dev {
            assert_eq!(
                result["state"]["players"][0]["creatures"][0]["s25"]["stance"],
                1
            );
            let current = result["state"].clone();
            assert_eq!(
                e.request(
                    json!({"cmd":"action","type":"stance","side":0,"source_uid":id,"stance":1})
                )["ok"],
                false
            );
            assert_eq!(ok(e.request(json!({"cmd":"state"})))["state"], current);
        } else {
            assert_eq!(ok(e.request(json!({"cmd":"state"})))["state"], before);
        }
    }
}

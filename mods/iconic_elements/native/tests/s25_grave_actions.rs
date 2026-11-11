#![cfg(feature = "iconic-s25-development")]
use etg::{
    card::CardSet,
    game::{Game, Kind, Stat},
    iconic_s25::{self as s25, actions, grave, grave_actions as ga, Life},
};
fn game() -> Game {
    let mut g = Game::new(73, CardSet::Original, 2, 0);
    g.use_iconic_s25_development();
    for side in 1..=2 {
        g.set_leader(side, side);
        g.init_player(side, 100, 100, 5, 1, 1, 1, vec![1500; 90]);
        g.get_player_mut(side).quanta = [40; 12];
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
fn play(g: &mut Game, name: &str, target: i16) -> i16 {
    let id = hand(g, name, g.turn);
    assert!(g.canactive(id));
    if g.requires_target(id) {
        assert!(g.can_target(id, target));
    }
    g.next(1, id, target, true);
    id
}

use iconic_elements_native::backend::NativeEngine;
use serde_json::{json, Value};
#[test]
fn each_skeleton_pays_its_source_spawn_cost_plus_one_from_its_own_faction_and_returns_same_uid_printed_and_sleeping(
) {
    for name in ["giant_skeleton", "sl_giant_skeleton", "sl_skeleton_warrior"] {
        let mut g = game();
        let corpse = field(&mut g, name, 1, 0);
        let printed_hp = g.get(corpse, Stat::maxhp);
        let cost = g.get(corpse, Stat::cost) + 1;
        s25::set_life(&mut g, corpse, Life::Mech);
        g.incrAtk(corpse, 20);
        g.set(corpse, Stat::maxhp, 50);
        g.set(corpse, Stat::hp, 0);
        g.die(corpse);
        assert!(ga::can_restless(&g, corpse));
        assert_eq!(ga::restless_cost(&g, corpse), cost);
        let before = g.get_player(1).quanta;
        g.next(10, corpse, 0, true);
        assert_eq!(g.get_player(1).quanta[1], before[1] - cost as u8);
        assert_eq!(&g.get_player(1).quanta[2..], &before[2..]);
        assert_eq!(g.getIndex(corpse), 0);
        assert_eq!(g.truehp(corpse), printed_hp);
        assert!(s25::life(&g, corpse) == Life::Undead);
        assert_eq!(s25::incarnation(&g, corpse), 1);
        assert!(g.s25.awakening.contains(&corpse));
        assert!(!grave::contains(&g, corpse));
        assert!(!ga::can_restless(&g, corpse));
        s25::owner_start(&mut g, 2);
        assert!(g.s25.awakening.contains(&corpse));
        s25::owner_start(&mut g, 1);
        assert!(actions::ready(&g, corpse));
    }
}
#[test]
fn restless_rejects_insufficient_funds_wrong_owner_non_skeleton_live_orphans_and_full_front_before_payment_or_rng(
) {
    let mut g = game();
    let corpse = field(&mut g, "sl_skeleton_warrior", 1, 0);
    g.die(corpse);
    let other = field(&mut g, "il_legion_recruit", 1, 0);
    g.die(other);
    let enemy = field(&mut g, "sl_skeleton_warrior", 2, 0);
    g.die(enemy);
    let orphan = g.new_thing(code("sl_skeleton_warrior"), 1);
    for id in [0, i16::MAX, other, enemy, orphan] {
        let before = g.hash();
        let next = g.clonegame().next32();
        assert!(!ga::can_restless(&g, id));
        ga::restless(&mut g, id);
        assert_eq!(g.hash(), before);
        assert_eq!(g.clonegame().next32(), next);
    }
    g.get_player_mut(1).quanta = [0; 12];
    let before = g.hash();
    ga::restless(&mut g, corpse);
    assert_eq!(g.hash(), before);
    g.get_player_mut(1).quanta = [40; 12];
    for slot in 0..7 {
        bare(&mut g, 1, slot);
    }
    let before = g.hash();
    assert!(!ga::can_restless(&g, corpse));
    ga::restless(&mut g, corpse);
    assert_eq!(g.hash(), before);
}
#[test]
fn restless_is_a_paid_grave_action_not_an_automatic_death_or_upkeep_replacement() {
    let mut g = game();
    let corpse = field(&mut g, "giant_skeleton", 1, 0);
    g.die(corpse);
    let before = g.get_player(1).quanta;
    s25::owner_start(&mut g, 1);
    s25::owner_start(&mut g, 2);
    assert!(grave::contains(&g, corpse));
    assert_eq!(g.getIndex(corpse), -1);
    assert_eq!(g.get_player(1).quanta, before);
}
#[test]
fn recycle_moves_the_exact_gear_from_either_grave_to_the_actors_hand_with_owner_transfer_and_one_shared_action(
) {
    for source_owner in [1, 2] {
        let mut g = game();
        let actor = field(&mut g, "sl_pirate_corsair", 1, 0);
        let chosen = hand(&mut g, "mg_flame_staff", source_owner);
        g.die(chosen);
        let other = hand(&mut g, "mg_frost_staff", source_owner);
        g.die(other);
        assert!(ga::can_recycle(&g, actor, chosen));
        let quanta = g.get_player(1).quanta;
        g.next(11, actor, chosen, true);
        assert!(g.get_player(1).hand_iter().any(|id| id == chosen));
        assert_eq!(g.get_owner(chosen), 1);
        assert!(!grave::contains(&g, chosen));
        assert!(grave::contains(&g, other));
        assert_eq!(g.get_player(1).quanta, quanta);
        assert_eq!(actions::spent(&g, actor), 1);
        assert!(!actions::ready(&g, actor));
        assert!(!ga::can_recycle(&g, actor, other));
        let ready_actor = field(&mut g, "sl_pirate_grunt", 1, 1);
        assert!(
            !ga::can_recycle(&g, ready_actor, chosen),
            "retrieved hand card is a stale grave target even for another ready actor"
        );
    }
}
#[test]
fn recycle_rejects_full_hand_living_worn_stale_and_special_targets_and_unavailable_actors_atomically(
) {
    let mut g = game();
    let actor = field(&mut g, "tf_recycler_crow", 1, 7);
    let item = hand(&mut g, "mg_heal_staff", 2);
    g.die(item);
    let spell = hand(&mut g, "il_special_bombard", 1);
    g.die(spell);
    let live = bare(&mut g, 2, 0);
    g.turn = 2;
    let worn = play(&mut g, "mg_frost_staff", live);
    g.turn = 1;
    for target in [0, i16::MAX, spell, live, worn] {
        let before = g.hash();
        assert!(!ga::can_recycle(&g, actor, target));
        ga::recycle(&mut g, actor, target);
        assert_eq!(g.hash(), before);
    }
    std::rc::Rc::make_mut(&mut g.s25).awakening.push(actor);
    assert!(!ga::can_recycle(&g, actor, item));
    std::rc::Rc::make_mut(&mut g.s25).awakening.clear();
    g.set(actor, Stat::frozen, 1);
    assert!(!ga::can_recycle(&g, actor, item));
    g.set(actor, Stat::frozen, 0);
    while g.get_player(1).hand_len() < 8 {
        hand(&mut g, "il_special_bombard", 1);
    }
    let before = g.hash();
    ga::recycle(&mut g, actor, item);
    assert_eq!(g.hash(), before);
    assert_eq!(actions::spent(&g, actor), 0);
    assert!(grave::contains(&g, item));
}
#[test]
fn grave_activations_preserve_copy_on_write_and_observation_rng_parity() {
    let mut g = game();
    let corpse = field(&mut g, "sl_skeleton_warrior", 1, 0);
    g.die(corpse);
    let actor = field(&mut g, "sl_pirate_grunt", 1, 1);
    let gear = hand(&mut g, "mg_heal_staff", 2);
    g.die(gear);
    let original = g.clonegame();
    let hash = original.hash();
    let mut quiet = g.clonegame();
    g.next(10, corpse, 0, true);
    quiet.next(10, corpse, 0, false);
    g.next(11, actor, gear, true);
    quiet.next(11, actor, gear, false);
    assert_eq!(g.hash(), quiet.hash());
    assert_eq!(g.next32(), quiet.next32());
    assert_eq!(original.hash(), hash);
}
fn engine(codes: Vec<i16>, mark: i16) -> (NativeEngine, Value) {
    let request = json!({"cmd":"start","catalog_id":"iconic_s25_development_v1","decks":[codes.clone(),codes],"marks":[mark,mark],"seed":73,"starting_side":0});
    let mut e = NativeEngine::default();
    let out = e.request(request.clone());
    assert_eq!(out["ok"], true, "{out}");
    (e, request)
}
#[test]
fn native_query_and_wrong_mode_actions_are_readonly_and_exact_normal_turn_restless_commands_replay()
{
    let (mut e, start) = engine(vec![code("sl_skeleton_warrior"); 40], 2);
    let mut commands = Vec::new();
    let mut acted = false;
    for _ in 0..16 {
        let before = e.request(json!({"cmd":"state"}));
        let legal = e.request(json!({"cmd":"s25_grave_actions"}));
        assert_eq!(legal["ok"], true);
        assert_eq!(
            e.request(json!({"cmd":"state"})),
            before,
            "legal query is pure, including revision and observations"
        );
        if let Some(row) = legal["restless"].as_array().unwrap().first() {
            let uid = row["source_uid"].clone();
            let cmd = json!({"cmd":"action","side":before["state"]["turn"],"type":"restless","source_uid":uid});
            let out = e.request(cmd.clone());
            assert_eq!(out["ok"], true, "{out}");
            commands.push(cmd);
            acted = true;
            break;
        }
        let side = before["state"]["turn"].as_u64().unwrap() as usize;
        let hand = before["state"]["players"][side]["hand"].as_array().unwrap();
        let discard = if hand.len() == 8 {
            hand[0]["uid"].as_i64().unwrap()
        } else {
            0
        };
        let cmd = json!({"cmd":"action","side":side,"type":"end_turn","discard_uid":discard});
        assert_eq!(e.request(cmd.clone())["ok"], true);
        commands.push(cmd);
    }
    assert!(acted);
    let final_state = e.request(json!({"cmd":"state"}));
    let mut replay = NativeEngine::default();
    assert_eq!(replay.request(start)["ok"], true);
    for command in commands {
        assert_eq!(replay.request(command)["ok"], true);
    }
    assert_eq!(replay.request(json!({"cmd":"state"})), final_state);
    let mut original = NativeEngine::default();
    assert_eq!(original.request(json!({"cmd":"start","decks":[vec![1500;40],vec![1500;40]],"marks":[2,2],"seed":73,"starting_side":0}))["ok"],true);
    let before = original.request(json!({"cmd":"state"}));
    for cmd in [
        json!({"cmd":"s25_grave_actions"}),
        json!({"cmd":"action","type":"restless","side":0,"source_uid":3}),
        json!({"cmd":"action","type":"recycle","side":0,"source_uid":3,"target_uid":4}),
    ] {
        assert_eq!(original.request(cmd)["ok"], false);
        assert_eq!(original.request(json!({"cmd":"state"})), before);
    }
}
#[test]
fn normal_play_discard_sleep_and_recycle_action_trace_replays_without_sandbox_or_hidden_state_injection(
) {
    let mut codes = vec![code("tf_recycler_crow"); 20];
    codes.extend(vec![code("mg_flame_staff"); 20]);
    let (mut e, start) = engine(codes, 3);
    let mut commands = Vec::new();
    let mut acted = false;
    for _ in 0..28 {
        let snapshot = e.request(json!({"cmd":"state"}));
        let side = snapshot["state"]["turn"].as_u64().unwrap() as usize;
        let legal = e.request(json!({"cmd":"s25_grave_actions"}));
        if let Some(row) = legal["recycle"].as_array().unwrap().first() {
            let cmd = json!({"cmd":"action","side":side,"type":"recycle","source_uid":row["source_uid"],"target_uid":row["target_uid"]});
            let out = e.request(cmd.clone());
            assert_eq!(out["ok"], true, "{out}");
            commands.push(cmd);
            acted = true;
            break;
        }
        if side == 0 {
            if let Some(card) = snapshot["state"]["players"][side]["hand"]
                .as_array()
                .unwrap()
                .iter()
                .find(|r| r["code"] == code("tf_recycler_crow") && r["can_activate"] == true)
            {
                let cmd =
                    json!({"cmd":"action","side":side,"type":"cast","source_uid":card["uid"]});
                assert_eq!(e.request(cmd.clone())["ok"], true);
                commands.push(cmd);
                continue;
            }
        }
        let snapshot = e.request(json!({"cmd":"state"}));
        let hand = snapshot["state"]["players"][side]["hand"]
            .as_array()
            .unwrap();
        let discard = if hand.len() == 8 {
            hand.iter()
                .find(|r| r["code"] == code("mg_flame_staff"))
                .unwrap_or(&hand[0])["uid"]
                .as_i64()
                .unwrap()
        } else {
            0
        };
        let cmd = json!({"cmd":"action","side":side,"type":"end_turn","discard_uid":discard});
        let out = e.request(cmd.clone());
        assert_eq!(out["ok"], true, "{out}");
        commands.push(cmd);
    }
    assert!(acted);
    let final_state = e.request(json!({"cmd":"state"}));
    let mut replay = NativeEngine::default();
    assert_eq!(replay.request(start)["ok"], true);
    for command in commands {
        let out = replay.request(command);
        assert_eq!(out["ok"], true, "{out}");
    }
    assert_eq!(replay.request(json!({"cmd":"state"})), final_state);
}

#[test]
fn original_wire_opcodes_remain_exact_and_new_grave_opcodes_are_appended() {
    use etg::game::GameMove::*;
    let cases = [
        (End(13), [0, 0, 13]),
        (Cast(17, 19), [1, 17, 19]),
        (Accept, [2, 0, 0]),
        (Mulligan, [3, 0, 0]),
        (Shuffle(23), [4, 0, 23]),
        (Foe(2), [5, 0, 2]),
        (Resign(1), [6, 1, 0]),
        (S25Stance(17, true), [7, 17, 1]),
        (S25Attack(17, 19), [8, 17, 19]),
        (S25SweepLeft(17, 19), [9, 17, 19]),
        (S25Restless(17), [10, 17, 0]),
        (S25Recycle(17, 19), [11, 17, 19]),
    ];
    for (movement, wire) in cases {
        assert_eq!(<[i16; 3]>::from(movement), wire);
        assert_eq!(<[i16; 3]>::from(etg::game::GameMove::from(wire)), wire);
    }
}

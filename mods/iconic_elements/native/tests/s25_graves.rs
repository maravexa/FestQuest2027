#![cfg(feature = "iconic-s25-development")]
use etg::{
    card::CardSet,
    game::{Game, GameMove, Kind, Stat},
    iconic_s25::{self, grave, BuffKind, Element, Life},
};
use iconic_elements_native::backend::NativeEngine;
use serde_json::{json, Value};
fn game() -> Game {
    let mut g = Game::new(53, CardSet::Original, 2, 0);
    g.use_iconic_s25_development();
    for side in 1..=2 {
        g.set_leader(side, side);
        g.init_player(side, 100, 100, 5, 1, 1, 1, vec![1500; 90]);
    }
    g
}
fn place(g: &mut Game, side: i16, slot: usize) -> i16 {
    let id = g.new_thing(1502, side);
    g.set_kind(id, Kind::Creature);
    g.get_player_mut(side).creatures[slot] = id;
    id
}
fn source(g: &mut Game, name: &str) -> i16 {
    let d = iconic_s25::DEFINITIONS
        .iter()
        .find(|d| d.source_id == name)
        .unwrap();
    let id = g.new_thing(d.code, 1);
    assert!(g.addCard(1, id) >= 0);
    g.get_player_mut(1).quanta = [40; 12];
    id
}
fn cast(g: &mut Game, name: &str, target: i16, observed: bool) -> i16 {
    let id = source(g, name);
    let raw: [i16; 3] = GameMove::Cast(id, target).into();
    g.next(raw[0], raw[1], raw[2], observed);
    id
}
fn end(g: &mut Game) {
    let id = if g.full_hand(g.turn) {
        g.get_player(g.turn).hand_iter().next().unwrap()
    } else {
        0
    };
    let raw: [i16; 3] = GameMove::End(id).into();
    g.next(raw[0], raw[1], raw[2], true);
}
#[test]
fn real_death_order_and_copy_on_write_graves_exclude_orphans_live_cards_and_repeated_deaths() {
    let mut g = game();
    let a = place(&mut g, 1, 0);
    let b = place(&mut g, 2, 0);
    let orphan = g.new_thing(1502, 1);
    assert!(!grave::contains(&g, orphan));
    assert!(!grave::contains(&g, a));
    let before = g.hash();
    let mut copy = g.clonegame();
    copy.die(a);
    assert_eq!(g.hash(), before);
    assert_ne!(g.hash(), copy.hash());
    g.die(b);
    g.die(a);
    g.die(b);
    assert_eq!(g.s25.graves, vec![b, a]);
    assert!(!grave::contains(&g, orphan));
    assert!(grave::contains(&g, a));
}
#[test]
fn regrowth_requires_the_exact_owned_grave_member_and_an_open_class_slot() {
    let mut g = game();
    let own = place(&mut g, 1, 0);
    let enemy = place(&mut g, 2, 0);
    let orphan = g.new_thing(1502, 1);
    g.die(own);
    g.die(enemy);
    let c = source(&mut g, "tf_special_regrowth");
    assert!(g.requires_target(c));
    assert!(g.can_target(c, own));
    assert!(!g.can_target(c, enemy));
    assert!(!g.can_target(c, orphan));
    assert!(!g.can_target(c, 0));
    for slot in 0..7 {
        place(&mut g, 1, slot);
    }
    assert!(
        !g.can_target(c, own),
        "outer native rows cannot substitute for a full minion row"
    );
}
#[test]
fn regrowth_restores_the_same_uid_printed_state_and_living_type_with_one_owner_turn_of_sleep() {
    let mut g = game();
    let id = place(&mut g, 1, 0);
    iconic_s25::set_life(&mut g, id, Life::Undead);
    iconic_s25::apply_buff(&mut g, id, BuffKind::Hp, 8, 3);
    iconic_s25::apply_buff(&mut g, id, BuffKind::Attack, 9, 3);
    g.set(id, Stat::poison, 2);
    g.delay(id, 3);
    iconic_s25::apply_stacks(&mut g, id, Element::Fire, 2);
    g.die(id);
    let spell = cast(&mut g, "tf_special_regrowth", id, true);
    assert_eq!(g.get_player(1).creatures[0], id);
    assert_eq!(g.get(id, Stat::hp), 3);
    assert_eq!(g.get(id, Stat::maxhp), 3);
    assert_eq!(g.get(id, Stat::atk), 3);
    assert_eq!(g.get(id, Stat::poison), 0);
    assert_eq!(g.get(id, Stat::delayed), 0);
    assert_eq!(iconic_s25::life(&g, id), Life::Living);
    assert!(g.s25.awakening.contains(&id));
    assert!(!grave::contains(&g, id));
    assert!(grave::contains(&g, spell));
    end(&mut g);
    assert_eq!(g.get(2, Stat::hp), 100);
    assert!(
        g.s25.awakening.contains(&id),
        "sleep persists through the enemy turn"
    );
    end(&mut g);
    assert!(!g.s25.awakening.contains(&id));
    end(&mut g);
    assert_eq!(g.get(2, Stat::hp), 97);
}
#[test]
fn necromancy_uses_both_graves_prefers_enemy_ties_and_moves_only_common_minions_to_front() {
    let mut g = game();
    let a = place(&mut g, 1, 0);
    let b = place(&mut g, 2, 0);
    let c = place(&mut g, 2, 1);
    g.die(a);
    g.die(b);
    g.die(c);
    for slot in 0..5 {
        place(&mut g, 1, slot);
    }
    cast(&mut g, "sl_special_necromancy", 0, true);
    assert_eq!(g.get_player(1).creatures[5], b);
    assert_eq!(g.get_player(1).creatures[6], c);
    assert!(grave::contains(&g, a));
    assert_eq!(g.get_owner(b), 1);
    assert_eq!(g.get_owner(c), 1);
    assert_eq!(iconic_s25::life(&g, b), Life::Undead);
    assert!(g.s25.awakening.contains(&b));
    assert!(g.get_player(1).creatures[7..].iter().all(|uid| *uid == 0));
}
#[test]
fn discarded_creatures_are_eligible_but_consumed_specials_are_not_and_reads_do_not_advance_rng() {
    let mut a = game();
    let id = a.new_thing(1502, 1);
    a.addCard(1, id);
    a.die(id);
    assert!(grave::contains(&a, id));
    let spell = source(&mut a, "tf_special_regrowth");
    let mut b = a.clonegame();
    let before = a.hash();
    let picks = grave::candidates(&a, spell);
    assert_eq!(picks, vec![id]);
    assert_eq!(a.hash(), before);
    assert_eq!(a.next32(), b.next32());
    let raw: [i16; 3] = GameMove::Cast(spell, id).into();
    a.next(raw[0], raw[1], raw[2], true);
    b.next(raw[0], raw[1], raw[2], false);
    assert_eq!(a.hash(), b.hash());
    assert_eq!(a.next32(), b.next32());
    assert!(b.take_observations().is_empty());
    assert!(grave::candidates(&a, spell).is_empty());
}
fn ok(v: Value) -> Value {
    assert_eq!(v["ok"], true, "{v}");
    v
}
fn state(e: &mut NativeEngine) -> Value {
    ok(e.request(json!({"cmd":"state"})))["state"].clone()
}
#[test]
fn native_api_lists_dead_targets_and_atomically_rejects_other_graves_and_stale_choices() {
    let mut e = NativeEngine::default();
    let code = iconic_s25::DEFINITIONS
        .iter()
        .find(|d| d.source_id == "tf_special_regrowth")
        .unwrap()
        .code;
    ok(e.request(json!({"cmd":"start","catalog_id":iconic_s25::CATALOG_ID,"decks":[vec![code;40],vec![1500;40]],"marks":[5,5],"seed":61,"starting_side":0})));
    let mut ids = vec![];
    for side in 0..2 {
        let reply=ok(e.request(json!({"cmd":"sandbox","operation":"spawn","side":side,"zone":"creature","code":1502,"slot":0})));
        let id = reply["state"]["players"][side]["creatures"][0]["uid"]
            .as_i64()
            .unwrap();
        ok(e.request(json!({"cmd":"sandbox","operation":"s25_destroy","uid":id})));
        ids.push(id);
    }
    ok(e.request(json!({"cmd":"sandbox","operation":"quanta","side":0,"element":5,"value":40})));
    let before = state(&mut e);
    let source = before["players"][0]["hand"][0]["uid"].as_i64().unwrap();
    assert_eq!(before["players"][0]["graveyard"][0]["uid"], ids[0]);
    let hand = &before["players"][0]["hand"][0];
    assert_eq!(hand["legal_targets"], json!([ids[0]]));
    assert_eq!(
        e.request(
            json!({"cmd":"action","type":"cast","side":0,"source_uid":source,"target_uid":ids[1]})
        )["ok"],
        false
    );
    assert_eq!(state(&mut e), before);
    ok(e.request(
        json!({"cmd":"action","type":"cast","side":0,"source_uid":source,"target_uid":ids[0]}),
    ));
    let after = state(&mut e);
    assert_eq!(after["players"][0]["creatures"][0]["uid"], ids[0]);
    assert_eq!(after["players"][0]["creatures"][0]["s25"]["sleeping"], true);
    let next = after["players"][0]["hand"][0]["uid"].as_i64().unwrap();
    assert_eq!(
        e.request(
            json!({"cmd":"action","type":"cast","side":0,"source_uid":next,"target_uid":ids[0]})
        )["ok"],
        false
    );
    assert_eq!(state(&mut e), after);
}
#[test]
fn native_necromancy_preserves_exact_player_order_rejects_duplicates_and_does_not_auto_fill_an_explicit_subset(
) {
    let mut e = NativeEngine::default();
    let code = iconic_s25::DEFINITIONS
        .iter()
        .find(|d| d.source_id == "sl_special_necromancy")
        .unwrap()
        .code;
    ok(e.request(json!({"cmd":"start","catalog_id":iconic_s25::CATALOG_ID,"decks":[vec![code;40],vec![1500;40]],"marks":[2,2],"seed":61,"starting_side":0})));
    let mut ids = vec![];
    for side in 0..2 {
        for slot in 0..2 {
            let reply=ok(e.request(json!({"cmd":"sandbox","operation":"spawn","side":side,"zone":"creature","code":1502,"slot":slot})));
            let id = reply["state"]["players"][side]["creatures"][0]["uid"]
                .as_i64()
                .unwrap();
            ok(e.request(json!({"cmd":"sandbox","operation":"s25_destroy","uid":id})));
            ids.push(id);
        }
    }
    ok(e.request(json!({"cmd":"sandbox","operation":"quanta","side":0,"element":2,"value":40})));
    let before = state(&mut e);
    let source = before["players"][0]["hand"][0]["uid"].as_i64().unwrap();
    for choices in [
        json!([ids[0], ids[0]]),
        json!([false]),
        json!([32767]),
        json!([ids[0], ids[1], ids[2], ids[3], ids[0], ids[1], ids[2], ids[3]]),
    ] {
        assert_eq!(e.request(json!({"cmd":"action","type":"cast","side":0,"source_uid":source,"grave_choices":choices}))["ok"],false);
        assert_eq!(state(&mut e), before);
    }
    let chosen = vec![ids[0], ids[3]];
    let reply = ok(e.request(
        json!({"cmd":"action","type":"cast","side":0,"source_uid":source,"grave_choices":chosen}),
    ));
    let after = &reply["state"];
    assert_eq!(
        after["players"][0]["creatures"]
            .as_array()
            .unwrap()
            .iter()
            .map(|unit| unit["uid"].as_i64().unwrap())
            .collect::<Vec<_>>(),
        chosen
    );
    assert_eq!(reply["action"]["grave_choices"], json!(chosen));
    assert_eq!(
        after["players"][1]["graveyard"].as_array().unwrap().len(),
        1
    );
    let next = after["players"][0]["hand"][0]["uid"].as_i64().unwrap();
    let result = ok(e.request(
        json!({"cmd":"action","type":"cast","side":0,"source_uid":next,"grave_choices":[]}),
    ));
    assert_eq!(
        result["state"]["players"][0]["creatures"]
            .as_array()
            .unwrap()
            .len(),
        2,
        "an empty explicit selection is not an automatic request"
    );
}
#[test]
fn chosen_grave_resolution_is_observation_independent_and_consumes_its_private_selection_once() {
    let mut a = game();
    let first = place(&mut a, 1, 0);
    let second = place(&mut a, 2, 0);
    a.die(first);
    a.die(second);
    let source = source(&mut a, "sl_special_necromancy");
    let mut b = a.clonegame();
    assert!(grave::valid_choices(&a, source, &[first, second]));
    let before = a.hash();
    assert!(!grave::valid_choices(&a, source, &[first, first]));
    assert_eq!(a.hash(), before);
    for game in [&mut a, &mut b] {
        std::rc::Rc::make_mut(&mut game.s25).pending_grave_choices = Some(vec![first, second]);
    }
    let raw: [i16; 3] = GameMove::Cast(source, 0).into();
    a.next(raw[0], raw[1], raw[2], true);
    b.next(raw[0], raw[1], raw[2], false);
    assert_eq!(a.hash(), b.hash());
    assert_eq!(a.next32(), b.next32());
    assert!(a.s25.pending_grave_choices.is_none());
    assert_eq!(a.get_player(1).creatures[0], first);
    assert_eq!(a.get_player(1).creatures[1], second);
}
#[test]
fn recalling_a_raised_sleeping_creature_clears_the_old_awakening_record_and_keeps_it_out_of_the_grave(
) {
    let mut g = game();
    let id = place(&mut g, 1, 0);
    g.die(id);
    cast(&mut g, "tf_special_regrowth", id, true);
    assert!(g.s25.awakening.contains(&id));
    cast(&mut g, "mg_special_recall", id, true);
    assert!(!g.s25.awakening.contains(&id));
    assert!(g.get_player(1).hand_iter().any(|uid| uid == id));
    assert!(!grave::contains(&g, id));
}
#[test]
fn grave_target_ai_search_is_deterministic_readonly_and_returns_a_legal_dead_uid_action() {
    let mut a = game();
    let id = place(&mut a, 1, 0);
    a.die(id);
    let card = source(&mut a, "tf_special_regrowth");
    // Remove alternative plays and fund the isolated target-enumeration regression.
    let other: Vec<_> = a
        .get_player(1)
        .hand_iter()
        .filter(|uid| *uid != card)
        .collect();
    for uid in other {
        a.remove(uid);
    }
    a.set(card, Stat::cost, 0);
    let before = a.hash();
    let mut b = a.clonegame();
    let raw = a.aisearch();
    assert_eq!(a.hash(), before);
    assert_eq!(raw, b.aisearch());
    assert_eq!(a.next32(), b.next32());
    let movement = GameMove::from([raw[0], raw[1], raw[2]]);
    assert!(
        matches!(movement,GameMove::Cast(source,target) if source==card && target==id),
        "AI must consider the grave target, got {raw:?}"
    );
}
#[test]
fn sleeping_grave_returns_block_enemy_targets_and_area_hits_but_allow_allied_healing_until_owner_upkeep(
) {
    let mut g = game();
    let id = place(&mut g, 1, 0);
    g.die(id);
    cast(&mut g, "tf_special_regrowth", id, true);
    let enemy_code = iconic_s25::DEFINITIONS
        .iter()
        .find(|d| d.source_id == "il_special_bombard")
        .unwrap()
        .code;
    let enemy_spell = g.new_thing(enemy_code, 2);
    g.addCard(2, enemy_spell);
    assert!(!g.can_target(enemy_spell, id));
    assert!(!g.canactive(id));
    let volley = iconic_s25::DEFINITIONS
        .iter()
        .position(|d| d.source_id == "il_special_arrow_volley")
        .unwrap() as i16;
    iconic_s25::resolve(volley, &mut g, enemy_spell, 0);
    assert_eq!(g.get(id, Stat::hp), 3);
    g.set(id, Stat::hp, 1);
    let ally_spell = source(&mut g, "gg_special_soothing_broth");
    let broth = iconic_s25::DEFINITIONS
        .iter()
        .position(|d| d.source_id == "gg_special_soothing_broth")
        .unwrap() as i16;
    iconic_s25::resolve(broth, &mut g, ally_spell, 0);
    assert_eq!(g.get(id, Stat::hp), 3);
    end(&mut g);
    assert!(g.s25.awakening.contains(&id));
    assert!(!g.can_target(enemy_spell, id));
    end(&mut g);
    assert!(!g.s25.awakening.contains(&id));
    assert!(g.can_target(enemy_spell, id));
}
#[test]
fn a_new_life_of_the_same_uid_invalidates_captured_old_pulses_without_reassigning_the_card() {
    let mut g = game();
    let id = place(&mut g, 1, 0);
    iconic_s25::pulse(&mut g, 1, id, iconic_s25::PulseKind::Heal, 3, 2, 0);
    let old = g.s25.pulses[0].clone();
    assert!(iconic_s25::pulse_valid(&g, &old));
    assert_eq!(iconic_s25::incarnation(&g, id), 0);
    g.die(id);
    assert!(grave::raise(&mut g, 1, id, Life::Living));
    assert_eq!(g.get_player(1).creatures[0], id);
    assert_eq!(iconic_s25::incarnation(&g, id), 1);
    assert!(!iconic_s25::pulse_valid(&g, &old));
    iconic_s25::pulse(&mut g, 1, id, iconic_s25::PulseKind::Heal, 3, 2, 0);
    assert!(iconic_s25::pulse_valid(&g, &g.s25.pulses[0]));
    let before = g.hash();
    let mut copy = g.clonegame();
    iconic_s25::next_incarnation(&mut copy, id);
    assert_eq!(g.hash(), before);
    assert_ne!(g.hash(), copy.hash());
    assert_eq!(g.next32(), copy.next32());
}

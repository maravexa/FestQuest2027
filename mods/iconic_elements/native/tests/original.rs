//! Exact Original rules fixtures, intentionally separate from upstream's mostly Open-set suite.
use etg::{
    card::CardSet,
    game::{Flag, Game, GameMove, Kind, Stat},
};
use iconic_elements_native::backend::NativeEngine;
use serde_json::{Value, json};
use etg::skill::{Event, Skill};

#[test]
fn compact_snapshots_preserve_live_state_and_readonly_failures() {
    let mut engine = NativeEngine::default();
    start(&mut engine);
    for _ in 0..15 {
        let mut full = ok(engine.request(json!({"cmd":"state"})));
        let compact = ok(engine.request(json!({"cmd":"state","compact":true})));
        for player in full["state"]["players"].as_array_mut().unwrap() {
            for card in player["deck"].as_array_mut().unwrap() {
                *card = json!({"uid":card["uid"],"code":card["code"]});
            }
        }
        assert_eq!(full, compact);
        let before = ok(engine.request(json!({"cmd":"state"})));
        assert_eq!(engine.request(json!({"cmd":"catalog","overrides":[{"code":3042}]}))["ok"], false);
        assert_eq!(engine.request(json!({"cmd":"generate_deck","e1":99,"e2":1}))["ok"], false);
        ok(engine.request(json!({"cmd":"metadata"})));
        assert_eq!(before, ok(engine.request(json!({"cmd":"state"}))));
        ok(engine.request(json!({"cmd":"ai","compact":true})));
    }
}

#[test]
fn death_observations_distinguish_damage_poison_and_non_death_removal() {
    for skill in [Skill::lightning, Skill::rewind, Skill::parallel, Skill::improve] {
        let mut observed = game(29);
        let source = place(&mut observed, 1101, 1);
        let target = place(&mut observed, 1603, 2);
        observed.setSkill(source, Event::Cast, match skill {
            Skill::lightning => &[Skill::lightning],
            Skill::rewind => &[Skill::rewind],
            Skill::parallel => &[Skill::parallel],
            _ => &[Skill::improve],
        });
        observed.set(source, Stat::cast, 0);
        observed.set(source, Stat::casts, 1);
        observed.set(target, Stat::hp, 1);
        let mut plain = observed.clone();
        let raw: [i16; 3] = GameMove::Cast(source, target).into();
        observed.next(raw[0], raw[1], raw[2], true);
        plain.next(raw[0], raw[1], raw[2], false);
        assert_eq!(observed.hash(), plain.hash());
        assert_eq!(observed.next32(), plain.next32());
        assert!(plain.take_observations().is_empty());
        let events = observed.take_observations();
        let deaths: Vec<_> = events.chunks_exact(15).filter(|event|event[0]==2).collect();
        if skill == Skill::lightning {
            assert_eq!(deaths.len(), 1);
            assert_eq!(&deaths[0][1..4], &[target, source, 3]);
        } else {
            assert!(deaths.is_empty(), "bounce/clone/transformation is not a death");
        }
    }
    let mut observed = game(7);
    let victim = place(&mut observed, 1603, 1);
    observed.set(victim, Stat::hp, 1);
    observed.set(victim, Stat::poison, 2);
    let raw: [i16;3] = GameMove::End(0).into();
    observed.next(raw[0],raw[1],raw[2],true);
    assert!(observed.take_observations().chunks_exact(15).any(|event|event[0]==2 && event[1]==victim && event[2]==0 && event[3]==2));
    let mut observed = game(9);
    let source = place(&mut observed, 1603, 1);
    let target = place(&mut observed, 1603, 2);
    observed.set(source, Stat::atk, 9);
    observed.set(target, Stat::hp, 1);
    observed.set(2, Stat::gpull, target);
    observed.next(raw[0],raw[1],raw[2],true);
    assert!(observed.take_observations().chunks_exact(15).any(|event|event[0]==2 && event[1]==target && event[2]==source && event[3]==1));
    let mut observed = game(11);
    let source = place(&mut observed, 1603, 1);
    let target = place(&mut observed, 1603, 2);
    observed.setSkill(source, Event::Cast, &[Skill::lightning]);
    observed.setSkill(target, Event::Predeath, &[Skill::bounce]);
    observed.set(source, Stat::cast, 0);
    observed.set(source, Stat::casts, 1);
    observed.set(target, Stat::hp, 1);
    let raw: [i16;3] = GameMove::Cast(source, target).into();
    observed.next(raw[0],raw[1],raw[2],true);
    assert!(observed.take_observations().chunks_exact(15).all(|event|event[0]!=2), "native predeath veto prevents a death observation");
}

fn game(seed: u32) -> Game {
    let mut g = Game::new(seed, CardSet::Original, 2, 0);
    for p in 1..=2 {
        g.set_leader(p, p);
    }
    for p in 1..=2 {
        g.init_player(p, 100, 100, 1, 1, 1, 1, vec![1100; 30]);
    }
    g
}
fn place(g: &mut Game, code: i16, owner: i16) -> i16 {
    let id = g.new_thing(code, owner);
    match g.get_card(code).kind {
        Kind::Creature => g.addCrea(owner, id),
        Kind::Permanent => g.addPerm(owner, id),
        Kind::Weapon => g.setWeapon(owner, id),
        Kind::Shield => g.setShield(owner, id),
        _ => panic!("Fixture must be a field card"),
    }
    id
}
fn cast(g: &mut Game, code: i16, target: i16) -> i16 {
    let owner = g.turn;
    // Fixtures replace the opening hand with the exact spell under test.
    g.get_player_mut(owner).hand = [0; 8];
    let id = g.new_thing(code, owner);
    g.addCard(owner, id);
    assert!(g.canactive(id), "Card {code} was not affordable");
    if g.requires_target(id) {
        assert!(
            g.can_target(id, target),
            "Card {code} cannot target {target}"
        );
    }
    g.r#move(GameMove::Cast(id, target));
    id
}
fn ok(reply: Value) -> Value {
    assert_eq!(reply["ok"], true, "{reply}");
    reply
}
fn start(engine: &mut NativeEngine) -> Value {
    ok(engine.request(
        json!({"cmd":"start","starting_side":0,"seed":12,"decks":[vec![1100;30],vec![1600;30]],"marks":[1,6]}),
    ))
}

#[test]
fn catalog_contains_all_478_exact_authored_rows_and_trigger_text() {
    let mut engine = NativeEngine::default();
    let r = ok(engine.request(json!({"cmd":"catalog"})));
    let cards = r["cards"].as_array().unwrap();
    assert_eq!(cards.len(), 478);
    let codes: std::collections::HashSet<_> =
        cards.iter().map(|c| c["code"].as_i64().unwrap()).collect();
    assert_eq!(codes.len(), 478);
    assert!(!codes.contains(&3042));
    assert_eq!(cards.iter().filter(|c| c["upgraded"] == true).count(), 239);
    for card in cards {
        assert!(!card["name"].as_str().unwrap().is_empty());
        assert!(card["description"].is_string());
    }
    let phoenix = cards.iter().find(|c| c["code"] == 1612).unwrap();
    assert!(
        phoenix["skills"]
            .as_object()
            .unwrap()
            .values()
            .any(|s| s.as_str().unwrap().contains("phoenix"))
    );
    assert!(
        phoenix["description"]
            .as_str()
            .unwrap()
            .to_lowercase()
            .contains("ash")
    );
}
#[test]
fn original_setup_has_100_hp_no_bonus_quanta_and_stable_reads() {
    let mut a = NativeEngine::default();
    let mut b = NativeEngine::default();
    let initial = start(&mut a);
    assert_eq!(initial, start(&mut b));
    assert_eq!(initial["state"]["phase"], "play");
    for player in initial["state"]["players"].as_array().unwrap() {
        assert_eq!(player["hp"], 100);
        assert_eq!(player["hand"].as_array().unwrap().len(), 7);
        assert!(
            player["quanta"]
                .as_object()
                .unwrap()
                .values()
                .all(|x| x == 0)
        );
    }
    assert_eq!(initial, ok(a.request(json!({"cmd":"state"}))));
}
#[test]
fn original_all_paid_opening_redraw_preserves_real_cards_without_zero_uid() {
    let mut a = NativeEngine::default();
    let mut b = NativeEngine::default();
    let command =
        json!({"cmd":"start","starting_side":0,"seed":44,"decks":[vec![1101;30],vec![2202;30]],"marks":[1,12]});
    let ar = ok(a.request(command.clone()));
    let br = ok(b.request(command));
    assert_eq!(ar, br);
    for p in ar["state"]["players"].as_array().unwrap() {
        let hand = p["hand"].as_array().unwrap();
        let deck = p["deck"].as_array().unwrap();
        assert_eq!(hand.len(), 7);
        assert_eq!(deck.len(), 23);
        let uids: std::collections::HashSet<_> = hand
            .iter()
            .chain(deck.iter())
            .map(|c| c["uid"].as_i64().unwrap())
            .collect();
        assert_eq!(uids.len(), 30);
        assert!(!uids.contains(&0));
    }
}
#[test]
fn invalid_cards_and_actions_restore_authoritative_state() {
    let mut e = NativeEngine::default();
    let before = start(&mut e);
    for command in [
        json!({"cmd":"start","starting_side":0,"decks":[vec![3042;30],vec![1100;30]],"marks":[1,1]}),
        json!({"cmd":"action","side":1,"type":"end_turn"}),
        json!({"cmd":"action","side":0,"type":"cast","source_uid":32767}),
        json!({"cmd":"action","side":0,"type":"end_turn","discard_uid":3}),
        json!({"cmd":"action","side":0,"type":"cast","source_uid":3.5}),
    ] {
        assert_eq!(e.request(command)["ok"], false);
        assert_eq!(before, ok(e.request(json!({"cmd":"state"}))));
    }
}
#[test]
fn difficulty_rebuilds_original_setup_only_before_moves() {
    let mut e = NativeEngine::default();
    start(&mut e);
    let r = ok(e.request(
        json!({"cmd":"configure","side":1,"hp":200,"draw_power":2,"deck_power":2,"mark_power":3}),
    ));
    let p = &r["state"]["players"][1];
    assert_eq!(p["hp"], 200);
    assert_eq!(p["deck"].as_array().unwrap().len(), 53);
    assert_eq!(p["mark_power"], 3);
    assert_eq!(p["draw_power"], 2);
    ok(e.request(json!({"cmd":"action","side":0,"type":"end_turn"})));
    assert_eq!(e.request(json!({"cmd":"configure","hp":500}))["ok"], false);
}
#[test]
fn exact_ai4_generation_is_deterministic_and_loadable() {
    let mut e = NativeEngine::default();
    for (e1, e2) in [(1, 6), (7, 12), (0, 0)] {
        let command = json!({"cmd":"generate_deck","e1":e1,"e2":e2,"seed":33});
        let deck = ok(e.request(command.clone()));
        assert_eq!(deck, ok(e.request(command)));
        assert_eq!(deck["codes"].as_array().unwrap().len(), 64);
        ok(e.request(json!({"cmd":"start","starting_side":0,"decks":[deck["codes"],deck["codes"]],"marks":[deck["mark"],deck["mark"]]})));
    }
}
#[test]
fn every_valid_imported_deck_starts_and_ai_can_make_its_first_moves() {
    let data: Value =
        serde_json::from_str(include_str!("../../data/vanilla/catalog.json")).unwrap();
    let mut count = 0;
    let mut rejected = 0;
    for deck in data["decks"].as_array().unwrap() {
        let mut e = NativeEngine::default();
        let r=e.request(json!({"cmd":"start","starting_side":0,"decks":[deck["codes"],vec![1100;30]],"marks":[deck["mark"],1],"seed":21}));
        if deck["valid"] == false {
            assert_eq!(r["ok"], false);
            assert_eq!(deck["name"], "Akebono");
            rejected += 1;
            continue;
        }
        ok(r);
        for _ in 0..3 {
            ok(e.request(json!({"cmd":"ai"})));
        }
        count += 1;
    }
    assert_eq!(count, 65);
    assert_eq!(rejected, 1);
}
#[test]
fn original_concession_retains_pending_inactive_semantics() {
    let mut e = NativeEngine::default();
    start(&mut e);
    let r = ok(e.request(json!({"cmd":"action","side":1,"type":"concede"})));
    assert_eq!(r["state"]["winner"], -1);
    assert_eq!(r["state"]["players"][1]["resigned"], true);
    let r = ok(e.request(json!({"cmd":"action","side":0,"type":"end_turn"})));
    assert_eq!(r["state"]["winner"], 0);
    assert_eq!(
        e.request(json!({"cmd":"action","side":0,"type":"end_turn"}))["ok"],
        false
    );
}
#[test]
fn administrative_disconnect_uses_upstream_death_immediately() {
    let mut e = NativeEngine::default();
    start(&mut e);
    let r = ok(e.request(json!({"cmd":"disconnect","side":1})));
    assert_eq!(r["state"]["winner"], 0);
    assert_eq!(e.request(json!({"cmd":"disconnect","side":0}))["ok"], false);
}
#[test]
fn playing_targeted_creature_is_untargeted_but_field_activation_targets() {
    let mut e = NativeEngine::default();
    let creatures: Vec<_> = vec![1101; 15].into_iter().chain(vec![1100; 15]).collect();
    ok(e.request(json!({"cmd":"start","starting_side":0,"seed":44,"decks":[creatures,vec![1100;30]],"marks":[1,1]})));
    let mut r = ok(e.request(json!({"cmd":"configure","side":0,"mark_power":99})));
    assert_eq!(
        r["state"]["players"][0]["hand"][0]["requires_target"],
        false
    );
    for side in [0, 1] {
        let hand = r["state"]["players"][side]["hand"].as_array().unwrap();
        let discard = if hand.len() == 8 {
            hand[0]["uid"].as_i64().unwrap()
        } else {
            0
        };
        r = ok(
            e.request(json!({"cmd":"action","side":side,"type":"end_turn","discard_uid":discard}))
        );
    }
    let uid = r["state"]["players"][0]["hand"]
        .as_array()
        .unwrap()
        .iter()
        .find(|c| c["code"] == 1101)
        .unwrap()["uid"]
        .clone();
    r = ok(
        e.request(json!({"cmd":"action","side":0,"type":"cast","source_uid":uid,"target_uid":0}))
    );
    assert_eq!(
        r["state"]["players"][0]["creatures"][0]["requires_target"],
        true
    );
    for side in [0, 1] {
        let hand = r["state"]["players"][side]["hand"].as_array().unwrap();
        let discard = if hand.len() == 8 {
            hand[0]["uid"].as_i64().unwrap()
        } else {
            0
        };
        r = ok(
            e.request(json!({"cmd":"action","side":side,"type":"end_turn","discard_uid":discard}))
        );
    }
    assert_eq!(
        e.request(json!({"cmd":"action","side":0,"type":"cast","source_uid":uid,"target_uid":0}))["ok"],
        false
    );
    r = ok(
        e.request(json!({"cmd":"action","side":0,"type":"cast","source_uid":uid,"target_uid":uid}))
    );
    assert!(
        r["state"]["players"][0]["creatures"]
            .as_array()
            .unwrap()
            .is_empty()
    );
}
#[test]
fn firebolt_and_drainlife_scale_from_original_pre_cost_quanta() {
    for (quanta, damage) in [(9, 3), (10, 6), (20, 9)] {
        let mut g = game(1);
        g.set_quanta(1, 6, quanta);
        cast(&mut g, 1604, 2);
        assert_eq!(g.get(2, Stat::hp), 100 - damage);
    }
    for (quanta, damage) in [(9, 2), (10, 4), (20, 6)] {
        let mut g = game(1);
        g.set(1, Stat::hp, 50);
        g.set_quanta(1, 11, quanta);
        cast(&mut g, 2108, 2);
        assert_eq!(g.get(2, Stat::hp), 100 - damage);
        assert_eq!(g.get(1, Stat::hp), 50 + damage);
    }
}
#[test]
fn poison_and_purify_retain_negative_poison_healing() {
    let mut g = game(2);
    g.set_quanta(1, 2, 9);
    cast(&mut g, 1208, 0);
    assert_eq!(g.get(2, Stat::poison), 2);
    g.set_quanta(1, 7, 9);
    cast(&mut g, 1706, 2);
    assert_eq!(g.get(2, Stat::poison), -2);
    g.set(2, Stat::hp, 80);
    g.r#move(GameMove::End(0));
    assert_eq!(g.get(2, Stat::hp), 82);
}

// Elements wiki: Dune Scorpion, Neurotoxin, and Purify. Neurotoxin grows the
// poison counter on card plays, rather than dealing immediate play damage.
#[test]
fn neurotoxin_requires_a_successful_hit_and_tracks_every_card_kind() {
    for attack in [0, 1, 2] {
        let mut g = game(41);
        let scorpion = place(&mut g, 2013, 1);
        g.set(scorpion, Stat::atk, attack);
        place(&mut g, 1036, 2); // One point of shield damage reduction.
        g.r#move(GameMove::End(0));
        assert_eq!(g.get(2, Flag::neuro), attack == 2);
        assert_eq!(g.get(2, Stat::poison), if attack == 2 { 1 } else { 0 });
    }
    let mut g = game(43);
    let scorpion = place(&mut g, 2013, 1);
    g.set(scorpion, Stat::atk, 1);
    g.r#move(GameMove::End(0));
    assert_eq!(g.get(2, Stat::hp), 99);
    g.die(scorpion);
    // Pillar, creature, weapon, shield, permanent, spell are all hand plays.
    for (index, code) in [1100, 1502, 1509, 1605, 1814, 1208].into_iter().enumerate() {
        for element in 1..=12 { g.set_quanta(2, element, 75); }
        cast(&mut g, code, 0);
        assert_eq!(g.get(2, Stat::poison), index as i16 + 2, "card {code}");
        assert_eq!(g.get(2, Stat::hp), 99, "playing a card increases poison, not immediate damage");
    }
    let creature = g.get_player(2).creatures[0];
    g.setSkill(creature, Event::Cast, &[Skill::growth(1, 1)]);
    g.set(creature, Stat::cast, 0);
    g.set(creature, Stat::casts, 1);
    g.r#move(GameMove::Cast(creature, 0));
    assert_eq!(g.get(2, Stat::poison), 7, "field activations are not card plays");
    cast(&mut g, 1706, 2);
    assert!(!g.get(2, Flag::neuro));
    assert_eq!(g.get(2, Stat::poison), -2, "Purify cures before the post-play neuro check");
    cast(&mut g, 1100, 0);
    assert_eq!(g.get(2, Stat::poison), -2);
}

#[test]
fn repeated_original_neurotoxin_is_idempotent_and_purify_clears_it() {
    let mut g = game(45);
    g.add_neuro(2);
    g.add_neuro(2);
    assert_eq!(g.neuro_stacks(2), 1);
    g.turn = 2;
    for element in 1..=12 { g.set_quanta(2, element, 75); }
    cast(&mut g, 1100, 0);
    assert_eq!(g.get(2, Stat::poison), 1, "Original applies one Neurotoxin penalty per card play");
    g.turn = 1;
    for element in 1..=12 { g.set_quanta(1, element, 75); }
    cast(&mut g, 1706, 2);
    assert_eq!(g.neuro_stacks(2), 0);
    assert_eq!(g.get(2, Stat::neuro), 0);
}

#[test]
fn original_healing_precedes_attacks_and_first_lethal_result_is_sticky() {
    let mut g = game(47);
    g.set(2, Stat::hp, 2);
    g.set(2, Stat::poison, -2);
    let frog = place(&mut g, 1502, 1);
    g.set(frog, Stat::atk, 3);
    let raw: [i16; 3] = GameMove::End(0).into();
    g.next(raw[0], raw[1], raw[2], true);
    assert_eq!(g.winner, 0, "Purify heals before incoming attacks");
    assert_eq!(g.get(2, Stat::hp), 1);
    let events = g.take_observations();
    let health: Vec<_> = events.chunks_exact(15).filter(|event| event[1] == 2 && event[0] != 4).collect();
    assert_eq!((health[0][0], health[0][4], health[0][9]), (3, 2, 4));
    assert_eq!((health[1][0], health[1][4], health[1][9]), (1, 3, 1));

    let mut g = game(49);
    g.set(2, Stat::hp, 2);
    let lethal = place(&mut g, 1502, 1);
    let heal = place(&mut g, 1502, 1);
    g.set(lethal, Stat::atk, 3);
    g.set(heal, Stat::atk, -5);
    g.next(raw[0], raw[1], raw[2], true);
    assert_eq!(g.winner, 1, "later committed healing cannot resurrect a defeated player");
    assert_eq!(g.get(2, Stat::hp), 4);
    let events = g.take_observations();
    let health: Vec<_> = events.chunks_exact(15).filter(|event| event[1] == 2 && event[0] != 4).collect();
    assert_eq!((health[0][0], health[0][9]), (1, -1));
    assert_eq!((health[1][0], health[1][9]), (3, 4));
}

#[test]
fn sacrifice_inverts_damage_and_healing_without_reordering_observations() {
    let mut observed = game(51);
    observed.set(2, Stat::hp, 90);
    observed.set(2, Stat::sosa, 2);
    observed.set(2, Stat::poison, -2);
    let frog = place(&mut observed, 1502, 1);
    observed.set(frog, Stat::atk, 3);
    let mut plain = observed.clone();
    let raw: [i16; 3] = GameMove::End(0).into();
    observed.next(raw[0], raw[1], raw[2], true);
    plain.next(raw[0], raw[1], raw[2], false);
    assert_eq!(observed.hash(), plain.hash());
    assert_eq!(observed.next32(), plain.next32());
    let events = observed.take_observations();
    let health: Vec<_> = events.chunks_exact(15).filter(|event| event[1] == 2 && event[0] != 4).collect();
    assert_eq!((health[0][0], health[0][3], health[0][9]), (1, 2, 88));
    assert_eq!((health[1][0], health[1][3], health[1][9]), (3, 1, 91));
}
#[test]
fn shield_dr_and_original_adrenaline_attack_count() {
    let mut g = game(2);
    place(&mut g, 1036, 2);
    let frog = place(&mut g, 1502, 1);
    assert_eq!(g.truedr(g.get_shield(2), frog), 1);
    g.r#move(GameMove::End(0));
    assert_eq!(g.get(2, Stat::hp), 98);
    let mut g = game(2);
    let frog = place(&mut g, 1502, 1);
    g.set(frog, Stat::adrenaline, 1);
    g.r#move(GameMove::End(0));
    assert_eq!(g.get(2, Stat::hp), 88);
}

#[test]
fn original_burrow_halves_live_strength_and_terminal_volley_tracks_overkill() {
    let mut g = game(13);
    let antlion = place(&mut g, 1409, 1);
    g.set(antlion, Stat::casts, 1);
    g.set_quanta(1, 4, 1);
	assert!(!g.get(antlion, Flag::burrowed));
	assert_eq!(g.trueatk(antlion), 8);
    g.r#move(GameMove::Cast(antlion, 0));
	assert!(g.get(antlion, Flag::burrowed));
	assert_eq!(g.trueatk(antlion), 4);
    g.incrAtk(antlion, 2);
	assert_eq!(g.trueatk(antlion), 5, "buffs remain inside burrow's live half-strength rule");

    let mut lethal = game(14);
    lethal.set(2, Stat::hp, 5);
    let first = place(&mut lethal, 1502, 1);
    let second = place(&mut lethal, 1502, 1);
    lethal.set(first, Stat::atk, 4);
    lethal.set(second, Stat::atk, 4);
    lethal.r#move(GameMove::End(0));
    assert_eq!(lethal.winner, 1);
    assert_eq!(lethal.get(2, Stat::hp), -3, "every committed attack lands after lethal");
}
#[test]
fn phoenix_death_creates_original_ash_and_rebirth_restores_phoenix() {
    for (phoenix, ash) in [(1612, 1613), (3612, 3613)] {
        let mut g = game(3);
        let id = place(&mut g, phoenix, 1);
        g.die(id);
        let ash_id = g.get_player(1).creatures[0];
        assert_ne!(ash_id, id);
        assert_eq!(g.get(ash_id, Stat::card), ash);
        g.set(ash_id, Stat::casts, 1);
        g.set_quanta(1, 6, 1);
        assert!(g.canactive(ash_id));
        g.r#move(GameMove::Cast(ash_id, 0));
        assert_eq!(g.get(ash_id, Stat::card), phoenix);
        assert!(g.get(ash_id, Flag::airborne));
    }
}
#[test]
fn pillar_stacking_quantum_and_pendulum_follow_upstream_resource_rules() {
    let mut g = game(4);
    let pillar = place(&mut g, 1600, 1);
    place(&mut g, 1600, 1);
    assert_eq!(g.get(pillar, Stat::charges), 2);
    assert_eq!(g.count_permanents(1), 1);
    g.r#move(GameMove::End(0));
    assert_eq!(g.get_quanta(1, 6), 2);
    assert_eq!(g.get_quanta(1, 1), 1);
    let mut g = game(4);
    place(&mut g, 1002, 1);
    g.r#move(GameMove::End(0));
    assert_eq!(
        g.get_player(1)
            .quanta
            .iter()
            .map(|&n| n as u16)
            .sum::<u16>(),
        4
    );
    let mut g = game(4);
    let pend = place(&mut g, 1650, 1);
    g.r#move(GameMove::End(0));
    assert_eq!(g.get_quanta(1, 6), 1);
    assert!(g.get(pend, Flag::pendstate));
    g.r#move(GameMove::End(0));
    g.r#move(GameMove::End(0));
    assert_eq!(g.get_quanta(1, 6), 1);
    assert_eq!(g.get_quanta(1, 1), 3);
    assert!(!g.get(pend, Flag::pendstate));
}
#[test]
fn quanta_presentation_patch_does_not_change_rng_or_engine_hash() {
    for resource in [1002, 1600, 3002, 3600, 1650, 3650] {
        let mut with_fx = game(55);
        place(&mut with_fx, resource, 1);
        place(&mut with_fx, resource, 1);
        let mut without_fx = with_fx.clone();
        let action: [i16; 3] = GameMove::End(0).into();
        let fx = with_fx.next(action[0], action[1], action[2], true).unwrap();
        without_fx.next(action[0], action[1], action[2], false);
        assert_eq!(
            with_fx.hash(),
            without_fx.hash(),
            "FX mutated resource {resource}"
        );
        assert!(!fx.is_empty(), "resource {resource} produced no FX");
        assert_eq!(
            with_fx.next32(),
            without_fx.next32(),
            "FX consumed RNG for {resource}"
        );
    }
}
#[test]
fn destroy_and_steal_consume_one_original_stack_charge() {
    let mut g = game(5);
    let wall = place(&mut g, 1211, 2);
    assert_eq!(g.get(wall, Stat::charges), 7);
    g.destroy(wall);
    assert_eq!(g.get(wall, Stat::charges), 6);
    assert_eq!(g.get_shield(2), wall);
    g.set_quanta(1, 11, 10);
    cast(&mut g, 2105, wall);
    assert_eq!(g.get(wall, Stat::charges), 5);
    let stolen = g.get_shield(1);
    assert_ne!(stolen, 0);
    assert_eq!(g.get(stolen, Stat::card), 1211);
    assert_eq!(g.get(stolen, Stat::charges), 1);
}
#[test]
fn gravity_pull_redirects_airborne_damage_into_the_guard() {
    let mut g = game(6);
    let guard = place(&mut g, 1304, 2);
    let bird = place(&mut g, 1908, 1);
    assert!(g.get(bird, Flag::airborne));
    g.set(2, Stat::gpull, guard);
    let hp = g.truehp(guard);
    g.r#move(GameMove::End(0));
    assert_eq!(g.get(2, Stat::hp), 100);
    assert_eq!(g.truehp(guard), hp - 3);
    assert_eq!(g.get_quanta(1, 8), 1);
}
#[test]
fn gravity_pull_redirects_weapon_damage_into_the_guard() {
    let mut g = game(61);
    let guard = place(&mut g, 1302, 2);
    let sword = place(&mut g, 1028, 1);
    assert!(g.get_kind(sword) == Kind::Weapon);
    g.set(2, Stat::gpull, guard);
    let guard_hp = g.truehp(guard);
    let player_hp = g.get(2, Stat::hp);
    g.r#move(GameMove::End(0));
    assert_eq!(g.get(2, Stat::hp), player_hp);
    assert_eq!(g.truehp(guard), guard_hp - 3);
}
#[test]
fn immaterial_cloak_and_reflect_use_original_targeting_and_damage() {
    let mut g = game(7);
    let creature = place(&mut g, 1502, 2);
    let spell = g.new_thing(1604, 1);
    g.get_player_mut(1).hand = [0; 8];
    g.addCard(1, spell);
    g.set_quanta(1, 6, 10);
    assert!(g.can_target(spell, creature));
    g.set(creature, Flag::immaterial, true);
    assert!(!g.can_target(spell, creature));
    g.set(creature, Flag::immaterial, false);
    let cloak = place(&mut g, 2114, 2);
    assert!(g.is_cloaked(2));
    assert!(!g.can_target(spell, creature));
    assert!(g.can_target(spell, 2));
    assert!(!g.can_target(spell, cloak));
    g.remove(cloak);
    place(&mut g, 1808, 2);
    g.r#move(GameMove::Cast(spell, 2));
    assert_eq!(g.get(2, Stat::hp), 100);
    assert_eq!(g.get(1, Stat::hp), 94);
}
#[test]
fn exact_upstream_ai_is_deterministic_and_reaches_terminal() {
    for seed in [1, 23, 101] {
        let mut decks = Vec::new();
        let mut marks = Vec::new();
        for (e1, e2) in [(6, 7), (3, 11)] {
            let mut d = etg::deckgen::deckgen_ai4(e1, e2, seed);
            marks.push(d.pop().unwrap() - 9010);
            decks.push(d);
        }
        let mut a = NativeEngine::default();
        let mut b = NativeEngine::default();
        let start = json!({"cmd":"start","starting_side":0,"decks":decks,"marks":marks,"seed":seed});
        ok(a.request(start.clone()));
        ok(b.request(start));
        let mut terminal = false;
        for _ in 0..1200 {
            let ar = ok(a.request(json!({"cmd":"ai"})));
            let br = ok(b.request(json!({"cmd":"ai"})));
            assert_eq!(ar["state"]["hash"], br["state"]["hash"]);
            assert_eq!(ar["action"], br["action"]);
            if ar["state"]["winner"] != -1 {
                terminal = true;
                break;
            }
        }
        assert!(
            terminal,
            "Original AI failed to finish seed {seed} within 1200 moves"
        );
    }
}

#[test]
fn custom_card_values_are_match_local_and_follow_draws_clones_and_transformations() {
    let mut engine = NativeEngine::default();
    let initial = ok(engine.request(json!({"cmd":"start","starting_side":0,"seed":19,
        "decks":[vec![1603;30],vec![1700;30]],"marks":[6,7],
        "overrides":[{"code":1603,"attack":9,"hp":14,"cost":0,"cast_cost":0}]})));
    let modified = ok(engine.request(json!({"cmd":"catalog","overrides":[{"code":1603,"attack":9,"hp":14,"cost":0}]})));
    assert!(modified["cards"].as_array().unwrap().iter().find(|c|c["code"]==1603).unwrap()["description"].as_str().unwrap().contains("9|14"));
    let hand = initial["state"]["players"][0]["hand"].as_array().unwrap();
    assert_eq!(hand[0]["attack"],9);
    assert_eq!(hand[0]["hp"],14);
    assert_eq!(hand[0]["cost"],0);
    let played = ok(engine.request(json!({"cmd":"action","side":0,"type":"cast","source_uid":hand[0]["uid"]})));
    assert_eq!(played["state"]["players"][0]["creatures"][0]["hp"],14);
    let ended = ok(engine.request(json!({"cmd":"action","side":0,"type":"end_turn"})));
    ok(engine.request(json!({"cmd":"action","side":1,"type":"end_turn","discard_uid":ended["state"]["players"][1]["hand"][0]["uid"]})));
    let state = ok(engine.request(json!({"cmd":"state"})));
    assert!(state["state"]["players"][0]["hand"].as_array().unwrap().iter().all(|c| c["hp"]==14 && c["cost"]==0));
    let mut baseline = NativeEngine::default();
    let raw = ok(baseline.request(json!({"cmd":"catalog"})));
    assert_ne!(raw["cards"].as_array().unwrap().iter().find(|c|c["code"]==1603).unwrap()["hp"],14);
    let mut g = game(88);
    let mut card = g.get_card(1603);
    card.attack = 9;
    card.health = 14;
    card.cost = 0;
    g.set_card_overrides(vec![card]);
    let mut twin = g.clone();
    let summoned = place(&mut twin,1603,1);
    assert_eq!(twin.truehp(summoned),14);
    let transformed = place(&mut twin,1702,1);
    twin.transform(transformed,1603);
    assert_eq!(twin.trueatk(transformed),9);
    assert_eq!(twin.truehp(transformed),14);
    assert!(twin.thingText(transformed).contains("14"));
}

#[test]
fn invalid_customization_cannot_replace_a_running_match() {
    let mut engine = NativeEngine::default();
    let initial = start(&mut engine);
    for changes in [json!([{"code":1603,"cost":-1}]),json!([{"code":1603,"skills":"unknown"}]),json!([{"code":1603,"hp":1.5}]),json!([{"code":3042,"hp":5}])] {
        assert_eq!(engine.request(json!({"cmd":"start","starting_side":0,"decks":[vec![1100;30],vec![1100;30]],"marks":[1,1],"overrides":changes}))["ok"],false);
        assert_eq!(ok(engine.request(json!({"cmd":"state"})))["state"]["hash"],initial["state"]["hash"]);
    }
}

#[test]
fn flash1327_patience_bonuses_distinguish_water_and_flooded_slots() {
    let mut g = game(73);
    g.get_player_mut(1).quanta.fill(99);
    place(&mut g, 1730, 1);
    let flooding = place(&mut g, 1713, 1);
    g.set(flooding, Stat::flooding, 5);
    let frog = place(&mut g, 1502, 1);
    let mut water = Vec::new();
    for _ in 1..8 {
        let creature = place(&mut g, 1502, 1);
        // Use a fixed 3/3 body with Water identity to isolate the bonus and slot rules.
        g.transform(creature, 1701);
        g.set(creature, Stat::atk, 3);
        g.set(creature, Stat::hp, 3);
        g.set(creature, Stat::maxhp, 3);
        water.push(creature);
    }
    g.v_endturn(1);
    assert_eq!((g.get(frog,Stat::atk),g.get(frog,Stat::hp)),(5,5));
    for (index, &creature) in water.iter().enumerate() {
        let bonus = if index + 1 >= 5 { 5 } else { 2 };
        assert_eq!((g.get(creature,Stat::atk),g.get(creature,Stat::hp)),(3+bonus,3+bonus));
    }
    assert_eq!(g.get(2,Stat::hp),100,"Patience delays all creature attacks");
}

#[test]
fn flooding_preserves_five_slots_and_existing_exemptions() {
    for threshold in [5] {
        let mut g=game(17);
        g.get_player_mut(1).quanta.fill(99);
        let flooding=place(&mut g,1713,1);
        g.set(flooding,Stat::flooding,threshold);
        let mut creatures=Vec::new();
        for _ in 0..12 { creatures.push(place(&mut g,1502,1)); }
        g.set(creatures[9],Flag::immaterial,true);
        g.set(creatures[10],Flag::burrowed,true);
        g.transform(creatures[11],1701); // Water survives.
        g.v_endturn(1);
        for (slot,&creature) in creatures.iter().enumerate() {
            assert_eq!(g.getIndex(creature)>=0,slot < 5 || slot>=9,"slot {slot}, threshold {threshold}");
        }
    }
}

#[test]
fn fresh_mutation_survivors_receive_an_activation() {
    let mut usable=0;
    for spell in [1108,3108] {
        for seed in 0..64 {
            let mut g=game(seed);
            g.get_player_mut(1).quanta.fill(99);
            let target=place(&mut g,1801,1);
            assert_eq!(g.get(target,Stat::casts),0);
            cast(&mut g,spell,target);
            if g.getIndex(target)>=0 {
                assert_eq!(g.get(target,Stat::casts),1,"spell {spell}, seed {seed}");
                if !g.getSkill(target,Event::Cast).is_empty() {
                    assert!(g.canactive(target),"mutant cast ready for spell {spell}, seed {seed}");
                    usable+=1;
                }
            }
        }
    }
    assert!(usable>0,"fixtures exercise actual activated mutant abilities");
}

#[test]
fn halfblood_draw_condition_uses_hand_size_before_the_draw_step() {
    for (before,expected) in [(0,2),(1,3),(2,4),(3,4),(7,8)] {
        let mut g=game(11);
        g.get_player_mut(2).drawpower=2;
        g.get_player_mut(2).low_hand_draw=true;
        g.get_player_mut(2).hand=[0;8];
        for _ in 0..before {
            let card=g.new_thing(1100,2);
            g.addCard(2,card);
        }
        let deck_before=g.get_player(2).deck.len();
        g.r#move(GameMove::End(0));
        assert_eq!(g.get_player(2).hand_len(),expected);
        assert_eq!(g.get_player(2).deck.len(),deck_before-(expected-before));
    }
    let mut g=game(11);
    g.get_player_mut(2).drawpower=2;
    g.get_player_mut(2).hand=[0;8];
    for _ in 0..3 { let card=g.new_thing(1100,2); g.addCard(2,card); }
    g.r#move(GameMove::End(0));
    assert_eq!(g.get_player(2).hand_len(),5,"False Gods retain unconditional double draw");
}

#[test]
fn random_opening_seat_is_seeded_and_rebuild_preserves_seats_and_difficulty() {
    let mut seen=[false;2];
    for seed in 0..32 {
        let command=json!({"cmd":"start","seed":seed,"decks":[vec![1100;30],vec![1600;64]],"marks":[1,6]});
        let mut a=NativeEngine::default();
        let mut b=NativeEngine::default();
        let initial=ok(a.request(command.clone()));
        assert_eq!(initial,ok(b.request(command)));
        let side=initial["state"]["turn"].as_u64().unwrap() as usize;
        seen[side]=true;
        let configured=ok(a.request(json!({"cmd":"configure","side":1,"hp":150,"mark_power":3,"draw_power":2,"low_hand_draw":true})));
        assert_eq!(configured["state"]["turn"],side);
        assert_eq!(configured["state"]["players"][0]["mark"],1);
        assert_eq!(configured["state"]["players"][1]["hp"],150);
        assert_eq!(configured["state"]["players"][1]["mark"],6);
        assert_eq!(configured["state"]["players"][1]["deck"].as_array().unwrap().len(),57);
        assert_eq!(configured["state"]["players"][1]["hand"].as_array().unwrap().len(),7);
        let ended=ok(a.request(json!({"cmd":"action","side":side,"type":"end_turn"})));
        assert_eq!(ended["state"]["players"][1-side]["hand"].as_array().unwrap().len(),8,"second player draws on first turn");
    }
    assert_eq!(seen,[true,true]);
}

#[test]
fn original_full_board_cast_admission_preserves_replacements_and_rng() {
    for side in [1, 2] {
        let mut g = game(773);
        g.turn = side;
        for e in 1..=12 { g.spend(side,e,-75); g.spend(3-side,e,-75); }
        g.get_player_mut(side).hand = [0;8];
        place(&mut g,1028,side);
        let queen = place(&mut g,1907,side);
        g.set(queen,Stat::casts,1);
        while g.get_player(side).creatures.contains(&0) { place(&mut g,1901,side); }
        let before = g.hash(); let mut control = g.clone();
        assert!(!g.canactive(queen));
        for code in [1901,3901,1430,3430,2203,4203,1906,3906] {
            let id=g.new_thing(code,side); g.addCard(side,id);
            assert!(!g.canactive(id), "full board admits {code}");
            g.remove(id);
        }
        // Admission does not draw random values; hand fixture changes are separate.
        assert_eq!(g.next32(),control.next32());
        assert_ne!(before,0);
        let egg=g.get_player(side).creatures[1];
        for code in [2001,4001] {
            g.transform(egg,code);g.set(egg,Stat::casts,1);
            let snapshot=g.hash();
            assert!(!g.canactive(egg),"Déjà Vu clone must not consume its one-shot ability on a full board");
            assert_eq!(snapshot,g.hash());
        }
        g.transform(egg,2002);g.set(egg,Stat::casts,1);
        assert!(g.canactive(egg),"in-place hatch remains legal");
        g.set(egg,Flag::ready,true);
        assert!(!g.canactive(egg),"Ready hatch also clones and requires another slot");
        g.set(egg,Flag::ready,false);
        for (code, counter, threshold) in [(1107,Stat::nova,2),(3107,Stat::nova2,1)] {
            let nova=g.new_thing(code,side);g.addCard(side,nova);
            g.set(side,counter,threshold-1);
            assert!(g.canactive(nova),"non-spawning Nova remains legal");
            g.set(side,counter,threshold);
            assert!(!g.canactive(nova),"Singularity-producing Nova requires space");
            g.remove(nova);
        }
        let chim=g.new_thing(1312,side);g.addCard(side,chim);
        assert!(g.canactive(chim),"consolidation frees slots before its replacement");g.remove(chim);
        let twin=g.new_thing(2203,side);g.addCard(side,twin);
        let target=g.get_player(side).creatures[2];
        // Use the named native identity rather than a fixture's guessed code.
        g.transform(target,etg::card::v_Chimera);
        assert!(g.canactive(twin) && g.can_target(twin,target),"Parallel Chimera consolidates at full capacity");
        let other=g.get_player(side).creatures[3];
        assert!(!g.can_target(twin,other),"ordinary clone target remains unavailable");
        let tears=g.new_thing(1712,side);g.addCard(side,tears);
        let own=place(&mut g,1600,side);let foe=place(&mut g,1600,3-side);
        assert!(!g.can_target(tears,own));assert!(g.can_target(tears,foe));
        assert!(g.canactive(tears),"target owner, not caster, determines Nymph capacity");
        g.remove(other);
        assert!(g.canactive(queen) && g.can_target(twin,egg));
    }
}

#[test]
fn native_full_board_rejection_is_atomic() {
    for side in [0,1] {
        let mut e=NativeEngine::default();
        ok(e.request(json!({"cmd":"start","starting_side":side,"seed":773,"decks":[vec![1901;30],vec![1901;30]],"marks":[9,9],"overrides":[{"code":1901,"cost":0}]})));
        for slot in 0..23 {ok(e.request(json!({"cmd":"sandbox","operation":"spawn","side":side,"zone":"creature","slot":slot,"code":1901})));}
        let before=ok(e.request(json!({"cmd":"state"})));
        let source=before["state"]["players"][side]["hand"][0]["uid"].clone();
        assert_eq!(before["state"]["players"][side]["hand"][0]["can_activate"],false);
        let result=e.request(json!({"cmd":"action","side":side,"type":"cast","source_uid":source,"target_uid":0}));
        assert_eq!(result["ok"],false);
        assert_eq!(ok(e.request(json!({"cmd":"state"}))),before,"rejection preserves full snapshot including quanta, hand, observations and hash");
        for code in [2001,4001] {
            let old=ok(e.request(json!({"cmd":"state"})))["state"]["players"][side]["creatures"][0]["uid"].clone();
            ok(e.request(json!({"cmd":"sandbox","operation":"remove","uid":old})));
            ok(e.request(json!({"cmd":"sandbox","operation":"spawn","side":side,"zone":"creature","slot":0,"code":code})));
            ok(e.request(json!({"cmd":"sandbox","operation":"quanta","side":side,"element":10,"value":75})));
            let before=ok(e.request(json!({"cmd":"state"})));
            let source=before["state"]["players"][side]["creatures"][0]["uid"].clone();
            let result=e.request(json!({"cmd":"action","side":side,"type":"cast","source_uid":source,"target_uid":0}));
            assert_eq!(result["ok"],false);
            assert_eq!(ok(e.request(json!({"cmd":"state"}))),before,"rejected Déjà Vu preserves its one-shot ability, cost and RNG");
        }
    }
}

#[test]
fn adrenaline_damage_curve_actual_volley_and_observations_both_seats() {
    // Independent expected Original attack table, not values calculated by the function under test.
    let cases: &[(i16, &[i16])] = &[
        (1,&[1,1,1,1]),(2,&[2,2,2,2]),(3,&[3,3,3,3]),
        (4,&[4,3,2]),(5,&[5,4,2]),(6,&[6,4,2]),(7,&[7,5,3]),
        (8,&[8,6,3]),(9,&[9,3]),(10,&[10,4]),(11,&[11,4]),
        (12,&[12,4]),(13,&[13,5]),(14,&[14,5]),(15,&[15,5]),(16,&[16]),
        (-4,&[-4,-3,-2]),(-10,&[-10,-4]),
    ];
    for owner in [1,2] {
        for &(attack, expected) in cases {
            for code in [1502,1103,1501,1602] {
            let mut g = game(932);
            if owner == 2 { g.r#move(GameMove::End(0)); }
            let target = g.get_foe(owner);
            g.set(target,Stat::maxhp,1000);
            g.set(target,Stat::hp,500);
            let creature = place(&mut g,code,owner);
            g.set(creature,Stat::atk,attack);
            g.set(creature,Stat::adrenaline,1);
            for (index, &value) in expected.iter().enumerate() {
                assert_eq!(g.trueatk_adrenaline(creature,index as i16+1),value);
            }
            let raw: [i16;3] = GameMove::End(0).into();
            g.next(raw[0],raw[1],raw[2],true);
            assert_eq!(500-g.get(target,Stat::hp),expected.iter().sum::<i16>(),"owner={owner}, attack={attack}");
            let raw = g.take_observations();
            let hits: Vec<i16> = raw.chunks_exact(15).filter(|e|e[0]==4 && e[2]==creature).map(|e|e[4]).collect();
            assert_eq!(hits,expected,"UI must receive the curved hits: owner={owner}, attack={attack}, code={code}");
            }
        }
    }
}

#[test]
fn original_voodoo_survives_lobotomy_and_relays_nonlethal_damage() {
    for owner in [1,2] {
        for code in [2112,4112] {
            let mut g=game(944);
            let doll=place(&mut g,code,owner);
            g.set(doll,Flag::momentum,true);
            g.setSkill(doll,Event::Cast,&[Skill::growth(2,2)]);
            Skill::lobotomize.proc(&mut g,doll,doll,&mut Default::default());
            assert!(g.get(doll,Flag::voodoo),"Voodoo remains an innate passive");
            assert!(!g.get(doll,Flag::momentum),"Original Lobotomize still removes Momentum");
            assert!(g.getSkill(doll,Event::Cast).is_empty(),"a granted active skill is removed");
            let foe=g.get_foe(owner);
            let before=g.get(foe,Stat::hp);
            g.dmg(doll,3);
            assert_eq!(g.get(foe,Stat::hp),before-3,"Voodoo keeps working after Lobotomize");
        }
    }
}

#[test]
fn original_gravity_pull_retargets_and_clears_with_its_selected_creature() {
    for owner in [1,2] {
        let mut g=game(945);
        let first=place(&mut g,1302,owner);
        let second=place(&mut g,2112,owner);
        Skill::gpullspell.proc(&mut g,first,first,&mut Default::default());
        assert_eq!(g.get(owner,Stat::gpull),first);
        Skill::gpullspell.proc(&mut g,first,second,&mut Default::default());
        assert_eq!(g.get(owner,Stat::gpull),second,"only the currently selected creature has Gravity Pull");
        g.die(first);
        assert_eq!(g.get(owner,Stat::gpull),second,"removing the old guard does not clear the new one");
        g.die(second);
        assert_eq!(g.get(owner,Stat::gpull),0,"removing the active guard clears Gravity Pull");
    }
}

#![cfg(feature = "iconic-s25-development")]
//! Real native execution for reviewed S25 mappings; this is not a complete season fixture.
use etg::{
    card::{self, CardSet},
    game::{Game, GameMove, Stat},
    skill::{Event, Skill},
};
use iconic_elements_native::backend::NativeEngine;
use serde_json::{json, Value};
fn ok(value: Value) -> Value {
    assert_eq!(value["ok"], true, "{value}");
    value
}
fn request(engine: &mut NativeEngine, value: Value) -> Value {
    ok(engine.request(value))
}
fn state(engine: &mut NativeEngine) -> Value {
    request(engine, json!({"cmd":"state"}))["state"].clone()
}
fn begin(engine: &mut NativeEngine, code: i16) -> Value {
    request(
        engine,
        json!({"cmd":"start","catalog_id":etg::iconic_s25::CATALOG_ID,"decks":[vec![code;30],vec![code;30]],"marks":[9,9],"seed":37,"starting_side":0}),
    )
}
fn spawn(engine: &mut NativeEngine, side: i16, slot: i16) -> i64 {
    request(
        engine,
        json!({"cmd":"sandbox","operation":"spawn","side":side,"zone":"creature","code":1502,"slot":slot}),
    );
    let id = state(engine)["players"][side as usize]["creatures"][slot as usize]["uid"]
        .as_i64()
        .unwrap();
    request(
        engine,
        json!({"cmd":"sandbox","operation":"edit_card","uid":id,"hp":20,"max_hp":20}),
    );
    id
}
fn unit(s: &Value, id: i64) -> &Value {
    s["players"]
        .as_array()
        .unwrap()
        .iter()
        .flat_map(|p| p["creatures"].as_array().unwrap())
        .find(|c| c["uid"] == id)
        .unwrap()
}
fn code(id: &str) -> i16 {
    etg::iconic_s25::DEFINITIONS
        .iter()
        .find(|c| c.source_id == id)
        .unwrap()
        .code
}

#[test]
fn catalogues_are_explicit_readonly_and_partial_content_never_impersonates_a_season() {
    let mut engine = NativeEngine::default();
    let original = request(&mut engine, json!({"cmd":"catalog"}));
    assert_eq!(original["count"], 478);
    let partial = request(
        &mut engine,
        json!({"cmd":"catalog","catalog_id":etg::iconic_s25::CATALOG_ID}),
    );
    assert_eq!(partial["count"], 478 + etg::iconic_s25::CARDS.len());
    assert_eq!(partial["ready_for_play"], false);
    assert_eq!(
        engine.request(json!({"cmd":"catalog","catalog_id":"iconic_s25_v1"}))["ok"],
        false
    );
    let status = request(&mut engine, json!({"cmd":"s25_status"}));
    assert_eq!(status["mapped_count"], etg::iconic_s25::DEFINITIONS.len());
    assert_eq!(status["source_count"], 197);
    assert_eq!(status["ready_for_play"], false);
    for row in &etg::iconic_s25::CARDS {
        assert!(card::OrigSet.try_get(row.code).is_none());
        assert_eq!(
            card::AsUpped(card::AsUpped(row.code, true), false),
            card::AsUpped(row.code, false)
        );
        let mapped = partial["cards"]
            .as_array()
            .unwrap()
            .iter()
            .find(|c| c["code"] == row.code)
            .unwrap();
        assert_eq!(mapped["name"], row.name());
        assert!(mapped["description"]
            .as_str()
            .unwrap()
            .contains(etg::iconic_s25::definition(row.code).unwrap().text));
        assert!(original["cards"]
            .as_array()
            .unwrap()
            .iter()
            .all(|c| c["code"] != row.code));
    }
    begin(&mut engine, code("bc_special_lullaby"));
    let before = state(&mut engine);
    request(
        &mut engine,
        json!({"cmd":"catalog","catalog_id":etg::iconic_s25::CATALOG_ID}),
    );
    request(&mut engine, json!({"cmd":"s25_status"}));
    assert_eq!(state(&mut engine), before);
    assert_eq!(engine.request(json!({"cmd":"start","decks":[vec![code("bc_special_lullaby");30],vec![1100;30]],"marks":[1,1]}))["ok"],false);
    assert_eq!(
        state(&mut engine),
        before,
        "a rejected Original start preserves the live development game"
    );
}

#[test]
fn baseline_damage_delay_native_cards_enforce_targets_payment_and_exact_effects_for_both_variants()
{
    for row in &etg::iconic_s25::CARDS {
        let d = etg::iconic_s25::definition(row.code).unwrap();
        if d.body.is_some() || !d.globals.is_empty()
            || d.effects.iter().any(|op| {
                !matches!(
                    op,
                    etg::iconic_s25::Op::Damage(_)
                        | etg::iconic_s25::Op::TrueDamage(_)
                        | etg::iconic_s25::Op::Delay(_)
                )
            })
        {
            continue;
        }
        let mut engine = NativeEngine::default();
        begin(&mut engine, row.code);
        let friendly = spawn(&mut engine, 0, 0);
        let target = spawn(&mut engine, 1, 0);
        let second = spawn(&mut engine, 1, 1);
        let source = state(&mut engine)["players"][0]["hand"][0]["uid"]
            .as_i64()
            .unwrap();
        let targeted = matches!(d.target, etg::iconic_s25::Target::Enemy);
        let action = json!({"cmd":"action","side":0,"type":"cast","source_uid":source,"target_uid":if targeted {target}else{0}});
        let before = state(&mut engine);
        assert_eq!(
            engine.request(action.clone())["ok"],
            false,
            "unaffordable {}",
            d.name
        );
        assert_eq!(state(&mut engine), before);
        request(
            &mut engine,
            json!({"cmd":"sandbox","operation":"quanta","side":0,"element":row.element,"value":row.cost}),
        );
        let mut invalid = action.clone();
        invalid["target_uid"] = json!(friendly);
        let before = state(&mut engine);
        assert_eq!(engine.request(invalid)["ok"], false);
        assert_eq!(state(&mut engine), before);
        let after = request(&mut engine, action.clone())["state"].clone();
        assert_eq!(after["players"][0]["quanta"][row.element.to_string()], 0);
        assert_eq!(after["players"][0]["hand"].as_array().unwrap().len(), 6);
        let mut damage = 0;
        let mut delay = 0;
        for op in d.effects {
            match op {
                etg::iconic_s25::Op::Damage(n) | etg::iconic_s25::Op::TrueDamage(n) => damage += n,
                etg::iconic_s25::Op::Delay(n) => delay += n,
                _ => unreachable!("separate fixture covers healing/recall"),
            }
        }
        assert_eq!(unit(&after, target)["hp"], 20 - damage, "{}", d.name);
        assert_eq!(unit(&after, target)["delayed"], delay, "{}", d.name);
        assert_eq!(
            unit(&after, second)["hp"],
            20 - if targeted { 0 } else { damage }
        );
        assert_eq!(
            unit(&after, second)["delayed"],
            if targeted { 0 } else { delay }
        );
        assert_eq!(unit(&after, friendly)["hp"], 20);
        assert_eq!(unit(&after, friendly)["delayed"], 0);
        assert_eq!(
            engine.request(action)["ok"],
            false,
            "consumed source cannot pay twice"
        );
        assert_eq!(state(&mut engine), after);
    }
}

fn game() -> Game {
    let mut g = Game::new(33, CardSet::Original, 2, 0);
    g.use_iconic_s25_development();
    for side in 1..=2 {
        g.set_leader(side, side);
        g.init_player(side, 100, 100, 4, 1, 1, 1, vec![1400; 30]);
    }
    g
}
fn place(g: &mut Game, code: i16, side: i16) -> i16 {
    let id = g.new_thing(code, side);
    g.addCrea(side, id);
    id
}
fn cast(g: &mut Game, code: i16, target: i16, observed: bool) {
    let source = g.new_thing(code, 1);
    g.addCard(1, source);
    g.get_player_mut(1).quanta = [75; 12];
    let raw: [i16; 3] = GameMove::Cast(source, target).into();
    g.next(raw[0], raw[1], raw[2], observed);
}
#[test]
fn damage_then_delay_keeps_the_original_uid_and_does_not_affect_a_death_replacement() {
    let mut g = game();
    let phoenix = place(&mut g, 1612, 2);
    cast(&mut g, code("tf_special_rusted_chains"), phoenix, true);
    assert!(g.getIndex(phoenix) < 0);
    let replacement = g.get_player(2).creatures[0];
    assert_ne!(replacement, 0);
    assert_ne!(replacement, phoenix);
    assert_eq!(g.get(replacement, Stat::delayed), 0);
    let events = g.take_observations();
    assert!(events
        .chunks_exact(15)
        .any(|e| e[0] == 2 && e[1] == phoenix));
    assert!(events
        .chunks_exact(15)
        .all(|e| e[0] != 15 || e[1] != replacement));
}
#[test]
fn three_turn_lullaby_delays_exactly_three_enemy_attack_steps_without_damage() {
    let mut g = game();
    let frog = place(&mut g, 1502, 2);
    cast(&mut g, code("bc_special_lullaby"), frog, true);
    assert_eq!(g.get(frog, Stat::hp), 3);
    for turn in 0..4 {
        for _ in 0..2 {
            let discard = if g.full_hand(g.turn) {
                g.get_player(g.turn).hand_iter().next().unwrap()
            } else {
                0
            };
            let raw: [i16; 3] = GameMove::End(discard).into();
            g.next(raw[0], raw[1], raw[2], true);
        }
        assert_eq!(g.get(1, Stat::hp), if turn < 3 { 100 } else { 97 });
        assert_eq!(g.get(frog, Stat::delayed), (2 - turn as i16).max(0));
    }
}
#[test]
fn direct_damage_bypasses_spell_prevention_while_ordinary_damage_preserves_it() {
    for (id, expected) in [("il_special_bombard", 20), ("sl_special_assassinate", 13)] {
        let mut g = game();
        let target = place(&mut g, 1502, 2);
        g.set(target, Stat::hp, 20);
        g.set(target, Stat::maxhp, 20);
        g.addskills(target, Event::Spelldmg, &[Skill::protectoncedmg]);
        cast(&mut g, code(id), target, true);
        assert_eq!(g.get(target, Stat::hp), expected);
    }
}
#[test]
fn observed_resolution_replay_and_next_rng_are_identical_for_every_mapping() {
    for row in etg::iconic_s25::CARDS.iter().filter(|c| !c.upped()) {
        if matches!(etg::iconic_s25::definition(row.code).unwrap().target,etg::iconic_s25::Target::OwnGrave) {continue;}
        let mut a = game();
        let target = place(&mut a, 1502, 2);
        let friendly = place(&mut a, 1502, 1);
        let mut b = a.clone();
        let t = if matches!(
            etg::iconic_s25::definition(row.code).unwrap().target,
            etg::iconic_s25::Target::Ally
        ) {
            friendly
        } else if etg::iconic_s25::targeted(
            etg::iconic_s25::DEFINITIONS
                .iter()
                .position(|d| d.code == row.code)
                .unwrap() as i16,
        ) {
            target
        } else {
            0
        };
        cast(&mut a, row.code, t, true);
        cast(&mut b, row.code, t, false);
        assert_eq!(a.hash(), b.hash(), "{}", row.name());
        assert_eq!(a.next32(), b.next32());
        assert!(b.take_observations().is_empty());
        for _ in 0..4 {
            let discard = if a.full_hand(a.turn) {
                a.get_player(a.turn).hand_iter().next().unwrap()
            } else {
                0
            };
            let raw: [i16; 3] = GameMove::End(discard).into();
            a.next(raw[0], raw[1], raw[2], true);
            b.next(raw[0], raw[1], raw[2], false);
            assert_eq!(a.hash(), b.hash(), "{} at handoff", row.name());
            assert_eq!(a.next32(), b.next32());
            assert!(b.take_observations().is_empty());
        }
    }
}

#[test]
fn content_pool_identity_is_hashed_and_cloned_even_before_a_new_card_is_drawn() {
    let mut original = Game::new(37, CardSet::Original, 2, 0);
    let before = original.hash();
    original.use_iconic_s25_development();
    assert_ne!(original.hash(), before);
    assert_eq!(original.hash(), original.clonegame().hash());
    let cards = etg::iconic_s25::DEVELOPMENT_SET;
    assert!(cards
        .data
        .windows(2)
        .all(|pair| pair[0].code < pair[1].code));
    assert!(cards.filter(false).iter().all(|card| !card.upped()));
    assert!(cards.filter(true).iter().all(|card| card.upped()));
}

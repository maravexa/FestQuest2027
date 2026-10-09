//! Card-facing Original rules checked independently of the Godot presentation.
use etg::{card::{self, CardSet}, game::{Game, GameMove, Stat}};
use iconic_elements_native::backend::NativeEngine;
use serde_json::json;

fn game() -> Game {
    let mut game = Game::new(29, CardSet::Original, 2, 0);
    for side in 1..=2 {
        game.set_leader(side, side);
        game.init_player(side, 100, 100, 1, 1, 1, 1, vec![1100; 30]);
    }
    game
}

#[test]
fn every_spell_keeps_its_effect_description_in_live_snapshots() {
    let mut engine = NativeEngine::default();
    let catalog = engine.request(json!({"cmd":"catalog"}));
    assert_eq!(catalog["ok"], true);
    let mut game = game();
    let mut spells = 0;
    for card in catalog["cards"].as_array().unwrap() {
        if card["kind"] != "spell" { continue; }
        spells += 1;
        let code = card["code"].as_i64().unwrap() as i16;
        let printed = card["description"].as_str().unwrap();
        assert!(!printed.trim().is_empty(), "Spell {code} has no effect text");
        let uid = game.new_thing(code, 1);
        assert!(game.thingText(uid).contains(printed), "Spell {code} loses its effect in hand: {}", game.thingText(uid));
    }
    assert!(spells > 100, "The full base and upgraded spell catalogue is covered");
    for code in [1605, 3605] {
        let card = card::OrigSet.get(code);
        assert!(etg::text::rawCardText(card::OrigSet, card).contains("1 damage to each attacking creature"));
    }
}

#[test]
fn chroma_weapons_require_and_spend_their_printed_random_quanta() {
    // Original wiki Weapon table: Daggers are free, Swords cost one, Hammers/Bows two.
    for (code, cost) in [(1027, 0), (3027, 0), (1028, 1), (3028, 1),
        (1029, 2), (3029, 2), (1035, 2), (3035, 2)] {
        let mut game = game();
        game.get_player_mut(1).hand = [0; 8];
        game.get_player_mut(1).quanta = [0; 12];
        let uid = game.new_thing(code, 1);
        game.addCard(1, uid);
        assert_eq!(game.get(uid, Stat::cost), cost);
        assert_eq!(game.get(uid, Stat::costele), 0);
        assert_eq!(game.canactive(uid), cost == 0, "Chroma is not a free-cost element: {code}");
        if cost > 0 {
            game.set_quanta(1, 6, 1);
            assert_eq!(game.canactive(uid), cost <= 1);
            game.set_quanta(1, 7, 1);
        }
        assert!(game.canactive(uid));
        let before: u16 = game.get_player(1).quanta.iter().map(|&q| q as u16).sum();
        game.r#move(GameMove::Cast(uid, 0));
        let after: u16 = game.get_player(1).quanta.iter().map(|&q| q as u16).sum();
        assert_eq!(before - after, cost as u16, "Weapon {code} must actually pay");
        assert_eq!(game.get_player(1).weapon, uid);
    }
}

#[test]
fn equipment_is_ready_immediately_and_immune_to_action_statuses() {
    let mut game = game();
    game.get_player_mut(1).quanta.fill(99);
    let weapon = game.new_thing(1407, 1); // Pulverizer has a field activation.
    game.addCard(1, weapon);
    game.r#move(GameMove::Cast(weapon, 0));
    assert_eq!(game.get_player(1).weapon, weapon);
    assert!(game.canactive(weapon), "a newly equipped weapon has no summoning sickness");
    game.freeze(weapon, 4);
    game.delay(weapon, 4);
    assert_eq!((game.get(weapon, Stat::frozen), game.get(weapon, Stat::delayed)), (0, 0));
    assert!(game.canactive(weapon));

    let shield = game.new_thing(1605, 1);
    game.setShield(1, shield);
    game.freeze(shield, 4);
    game.delay(shield, 4);
    assert_eq!((game.get(shield, Stat::frozen), game.get(shield, Stat::delayed)), (0, 0));
}

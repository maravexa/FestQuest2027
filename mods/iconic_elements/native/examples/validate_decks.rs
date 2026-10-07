//! Bounded replay check of every imported, usable Original starter/named deck.
use etg::{
    card::{self, CardSet},
    game::{Game, GameMove, Stat},
};
use serde_json::{Value, json};
use std::{collections::BTreeSet, fs};

fn main() {
    let catalog: Value =
        serde_json::from_str(include_str!("../../data/vanilla/catalog.json")).unwrap();
    let decks = catalog["decks"].as_array().unwrap();
    let starters: Vec<_> = decks.iter().filter(|d| d["group"] == "starter").collect();
    let mut reports = Vec::new();
    let mut skipped = Vec::new();
    let mut all_played = BTreeSet::new();
    for (index, deck) in decks.iter().enumerate() {
        let codes: Vec<i16> = deck["codes"]
            .as_array()
            .unwrap()
            .iter()
            .map(|c| c.as_i64().unwrap() as i16)
            .collect();
        let missing: Vec<_> = codes
            .iter()
            .filter(|c| !card::OrigSet.data.iter().any(|card| card.code == **c))
            .copied()
            .collect();
        if !missing.is_empty() {
            assert_eq!(deck["name"], "Akebono");
            assert_eq!(missing, vec![3042, 3042]);
            skipped.push(json!({"name":deck["name"],"reason":"Unavailable authored Original codes","missing_codes":missing}));
            continue;
        }
        for seed in [7, 29] {
            let opponent = starters[(index + seed as usize) % starters.len()];
            let opponent_codes: Vec<i16> = opponent["codes"]
                .as_array()
                .unwrap()
                .iter()
                .map(|c| c.as_i64().unwrap() as i16)
                .collect();
            let mut a = Game::new(seed, CardSet::Original, 2, 0);
            a.set_leader(1, 1);
            a.set_leader(2, 2);
            a.init_player(
                1,
                100,
                100,
                opponent["mark"].as_i64().unwrap() as i8,
                1,
                1,
                1,
                opponent_codes,
            );
            let (hp, draw, power, income) = if deck["group"] == "fg" {
                (200, 2, 2, 3)
            } else {
                (100, 1, 1, 1)
            };
            a.init_player(
                2,
                hp,
                hp,
                deck["mark"].as_i64().unwrap() as i8,
                draw,
                power,
                income,
                codes.clone(),
            );
            let mut b = a.clone();
            let mut moves = 0;
            let mut played = BTreeSet::new();
            while a.winner == 0 && moves < 1600 {
                let movement = a.aisearch();
                let replay = b.aisearch();
                assert_eq!(
                    movement, replay,
                    "AI changed for {} seed {seed}",
                    deck["name"]
                );
                let movement = [movement[0], movement[1], movement[2]];
                if let GameMove::Cast(uid, _) = movement.into() {
                    played.insert(a.get(uid, Stat::card));
                }
                a.next(movement[0], movement[1], movement[2], true);
                b.next(movement[0], movement[1], movement[2], false);
                assert_eq!(
                    a.hash(),
                    b.hash(),
                    "Replay/FX changed for {} seed {seed}",
                    deck["name"]
                );
                moves += 1;
            }
            assert_ne!(
                a.winner, 0,
                "{} seed {seed} exceeded 1600 moves",
                deck["name"]
            );
            all_played.extend(played.iter().copied());
            reports.push(json!({"name":deck["name"],"group":deck["group"],"id":deck["id"],"seed":seed,"opponent":opponent["name"],"moves":moves,"winner":a.winner-1,"hash":a.hash(),"played_codes":played}));
        }
    }
    assert_eq!(reports.len(), 130);
    assert_eq!(skipped.len(), 1);
    let result = json!({"ok":true,"valid_decks":65,"duels":reports.len(),"seeds":[7,29],"skipped":skipped,"unique_played_codes":all_played.len(),"played_codes":all_played,"results":reports});
    if let Some(path) = std::env::args().nth(1) {
        fs::write(&path, serde_json::to_string_pretty(&result).unwrap() + "\n").unwrap();
        println!("Evidence: {path}");
    }
    println!(
        "ORIGINAL_DECK_REPLAYS PASS: 65 valid decks, 130 terminal deterministic duels, {} distinct played codes; Akebono rejected (3042 x2)",
        result["unique_played_codes"]
    );
}

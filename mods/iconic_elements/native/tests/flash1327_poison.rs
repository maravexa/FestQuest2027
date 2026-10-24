//! Independent fixtures derived from static Elements 1.327 bytecode, not OpenETG.
//! SWF SHA-256: ed265382a655c0341d33c4995e31449c5f338e68474150424f1270659946298f.
//! Addresses below are decompressed DoAction tag offsets + relative action offsets.
//! No original assets or disassembled code are bundled with these fixtures.
use etg::{
    card::{self, CardSet},
    game::{Flag, Game, GameMove, Phase, Stat},
    skill::{Event, Skill},
};

fn original(turn: i16) -> Game {
    let mut game = Game::new(1327, CardSet::Original, 2, 0);
    for side in 1..=2 {
        game.set_leader(side, side);
    }
    for side in 1..=2 {
        game.init_player(side, 100, 100, 1, 1, 1, 1, vec![1100; 30]);
    }
    game.turn = turn;
    game
}

fn play(game: &mut Game, code: i16, target: i16) {
    let side = game.turn;
    game.get_player_mut(side).hand = [0; 8];
    let card = game.new_thing(code, side);
    game.addCard(side, card);
    assert!(game.canactive(card));
    assert!(!game.requires_target(card) || game.can_target(card, target));
    game.r#move(GameMove::Cast(card, target));
}

fn scorpion(game: &mut Game, side: i16) -> i16 {
    let card = game.new_thing(2013, side);
    game.addCrea(side, card);
    game.set(card, Stat::atk, 1);
    assert!(game.getSkill(card, Event::Hit).contains(&Skill::neuro));
    card
}

#[test]
fn flash1327_repeated_hits_then_play_add_three_poison_both_seats() {
    // Hits: 6268825:8732..8832 and 6351383:8582..8682 set neuro=1 + poison+=1.
    // Plays: button payload 6282876:15012..15061 and 6302586:15684..15733 add 1.
    for attacker in 1..=2 {
        let mut game = original(attacker);
        let defender = 3 - attacker;
        scorpion(&mut game, attacker);
        scorpion(&mut game, attacker);
        game.r#move(GameMove::End(0));
        assert_eq!(game.turn, defender);
        assert_eq!(game.get(defender, Stat::hp), 98);
        assert_eq!(game.get(defender, Stat::poison), 2);
        assert!(game.get(defender, Flag::neuro));
        play(&mut game, 1100, 0); // A legal, zero-cost pillar play; no intervening tick.
        assert_eq!(
            game.get(defender, Stat::poison),
            3,
            "attacking seat {attacker}"
        );
        assert_eq!(
            game.get(defender, Stat::hp),
            98,
            "play adds poison, not immediate damage"
        );
        assert_eq!(game.neuro_stacks(defender), 1);
    }
}

#[test]
fn flash1327_blocked_and_dodged_hits_do_not_apply_neuro_both_seats() {
    // 6268825:6595..8107 and 6351383:6519..8031: zero resolved attack skips on-hit.
    for attacker in 1..=2 {
        for dodge in [false, true] {
            let mut game = original(attacker);
            let defender = 3 - attacker;
            let source = scorpion(&mut game, attacker);
            let shield = game.new_thing(1036, defender);
            game.setShield(defender, shield);
            if dodge {
                game.set(shield, Stat::hp, 0); // Dodge, not damage reduction, must stop this hit.
                game.setSkill(shield, Event::Shield, &[Skill::evade(100)]);
            }
            let action: [i16; 3] = GameMove::End(0).into();
            game.next(action[0], action[1], action[2], true);
            assert_eq!(game.get(defender, Stat::hp), 100);
            assert_eq!(game.get(defender, Stat::poison), 0);
            assert!(!game.get(defender, Flag::neuro));
            assert_eq!(game.neuro_stacks(defender), 0);
            assert!(game.take_observations().chunks_exact(15).any(|event| {
                event[0] == 4 && event[2] == source && event[3] == if dodge { 4 } else { 5 }
            }));
        }
    }
}

#[test]
fn flash1327_purify_arithmetic_and_resets_both_seats() {
    // 39737:35853..36090 / 38374..38611 (players), 41005..41160 (creatures).
    // Ordinary positive-poison self-cure is covered; caller-specific intermediate timing is not.
    for side in 1..=2 {
        for creature in [false, true] {
            for (poison, expected) in [(5, -2), (0, -2), (-2, -4)] {
                let mut game = original(side);
                let target = if creature {
                    let target = game.new_thing(1502, side);
                    game.addCrea(side, target);
                    game.set(target, Flag::aflatoxin, true);
                    target
                } else {
                    game.set(side, Stat::sosa, 2);
                    side
                };
                game.set(target, Stat::poison, poison);
                game.set_quanta(side, 7, 9);
                play(&mut game, 1706, target);
                assert_eq!(game.get(target, Stat::poison), expected);
                assert!(!game.get(target, Flag::aflatoxin));
                if !creature {
                    assert_eq!(game.get(target, Stat::sosa), 0);
                }
            }
        }
        let mut game = original(side);
        game.add_neuro(side);
        game.add_neuro(side);
        game.set(side, Stat::poison, 5);
        game.set_quanta(side, 7, 9);
        play(&mut game, 1706, side);
        assert_eq!(game.get(side, Stat::poison), -2);
        assert!(!game.get(side, Flag::neuro));
        assert_eq!(game.get(side, Stat::neuro), 0);
        play(&mut game, 1100, 0);
        assert_eq!(game.get(side, Stat::poison), -2);
    }
}

#[test]
fn open_neuro_stacking_and_card_play_are_unchanged() {
    // Compatibility guard for existing Open behavior; not a Flash parity expectation.
    for side in 1..=2 {
        let mut game = Game::new(1327, CardSet::Open, 2, 0);
        for owner in 1..=2 {
            game.set_leader(owner, owner);
        }
        for owner in 1..=2 {
            game.init_player(owner, 100, 100, 1, 1, 1, 1, vec![card::QuantumPillar; 30]);
        }
        game.phase = Phase::Play;
        game.turn = side;
        game.add_neuro(side);
        game.add_neuro(side);
        assert_eq!(game.neuro_stacks(side), 2);
        play(&mut game, card::QuantumPillar, 0);
        assert_eq!(game.get(side, Stat::poison), 2);
        assert_eq!(game.get(side, Stat::hp), 100);
    }
}

//! Ruffle-observed expectations: audit/RUFFLE_TARGETED_FINAL.md.
//! Original SWF SHA256 ed265382a655c0341d33c4995e31449c5f338e68474150424f1270659946298f.
//! These are scoped expectations, not proof of Adobe parity. No injected callbacks.
use etg::{
    card::CardSet,
    game::{Game, GameMove, Phase, Stat},
};
fn game(side: i16) -> Game {
    let mut g = Game::new(1327, CardSet::Original, 2, 0);
    for s in 1..=2 {
        g.set_leader(s, s);
        g.init_player(s, 100, 100, 1, 1, 1, 1, vec![1100; 30]);
    }
    g.turn = side;
    g.phase = Phase::Play;
    g
}
fn creature(g: &mut Game, s: i16, code: i16) -> i16 {
    let c = g.new_thing(code, s);
    g.addCrea(s, c);
    c
}
fn perm(g: &mut Game, s: i16, code: i16) -> i16 {
    let c = g.new_thing(code, s);
    g.addPerm(s, c);
    c
}
fn action(g: &mut Game, m: GameMove) -> Vec<Vec<i16>> {
    let [x, c, t] = m.into();
    g.next(x, c, t, true);
    g.take_observations()
        .chunks_exact(15)
        .map(|e| e.to_vec())
        .collect()
}
fn flood(s: i16, case: u8) -> (Game, Vec<Vec<i16>>, i16, i16, Vec<i16>) {
    let mut g = game(s);
    let a = perm(&mut g, s, 1713);
    let b = perm(&mut g, if case == 2 { s } else { 3 - s }, 1713);
    g.set_quanta(s, 7, if case == 2 { 1 } else { 0 });
    g.set_quanta(3 - s, 7, 9);
    let cs = (0..8)
        .map(|_| creature(&mut g, s, 1502))
        .collect::<Vec<_>>();
    if case == 0 {
        g.die(a);
    }
    let es = action(&mut g, GameMove::End(0));
    (g, es, a, b, cs)
}
#[test]
fn competing_flooding_identity_payment_and_slots() {
    for s in 1..=2 {
        for case in 0..3 {
            let (g, es, a, b, cs) = flood(s, case);
            assert_eq!(g.getIndex(a) >= 0, case == 2);
            assert_eq!(g.getIndex(b) >= 0, case != 2);
            assert_eq!(g.get_player(s).quanta(7), 0);
            assert_eq!(g.get_player(3 - s).quanta(7), 9);
            assert_eq!(
                es.iter()
                    .filter(|e| e[0] == 2)
                    .map(|e| e[1])
                    .collect::<Vec<_>>(),
                cs[5..]
            );
            for (i, c) in cs.iter().enumerate() {
                assert_eq!(g.getIndex(*c) >= 0, i < 5);
            }
        }
    }
}
#[test]
fn original_flooding_deaths_before_failed_upkeep() {
    // A(6213786):2843..3028; creature/permanent frames159/164,192/197.
    let mut actual = vec![];
    for s in 1..=2 {
        for case in 1..3 {
            let (_, es, a, b, cs) = flood(s, case);
            let removed = if case == 2 { b } else { a };
            actual.push(
                es.iter()
                    .filter(|e| (e[0] == 2 && cs.contains(&e[1])) || (e[0] == 7 && e[1] == removed))
                    .map(|e| e[0])
                    .collect::<Vec<_>>(),
            );
        }
    }
    assert_eq!(actual, vec![vec![2, 2, 2, 7]; 4]);
}
#[test]
fn scavenger_rescue_and_boneyard_slot_reservation() {
    // A(96403):16276..17969. Native Vulture1204 is original Scavenger204.
    for s in 1..=2 {
        for first in [false, true] {
            let mut g = game(s);
            perm(&mut g, s, 1207);
            perm(&mut g, s, 1215);
            let a = creature(&mut g, s, if first { 1204 } else { 1502 });
            let b = creature(&mut g, s, if first { 1502 } else { 1204 });
            for c in [a, b] {
                g.set(c, Stat::hp, 1);
                g.set(c, Stat::maxhp, 1);
                g.set(c, Stat::poison, 1);
            }
            let es = action(&mut g, GameMove::End(0));
            assert_eq!(
                es.iter()
                    .filter(|e| e[0] == 2)
                    .map(|e| e[1])
                    .collect::<Vec<_>>(),
                if first { vec![a, b] } else { vec![a] }
            );
            let board = g.get_player(s).creatures;
            assert_eq!(g.get(board[0], Stat::card), 1206);
            if first {
                assert_eq!(g.get(board[1], Stat::card), 1206);
                assert_ne!(board[0], board[1]);
            } else {
                assert_eq!(board[1], b);
                assert_eq!(g.get(b, Stat::hp), 1);
                let growth = es.iter().position(|e| e[0] == 3 && e[1] == b).unwrap();
                let poison = es.iter().position(|e| e[0] == 1 && e[1] == b).unwrap();
                assert!(growth < poison);
                assert_eq!(es[growth][9], 2);
                assert_eq!(es[poison][9], 1);
            }
        }
    }
}
#[test]
fn aflatoxin_phoenix_replacement_before_boneyard() {
    use etg::game::Flag;
    for s in 1..=2 {
        let mut g = game(s);
        perm(&mut g, s, 1207);
        let p = creature(&mut g, s, 1612);
        g.set(p, Flag::aflatoxin, true);
        g.set(p, Stat::hp, 1);
        g.set(p, Stat::poison, 1);
        let es = action(&mut g, GameMove::End(0));
        let board = g.get_player(s).creatures;
        assert_eq!(g.get(board[0], Stat::card), 1032);
        assert_eq!(g.get(board[1], Stat::card), 1206);
        let death = es.iter().position(|e| e[0] == 2 && e[1] == p).unwrap();
        let replacement = es.iter().position(|e| e[0] == 8 && e[2] == p).unwrap();
        assert!(death < replacement);
        assert_eq!(es[replacement][1], board[0]);
    }
}
#[test]
fn original_nightfall_removal_delivers_voodoo_damage() {
    // A(6472071):1259..1643; A(96403):14719..15192. Nonlethal control.
    // Actual legal Destroy action; original probe directly removed the source.
    let mut actual = vec![];
    for s in 1..=2 {
        for offset in [false, true] {
            let mut g = game(s);
            let n = perm(&mut g, s, 2106);
            if offset {
                creature(&mut g, s, 1502);
            }
            for owner in 1..=2 {
                let d = creature(&mut g, owner, 2112);
                assert_eq!(g.truehp(d), 17);
                g.set(owner, Stat::hp, 2);
            }
            g.get_player_mut(s).hand = [0; 8];
            g.set_quanta(s, 6, 3);
            let c = g.new_thing(1606, s);
            g.addCard(s, c);
            assert!(g.canactive(c) && g.can_target(c, n));
            let es = action(&mut g, GameMove::Cast(c, n));
            assert_eq!(g.getIndex(n), -1);
            actual.push((
                g.get(1, Stat::hp),
                g.get(2, Stat::hp),
                es.iter()
                    .filter(|e| e[0] == 1 && (e[1] == 1 || e[1] == 2))
                    .count(),
            ));
        }
    }
    assert_eq!(actual, vec![(1, 1, 2); 4]);
}

#[test]
fn first_winner_survives_committed_flooding_deaths() {
    for s in 1..=2 {
        let mut g = game(s);
        perm(&mut g, s, 1713);
        g.set_quanta(s, 7, 1);
        g.set(3 - s, Stat::hp, 1);
        let cs = (0..8)
            .map(|_| creature(&mut g, s, 1502))
            .collect::<Vec<_>>();
        let es = action(&mut g, GameMove::End(0));
        assert_eq!(g.winner, s);
        assert!(g.phase == Phase::End);
        let lethal = es
            .iter()
            .position(|e| e[0] == 1 && e[1] == 3 - s && e[9] <= 0)
            .unwrap();
        let death = es.iter().position(|e| e[0] == 2 && e[1] == cs[5]).unwrap();
        assert!(lethal < death);
        assert_eq!(g.getIndex(cs[7]), -1);
        assert_eq!(g.winner, s);
    }
}
#[test]
fn first_winner_survives_scavenger_rescue_and_boneyard_chain() {
    for s in 1..=2 {
        let mut g = game(s);
        perm(&mut g, s, 1207);
        g.set(3 - s, Stat::hp, 1);
        let a = creature(&mut g, s, 1502);
        let b = creature(&mut g, s, 1204);
        for c in [a, b] {
            g.set(c, Stat::hp, 1);
            g.set(c, Stat::maxhp, 1);
            g.set(c, Stat::poison, 1);
        }
        let es = action(&mut g, GameMove::End(0));
        assert_eq!(g.winner, s);
        assert_eq!(g.get(b, Stat::hp), 1);
        let lethal = es
            .iter()
            .position(|e| e[0] == 1 && e[1] == 3 - s && e[9] <= 0)
            .unwrap();
        let death = es.iter().position(|e| e[0] == 2 && e[1] == a).unwrap();
        assert!(lethal < death);
        assert_eq!(g.get(g.get_player(s).creatures[0], Stat::card), 1206);
        assert_eq!(g.winner, s);
    }
}

#[test]
fn nightfall_lethal_chain_retains_first_winner_in_slot_then_seat_order() {
    // Original monitor A(6472071) interleaves player/enemy per slot.
    // ADR0111 keeps the first winner while both committed losses complete.
    for source_owner in 1..=2 {
        for later_seat in [0, 1, 2] {
            let mut g = game(source_owner);
            let n = perm(&mut g, source_owner, 2106);
            if later_seat != 0 {
                creature(&mut g, later_seat, 1502);
            }
            let dolls = [creature(&mut g, 1, 2112), creature(&mut g, 2, 2112)];
            for s in 1..=2 {
                g.set(s, Stat::hp, 1);
            }
            g.get_player_mut(source_owner).hand = [0; 8];
            g.set_quanta(source_owner, 6, 3);
            let c = g.new_thing(1606, source_owner);
            g.addCard(source_owner, c);
            assert!(g.canactive(c) && g.can_target(c, n));
            let es = action(&mut g, GameMove::Cast(c, n));
            let first = if later_seat == 1 { 2 } else { 1 };
            let hits = es
                .iter()
                .filter(|e| e[0] == 1 && (e[1] == 1 || e[1] == 2))
                .collect::<Vec<_>>();
            assert_eq!(hits.len(), 2);
            assert_eq!(hits[0][1], 3 - first);
            assert_eq!(hits[1][1], first);
            assert_eq!(hits[0][2], dolls[(first - 1) as usize]);
            assert_eq!((g.get(1, Stat::hp), g.get(2, Stat::hp)), (0, 0));
            assert_eq!(g.winner, first);
            assert!(g.phase == Phase::End);
            for doll in dolls {
                assert_eq!(g.truehp(doll), 16);
            }
            g.remove(n); // Already unlinked: no second withdrawal or winner change.
            assert_eq!((g.get(1, Stat::hp), g.get(2, Stat::hp)), (0, 0));
            assert_eq!(g.winner, first);
        }
    }
}
#[test]
fn nightfall_removal_only_damages_for_actual_lost_bonus() {
    for s in 1..=2 {
        for remaining in [2106, 4106] {
            // Nightfall or Eclipse HP aura still present.
            let mut g = game(s);
            let n = perm(&mut g, s, 2106);
            let other = perm(&mut g, 3 - s, remaining);
            let dolls = [creature(&mut g, 1, 2112), creature(&mut g, 2, 2112)];
            let hp = [g.truehp(dolls[0]), g.truehp(dolls[1])];
            g.remove(n);
            assert_eq!((g.get(1, Stat::hp), g.get(2, Stat::hp)), (100, 100));
            assert_eq!([g.truehp(dolls[0]), g.truehp(dolls[1])], hp);
            assert!(g.getIndex(other) >= 0);
        }
        let mut g = game(s);
        let n = perm(&mut g, s, 2106);
        let ordinary = creature(&mut g, 3 - s, 1206);
        assert_eq!(g.truehp(ordinary), 2);
        g.remove(n);
        assert_eq!(g.truehp(ordinary), 1);
        assert_eq!((g.get(1, Stat::hp), g.get(2, Stat::hp)), (100, 100));
    }
}
#[test]
fn open_nightfall_removal_keeps_existing_no_damage_behavior() {
    use etg::card;
    for s in 1..=2 {
        let mut g = Game::new(1327, CardSet::Open, 2, 0);
        for seat in 1..=2 {
            g.set_leader(seat, seat);
            g.init_player(seat, 100, 100, 1, 1, 1, 1, vec![card::QuantumPillar; 30]);
        }
        let n = perm(&mut g, s, card::Nightfall);
        for owner in 1..=2 {
            creature(&mut g, owner, card::VoodooDoll);
        }
        g.remove(n);
        assert_eq!((g.get(1, Stat::hp), g.get(2, Stat::hp)), (100, 100));
    }
}
#[test]
fn nightfall_observation_collection_does_not_change_state_or_rng() {
    for s in 1..=2 {
        let mut g = game(s);
        let n = perm(&mut g, s, 2106);
        for owner in 1..=2 {
            creature(&mut g, owner, 2112);
            g.set(owner, Stat::hp, 1);
        }
        g.get_player_mut(s).hand = [0; 8];
        g.set_quanta(s, 6, 3);
        let c = g.new_thing(1606, s);
        g.addCard(s, c);
        let mut plain = g.clone();
        action(&mut g, GameMove::Cast(c, n));
        plain.next(1, c, n, false);
        assert_eq!(g.hash(), plain.hash());
        assert_eq!(g.next32(), plain.next32());
    }
}

//! Scoped static expectations; audit/AURA_DEATH_MATRIX.md distinguishes inference/policy.
//! SWF SHA256 ed265382a655c0341d33c4995e31449c5f338e68474150424f1270659946298f.
use etg::{
    card::CardSet,
    game::{Flag, Game, GameMove, Phase, Stat},
};
fn game(s: i16) -> Game {
    let mut g = Game::new(1327, CardSet::Original, 2, 0);
    for p in 1..=2 {
        g.set_leader(p, p);
        g.init_player(p, 100, 100, 1, 1, 1, 1, vec![1100; 30]);
    }
    g.turn = s;
    g.phase = Phase::Play;
    g
}
fn cr(g: &mut Game, s: i16, code: i16) -> i16 {
    let id = g.new_thing(code, s);
    g.addCrea(s, id);
    id
}
fn pr(g: &mut Game, s: i16, code: i16) -> i16 {
    let id = g.new_thing(code, s);
    g.addPerm(s, id);
    id
}
fn action(g: &mut Game, m: GameMove) -> Vec<Vec<i16>> {
    let [x, c, t] = m.into();
    g.next(x, c, t, true);
    g.take_observations()
        .chunks_exact(15)
        .map(|e| e.to_vec())
        .collect()
}
fn destroy(g: &mut Game, s: i16, target: i16) -> Vec<Vec<i16>> {
    g.get_player_mut(s).hand = [0; 8];
    g.set_quanta(s, 6, 3);
    let spell = g.new_thing(1606, s);
    g.addCard(s, spell);
    assert!(g.canactive(spell) && g.can_target(spell, target));
    action(g, GameMove::Cast(spell, target))
}
#[test]
fn fresh_auras_and_new_creatures_use_one_health_and_highest_attack_bonus() {
    // Initialization A(6261394):1294..1378; fresh Eclipse avoids upgrade asymmetry.
    for source in 1..=2 {
        for code in [2106, 4106] {
            for born_after in [false, true] {
                let mut g = game(source);
                if born_after {
                    pr(&mut g, source, code);
                }
                let cs = [
                    cr(&mut g, 1, 1206),
                    cr(&mut g, 2, 1206),
                    cr(&mut g, 1, 1502),
                ];
                if !born_after {
                    pr(&mut g, source, code);
                }
                for c in &cs[..2] {
                    assert_eq!(g.truehp(*c), 2);
                    assert_eq!(g.trueatk(*c), if code == 2106 { 2 } else { 3 });
                }
                assert_eq!((g.trueatk(cs[2]), g.truehp(cs[2])), (3, 3));
                pr(&mut g, 3 - source, code);
                for c in &cs[..2] {
                    assert_eq!(g.truehp(*c), 2);
                    assert_eq!(g.trueatk(*c), if code == 2106 { 2 } else { 3 });
                }
            }
        }
    }
}
#[test]
fn eclipse_downgrade_to_nightfall_changes_attack_only() {
    // A(6472071):809..1188, level2->1 leaves health unchanged.
    for s in 1..=2 {
        let mut g = game(s);
        let eclipse = pr(&mut g, s, 4106);
        pr(&mut g, 3 - s, 2106);
        let cs = [cr(&mut g, 1, 2112), cr(&mut g, 2, 2112)];
        let before = cs.map(|c| (g.trueatk(c), g.truehp(c)));
        let es = destroy(&mut g, s, eclipse);
        for (i, c) in cs.iter().enumerate() {
            assert_eq!(
                (g.trueatk(*c), g.truehp(*c)),
                (before[i].0 - 1, before[i].1)
            );
        }
        assert!(!es.iter().any(|e| e[0] == 1));
        assert_eq!((g.get(1, Stat::hp), g.get(2, Stat::hp)), (100, 100));
    }
}
#[test]
fn last_eclipse_withdrawal_calls_voodoo_like_last_nightfall() {
    // Same level->0 monitor branch A(6472071):1214..2035; no new runtime observation.
    let mut actual = vec![];
    for s in 1..=2 {
        let mut g = game(s);
        let n = pr(&mut g, s, 4106);
        for p in 1..=2 {
            cr(&mut g, p, 2112);
        }
        let es = destroy(&mut g, s, n);
        actual.push((
            g.get(1, Stat::hp),
            g.get(2, Stat::hp),
            es.iter().filter(|e| e[0] == 1).count(),
        ));
    }
    assert_eq!(actual, vec![(99, 99, 2); 2]);
}
#[test]
fn final_nightfall_withdrawal_clears_lethal_occupied_creature() {
    // A(6472071):1571..1643 /1963..2035 explicitly clears occupancy at <=0.
    // Wound through actual damage while aura sustains one effective HP.
    let mut actual = vec![];
    for s in 1..=2 {
        for owner in 1..=2 {
            let mut g = game(s);
            let n = pr(&mut g, s, 2106);
            let c = cr(&mut g, owner, 1204);
            g.dmg(c, 1);
            assert_eq!(g.truehp(c), 1);
            assert!(g.getIndex(c) >= 0);
            destroy(&mut g, s, n);
            actual.push((g.getIndex(c) == -1, g.truehp(c)));
        }
    }
    assert_eq!(actual, vec![(true, 0); 4]);
}
#[test]
fn death_scavenger_dispatch_interleaves_seats_by_slot() {
    // Direct deathtrigger body A(96403):16253..16790: c1,ce1,c2,ce2.
    let mut actual = vec![];
    let mut expected = vec![];
    for s in 1..=2 {
        let mut g = game(s);
        let a = cr(&mut g, 1, 1204);
        let b = cr(&mut g, 1, 1204);
        let c = cr(&mut g, 2, 1204);
        let d = cr(&mut g, 2, 1204);
        let doomed = cr(&mut g, s, 1502);
        g.set(doomed, Stat::hp, 1);
        g.set(doomed, Stat::poison, 1);
        let es = action(&mut g, GameMove::End(0));
        actual.push(
            es.iter()
                .filter(|e| e[0] == 3 && [a, b, c, d].contains(&e[1]))
                .map(|e| e[1])
                .collect::<Vec<_>>(),
        );
        expected.push(vec![a, c, b, d]);
    }
    assert_eq!(actual, expected);
}
#[test]
fn aflatoxin_and_boneyard_replacements_inherit_only_applicable_aura() {
    // Composition of observed reservation and static new-creature initialization;
    // not an original runtime trace of this exact combined board.
    for s in 1..=2 {
        let mut g = game(s);
        pr(&mut g, 3 - s, 2106);
        pr(&mut g, s, 1207);
        let victims = [cr(&mut g, s, 1612), cr(&mut g, s, 1612)];
        for c in victims {
            g.set(c, Flag::aflatoxin, true);
            g.set(c, Stat::hp, 1);
            g.set(c, Stat::poison, 1);
        }
        let es = action(&mut g, GameMove::End(0));
        let board = g.get_player(s).creatures;
        assert_eq!(
            es.iter()
                .filter(|e| e[0] == 2)
                .map(|e| e[1])
                .collect::<Vec<_>>(),
            victims
        );
        for slot in 0..2 {
            assert_eq!(g.get(board[slot], Stat::card), 1032);
            assert_eq!(g.truehp(board[slot]), 1);
        }
        for slot in 2..4 {
            assert_eq!(g.get(board[slot], Stat::card), 1206);
            assert_eq!((g.trueatk(board[slot]), g.truehp(board[slot])), (2, 2));
        }
        assert_ne!(board[2], board[3]);
    }
}

#[test]
fn nightfall_wounded_healing_cap_and_removal_have_no_residual_bonus() {
    // Fresh Nightfall +1 current/base health, withdrawal -1; avoid Eclipse upgrade defect.
    for source in 1..=2 {
        for owner in 1..=2 {
            let mut g = game(source);
            let n = pr(&mut g, source, 2106);
            let c = cr(&mut g, owner, 1204);
            assert_eq!(g.truehp(c), 2);
            g.dmg(c, 1);
            assert_eq!(g.truehp(c), 1);
            g.dmg(c, -99);
            assert_eq!(g.truehp(c), 2);
            destroy(&mut g, source, n);
            assert_eq!(g.truehp(c), 1);
            assert!(g.getIndex(c) >= 0);
        }
    }
}
#[test]
fn current_symmetric_eclipse_upgrade_is_compatibility_not_original_parity() {
    // The original asymmetric installer branch is a pending policy decision.
    // This explicitly labels current behavior; it is not an original oracle.
    for s in 1..=2 {
        let mut g = game(s);
        pr(&mut g, s, 2106);
        let cs = [cr(&mut g, 1, 1206), cr(&mut g, 2, 1206)];
        pr(&mut g, 3 - s, 4106);
        for c in cs {
            assert_eq!((g.trueatk(c), g.truehp(c)), (3, 2));
        }
    }
}

fn wound_to(g: &mut Game, c: i16, hp: i16) {
    let amount = g.truehp(c) - hp;
    assert!(amount >= 0);
    g.dmg(c, amount);
    assert_eq!(g.truehp(c), hp);
    assert!(g.getIndex(c) >= 0);
}
#[test]
fn aura_batch_cannot_rescue_doomed_scavengers_and_reserves_pending_slots() {
    // RUFFLE_AURA_WITHDRAWAL: c2 death dispatch precedes c1; c1 remains reserved.
    for s in 1..=2 {
        for code in [2106, 4106] {
            let mut g = game(s);
            let n = pr(&mut g, s, code);
            pr(&mut g, s, 1207);
            pr(&mut g, 3 - s, 1207);
            let a = cr(&mut g, s, 1204);
            let b = cr(&mut g, s, 1204);
            wound_to(&mut g, a, 1);
            wound_to(&mut g, b, 1);
            let mut plain = g.clone();
            let es = destroy(&mut g, s, n);
            plain.get_player_mut(s).hand = [0; 8];
            plain.set_quanta(s, 6, 3);
            let spell = plain.new_thing(1606, s);
            plain.addCard(s, spell);
            plain.next(1, spell, n, false);
            assert!(plain.take_observations().is_empty());
            assert_eq!(g.hash(), plain.hash());
            assert_eq!(g.next32(), plain.next32());
            assert_eq!(
                es.iter()
                    .filter(|e| e[0] == 2)
                    .map(|e| e[1])
                    .collect::<Vec<_>>(),
                vec![b, a]
            );
            assert!(!es.iter().any(|e| e[0] == 3 && [a, b].contains(&e[1])));
            let board = g.get_player(s).creatures;
            for owner in 1..=2 {
                for slot in 0..2 {
                    assert_eq!(g.get(g.get_player(owner).creatures[slot], Stat::card), 1206);
                }
            }
            let replacements = es
                .iter()
                .filter(|e| e[0] == 8 && [a, b].contains(&e[2]))
                .map(|e| (e[1], e[2]))
                .collect::<Vec<_>>();
            assert_eq!(replacements, vec![(board[1], b), (board[0], a)]);
        }
    }
}
#[test]
fn aura_survivor_receives_growth_only_after_withdrawal() {
    for s in 1..=2 {
        let mut g = game(s);
        let n = pr(&mut g, s, 2106);
        pr(&mut g, s, 1207);
        let a = cr(&mut g, s, 1201);
        let b = cr(&mut g, s, 1204);
        wound_to(&mut g, a, 1);
        wound_to(&mut g, b, 2);
        let es = destroy(&mut g, s, n);
        assert_eq!(g.getIndex(a), -1);
        assert!(g.getIndex(b) >= 0);
        assert_eq!(g.truehp(b), 2);
        assert_eq!(
            es.iter()
                .filter(|e| e[0] == 2)
                .map(|e| e[1])
                .collect::<Vec<_>>(),
            vec![a]
        );
        let heal = es.iter().find(|e| e[0] == 3 && e[1] == b).unwrap();
        assert_eq!((heal[4], heal[9]), (1, 2));
    }
}
#[test]
fn aura_batch_preserves_intrinsic_replacement_before_boneyard() {
    for s in 1..=2 {
        let mut g = game(s);
        let n = pr(&mut g, s, 2106);
        pr(&mut g, s, 1207);
        let a = cr(&mut g, s, 1204);
        let b = cr(&mut g, s, 1204);
        g.set(a, Flag::aflatoxin, true);
        wound_to(&mut g, a, 1);
        wound_to(&mut g, b, 1);
        let es = destroy(&mut g, s, n);
        let board = g.get_player(s).creatures;
        assert_eq!(g.get(board[0], Stat::card), 1032);
        assert_eq!(g.get(board[1], Stat::card), 1206);
        assert_eq!(g.get(board[2], Stat::card), 1206);
        assert_eq!(
            es.iter()
                .filter(|e| e[0] == 2)
                .map(|e| e[1])
                .collect::<Vec<_>>(),
            vec![b, a]
        );
    }
}
#[test]
fn aura_dispatch_uses_authored_depth_not_reverse_slot_contract() {
    // Static placements: c1=6144,c3=5844; mirrored ce1=10862,ce3=10552.
    // Unprobed slots use a documented remaster inference, not an Adobe parity claim.
    for s in 1..=2 {
        let mut g = game(s);
        let n = pr(&mut g, s, 2106);
        let a = cr(&mut g, s, 1204);
        cr(&mut g, s, 1502);
        let b = cr(&mut g, s, 1204);
        wound_to(&mut g, a, 1);
        wound_to(&mut g, b, 1);
        let es = destroy(&mut g, s, n);
        assert_eq!(
            es.iter()
                .filter(|e| e[0] == 2)
                .map(|e| e[1])
                .collect::<Vec<_>>(),
            vec![a, b]
        );
    }
}
#[test]
fn aura_cross_seat_callbacks_follow_recorded_depth_order() {
    for source in 1..=2 {
        let mut g = game(source);
        let n = pr(&mut g, source, 2106);
        pr(&mut g, 1, 1207);
        pr(&mut g, 2, 1207);
        let a = cr(&mut g, 1, 1204);
        let b = cr(&mut g, 2, 1204);
        wound_to(&mut g, a, 1);
        wound_to(&mut g, b, 1);
        let es = destroy(&mut g, source, n);
        assert_eq!(
            es.iter()
                .filter(|e| e[0] == 2)
                .map(|e| e[1])
                .collect::<Vec<_>>(),
            vec![b, a]
        );
        let board = g.get_player(1).creatures;
        assert_eq!(g.get(board[0], Stat::card), 1206);
        assert_eq!(g.get(board[1], Stat::card), 1206);
        let first = es.iter().find(|e| e[0] == 8).unwrap();
        assert_eq!(first[2], b);
    }
}
#[test]
fn lethal_eclipse_dolls_complete_deaths_and_keep_first_winner() {
    for source in 1..=2 {
        let mut g = game(source);
        let n = pr(&mut g, source, 4106);
        pr(&mut g, 1, 1207);
        pr(&mut g, 2, 1207);
        let a = cr(&mut g, 1, 2112);
        let b = cr(&mut g, 2, 2112);
        wound_to(&mut g, a, 1);
        wound_to(&mut g, b, 1);
        g.set(1, Stat::hp, 1);
        g.set(2, Stat::hp, 1);
        let es = destroy(&mut g, source, n);
        assert_eq!((g.get(1, Stat::hp), g.get(2, Stat::hp)), (0, 0));
        assert_eq!(g.winner, 1);
        assert!(g.phase == Phase::End);
        let hits = es
            .iter()
            .filter(|e| e[0] == 1 && [1, 2].contains(&e[1]))
            .map(|e| e[1])
            .collect::<Vec<_>>();
        assert_eq!(hits, vec![2, 1]);
        assert_eq!(
            es.iter()
                .filter(|e| e[0] == 2)
                .map(|e| e[1])
                .collect::<Vec<_>>(),
            vec![b, a]
        );
        assert_eq!(g.get(g.get_player(1).creatures[0], Stat::card), 1206);
        assert_eq!(g.get(g.get_player(2).creatures[0], Stat::card), 1206);
    }
}

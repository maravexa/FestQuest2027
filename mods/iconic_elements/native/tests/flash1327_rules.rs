//! Permanent Original 1.327 behavioral regressions; independent expectations from cited static slices.
//! Original SWF ed265382a655c0341d33c4995e31449c5f338e68474150424f1270659946298f.
use etg::{
    card::CardSet,
    game::{Flag, Game, GameMove, Phase, Stat},
    skill::{Event, ProcData},
};
fn game(side: i16) -> Game {
    game_seed(side, 1327)
}
fn game_seed(side: i16, seed: u32) -> Game {
    let mut g = Game::new(seed, CardSet::Original, 2, 0);
    for s in 1..=2 {
        g.set_leader(s, s);
    }
    for s in 1..=2 {
        g.init_player(s, 100, 100, 1, 1, 1, 1, vec![1100; 30]);
    }
    g.turn = side;
    g.phase = Phase::Play;
    g
}
#[test]
fn original_nymph_literal_cost_is_nine() {
    // A(5157852):215 and A(5302444):215, same mirrored definition timeline.
    let g = game(1);
    let actual: Vec<_> = [1320, 3320]
        .iter()
        .map(|&code| g.get_card(code).cost)
        .collect();
    println!("nymph costs {actual:?}");
    assert_eq!(actual, vec![9, 9]);
}
#[test]
fn original_draw_checks_exhaustion_before_full_hand() {
    // A(96403):24206..24725; root A(6495612):78..134 corroborates.
    let mut actual = Vec::new();
    for side in 1..=2 {
        let mut g = game(side);
        g.get_player_mut(side).hand = [0; 8];
        for _ in 0..8 {
            let c = g.new_thing(1100, side);
            g.addCard(side, c);
        }
        g.get_player_mut(side).deck_mut().clear();
        g.drawcard(side);
        actual.push(g.get(side, Flag::out));
    }
    println!("full hand deck-out {actual:?}");
    assert_eq!(actual, vec![true, true]);
}
#[test]
fn human_targeted_purify_negative_poison_includes_preselection_penalty() {
    // B(2631,2,6282876):3972..4072 +15012..15061; B(2380,0,5769773):3183..3451.
    // Human UI path: -2 + 1 before target; then subtract 2 => -3. AI path differs.
    let mut actual = Vec::new();
    for side in 1..=2 {
        let mut g = game(side);
        g.get_player_mut(side).hand = [0; 8];
        g.set(side, Stat::poison, -2);
        g.add_neuro(side);
        g.set_quanta(side, 7, 9);
        let c = g.new_thing(1706, side);
        g.addCard(side, c);
        assert!(g.canactive(c) && g.can_target(c, side));
        g.r#move(GameMove::Cast(c, side));
        actual.push(g.get(side, Stat::poison));
    }
    println!("self purify {actual:?}");
    assert_eq!(actual, vec![-3, -3]);
}
#[test]
fn aflatoxin_overrides_phoenix_replacement() {
    // A(6259671):694..828 sets phoenix then overwrites with aflatoxin; D2.
    for side in 1..=2 {
        let mut g = game(side);
        let c = g.new_thing(1612, side);
        g.addCrea(side, c);
        let i = g.getIndex(c) as usize;
        g.set(c, Flag::aflatoxin, true);
        g.die(c);
        let replacement = g.get_player(side).creatures[i];
        assert_ne!(replacement, 0);
        assert_eq!(g.get(replacement, Stat::card), 1032);
    }
}
#[test]
fn lethal_poison_prefix_does_not_suppress_ordinary_attack() {
    // A(6268825):1795..1833, attack before death branch9501..9672; mirrored.
    for side in 1..=2 {
        let mut g = game(side);
        let c = g.new_thing(1502, side);
        g.addCrea(side, c);
        g.set(c, Stat::atk, 1);
        g.set(c, Stat::hp, 1);
        g.set(c, Stat::poison, 2);
        g.r#move(GameMove::End(0));
        assert_eq!(g.get(3 - side, Stat::hp), 99);
        assert_eq!(g.getIndex(c), -1);
    }
}
#[test]
fn adrenaline_neuro_throttle_matches_first_last_rule() {
    // Isolated Hit-dispatch diagnostic, not a full original timeline execution.
    // A(6268825):3476..3680,8732..8832 => 1-attack sequence admits first,last.
    let mut actual = Vec::new();
    for side in 1..=2 {
        let mut g = game(side);
        let c = g.new_thing(2013, side);
        g.addCrea(side, c);
        g.set(c, Stat::atk, 1); // Model the cited one-attack sequence explicitly.
        let mut deltas = Vec::new();
        let foe = 3 - side;
        for strike in 1..=4 {
            g.set(c, Stat::adrenaline, strike);
            let before = g.get(foe, Stat::poison);
            g.trigger_data(Event::Hit, c, foe, &mut ProcData::default());
            deltas.push(g.get(foe, Stat::poison) - before);
        }
        actual.push(deltas);
    }
    println!("hit throttle {actual:?}");
    assert_eq!(actual, vec![vec![1, 0, 0, 1]; 2]);
}
#[test]
fn established_flood_kills_sixth_nonwater_slot() {
    // Root positions are 1-based. A(6268825):9501..9672 and mirrored A(6351383):9351..9522.
    let mut actual = Vec::new();
    for side in 1..=2 {
        let mut g = game(side);
        g.set_quanta(side, 7, 20);
        let flood = g.new_thing(1713, side);
        g.addPerm(side, flood);
        g.set(flood, Stat::flooding, 5); // Established native field, not initial grace boundary.
        let mut creatures = Vec::new();
        for _ in 0..7 {
            let c = g.new_thing(1502, side);
            g.addCrea(side, c);
            creatures.push(c);
        }
        g.v_endturn(side);
        actual.push(g.getIndex(creatures[5]) != -1);
    }
    println!("sixth creature survived {actual:?}");
    assert_eq!(actual, vec![false, false]);
}
#[test]
fn upgraded_icebolt_creature_freeze_is_three_when_it_procs() {
    // Human creature target B(2617,2,6247382):6329..6451: icebolt frozen=3;
    // congeal alone changes it to4. Mirrored target B(2673,2,6330898):6052..6201.
    let mut actual = Vec::new();
    for side in 1..=2 {
        let mut g = game(side);
        g.get_player_mut(side).hand = [0; 8];
        g.set_quanta(side, 7, 1);
        let target = g.new_thing(1502, side);
        g.addCrea(side, target);
        g.set(target, Stat::hp, 100);
        g.set(target, Stat::maxhp, 100);
        // Own-creature handler accepts freeze >=1. At damage16 it always procs.
        // Opponent target tests ==1 and is deliberately outside this expectation.
        g.set_quanta(side, 7, 75);
        let spell = g.new_thing(3704, side);
        g.addCard(side, spell);
        assert!(g.canactive(spell) && g.can_target(spell, target));
        g.r#move(GameMove::Cast(spell, target));
        actual.push(g.get(target, Stat::frozen));
    }
    println!("upgraded icebolt freeze {actual:?}");
    assert_eq!(actual, vec![3, 3]);
}
#[test]
fn integrity_stats_follow_original_attack_health_weights() {
    // A(6261394):2504..3308, HS payload6282876:13622..14315.
    let mut actual = Vec::new();
    for side in 1..=2 {
        for extra_light in [false, true] {
            let mut g = game(side);
            g.get_player_mut(side).hand = [0; 8];
            g.set_quanta(side, 4, 10);
            if extra_light {
                let s = g.new_thing(1830, side);
                g.addCard(side, s);
            }
            let c = g.new_thing(1430, side);
            g.addCard(side, c);
            assert!(g.canactive(c));
            g.r#move(GameMove::Cast(c, 0));
            let cr = g
                .get_player(side)
                .creatures
                .iter()
                .copied()
                .find(|&x| x != 0)
                .unwrap();
            let template = g.get(side, Stat::shardgolem);
            println!(
                "seat {side}, extra Light {extra_light}: stored template {:?}",
                (g.get(template, Stat::atk), g.get(template, Stat::maxhp))
            );
            actual.push((g.get(cr, Stat::atk), g.get(cr, Stat::maxhp)));
        }
    }
    println!("golem attack/health {actual:?}");
    assert_eq!(actual, vec![(1, 4), (3, 6), (1, 4), (3, 6)]);
}
#[test]
fn integrity_one_light_overrides_default_burrow() {
    // Original A(6261394):3333..3600, Earth default then Light>=1 selects heal.
    let mut actual = Vec::new();
    for side in 1..=2 {
        let mut g = game(side);
        g.get_player_mut(side).hand = [0; 8];
        g.set_quanta(side, 4, 10);
        let s = g.new_thing(1830, side);
        g.addCard(side, s);
        let c = g.new_thing(1430, side);
        g.addCard(side, c);
        g.r#move(GameMove::Cast(c, 0));
        let cr = g
            .get_player(side)
            .creatures
            .iter()
            .copied()
            .find(|&x| x != 0)
            .unwrap();
        actual.push(format!("{:?}", g.getSkill(cr, Event::Cast)));
    }
    println!("golem activation {actual:?}");
    // Compare against the corresponding native heal skill, not original spelling.
    assert_eq!(actual, vec!["[mend]".to_string(); 2]);
}

#[test]
fn integrity_consumes_original_light_shard() {
    // B(2631,2,6282876):13622..14315 consumes base830, mapped to current1830.
    let mut remaining = Vec::new();
    for side in 1..=2 {
        let mut g = game(side);
        g.get_player_mut(side).hand = [0; 8];
        g.set_quanta(side, 4, 10);
        let light = g.new_thing(1830, side);
        g.addCard(side, light);
        let integrity = g.new_thing(1430, side);
        g.addCard(side, integrity);
        g.r#move(GameMove::Cast(integrity, 0));
        remaining.push(g.get_player(side).hand.contains(&light));
    }
    println!("Light shard remains {remaining:?}");
    assert_eq!(remaining, vec![false, false]);
}

// Follow-up cases use explicit expected values from the recipe and action paths,
// rather than reading expected values back from the implementation.
#[test]
fn nymph_affordability_and_payment_boundary_both_seats() {
    for side in 1..=2 {
        for code in [1320, 3320] {
            let mut g = game(side);
            g.get_player_mut(side).hand = [0; 8];
            let c = g.new_thing(code, side);
            g.addCard(side, c);
            g.set_quanta(side, 3, 8);
            assert!(!g.canactive(c));
            g.set_quanta(side, 3, 9);
            assert!(g.canactive(c));
            g.r#move(GameMove::Cast(c, 0));
            assert_eq!(g.get_player(side).quanta(3), 0);
            assert!(g.getIndex(c) >= 0);
        }
    }
}
#[test]
fn full_hand_draw_preserves_nonempty_deck_and_open_exhaustion_policy() {
    use etg::card;
    for side in 1..=2 {
        for set in [CardSet::Original, CardSet::Open] {
            let code = if set == CardSet::Original {
                1100
            } else {
                card::QuantumPillar
            };
            let mut g = Game::new(1327, set, 2, 0);
            for s in 1..=2 {
                g.set_leader(s, s);
                g.init_player(s, 100, 100, 1, 1, 1, 1, vec![code; 30]);
            }
            g.get_player_mut(side).hand = [0; 8];
            for _ in 0..8 {
                let c = g.new_thing(code, side);
                g.addCard(side, c);
            }
            let before = g.get_player(side).deck.len();
            g.drawcard(side);
            assert_eq!(g.get_player(side).deck.len(), before);
            assert!(!g.get(side, Flag::out));
            if set == CardSet::Open {
                g.get_player_mut(side).deck_mut().clear();
                g.drawcard(side);
                assert!(!g.get(side, Flag::out));
            }
        }
    }
}
#[test]
fn adrenaline_poison_hit_sequence_includes_only_first_and_last_unblocked_hits() {
    use etg::skill::Skill;
    // Original updates adrush before venom/neuro: A(6268825):3476..3680,8594..8832.
    for side in 1..=2 {
        for (atk, mask, expected) in [
            (1, [false, false, false, false], [1, 0, 0, 1]),
            (1, [true, false, false, false], [0, 0, 0, 1]),
            (1, [false, false, false, true], [1, 0, 0, 0]),
            (4, [false, false, false, true], [1, 0, 1, 0]),
            (9, [false, false, true, true], [1, 1, 0, 0]),
        ] {
            for venom in [false, true] {
                let mut g = game(side);
                let c = g.new_thing(2013, side);
                g.addCrea(side, c);
                g.set(c, Stat::atk, atk);
                if venom {
                    g.setSkill(c, Event::Hit, &[Skill::poison(1)]);
                }
                let mut deltas = [0; 4];
                for i in 0..4 {
                    if mask[i] {
                        continue;
                    }
                    g.set(c, Stat::adrenaline, i as i16 + 1);
                    let before = g.get(3 - side, Stat::poison);
                    g.trigger_data(Event::Hit, c, 3 - side, &mut ProcData::default());
                    deltas[i] = g.get(3 - side, Stat::poison) - before;
                }
                assert_eq!(deltas, expected, "side {side}, attack {atk}, venom {venom}");
            }
        }
    }
}
#[test]
fn adrenaline_real_attacks_respect_full_block_and_dodge() {
    use etg::skill::Skill;
    for side in 1..=2 {
        for dodge in [false, true] {
            let mut g = game(side);
            let c = g.new_thing(2013, side);
            g.addCrea(side, c);
            g.set(c, Stat::atk, 1);
            g.set(c, Stat::adrenaline, 1);
            let shield = g.new_thing(1036, 3 - side);
            g.setShield(3 - side, shield);
            if dodge {
                g.set(shield, Stat::hp, 0);
                g.setSkill(shield, Event::Shield, &[Skill::evade(100)]);
            }
            g.r#move(GameMove::End(0));
            assert_eq!(g.get(3 - side, Stat::hp), 100);
            assert_eq!(g.get(3 - side, Stat::poison), 0);
            assert!(!g.get(3 - side, Flag::neuro));
        }
    }
}
fn integrity(g: &mut Game, side: i16, code: i16, shards: &[i16]) -> i16 {
    g.get_player_mut(side).hand = [0; 8];
    g.set_quanta(side, 4, 20);
    for &shard in shards {
        let id = g.new_thing(shard, side);
        g.addCard(side, id);
    }
    let c = g.new_thing(code, side);
    g.addCard(side, c);
    assert!(g.canactive(c));
    g.r#move(GameMove::Cast(c, 0));
    g.get_player(side)
        .creatures
        .iter()
        .copied()
        .find(|&x| x != 0)
        .unwrap()
}
#[test]
fn integrity_consumes_all_twelve_shard_types_and_preserves_unrelated_cards() {
    for side in 1..=2 {
        for (shard, atk, hp) in [
            (1130, 3, 6),
            (1230, 3, 6),
            (1330, 1, 10),
            (1430, 2, 8),
            (1530, 3, 6),
            (1630, 4, 4),
            (1730, 3, 6),
            (1830, 3, 6),
            (1930, 3, 6),
            (2030, 3, 6),
            (2130, 3, 6),
            (2230, 3, 6),
        ] {
            for upgraded in [false, true] {
                let mut g = game(side);
                let c = integrity(
                    &mut g,
                    side,
                    1430,
                    &[shard + if upgraded { 2000 } else { 0 }, 1100],
                );
                assert_eq!(
                    (g.get(c, Stat::atk), g.get(c, Stat::maxhp)),
                    (atk + i16::from(upgraded), hp + i16::from(upgraded))
                );
                let hand: Vec<_> = g
                    .get_player(side)
                    .hand_iter()
                    .map(|id| g.get(id, Stat::card))
                    .collect();
                assert_eq!(hand, vec![1100]);
                assert_eq!(g.get(c, Stat::casts), 0);
            }
        }
    }
}
#[test]
fn integrity_ordered_overwrites_costs_and_upgraded_integrity() {
    use etg::skill::Skill;
    // Worked recipes: counts do not choose the most numerous element.
    for side in 1..=2 {
        for (shards, skill, cost, event) in [
            (vec![1130, 1830], Skill::mend, 1, Event::Cast),
            (vec![1430, 1830], Skill::v_stoneform, 1, Event::Cast),
            (vec![1230, 1230, 1830], Skill::growth(1, 1), 0, Event::Death),
            (
                vec![1730, 1730, 1730, 1730],
                Skill::freeze(3),
                3,
                Event::Cast,
            ),
            (vec![2030, 2030, 2030, 2030], Skill::neuro, 0, Event::Hit),
            (vec![1630, 1630, 1630], Skill::fiery, 0, Event::Buff),
            (
                vec![1430, 1430, 1430, 1430, 1430],
                Skill::v_bblood,
                2,
                Event::Cast,
            ),
        ] {
            let mut g = game(side);
            let c = integrity(&mut g, side, 3430, &shards);
            assert!(g.getSkill(c, event).contains(&skill), "shards {shards:?}");
            assert_eq!(g.get(c, Stat::cast), cost);
            assert_eq!(g.get(c, Stat::castele), 4);
            assert_eq!(g.get(c, Stat::card), 3415);
        }
    }
}
#[test]
fn integrity_light_heals_creature_five_for_one_earth() {
    for side in 1..=2 {
        let mut g = game(side);
        let c = integrity(&mut g, side, 1430, &[1830]);
        g.set(c, Stat::casts, 1);
        g.set(c, Stat::hp, 1);
        g.set_quanta(side, 4, 1);
        assert!(g.canactive(c) && g.can_target(c, c));
        g.r#move(GameMove::Cast(c, c));
        assert_eq!(g.get(c, Stat::hp), 6);
        assert_eq!(g.get(side, Stat::hp), 100);
        assert_eq!(g.get_player(side).quanta(4), 0);
    }
}
#[test]
fn icebolt_base_and_upgrade_use_sixty_percent_low_tier_and_three_turns() {
    // At D=2, original round(r+0.1)>=1 iff r>=0.4. Each native twentieth
    // represents one equal bucket. The boundary is independently fixed at 8/20.
    for side in 1..=2 {
        for code in [1704, 3704] {
            let mut seen = [false; 20];
            for seed in 0..128 {
                let mut g = game_seed(side, seed);
                g.get_player_mut(side).hand = [0; 8];
                let t = g.new_thing(1502, side);
                g.addCrea(side, t);
                g.set(t, Stat::hp, 100);
                g.set(t, Stat::maxhp, 100);
                let c = g.new_thing(code, side);
                g.addCard(side, c);
                let cost = g.get(c, Stat::cost);
                g.set_quanta(side, 7, cost as u8);
                let roll = g.clone().upto(20) as usize;
                seen[roll] = true;
                g.r#move(GameMove::Cast(c, t));
                assert_eq!(g.get(t, Stat::hp), 98);
                assert_eq!(
                    g.get(t, Stat::frozen),
                    if roll >= 8 { 3 } else { 0 },
                    "roll {roll}, card {code}"
                );
                assert_eq!(g.get_player(side).quanta(7), 0);
            }
            assert!(seen.iter().all(|x| *x));
        }
    }
}

#[test]
fn original_neutral_payment_uses_uniform_nonempty_elements_and_pays_full_cost() {
    // Q2 picks an element 1..12 and rejects empties, independent of its quantity.
    for side in 1..=2 {
        for seed in 0..16 {
            let mut g = game_seed(side, seed);
            for e in 1..=12 {
                g.set_quanta(side, e, 0);
            }
            g.set_quanta(side, 1, 9);
            g.set_quanta(side, 2, 1);
            let mut oracle = g.clone();
            let selected = loop {
                let e = oracle.upto(12) + 1;
                if e <= 2 {
                    break e;
                }
            };
            assert!(g.spend(side, 0, 1));
            let expected = if selected == 1 { (8, 1) } else { (9, 0) };
            assert_eq!(
                (g.get_player(side).quanta(1), g.get_player(side).quanta(2)),
                expected,
                "seat {side}, seed {seed}"
            );
            assert!(g.spend(side, 0, 9));
            assert_eq!(
                g.get_player(side)
                    .quanta
                    .iter()
                    .map(|&q| q as u16)
                    .sum::<u16>(),
                0
            );
            assert!(!g.spend(side, 0, 1));
            assert!(g.spend(side, 1, -100));
            assert_eq!(g.get_player(side).quanta(1), 75);
        }
    }
}
#[test]
fn open_hit_throttle_and_upgraded_icebolt_remain_unchanged() {
    use etg::{card, skill::Skill};
    for side in 1..=2 {
        let mut g = Game::new(1327, CardSet::Open, 2, 0);
        for s in 1..=2 {
            g.set_leader(s, s);
            g.init_player(s, 100, 100, 1, 1, 1, 1, vec![card::QuantumPillar; 30]);
        }
        g.turn = side;
        g.phase = Phase::Play;
        let c = g.new_thing(card::Skeleton, side);
        g.addCrea(side, c);
        g.set(c, Stat::atk, 1);
        g.setSkill(c, Event::Hit, &[Skill::neuro]);
        let mut deltas = vec![];
        for i in 1..=4 {
            g.set(c, Stat::adrenaline, i);
            let before = g.get(3 - side, Stat::poison);
            g.trigger_data(Event::Hit, c, 3 - side, &mut ProcData::default());
            deltas.push(g.get(3 - side, Stat::poison) - before);
        }
        assert_eq!(deltas, vec![1, 1, 0, 0]);
        let bolt = g.new_thing(card::AsUpped(card::IceBolt, true), side);
        g.set_quanta(side, 7, 75);
        g.set(c, Stat::hp, 100);
        g.set(c, Stat::maxhp, 100);
        Skill::icebolt.proc(&mut g, bolt, c, &mut ProcData::default());
        assert_eq!(g.get(c, Stat::frozen), 4);
    }
}
#[test]
fn preserved_copy_status_policy_is_symmetric_pending_original_quirk_decision() {
    // Compatibility guard, explicitly not a Flash-parity assertion for opposing copies.
    for side in 1..=2 {
        for own in [false, true] {
            let mut g = game(side);
            g.get_player_mut(side).hand = [0; 8];
            g.set_quanta(side, 12, 20);
            let owner = if own { side } else { 3 - side };
            let t = g.new_thing(1502, owner);
            g.addCrea(owner, t);
            g.set(t, Flag::aflatoxin, true);
            let c = g.new_thing(2203, side);
            g.addCard(side, c);
            assert!(g.can_target(c, t));
            g.r#move(GameMove::Cast(c, t));
            let copy = g
                .get_player(side)
                .creatures
                .iter()
                .copied()
                .find(|&x| x != 0 && x != t)
                .unwrap();
            assert!(g.get(copy, Flag::aflatoxin));
        }
    }
}

#[test]
fn patience_original_stats_and_flooded_sixth_water_slot_both_seats() {
    // Mirrored A(96403):20972..22560: ordinary +2/+2; Water pos>5 with flood +5/+5.
    for side in 1..=2 {
        let mut g = game(side);
        g.set_quanta(side, 7, 20);
        let p = g.new_thing(1730, side);
        g.addPerm(side, p);
        let flood = g.new_thing(1713, side);
        g.addPerm(side, flood);
        g.set(flood, Stat::flooding, 5);
        let mut creatures = vec![];
        for slot in 0..7 {
            let c = g.new_thing(if slot == 0 { 1502 } else { 1701 }, side);
            g.addCrea(side, c);
            g.set(c, Stat::atk, 3);
            g.set(c, Stat::hp, 3);
            g.set(c, Stat::maxhp, 3);
            creatures.push(c);
        }
        g.v_endturn(side);
        for (slot, c) in creatures.into_iter().enumerate() {
            let expected = if slot >= 5 { 8 } else { 5 };
            assert_eq!(
                (g.get(c, Stat::atk), g.get(c, Stat::maxhp)),
                (expected, expected),
                "slot {slot}, seat {side}"
            );
        }
        assert_eq!(g.get(3 - side, Stat::hp), 100);
    }
}

#[test]
fn completed_flooding_placement_has_five_safe_slots_on_both_seats() {
    // A(6209685):3228..3291 / A(6178626):3417..3480 establishes flood=1.
    // A(6268825):9541..9632 / A(6351383):9391..9482 tests pos>5.
    // Completed placement only: no assertion about same-tick callback scheduling.
    for side in 1..=2 {
        for owner in 1..=2 {
            for code in [1713, 3713] {
                let mut g = game(side);
                g.set_quanta(owner, 7, 20);
                let flood = g.new_thing(code, owner);
                g.addPerm(owner, flood);
                let mut creatures = Vec::new();
                for _ in 0..8 {
                    let c = g.new_thing(1502, side);
                    g.addCrea(side, c);
                    creatures.push(c);
                }
                g.v_endturn(side);
                for (slot, c) in creatures.into_iter().enumerate() {
                    assert_eq!(g.getIndex(c) >= 0, slot < 5, "side {side}, owner {owner}, card {code}, slot {}", slot + 1);
                }
            }
        }
    }
}

#[test]
fn six_aether_golem_retains_intentional_remaster_repair() {
    use etg::skill::Skill;
    // Intentional repair, NOT literal parity: original assigns "immortal" but
    // targeting/dispatch accepts "immortality". See UNCERTAINTY_RESOLUTION.md.
    for side in 1..=2 {
        for code in [1430, 3430] {
            for target_side in 1..=2 {
                let mut g = game(side);
                let golem = integrity(&mut g, side, code, &[2230; 6]);
                assert_eq!(g.getSkill(golem, Event::Cast), &[Skill::quint]);
                assert_eq!(g.get(golem, Stat::cast), 2);
                assert_eq!(g.get(golem, Stat::castele), 4);
                let target = g.new_thing(1502, target_side);
                g.addCrea(target_side, target);
                g.set(target, Stat::frozen, 3);
                g.set(target, Stat::poison, 2);
                g.set(golem, Stat::casts, 1); // Activation-ready turn; no scheduling assumption.
                g.set_quanta(side, 4, 1);
                assert!(!g.canactive(golem));
                g.set_quanta(side, 4, 2);
                assert!(g.canactive(golem) && g.can_target(golem, target));
                g.r#move(GameMove::Cast(golem, target));
                assert!(g.get(target, Flag::immaterial));
                assert_eq!(g.get(target, Stat::frozen), 0);
                assert_eq!(g.get(target, Stat::poison), 2);
                assert_eq!(g.get_player(side).quanta[3], 0);
                assert!(!g.canactive(golem));
            }
        }
    }
}

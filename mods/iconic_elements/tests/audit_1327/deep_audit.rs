//! Isolated audit probes; deliberately failing parity assertions are findings, not fixes.
//! Original SWF ed265382a655c0341d33c4995e31449c5f338e68474150424f1270659946298f.
use etg::{
    card::CardSet,
    game::{Flag, Game, GameMove, Phase, Stat},
    skill::{Event, ProcData},
};
fn game(side: i16) -> Game {
    let mut g = Game::new(1327, CardSet::Original, 2, 0);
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

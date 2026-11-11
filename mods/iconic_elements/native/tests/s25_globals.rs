#![cfg(feature = "iconic-s25-development")]
use etg::{
    card::CardSet,
    game::{Game, GameMove, Kind, Stat},
    iconic_s25::{self, BuffKind, Element, Life},
};
fn game() -> Game {
    let mut g = Game::new(73, CardSet::Original, 2, 0);
    g.use_iconic_s25_development();
    for p in 1..=2 {
        g.set_leader(p, p);
        g.init_player(p, 100, 100, 5, 1, 1, 1, vec![1500; 90]);
    }
    g
}
fn place(g: &mut Game, p: i16, slot: usize, code: i16) -> i16 {
    let id = g.new_thing(code, p);
    g.set_kind(id, Kind::Creature);
    g.get_player_mut(p).creatures[slot] = id;
    g.set(id, Stat::hp, 30);
    g.set(id, Stat::maxhp, 30);
    id
}
fn source(g: &mut Game, id: &str) -> i16 {
    let d = iconic_s25::DEFINITIONS
        .iter()
        .find(|d| d.source_id == id)
        .unwrap();
    let c = g.new_thing(d.code, 1);
    g.addCard(1, c);
    c
}
fn cast(g: &mut Game, id: &str, t: i16) {
    let c = source(g, id);
    g.get_player_mut(1).quanta = [40; 12];
    let raw: [i16; 3] = GameMove::Cast(c, t).into();
    g.next(raw[0], raw[1], raw[2], true);
}
#[test]
fn elemental_surges_are_owner_auras_covering_later_summons_and_end_at_the_first_handoff() {
    let mut g = game();
    let a = place(&mut g, 1, 0, 1602);
    let b = place(&mut g, 2, 0, 1502);
    // Quanta affinity alone is not an operative attack element.
    cast(&mut g,"mg_flame_staff",a);
    cast(&mut g,"mg_special_firestorm",0);
    assert_eq!(g.get(b, Stat::hp), 28);
    assert_eq!(iconic_s25::stacks(&g, b, Element::Fire), 2);
    assert_eq!(iconic_s25::buff_value(&g, 1, BuffKind::ElementAttack(6)), 1);
    let printed = g.get(a, Stat::atk);
    assert_eq!(g.trueatk(a), printed as i16 + 1);
    let later = place(&mut g, 1, 1, 1602);
    assert_eq!(g.trueatk(later),g.get(later,Stat::atk),"affinity alone grants no operative Fire bonus");
    cast(&mut g,"mg_flame_staff",later);
    assert_eq!(g.trueatk(later), printed as i16 + 1);
    iconic_s25::begin_handoff(&mut g);
    iconic_s25::owner_start(&mut g, 2);
    assert_eq!(g.trueatk(a), printed as i16);
    assert_eq!(g.trueatk(later), printed as i16);
    assert_eq!(iconic_s25::buff_value(&g, 1, BuffKind::ElementProc(6)), 0);
}
#[test]
fn resource_grants_repeat_per_owner_and_overlapping_casts_remain_independent() {
    let mut g = game();
    let c = source(&mut g, "il_special_conscription");
    let index = iconic_s25::DEFINITIONS
        .iter()
        .position(|d| d.source_id == "il_special_conscription")
        .unwrap() as i16;
    let before = g.get_player(1).quanta[4];
    iconic_s25::resolve(index, &mut g, c, 0);
    iconic_s25::resolve(index, &mut g, c, 0);
    assert_eq!(g.get_player(1).quanta[4], before + 2);
    iconic_s25::owner_start(&mut g, 2);
    assert_eq!(g.get_player(1).quanta[4], before + 2);
    iconic_s25::owner_start(&mut g, 1);
    assert_eq!(g.get_player(1).quanta[4], before + 4);
    let mut copy = g.clonegame();
    iconic_s25::owner_start(&mut g, 1);
    iconic_s25::owner_start(&mut copy, 1);
    assert_eq!(g.hash(), copy.hash());
    assert_eq!(g.get_player(1).quanta[4], before + 6);
    assert!(g.s25.pulses.is_empty());
    iconic_s25::owner_start(&mut g, 1);
    assert_eq!(g.get_player(1).quanta[4], before + 6);
}
#[test]
fn poison_pip_immunity_does_not_cancel_the_opponents_one_refresh_resource_tax() {
    let mut g = game();
    let a = place(&mut g, 2, 0, 1502);
    let b = place(&mut g, 2, 1, 1502);
    iconic_s25::set_life(&mut g, b, Life::Undead);
    g.get_player_mut(2).quanta[4] = 3;
    cast(&mut g, "sl_special_blight_spores", 0);
    assert_eq!(g.get(a, Stat::hp), 29);
    assert_eq!(g.get(b, Stat::hp), 29);
    assert_eq!(iconic_s25::stacks(&g, a, Element::Poison), 1);
    assert_eq!(iconic_s25::stacks(&g, b, Element::Poison), 0);
    iconic_s25::owner_start(&mut g, 2);
    assert_eq!(g.get_player(2).quanta[4], 2);
    assert_eq!(g.get(a, Stat::hp), 28);
    iconic_s25::owner_start(&mut g, 2);
    assert_eq!(g.get_player(2).quanta[4], 2);
    assert_eq!(g.get(a, Stat::hp), 28);
}
#[test]
fn noxmist_waits_for_each_enemy_upkeep_and_is_not_a_poison_stack_or_an_extra_cast_roll() {
    let mut g = game();
    let a = place(&mut g, 2, 0, 1502);
    let b = place(&mut g, 1, 0, 1502);
    cast(&mut g, "tf_special_noxmist", 0);
    assert_eq!(g.get(a, Stat::hp), 30);
    assert_eq!(iconic_s25::stacks(&g, a, Element::Poison), 0);
    assert_eq!(iconic_s25::buff_value(&g, b, BuffKind::Dodge), 30);
    iconic_s25::owner_start(&mut g, 1);
    assert_eq!(g.get(a, Stat::hp), 30);
    for hp in [29, 28, 28] {
        iconic_s25::owner_start(&mut g, 2);
        assert_eq!(g.get(a, Stat::hp), hp);
    }
}
#[test]
fn band_order_is_primary_then_near_left_right_then_far_left_right_with_gaps_and_no_cross_row() {
    let mut g = game();
    let ids: [i16; 8] = core::array::from_fn(|slot| place(&mut g, 2, slot, 1502));
    assert_eq!(
        iconic_s25::row_band(&g, 2, 0)
            .iter()
            .map(|r| r.0)
            .collect::<Vec<_>>(),
        vec![ids[0], ids[1], ids[2], ids[3], ids[4]]
    );
    cast(&mut g, "bc_special_pyrotechnics", ids[0]);
    for (slot, damage) in [5, 5, 5, 2, 2, 0, 0, 0].into_iter().enumerate() {
        assert_eq!(g.get(ids[slot], Stat::hp), 30 - damage);
        if slot < 3 {
            assert_eq!(iconic_s25::stacks(&g, ids[slot], Element::Fire), 1);
        }
    }
    let mut b = g.clonegame();
    cast(&mut g, "mg_special_ball_lightning", ids[0]);
    cast(&mut b, "mg_special_ball_lightning", ids[0]);
    assert_eq!(g.hash(), b.hash());
    assert_eq!(g.next32(), b.next32());
}
#[test]
fn blood_ritual_spends_temporary_quanta_first_and_expires_only_the_unspent_actual_grant() {
    let mut g = game();
    let ally = place(&mut g, 1, 0, 1502);
    g.set(ally, Stat::hp, 8);
    cast(&mut g, "sl_special_blood_ritual", ally);
    assert!(g.getIndex(ally) < 0);
    assert_eq!(g.get_player(1).quanta[4], 48);
    assert_eq!(
        g.get_player(1).quanta[1],
        37,
        "spell pays its own native Death cost before grant"
    );
    assert!(g.spend(1, 5, 5));
    assert_eq!(g.get_player(1).quanta[4], 43);
    assert_eq!(g.s25.temporary.iter().map(|q| q.amount).sum::<i16>(), 3);
    let mut copy = g.clonegame();
    iconic_s25::begin_handoff(&mut g);
    iconic_s25::begin_handoff(&mut copy);
    assert_eq!(g.hash(), copy.hash());
    assert_eq!(g.get_player(1).quanta[4], 40);
    assert!(g.s25.temporary.is_empty());
}
#[test]
fn temporary_grants_track_caps_chroma_distribution_and_do_not_remove_later_permanent_income() {
    let mut g = game();
    g.get_player_mut(1).quanta[4] = 74;
    iconic_s25::grant_temporary(&mut g, 1, 10);
    assert_eq!(g.s25.temporary[0].amount, 1);
    assert!(g.spend(1, 5, 1));
    g.spend(1, 5, -1);
    iconic_s25::begin_handoff(&mut g);
    assert_eq!(g.get_player(1).quanta[4], 75);
    g.get_player_mut(1).mark = 0;
    g.get_player_mut(1).quanta = [0; 12];
    iconic_s25::grant_temporary(&mut g, 1, 9);
    assert_eq!(g.s25.temporary.iter().map(|q| q.amount).sum::<i16>(), 9);
    assert!(g.spend(1, 0, 4));
    assert_eq!(g.s25.temporary.iter().map(|q| q.amount).sum::<i16>(), 5);
    iconic_s25::begin_handoff(&mut g);
    assert_eq!(g.get_player(1).quanta, [0; 12]);
}
#[test]
fn eclipse_buffs_both_sides_by_source_faction_or_life_and_not_every_caster_ally() {
    let mut g = game();
    let allied = place(&mut g, 1, 0, 1502);
    let enemy = place(&mut g, 2, 0, 1502);
    let living = place(&mut g, 1, 1, 1502);
    let shadow = place(&mut g, 2, 1, 1502);
    iconic_s25::set_life(&mut g, allied, Life::Undead);
    iconic_s25::set_life(&mut g, enemy, Life::Undead);
    let shadow_code = iconic_s25::DEFINITIONS
        .iter()
        .find(|d| d.source_id == "sl_special_assassinate")
        .unwrap()
        .code;
    g.set(shadow, Stat::card, shadow_code);
    cast(&mut g, "sl_special_eclipse", 0);
    for id in [allied, enemy, shadow] {
        assert_eq!(g.get(id, Stat::atk), 5);
        assert_eq!(iconic_s25::buff_value(&g, id, BuffKind::Armor), 2);
    }
    assert_eq!(g.get(living, Stat::atk), 3);
    iconic_s25::begin_handoff(&mut g);
    iconic_s25::owner_start(&mut g, 2);
    assert_eq!(g.get(enemy, Stat::atk), 5);
    iconic_s25::begin_handoff(&mut g);
    iconic_s25::owner_start(&mut g, 1);
    for id in [allied, enemy, shadow] {
        assert_eq!(g.get(id, Stat::atk), 3);
    }
}

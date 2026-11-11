#![cfg(feature = "iconic-s25-development")]
use etg::{
    card::CardSet,
    game::{Game, GameMove, Stat},
    iconic_s25::{self, BuffKind},
};
fn game() -> Game {
    let mut g = Game::new(17, CardSet::Original, 2, 0);
    g.use_iconic_s25_development();
    for side in 1..=2 {
        g.set_leader(side, side);
        g.init_player(side, 100, 100, 5, 1, 1, 1, vec![1500; 80]);
    }
    g
}
fn place(g: &mut Game, side: i16, slot: usize) -> i16 {
    let id = g.new_thing(1502, side);
    g.set_kind(id, etg::game::Kind::Creature);
    g.get_player_mut(side).creatures[slot] = id;
    g.set(id, Stat::hp, 20);
    g.set(id, Stat::maxhp, 20);
    id
}
fn cast(g: &mut Game, id: &str, target: i16) {
    let d = iconic_s25::DEFINITIONS
        .iter()
        .find(|d| d.source_id == id)
        .unwrap();
    let c = g.new_thing(d.code, 1);
    assert!(g.addCard(1, c) >= 0);
    g.get_player_mut(1).quanta = [75; 12];
    let raw: [i16; 3] = GameMove::Cast(c, target).into();
    g.next(raw[0], raw[1], raw[2], true);
}
fn end(g: &mut Game) {
    let discard = if g.full_hand(g.turn) {
        g.get_player(g.turn).hand_iter().next().unwrap()
    } else {
        0
    };
    let raw: [i16; 3] = GameMove::End(discard).into();
    g.next(raw[0], raw[1], raw[2], true);
}
#[test]
fn row_spells_follow_drawn_geometry_not_native_attack_order_and_only_stun_the_primary() {
    let mut g = game();
    let ids: [i16; 8] = core::array::from_fn(|slot| place(&mut g, 2, slot));
    cast(&mut g, "bc_special_ring_toss", ids[0]);
    for slot in 0..8 {
        assert_eq!(g.get(ids[slot], Stat::hp), if slot < 3 { 17 } else { 20 });
        assert_eq!(
            g.get(ids[slot], Stat::delayed),
            if slot == 0 { 1 } else { 0 }
        );
    }
    let mut g = game();
    let ids: [i16; 8] = core::array::from_fn(|slot| place(&mut g, 2, slot));
    cast(&mut g, "il_special_siege_volley", ids[0]);
    for (slot, damage) in [6, 4, 4, 2, 2, 0, 0, 0].into_iter().enumerate() {
        assert_eq!(g.get(ids[slot], Stat::hp), 20 - damage);
    }
}
#[test]
fn neighbors_still_resolve_after_a_lethal_primary_without_hitting_its_replacement() {
    let mut g = game();
    let target = g.new_thing(1612, 2);
    g.addCrea(2, target);
    let neighbor = place(&mut g, 2, 1);
    cast(&mut g, "bc_special_ring_toss", target);
    assert!(g.getIndex(target) < 0);
    let replacement = g.get_player(2).creatures[0];
    assert_eq!(g.get(replacement, Stat::delayed), 0);
    assert_eq!(g.get(neighbor, Stat::hp), 17);
}
#[test]
fn resistance_armor_and_direct_damage_keep_distinct_rules_and_expire_on_the_full_round_boundary() {
    let mut g = game();
    let id = place(&mut g, 1, 0);
    cast(&mut g, "gg_special_liquid_courage", 0);
    cast(&mut g, "il_special_shield_wall", 0);
    assert_eq!(g.dmg(id, 7), 2);
    assert_eq!(g.s25_direct_damage(id, 7), 7);
    assert_eq!(g.get(id, Stat::hp), 11);
    for _ in 0..3 {
        end(&mut g);
    }
    assert_eq!(iconic_s25::buff_value(&g, id, BuffKind::Resist), 50);
    end(&mut g);
    assert_eq!(iconic_s25::buff_value(&g, id, BuffKind::Resist), 0);
    assert_eq!(iconic_s25::buff_value(&g, id, BuffKind::Armor), 0);
}
#[test]
fn temporary_health_expiry_keeps_real_healing_and_speed_buffs_add_native_attacks() {
    let mut g = game();
    let id = place(&mut g, 1, 0);
    g.set(id, Stat::hp, 10);
    cast(&mut g, "gg_special_iron_chef", 0);
    assert_eq!(g.get(id, Stat::hp), 12);
    assert_eq!(g.get(id, Stat::maxhp), 22);
    for _ in 0..6 {
        end(&mut g);
    }
    assert_eq!(g.get(id, Stat::maxhp), 20);
    assert_eq!(g.get(id, Stat::hp), 12);
    let mut g = game();
    place(&mut g, 1, 0);
    cast(&mut g, "bc_special_encore", 0);
    end(&mut g);
    assert_eq!(g.get(2, Stat::hp), 94);
    end(&mut g);
    end(&mut g);
    assert_eq!(g.get(2, Stat::hp), 91);
}
#[test]
fn feast_has_one_immediate_and_two_owner_upkeep_pulses_and_does_not_cleanse() {
    let mut g = game();
    let a = place(&mut g, 1, 0);
    let b = place(&mut g, 2, 0);
    g.set(a, Stat::hp, 10);
    g.set(b, Stat::hp, 10);
    iconic_s25::add_pips(&mut g, a, iconic_s25::Element::Hex, 2, 100);
    cast(&mut g, "gg_special_feast_of_champions", 0);
    assert_eq!(g.get(a, Stat::hp), 13);
    assert_eq!(g.get(b, Stat::hp), 13);
    assert_eq!(iconic_s25::stacks(&g, a, iconic_s25::Element::Hex), 2);
    end(&mut g);
    assert_eq!(g.get(b, Stat::hp), 16);
    end(&mut g);
    assert_eq!(g.get(a, Stat::hp), 16);
    end(&mut g);
    end(&mut g);
    assert_eq!(g.get(a, Stat::hp), 19);
    assert!(g.s25.pulses.is_empty());
}
#[test]
fn timer_and_ailment_clones_keep_private_state_and_identical_next_rng() {
    let mut a = game();
    let id = place(&mut a, 1, 0);
    cast(&mut a, "il_special_fortify", 0);
    iconic_s25::add_pips(&mut a, id, iconic_s25::Element::Fire, 3, 100);
    let mut b = a.clonegame();
    let before = a.hash();
    iconic_s25::cleanse(&mut b, id);
    assert_eq!(a.hash(), before);
    assert_ne!(a.hash(), b.hash());
    let mut b = a.clonegame();
    end(&mut a);
    end(&mut b);
    assert_eq!(a.hash(), b.hash());
    assert_eq!(a.next32(), b.next32());
}
#[test]
fn speed_counters_stun_as_an_action_tax_without_erasing_the_remaining_rounds() {
    let mut g = game();
    let id = place(&mut g, 1, 0);
    iconic_s25::apply_buff(&mut g, id, BuffKind::Speed, 1, 4);
    g.delay(id, 1);
    assert_eq!(iconic_s25::attack_steps(&g, id), 1);
    end(&mut g);
    assert_eq!(g.get(2, Stat::hp), 97);
    assert_eq!(g.get(id, Stat::delayed), 0);
    let mut g = game();
    let id = place(&mut g, 1, 0);
    iconic_s25::apply_buff(&mut g, id, BuffKind::Speed, 1, 4);
    g.delay(id, 3);
    for (hp, delay) in [(100, 2), (100, 1), (97, 0), (91, 0)] {
        end(&mut g);
        assert_eq!(g.get(2, Stat::hp), hp);
        assert_eq!(g.get(id, Stat::delayed), delay);
        end(&mut g);
    }
}
#[test]
fn frost_owner_roll_locks_one_turn_even_after_pip_decay_without_mutating_native_freeze() {
    let mut g = game();
    let id = place(&mut g, 1, 0);
    iconic_s25::apply_buff(&mut g, id, BuffKind::Speed, 2, 2);
    iconic_s25::apply_stacks(&mut g, id, iconic_s25::Element::Frost, 3);
    iconic_s25::owner_start(&mut g, 1);
    assert!(g.s25.frost_flags.contains(&id));
    assert_eq!(g.get(id, Stat::frozen), 0);
    assert_eq!(iconic_s25::attack_steps(&g, id), 1);
    end(&mut g);
    assert_eq!(g.get(2, Stat::hp), 100);
    assert!(!g.s25.frost_flags.contains(&id));
}
#[test]
fn repeated_feasts_stack_the_immediate_heal_but_keep_one_strongest_future_pulse() {
    let mut g = game();
    let id = place(&mut g, 1, 0);
    g.set(id, Stat::hp, 5);
    cast(&mut g, "gg_special_feast_of_champions", 0);
    cast(&mut g, "gg_special_feast_of_champions", 0);
    assert_eq!(g.get(id, Stat::hp), 11);
    assert_eq!(g.s25.pulses.iter().filter(|p| p.target == id).count(), 1);
    iconic_s25::owner_start(&mut g, 1);
    assert_eq!(g.get(id, Stat::hp), 14);
    iconic_s25::owner_start(&mut g, 1);
    assert_eq!(g.get(id, Stat::hp), 17);
    assert!(g.s25.pulses.iter().all(|p| p.target != id));
}

#![cfg(feature = "iconic-s25-development")]
use etg::{
    card::CardSet,
    game::{Game, Kind, Stat},
    iconic_s25::{
        self as s25, actions, creatures,
        equipment::{self as gear},
        grave, upkeep, Element, Life,
    },
};
fn game() -> Game {
    let mut g = Game::new(73, CardSet::Original, 2, 0);
    g.use_iconic_s25_development();
    for side in 1..=2 {
        g.set_leader(side, side);
        g.init_player(side, 100, 100, 5, 1, 1, 1, vec![1500; 90]);
        g.get_player_mut(side).quanta = [40; 12];
    }
    g
}
fn code(name: &str) -> i16 {
    s25::DEFINITIONS
        .iter()
        .find(|d| d.source_id == name)
        .unwrap()
        .code
}
fn field(g: &mut Game, name: &str, side: i16, slot: usize) -> i16 {
    let id = g.new_thing(code(name), side);
    g.set_kind(id, Kind::Creature);
    g.get_player_mut(side).creatures[slot] = id;
    id
}
fn bare(g: &mut Game, side: i16, slot: usize) -> i16 {
    let id = g.new_thing(1502, side);
    g.set_kind(id, Kind::Creature);
    g.set(id, Stat::hp, 30);
    g.set(id, Stat::maxhp, 30);
    g.get_player_mut(side).creatures[slot] = id;
    id
}
fn hand(g: &mut Game, name: &str, side: i16) -> i16 {
    let id = g.new_thing(code(name), side);
    assert!(g.addCard(side, id) >= 0);
    id
}
fn play(g: &mut Game, name: &str, target: i16) -> i16 {
    let id = hand(g, name, g.turn);
    assert!(g.canactive(id));
    if g.requires_target(id) {
        assert!(g.can_target(id, target));
    }
    g.next(1, id, target, true);
    id
}

#[test]
fn regeneration_prefers_own_program_then_first_permanent_gear_and_never_burns_undead_or_heals_mechs(
) {
    for life in [Life::Living, Life::Undead, Life::Mech] {
        let mut g = game();
        let id = field(&mut g, "gg_barkeep", 1, 0);
        play(&mut g, "tf_enchanted_earth_corset", id);
        play(&mut g, "mg_mishas_amulet", id);
        s25::set_life(&mut g, id, life);
        g.set(id, Stat::hp, 2);
        g.set(id, Stat::maxhp, 20);
        upkeep::owner_start(&mut g, 2);
        assert_eq!(g.truehp(id), 2);
        upkeep::owner_start(&mut g, 1);
        assert_eq!(g.truehp(id), if life == Life::Living { 4 } else { 2 });
        assert_eq!(
            s25::overheal_value(&g, id),
            0,
            "own two-point regeneration suppresses corset overflow"
        );
    }
    let mut g = game();
    let id = bare(&mut g, 1, 0);
    play(&mut g, "tf_enchanted_earth_corset", id);
    play(&mut g, "mg_mishas_amulet", id);
    g.set(id, Stat::hp, 20);
    g.set(id, Stat::maxhp, 30);
    upkeep::owner_start(&mut g, 1);
    assert_eq!(
        g.truehp(id),
        21,
        "armor precedes amulet; regeneration is not summed"
    );
    g.set(id, Stat::hp, 30);
    upkeep::owner_start(&mut g, 1);
    assert_eq!((g.truehp(id), s25::overheal_value(&g, id)), (31, 1));
}
#[test]
fn fire_suppressed_regeneration_does_not_reissue_the_missing_heal_as_overheal() {
    let mut g = game();
    let id = bare(&mut g, 1, 0);
    play(&mut g, "tf_enchanted_earth_corset", id);
    g.set(id, Stat::hp, 20);
    g.set(id, Stat::maxhp, 30);
    std::rc::Rc::make_mut(&mut g.s25).suppression.push((id, 3));
    upkeep::owner_start(&mut g, 1);
    assert_eq!((g.truehp(id), s25::overheal_value(&g, id)), (20, 0));
}
#[test]
fn adjacent_regeneration_is_stance_gated_same_row_and_obeys_life_with_immediate_death_cleanup() {
    let mut g = game();
    let bard = field(&mut g, "bc_common_bard", 1, 0);
    let left = bare(&mut g, 1, 1);
    let right = bare(&mut g, 1, 2);
    let far = bare(&mut g, 1, 3);
    let rear = bare(&mut g, 1, 8);
    let enemy = bare(&mut g, 2, 0);
    for id in [bard, left, right, far, rear, enemy] {
        g.set(id, Stat::hp, 10);
        g.set(id, Stat::maxhp, 30);
    }
    s25::set_life(&mut g, right, Life::Mech);
    upkeep::owner_start(&mut g, 1);
    assert_eq!(
        [
            g.truehp(bard),
            g.truehp(left),
            g.truehp(right),
            g.truehp(far),
            g.truehp(rear),
            g.truehp(enemy)
        ],
        [11, 11, 10, 10, 10, 10]
    );
    actions::set_stance(&mut g, bard, false);
    upkeep::owner_start(&mut g, 1);
    assert_eq!(g.truehp(left), 11);
    actions::set_stance(&mut g, bard, true);
    s25::set_life(&mut g, left, Life::Undead);
    g.set(left, Stat::hp, 1);
    upkeep::owner_start(&mut g, 1);
    assert!(grave::contains(&g, left));
    assert!(!creatures::live(&g, left));
}
#[test]
fn mending_stacks_live_carriers_heals_self_and_team_and_keeps_enemy_and_mech_unchanged() {
    let mut g = game();
    let a = field(&mut g, "bc_minstrel_libby", 1, 7);
    let b = field(&mut g, "bc_minstrel_libby", 1, 9);
    let ally = bare(&mut g, 1, 0);
    let mech = bare(&mut g, 1, 1);
    let undead = bare(&mut g, 1, 2);
    let enemy = bare(&mut g, 2, 0);
    for id in [a, b, ally, mech, undead, enemy] {
        g.set(id, Stat::hp, 10);
        g.set(id, Stat::maxhp, 30);
    }
    s25::set_life(&mut g, mech, Life::Mech);
    s25::set_life(&mut g, undead, Life::Undead);
    upkeep::owner_start(&mut g, 1);
    assert_eq!(
        [
            g.truehp(a),
            g.truehp(b),
            g.truehp(ally),
            g.truehp(mech),
            g.truehp(undead),
            g.truehp(enemy)
        ],
        [12, 12, 12, 10, 7, 10]
    );
    actions::set_stance(&mut g, b, false);
    upkeep::owner_start(&mut g, 1);
    assert_eq!(g.truehp(ally), 13);
    g.die(a);
    upkeep::owner_start(&mut g, 1);
    assert_eq!(g.truehp(ally), 13);
}
#[test]
fn auto_brace_waits_until_all_outgoing_actions_and_does_not_spend_another_action() {
    let mut g = game();
    let dancer = field(&mut g, "bc_firedancer_angie", 1, 7);
    actions::set_stance(&mut g, dancer, false);
    let target = bare(&mut g, 2, 0);
    g.set(target, Stat::hp, 100);
    g.set(target, Stat::maxhp, 100);
    let damage = g.trueatk(dancer);
    let actions = s25::attack_steps(&g, dancer);
    assert_eq!(actions, 2);
    g.next(0, 0, 0, true);
    assert_eq!(
        g.truehp(target),
        100 - damage * actions - 2,
        "both ATK swings precede the incoming owner Fire tick (two pips in this seed)"
    );
    assert!(actions::defending(&g, dancer));
    assert_eq!(actions::spent(&g, dancer), 2);
    assert_eq!(g.turn, 2);
    assert_eq!(s25::dodge_chance(&g, dancer), 30);
}
#[test]
fn creature_ward_precedes_equipment_and_uses_keyword_damage_even_when_defender_dies() {
    let mut g = game();
    let target = field(&mut g, "gg_barkeep", 1, 0);
    play(&mut g, "bc_flaming_corset", target);
    let attacker = bare(&mut g, 2, 0);
    g.set(attacker, Stat::atk, 50);
    g.turn = 2;
    g.next(8, attacker, target, true);
    assert!(!creatures::live(&g, target));
    assert!(grave::contains(&g, target));
    assert_eq!(
        g.truehp(attacker),
        30,
        "zero keyword damage does not use attack modifier"
    );
    assert_eq!(s25::stacks(&g, attacker, Element::Frost), 1);
    assert_eq!(s25::stacks(&g, attacker, Element::Fire), 0);
    let mut g = game();
    let target = field(&mut g, "mg_flame_elemental", 2, 0);
    let attacker = bare(&mut g, 1, 0);
    g.next(8, attacker, target, true);
    assert_eq!(g.truehp(attacker), 29);
    assert_eq!(s25::stacks(&g, attacker, Element::Fire), 1);
    actions::set_stance(&mut g, target, false);
    assert!(gear::wards(&g, target).is_empty());
}
#[test]
fn zero_damage_firebreather_ward_is_guaranteed_but_ranged_attacks_do_not_trigger_it() {
    let mut g = game();
    let target = field(&mut g, "bc_firebreather", 2, 0);
    let attacker = bare(&mut g, 1, 0);
    let ward = gear::wards(&g, target);
    assert_eq!((ward[0].damage, ward[0].stacks), (0, 1));
    g.next(8, attacker, target, true);
    assert_eq!(g.truehp(attacker), 30);
    assert_eq!(s25::stacks(&g, attacker, Element::Fire), 1);
    let ranger = field(&mut g, "il_huntress", 1, 1);
    actions::set_stance(&mut g, ranger, false);
    g.next(8, ranger, target, true);
    assert_eq!(s25::stacks(&g, ranger, Element::Fire), 0);
}
#[test]
fn new_upkeep_and_retaliation_keep_copy_on_write_and_observation_rng_parity() {
    let mut g = game();
    let bard = field(&mut g, "bc_common_bard", 1, 0);
    let dancer = field(&mut g, "bc_firedancer_angie", 1, 7);
    actions::set_stance(&mut g, dancer, false);
    let target = field(&mut g, "mg_flame_elemental", 2, 0);
    g.set(bard, Stat::hp, 1);
    g.set(target, Stat::hp, 30);
    g.set(target, Stat::maxhp, 30);
    let unchanged = g.clonegame();
    let before = unchanged.hash();
    let mut silent = g.clonegame();
    g.next(8, dancer, target, true);
    silent.next(8, dancer, target, false);
    g.next(0, 0, 0, true);
    silent.next(0, 0, 0, false);
    assert_eq!(g.hash(), silent.hash());
    assert_eq!(g.next32(), silent.next32());
    assert_eq!(unchanged.hash(), before);
}

#[test]
fn beast_bane_uses_actual_source_subclass_and_rounds_up_without_affecting_non_beasts() {
    let mut g = game();
    let arty = field(&mut g, "tf_beast_herder_arty", 1, 7);
    let beast = field(&mut g, "il_appa_goldfang", 2, 7);
    let person = field(&mut g, "il_legion_recruit", 2, 0);
    assert_eq!(creatures::offense(&g, arty, beast, 3), 5);
    assert_eq!(creatures::offense(&g, arty, person, 3), 3);
    actions::set_stance(&mut g, arty, false);
    assert_eq!(
        creatures::offense(&g, arty, beast, 3),
        5,
        "passive bane remains active in ATK"
    );
}

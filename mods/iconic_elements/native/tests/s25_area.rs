#![cfg(feature = "iconic-s25-development")]
use etg::{
    card::CardSet,
    game::{Game, Kind, Stat},
    iconic_s25::{
        self as s25, actions, area,
        equipment::{AttackType, DamageElement},
        grave, BuffKind, Element, Life,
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
fn magic_circle_counts_other_friendly_mage_icons_by_subclass_not_novices_alchemists_or_enemies() {
    let mut g = game();
    let mik = field(&mut g, "mg_fire_mage_mik", 1, 7);
    let ram = field(&mut g, "mg_ice_mage_ram", 1, 8);
    let mara = field(&mut g, "mg_arch_mage_mara", 1, 9);
    field(&mut g, "mg_alchemist_alicia", 1, 10);
    field(&mut g, "mg_novice_flame_mage", 1, 0);
    field(&mut g, "mg_heal_mage_misha", 2, 7);
    assert_eq!(g.trueatk(mik), 3);
    actions::set_stance(&mut g, mik, false);
    assert_eq!(g.trueatk(mik), 8);
    actions::set_stance(&mut g, mara, false);
    assert_eq!(g.trueatk(mik), 8, "mage identity does not depend on stance");
    g.die(ram);
    assert_eq!(g.trueatk(mik), 7);
}
#[test]
fn energy_siphon_counts_natural_active_spell_abilities_on_both_sides_including_self_and_excludes_spell_weapons(
) {
    let mut g = game();
    let mara = field(&mut g, "mg_arch_mage_mara", 1, 7);
    assert_eq!(g.trueatk(mara), 2);
    let rio = field(&mut g, "il_blademaster_rio", 1, 8);
    play(&mut g, "mg_storm_staff", rio);
    assert_eq!(
        g.trueatk(mara),
        2,
        "a weapon is not an active SPELL ability"
    );
    let enemy = field(&mut g, "bc_common_bard", 2, 0);
    assert_eq!(g.trueatk(mara), 3);
    let novice = field(&mut g, "mg_novice_flame_mage", 1, 0);
    assert_eq!(g.trueatk(mara), 4);
    g.die(enemy);
    assert_eq!(g.trueatk(mara), 3);
    g.die(novice);
    actions::set_stance(&mut g, mara, false);
    assert_eq!(g.trueatk(mara), 7);
}
#[test]
fn damage_splash_uses_primary_prearmor_damage_then_each_captured_recipient_defenses_in_native_geometry(
) {
    let mut g = game();
    let dj = field(&mut g, "bc_dj_ghot", 1, 7);
    actions::set_stance(&mut g, dj, false);
    let center = bare(&mut g, 2, 0);
    let left = bare(&mut g, 2, 1);
    let right = bare(&mut g, 2, 2);
    let above = bare(&mut g, 2, 7);
    let below = bare(&mut g, 2, 15);
    let far = bare(&mut g, 2, 3);
    s25::apply_buff(&mut g, center, BuffKind::Resist, 50, 2);
    g.next(8, dj, center, true);
    assert_eq!(
        [center, left, right, above, below, far].map(|uid| g.truehp(uid)),
        [27, 29, 29, 29, 29, 30],
        "ceil(6/2) primary, floor(3/2) splash"
    );
    assert_eq!(actions::spent(&g, dj), 1);
}
#[test]
fn damage_splash_respects_hard_hiding_and_enemy_spawn_protection_but_body_double_only_blocks_direct_selection(
) {
    let mut g = game();
    let dj = field(&mut g, "bc_dj_ghot", 1, 7);
    actions::set_stance(&mut g, dj, false);
    let center = bare(&mut g, 2, 0);
    let empress = field(&mut g, "il_empress_rachel", 2, 7);
    actions::set_stance(&mut g, empress, false);
    g.set(empress, Stat::hp, 20);
    g.set(empress, Stat::maxhp, 20);
    let hidden = field(&mut g, "sl_shadow_assassin", 2, 1);
    let sleeping = bare(&mut g, 2, 2);
    std::rc::Rc::make_mut(&mut g.s25).awakening.push(sleeping);
    assert!(!actions::can_attack(&g, dj, empress));
    let before = g.truehp(empress);
    g.next(8, dj, center, true);
    assert_eq!(
        g.truehp(empress),
        before - 2,
        "three collateral damage minus one per-hit armor"
    );
    assert_eq!(g.truehp(hidden), 4);
    assert_eq!(g.truehp(sleeping), 30);
}
#[test]
fn healing_splash_is_same_row_capped_and_has_no_dodge_or_150_percent_undead_multiplier() {
    let mut g = game();
    let misha = field(&mut g, "mg_heal_mage_misha", 1, 7);
    actions::set_stance(&mut g, misha, false);
    let center = bare(&mut g, 1, 0);
    let left = bare(&mut g, 1, 1);
    let right = bare(&mut g, 1, 2);
    let cross = bare(&mut g, 1, 15);
    for id in [center, left, right, cross] {
        g.set(id, Stat::hp, 10);
    }
    s25::set_life(&mut g, right, Life::Undead);
    s25::apply_buff(&mut g, left, BuffKind::Dodge, 80, 2);
    g.next(8, misha, center, true);
    assert_eq!(
        [center, left, right, cross].map(|id| g.truehp(id)),
        [15, 12, 8, 10],
        "Heal5 primary, floor(5/2)=2 neighbours; cross-row excluded"
    );
}
#[test]
fn heal_vs_undead_primary_selects_damage_splash_while_a_living_primary_selects_healing_splash() {
    let mut g = game();
    let misha = field(&mut g, "mg_heal_mage_misha", 1, 7);
    actions::set_stance(&mut g, misha, false);
    let undead = bare(&mut g, 2, 0);
    let living = bare(&mut g, 2, 1);
    s25::set_life(&mut g, undead, Life::Undead);
    g.next(8, misha, undead, true);
    assert_eq!(g.truehp(undead), 22, "ceil(5*1.5)=8");
    assert_eq!(
        g.truehp(living),
        26,
        "damage-branch splash floor(8/2)=4, with no second 150% multiplier"
    );
}
#[test]
fn elemental_splash_has_independent_percentage_pips_and_skips_fire_immunity_without_retaliation() {
    let mut g = game();
    let mik = field(&mut g, "mg_fire_mage_mik", 1, 7);
    actions::set_stance(&mut g, mik, false);
    let center = bare(&mut g, 2, 0);
    let left = bare(&mut g, 2, 1);
    let right = bare(&mut g, 2, 2);
    let protected = bare(&mut g, 2, 7);
    g.turn = 2;
    play(&mut g, "gg_emberheart_amulet", protected);
    g.turn = 1;
    let hp = g.truehp(protected);
    let actor_hp = g.truehp(mik);
    g.next(8, mik, center, true);
    assert_eq!(g.truehp(left), 27);
    assert_eq!(g.truehp(right), 27);
    assert_eq!(g.truehp(protected), hp);
    assert_eq!(s25::stacks(&g, protected, Element::Fire), 0);
    assert_eq!(g.truehp(mik), actor_hp);
    assert!(
        s25::stacks(&g, left, Element::Fire) <= 1 && s25::stacks(&g, right, Element::Fire) <= 1
    );
}
#[test]
fn captured_splash_rejects_a_revived_incarnation_and_lethal_secondary_bodies_are_graved_once() {
    let mut g = game();
    let actor = field(&mut g, "bc_dj_ghot", 1, 7);
    let center = bare(&mut g, 2, 0);
    let victim = field(&mut g, "il_legion_recruit", 2, 1);
    let captured = area::capture(&g, actor, center, false);
    g.die(victim);
    assert!(grave::raise(&mut g, 2, victim, Life::Living));
    let hp = g.truehp(victim);
    area::damage(
        &mut g,
        &captured,
        20,
        DamageElement::Magic,
        AttackType::Spell,
        50,
    );
    assert_eq!(g.truehp(victim), hp);
    let other = bare(&mut g, 2, 2);
    g.set(other, Stat::hp, 1);
    let captured = area::capture(&g, actor, center, false);
    area::damage(
        &mut g,
        &captured,
        20,
        DamageElement::Magic,
        AttackType::Spell,
        50,
    );
    assert_eq!(g.s25.graves.iter().filter(|uid| **uid == other).count(), 1);
}
#[test]
fn sweep_uses_the_same_collateral_gate_and_guaranteed_elemental_pips_without_double_dodge_rolls() {
    let mut g = game();
    let actor = field(&mut g, "il_mercenary_charlie", 1, 7);
    play(&mut g, "mg_flame_staff", actor);
    actions::set_stance(&mut g, actor, false);
    let center = bare(&mut g, 2, 0);
    let right = bare(&mut g, 2, 2);
    g.next(8, actor, center, true);
    assert_eq!(s25::stacks(&g, right, Element::Fire), 1);
}
#[test]
fn area_actions_preserve_observation_rng_and_copy_on_write() {
    let mut g = game();
    let mik = field(&mut g, "mg_fire_mage_mik", 1, 7);
    actions::set_stance(&mut g, mik, false);
    bare(&mut g, 2, 0);
    bare(&mut g, 2, 1);
    bare(&mut g, 2, 2);
    let target = g.get_player(2).creatures[0];
    let original = g.clonegame();
    let hash = original.hash();
    let mut silent = g.clonegame();
    g.next(8, mik, target, true);
    silent.next(8, mik, target, false);
    assert_eq!(g.hash(), silent.hash());
    assert_eq!(g.next32(), silent.next32());
    assert_eq!(original.hash(), hash);
}

#[test]
fn ordinary_banded_specials_share_collateral_selection_without_losing_spell_prevention() {
    let mut g = game();
    let center = bare(&mut g, 2, 0);
    let empress = field(&mut g, "il_empress_rachel", 2, 1);
    actions::set_stance(&mut g, empress, false);
    g.set(empress, Stat::hp, 20);
    g.set(empress, Stat::maxhp, 20);
    play(&mut g, "il_special_siege_volley", center);
    assert_eq!(g.truehp(center), 24);
    assert_eq!(
        g.truehp(empress),
        17,
        "near4 minus armor1; Body Double cannot hide from collateral"
    );
    let mut g = game();
    let center = bare(&mut g, 2, 0);
    let neighbour = bare(&mut g, 2, 1);
    g.addskills(
        neighbour,
        etg::skill::Event::Spelldmg,
        &[etg::skill::Skill::protectoncedmg],
    );
    play(&mut g, "il_special_siege_volley", center);
    assert_eq!(
        g.truehp(neighbour),
        30,
        "ordinary collateral retains native spell prevention"
    );
}

#[test]
fn a_mech_primary_ends_healing_before_even_living_neighbours_can_receive_splash() {
    let mut g = game();
    let misha = field(&mut g, "mg_heal_mage_misha", 1, 7);
    actions::set_stance(&mut g, misha, false);
    let center = bare(&mut g, 1, 0);
    let left = bare(&mut g, 1, 1);
    s25::set_life(&mut g, center, Life::Mech);
    g.set(center, Stat::hp, 10);
    g.set(left, Stat::hp, 10);
    g.next(8, misha, center, true);
    assert_eq!([g.truehp(center), g.truehp(left)], [10, 10]);
}

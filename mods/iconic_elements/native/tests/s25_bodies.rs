#![cfg(feature = "iconic-s25-development")]
use etg::{
    card::CardSet,
    game::{Game, Kind, Stat},
    iconic_s25::{
        self as s25, actions, creatures,
        equipment::{self as gear, AttackType, DamageElement},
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
fn hp_half_replaces_only_printed_attack_in_attack_stance_preserving_runtime_modifiers_and_floor() {
    for name in [
        "gg_baker_elle",
        "gg_baker_julie",
        "gg_cheese_artisan_natalie",
    ] {
        let mut g = game();
        let id = field(&mut g, name, 1, 7);
        let profile = creatures::profile(&g, id).unwrap();
        let printed = profile.attack;
        g.set(id, Stat::hp, 7);
        g.set(id, Stat::maxhp, 20);
        g.incrAtk(id, 2);
        let modifier = profile.attack_ability.unwrap().damage_modifier;
        assert_eq!(g.trueatk(id), printed + 2);
        actions::set_stance(&mut g, id, false);
        assert_eq!(g.trueatk(id), 3 + 2 + modifier);
        g.set(id, Stat::hp, 2);
        assert_eq!(g.trueatk(id), 1 + 2 + modifier);
        s25::apply_stacks(&mut g, id, Element::Hex, 1);
        assert_eq!(g.trueatk(id), 2 + modifier);
        actions::set_stance(&mut g, id, true);
        assert_eq!(g.trueatk(id), (printed + 1).max(0));
    }
}
#[test]
fn healing_mastery_doubles_cast_healing_before_undead_reversal_and_not_displayed_attack() {
    for (life, expected) in [(Life::Living, 12), (Life::Undead, 27), (Life::Mech, 10)] {
        let mut g = game();
        let chef = field(&mut g, "gg_line_cook", 1, 0);
        let target = bare(&mut g, 2, 0);
        let amount = g.trueatk(chef);
        assert_eq!(amount, 1);
        s25::set_life(&mut g, target, life);
        g.set(target, Stat::hp, if life == Life::Undead { 30 } else { 10 });
        g.next(8, chef, target, true);
        assert_eq!(g.truehp(target), expected, "life={life:?}");
        assert_eq!(
            g.trueatk(chef),
            amount,
            "mastery changes Heal amount, not base attack"
        );
    }
}
#[test]
fn mastery_preserves_source_plain_potion_and_regeneration_amounts() {
    let mut g = game();
    let chef = field(&mut g, "gg_line_cook", 1, 0);
    g.set(chef, Stat::maxhp, 30);
    g.set(chef, Stat::hp, 10);
    play(&mut g, "gg_hearty_mead", chef);
    assert_eq!(g.truehp(chef), 11);
    gear::owner_start(&mut g, 1);
    assert_eq!(g.truehp(chef), 12);
    play(&mut g, "mg_mishas_amulet", chef);
    upkeep::owner_start(&mut g, 1);
    assert_eq!(g.truehp(chef), 14, "regeneration is not doubled");
}
#[test]
fn antidote_poison_immunity_is_unconditional_but_other_element_pips_use_the_authored_narrow_scope()
{
    for name in ["mg_alchemist_alicia", "mg_alchemist_cadence"] {
        let mut g = game();
        let id = field(&mut g, name, 1, 7);
        let hp = g.truehp(id);
        assert!(creatures::poison_immune(&g, id));
        assert!(creatures::antidote_covers(&g, id, DamageElement::Poison));
        assert!(!creatures::antidote_covers(&g, id, DamageElement::Fire));
        assert_eq!(
            gear::damage(
                &mut g,
                id,
                10,
                DamageElement::Poison,
                AttackType::Spell,
                true
            ),
            0
        );
        assert_eq!(g.truehp(id), hp);
        for e in [
            Element::Poison,
            Element::Fire,
            Element::Frost,
            Element::Storm,
            Element::Hex,
        ] {
            s25::apply_stacks(&mut g, id, e, 2);
        }
        assert_eq!(s25::stacks(&g, id, Element::Poison), 0);
        assert_eq!(s25::stacks(&g, id, Element::Fire), 2);
        assert_eq!(s25::stacks(&g, id, Element::Frost), 2);
        actions::set_stance(&mut g, id, false);
        assert!(
            creatures::poison_immune(&g, id),
            "passive remains live in ATK"
        );
    }
}
#[test]
fn antidote_poison_hit_ends_before_stun_and_other_riders_while_rotborn_has_its_distinct_restore() {
    let mut g = game();
    let attacker = field(&mut g, "gg_forager_jerren", 1, 7);
    actions::set_stance(&mut g, attacker, false);
    let immune = field(&mut g, "mg_alchemist_cadence", 2, 7);
    let hp = g.truehp(immune);
    let before = g.get(immune, Stat::delayed);
    g.next(8, attacker, immune, true);
    assert_eq!(g.truehp(immune), hp);
    assert_eq!(g.get(immune, Stat::delayed), before);
    assert_eq!(s25::stacks(&g, immune, Element::Poison), 0);
    let mut g = game();
    let possum = field(&mut g, "tf_rotborn_possum", 1, 0);
    g.set(possum, Stat::hp, 1);
    let max = g.get(possum, Stat::maxhp);
    gear::damage(
        &mut g,
        possum,
        2,
        DamageElement::Poison,
        AttackType::Spell,
        true,
    );
    assert_eq!(g.truehp(possum), 3.min(max));
    s25::apply_stacks(&mut g, possum, Element::Poison, 1);
    assert_eq!(s25::stacks(&g, possum, Element::Poison), 1);
}
#[test]
fn direct_bypasses_front_bodies_only_in_its_active_stance_and_never_bypasses_identity_screening() {
    for name in ["sl_assassin_elite_jenna", "sl_assassin_elite_zia"] {
        let mut g = game();
        let id = field(&mut g, name, 1, 7);
        let front = bare(&mut g, 2, 0);
        let rear = bare(&mut g, 2, 7);
        assert!(!actions::can_attack(&g, id, rear));
        actions::set_stance(&mut g, id, false);
        assert!(actions::can_attack(&g, id, rear));
        assert!(actions::can_attack(&g, id, front));
        assert!(!actions::can_attack(&g, id, 2));
        g.next(8, id, rear, true);
        assert_eq!(
            s25::stacks(&g, rear, Element::Poison),
            1,
            "passive poison blades are guaranteed"
        );
    }
}
#[test]
fn burrow_blocks_all_targeting_can_surface_while_sleeping_and_exhausted_haste_can_only_dive() {
    let mut g = game();
    let id = play(&mut g, "sl_shadow_assassin", 0);
    let ally = bare(&mut g, 1, 1);
    let foe = bare(&mut g, 2, 0);
    assert!(g.s25.awakening.contains(&id));
    assert!(!s25::targetable(&g, ally, id));
    assert!(!s25::targetable(&g, foe, id));
    assert!(actions::can_change(&g, id, false));
    g.next(7, id, 0, true);
    assert!(!actions::defending(&g, id));
    assert!(!actions::ready(&g, id));
    s25::owner_start(&mut g, 1);
    assert!(actions::ready(&g, id));
    let mut g = game();
    let id = play(&mut g, "tf_scraphopper", 0);
    let foe = bare(&mut g, 2, 0);
    g.set(foe, Stat::hp, 100);
    g.set(foe, Stat::maxhp, 100);
    assert!(!g.s25.awakening.contains(&id));
    assert!(!actions::ready(&g, id));
    g.next(7, id, 0, true);
    assert!(actions::ready(&g, id));
    while actions::ready(&g, id) {
        g.next(8, id, foe, true);
    }
    let spent = actions::spent(&g, id);
    assert!(spent > 0);
    assert!(actions::can_change(&g, id, true));
    g.next(7, id, 1, true);
    assert!(actions::defending(&g, id));
    assert!(!actions::can_change(&g, id, false));
    assert_eq!(actions::spent(&g, id), spent);
}
#[test]
fn guaranteed_melee_stun_ward_survives_lethal_hit_and_ranged_hits_do_not_trigger_it() {
    let mut g = game();
    let matt = field(&mut g, "tf_ranger_matt", 2, 7);
    let attacker = bare(&mut g, 1, 0);
    g.set(attacker, Stat::atk, 50);
    g.next(8, attacker, matt, true);
    assert!(grave::contains(&g, matt));
    assert_eq!(g.get(attacker, Stat::delayed), 1);
    let mut g = game();
    let matt = field(&mut g, "tf_ranger_matt", 2, 7);
    let attacker = field(&mut g, "il_huntress", 1, 0);
    actions::set_stance(&mut g, attacker, false);
    g.next(8, attacker, matt, true);
    assert_eq!(g.get(attacker, Stat::delayed), 0);
}
#[test]
fn new_body_actions_preserve_observation_rng_copy_on_write_and_rejected_admission() {
    let mut g = game();
    let id = play(&mut g, "tf_scraphopper", 0);
    let foe = field(&mut g, "tf_ranger_matt", 2, 7);
    let original = g.clonegame();
    let before = original.hash();
    let mut silent = g.clonegame();
    g.next(7, id, 0, true);
    silent.next(7, id, 0, false);
    g.next(8, id, foe, true);
    silent.next(8, id, foe, false);
    assert_eq!(g.hash(), silent.hash());
    assert_eq!(g.next32(), silent.next32());
    assert_eq!(original.hash(), before);
}

#[test]
fn every_mastery_carrier_can_double_healing_through_an_equipped_heal_staff() {
    for name in [
        "gg_baker_elle",
        "gg_baker_julie",
        "gg_chef_julia",
        "gg_chef_liz",
        "gg_chef_morel",
        "gg_chef_ram",
        "gg_line_cook",
        "gg_sous_chef",
    ] {
        let mut g = game();
        let chef = field(&mut g, name, 1, 7);
        play(&mut g, "mg_heal_staff", chef);
        actions::set_stance(&mut g, chef, false);
        let ally = bare(&mut g, 1, 0);
        g.set(ally, Stat::hp, 1);
        g.set(ally, Stat::maxhp, 100);
        let amount = g.trueatk(chef) * 2;
        g.next(8, chef, ally, true);
        assert_eq!(g.truehp(ally), 1 + amount, "{name}");
    }
}

#![cfg(feature = "iconic-s25-development")]
use etg::{
    card::CardSet,
    game::{Flag, Game, GameMove, Stat},
    iconic_s25::{self, Life},
    skill::{Event, Skill},
};
fn game() -> Game {
    let mut g = Game::new(17, CardSet::Original, 2, 0);
    g.use_iconic_s25_development();
    for side in 1..=2 {
        g.set_leader(side, side);
        g.init_player(side, 100, 100, 5, 1, 1, 1, vec![1500; 30]);
    }
    g
}
fn place(g: &mut Game, side: i16) -> i16 {
    let id = g.new_thing(1502, side);
    g.addCrea(side, id);
    g.set(id, Stat::maxhp, 20);
    g.set(id, Stat::hp, 10);
    id
}
fn spell(g: &mut Game, id: &str) -> i16 {
    let d = iconic_s25::DEFINITIONS
        .iter()
        .find(|d| d.source_id == id)
        .unwrap();
    let c = g.new_thing(d.code, 1);
    g.addCard(1, c);
    g.get_player_mut(1).quanta = [75; 12];
    c
}
fn cast(g: &mut Game, id: &str, t: i16, observed: bool) {
    let c = spell(g, id);
    let raw: [i16; 3] = GameMove::Cast(c, t).into();
    g.next(raw[0], raw[1], raw[2], observed);
}
#[test]
fn broth_heals_living_cleanses_mechs_reverses_for_undead_and_never_cures_stun() {
    let mut g = game();
    let a = place(&mut g, 1);
    let b = place(&mut g, 1);
    let c = place(&mut g, 1);
    let enemy = place(&mut g, 2);
    iconic_s25::set_life(&mut g, b, Life::Undead);
    iconic_s25::set_life(&mut g, c, Life::Mech);
    for id in [a, b, c] {
        g.set(id, Stat::poison, 2);
        g.set(id, Stat::frozen, 2);
        g.set(id, Stat::delayed, 2);
        g.set(id, Stat::neuro, 1);
        g.set(id, Flag::neuro, true);
    }
    cast(&mut g, "gg_special_soothing_broth", 0, true);
    assert_eq!(g.get(a, Stat::hp), 13);
    assert_eq!(g.get(b, Stat::hp), 5);
    assert_eq!(g.get(c, Stat::hp), 10);
    assert_eq!(g.get(enemy, Stat::hp), 10);
    for id in [a, c] {
        assert_eq!(g.get(id, Stat::poison), 0);
        assert_eq!(g.get(id, Stat::frozen), 0);
        assert_eq!(g.get(id, Stat::neuro), 0);
        assert!(!g.get(id, Flag::neuro));
        assert_eq!(g.get(id, Stat::delayed), 2);
    }
    assert_eq!(
        g.get(b, Stat::poison),
        2,
        "source reversed heal skips cleansing"
    );
}
#[test]
fn mending_cleanses_and_overheals_all_three_life_types_without_reversal() {
    let mut g = game();
    for life in [Life::Living, Life::Undead, Life::Mech] {
        let id = place(&mut g, 1);
        iconic_s25::set_life(&mut g, id, life);
        g.set(id, Stat::poison, 3);
    }
    let ids = g.get_player(1).creatures;
    cast(&mut g, "tf_special_natures_mending", 0, true);
    for id in ids.into_iter().filter(|id| *id != 0) {
        assert_eq!(g.get(id, Stat::hp), 11);
        assert_eq!(g.get(id, Stat::maxhp), 20);
        assert_eq!(iconic_s25::overheal_value(&g, id), 1);
        assert_eq!(g.get(id, Stat::poison), 0);
    }
}
#[test]
fn royal_feast_uses_maximum_health_for_living_heal_and_undead_reversal() {
    let mut g = game();
    let a = place(&mut g, 1);
    let b = place(&mut g, 1);
    let c = place(&mut g, 1);
    iconic_s25::set_life(&mut g, b, Life::Undead);
    iconic_s25::set_life(&mut g, c, Life::Mech);
    cast(&mut g, "gg_special_royal_feast", 0, true);
    assert_eq!(g.get(a, Stat::hp), 20);
    assert!(g.getIndex(b) < 0);
    assert_eq!(g.get(c, Stat::hp), 10);
}
#[test]
fn recall_preserves_the_target_uid_resets_printed_state_and_rejects_a_full_destination_for_an_activation(
) {
    let mut g = game();
    let target = place(&mut g, 1);
    g.set(target, Stat::poison, 4);
    g.set(target, Stat::delayed, 3);
    g.set(target, Stat::atk, 22);
    iconic_s25::set_life(&mut g, target, Life::Undead);
    let source = spell(&mut g, "mg_special_recall");
    assert!(g.can_target(source, target));
    let raw: [i16; 3] = GameMove::Cast(source, target).into();
    g.next(raw[0], raw[1], raw[2], true);
    assert!(g.get_player(1).hand_iter().any(|id| id == target));
    assert_eq!(g.get(target, Stat::atk), 3);
    assert_eq!(g.get(target, Stat::hp), 3);
    assert_eq!(g.get(target, Stat::poison), 0);
    assert_eq!(g.get(target, Stat::delayed), 0);
    assert_eq!(iconic_s25::life(&g, target), Life::Living);
    let mut g = game();
    let target = place(&mut g, 1);
    let ability = place(&mut g, 1);
    let index = iconic_s25::DEFINITIONS
        .iter()
        .position(|d| d.source_id == "mg_special_recall")
        .unwrap() as i16;
    g.get_thing_mut(ability).skill.insert(
        Event::Cast,
        std::borrow::Cow::Owned(vec![Skill::iconic_s25(index)]),
    );
    let filler = g.new_thing(1500, 1);
    g.addCard(1, filler);
    assert!(g.get_player(1).hand_full());
    let before = g.hash();
    assert!(!g.can_target(ability, target));
    assert_eq!(g.hash(), before);
    g.remove(filler);
    assert!(g.can_target(ability, target));
}
#[test]
fn healing_state_copies_are_private_and_observation_does_not_change_rng_or_rules() {
    let mut a = game();
    let id = place(&mut a, 1);
    iconic_s25::set_life(&mut a, id, Life::Undead);
    let mut b = a.clonegame();
    let before = a.hash();
    iconic_s25::set_life(&mut b, id, Life::Mech);
    assert_eq!(a.hash(), before);
    assert_ne!(a.hash(), b.hash());
    let mut b = a.clonegame();
    cast(&mut a, "gg_special_soothing_broth", 0, true);
    cast(&mut b, "gg_special_soothing_broth", 0, false);
    assert_eq!(a.hash(), b.hash());
    assert_eq!(a.next32(), b.next32());
}
#[test]
fn overheal_preserves_printed_maximum_erodes_on_damage_and_cannot_be_recreated_by_healing() {
    let mut g = game();
    let id = place(&mut g, 1);
    g.set(id, Stat::hp, 19);
    iconic_s25::overheal(&mut g, id, 3);
    assert_eq!(g.get(id, Stat::hp), 22);
    assert_eq!(g.get(id, Stat::maxhp), 20);
    assert_eq!(iconic_s25::overheal_value(&g, id), 3);
    iconic_s25::apply_buff(&mut g, id, iconic_s25::BuffKind::Hp, 2, 1);
    assert_eq!(g.get(id, Stat::hp), 24);
    assert_eq!(g.get(id, Stat::maxhp), 22);
    assert_eq!(iconic_s25::overheal_value(&g, id), 3);
    g.s25_direct_damage(id, 4);
    assert_eq!(g.get(id, Stat::hp), 20);
    assert_eq!(iconic_s25::overheal_value(&g, id), 0);
    iconic_s25::heal(&mut g, id, 8);
    assert_eq!(g.get(id, Stat::hp), 22);
    iconic_s25::begin_handoff(&mut g);
    iconic_s25::begin_handoff(&mut g);
    iconic_s25::owner_start(&mut g, 1);
    assert_eq!(g.get(id, Stat::hp), 20);
    assert_eq!(g.get(id, Stat::maxhp), 20);
}
#[test]
fn fire_suppression_is_armed_after_decay_and_spent_only_once_by_owner_upkeep_heals() {
    let mut g = game();
    let id = place(&mut g, 1);
    iconic_s25::apply_stacks(&mut g, id, iconic_s25::Element::Fire, 3);
    iconic_s25::heal(&mut g, id, 3);
    assert_eq!(
        g.get(id, Stat::hp),
        13,
        "new pips do not retroactively arm an upkeep budget"
    );
    iconic_s25::owner_start(&mut g, 1);
    assert_eq!(g.get(id, Stat::hp), 10);
    iconic_s25::heal(&mut g, id, 3);
    assert_eq!(g.get(id, Stat::hp), 11);
    iconic_s25::heal(&mut g, id, 3);
    assert_eq!(g.get(id, Stat::hp), 14);
    iconic_s25::apply_stacks(&mut g, id, iconic_s25::Element::Bleed, 3);
    assert_eq!(g.get(id, Stat::maxhp), 20);
    iconic_s25::heal(&mut g, id, 99);
    assert_eq!(g.get(id, Stat::hp), 17);
    iconic_s25::cleanse(&mut g, id);
    assert_eq!(g.get(id, Stat::hp), 17);
    iconic_s25::heal(&mut g, id, 99);
    assert_eq!(g.get(id, Stat::hp), 20);
}

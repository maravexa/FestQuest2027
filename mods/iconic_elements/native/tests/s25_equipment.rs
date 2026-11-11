#![cfg(feature = "iconic-s25-development")]
use etg::{
    card::CardSet,
    game::{Game, GameMove, Kind, Stat},
    iconic_s25::{
        self as s25, actions,
        equipment::{self as gear, AttackType, DamageElement, Slot},
        grave, BuffKind, Element, Life,
    },
};
use iconic_elements_native::backend::NativeEngine;
use serde_json::json;
fn game() -> Game {
    let mut g = Game::new(53, CardSet::Original, 2, 0);
    g.use_iconic_s25_development();
    for s in 1..=2 {
        g.set_leader(s, s);
        g.init_player(s, 100, 100, 5, 1, 1, 1, vec![1500; 90]);
        g.get_player_mut(s).quanta = [40; 12];
    }
    g
}
fn place(g: &mut Game, side: i16, slot: usize) -> i16 {
    let id = g.new_thing(1502, side);
    g.set_kind(id, Kind::Creature);
    g.get_player_mut(side).creatures[slot] = id;
    g.set(id, Stat::hp, 20);
    g.set(id, Stat::maxhp, 20);
    id
}
fn card(g: &mut Game, name: &str, side: i16) -> i16 {
    let code = s25::DEFINITIONS
        .iter()
        .find(|d| d.source_id == name)
        .unwrap()
        .code;
    let id = g.new_thing(code, side);
    assert!(g.addCard(side, id) >= 0);
    id
}
fn play(g: &mut Game, name: &str, target: i16, side: i16) -> i16 {
    let id = card(g, name, side);
    assert!(g.canactive(id));
    if g.requires_target(id) {
        assert!(g.can_target(id, target));
    }
    let raw: [i16; 3] = GameMove::Cast(id, target).into();
    g.next(raw[0], raw[1], raw[2], true);
    id
}
#[test]
fn every_equipment_card_compiles_to_an_owned_attachment_with_exact_reversible_source_stats() {
    let all: Vec<_> = s25::DEFINITIONS
        .iter()
        .filter(|d| d.gear.is_some())
        .collect();
    assert_eq!(all.len(), 45);
    for d in all {
        let mut g = game();
        let target = place(&mut g, 1, 0);
        let spec = d.gear.as_ref().unwrap();
        let uid = play(&mut g, d.source_id, target, 1);
        assert_eq!(
            gear::worn(&g, target, spec.slot),
            Some(uid),
            "{}",
            d.source_id
        );
        assert!(!grave::contains(&g, uid));
        assert_eq!(g.get_owner(uid), 1);
        assert_eq!(g.get(target, Stat::atk), 3 + spec.attack);
        assert_eq!(
            g.get(target, Stat::maxhp),
            20 + spec.hp + spec.health_modifier
        );
        assert_eq!(gear::stat(&g, target, |s| s.armor), spec.armor);
        gear::discard(&mut g, uid);
        assert_eq!(g.get(target, Stat::atk), 3);
        assert_eq!(g.get(target, Stat::maxhp), 20);
        assert!(grave::contains(&g, uid));
    }
}
#[test]
fn replacing_any_slot_and_creature_death_discard_exactly_once_without_reassigning_gear_owner() {
    let mut g = game();
    let target = place(&mut g, 1, 0);
    let first = play(&mut g, "il_imperial_sword", target, 1);
    g.set_owner(first, 2);
    let second = play(&mut g, "mg_flame_staff", target, 1);
    assert!(grave::contains(&g, first));
    assert_eq!(g.get_owner(first), 2);
    assert_eq!(g.get(target, Stat::atk), 6);
    g.die(target);
    g.die(target);
    assert!(grave::contains(&g, second));
    assert_eq!(g.s25.graves.iter().filter(|id| **id == second).count(), 1);
    assert!(gear::pieces(&g, target, false).is_empty());
}
#[test]
fn potions_proc_at_equip_and_one_owner_upkeep_then_reverse_before_third_proc() {
    let mut g = game();
    let t = place(&mut g, 1, 0);
    let p = play(&mut g, "il_health_potion", t, 1);
    assert_eq!(g.get(t, Stat::hp), 22);
    assert_eq!(g.get(t, Stat::maxhp), 20);
    gear::owner_start(&mut g, 2);
    assert_eq!(g.get(t, Stat::hp), 22);
    gear::owner_start(&mut g, 1);
    assert_eq!(g.get(t, Stat::hp), 24);
    gear::owner_start(&mut g, 1);
    assert_eq!(g.get(t, Stat::hp), 24);
    assert!(grave::contains(&g, p));
    assert!(gear::worn(&g, t, Slot::Potion).is_none());
    let p = play(&mut g, "tf_stamina_potion", t, 1);
    assert_eq!(s25::attack_steps(&g, t), 2);
    gear::owner_start(&mut g, 1);
    assert_eq!(s25::attack_steps(&g, t), 2);
    gear::owner_start(&mut g, 1);
    assert_eq!(s25::attack_steps(&g, t), 1);
    assert!(grave::contains(&g, p));
}
#[test]
fn potion_healing_obeys_life_and_fire_missing_heal_is_not_reissued_as_overheal() {
    for (life, expected) in [(Life::Living, 12), (Life::Undead, 7), (Life::Mech, 10)] {
        let mut g = game();
        let t = place(&mut g, 1, 0);
        g.set(t, Stat::hp, 10);
        s25::set_life(&mut g, t, life);
        play(&mut g, "il_health_potion", t, 1);
        assert_eq!(g.get(t, Stat::hp), expected);
    }
    let mut g = game();
    let t = place(&mut g, 1, 0);
    g.set(t, Stat::hp, 19);
    std::rc::Rc::make_mut(&mut g.s25).suppression.push((t, 1));
    play(&mut g, "il_health_potion", t, 1);
    assert_eq!(g.get(t, Stat::hp), 20);
    assert_eq!(s25::overheal_value(&g, t), 1);
}
#[test]
fn recall_reserves_the_body_slot_returns_all_five_pieces_and_routes_overflow_to_each_owner() {
    let mut g = game();
    let t = place(&mut g, 1, 0);
    let mut equipment = Vec::new();
    for name in [
        "il_imperial_sword",
        "il_imperial_shield",
        "il_imperial_armor",
        "il_amulet_of_the_empress",
        "tf_stamina_potion",
    ] {
        equipment.push(play(&mut g, name, t, 1));
    }
    g.set_owner(equipment[0], 2);
    while g.get_player(1).hand_len() < 7 {
        let id = g.new_thing(1500, 1);
        g.addCard(1, id);
    }
    let recall = play(&mut g, "mg_special_recall", t, 1);
    assert!(g.get_player(1).hand_iter().any(|id| id == t));
    assert!(g.get_player(2).hand_iter().any(|id| id == equipment[0]));
    assert_eq!(g.get_player(1).hand_len(), 8);
    assert!(equipment[1..].iter().all(|id| grave::contains(&g, *id)));
    assert!(grave::contains(&g, recall));
    assert!(gear::pieces(&g, t, false).is_empty());
}
#[test]
fn stack_immunity_does_not_cleanse_existing_pips_and_fire_and_rotborn_have_distinct_rules() {
    let mut g = game();
    let t = place(&mut g, 1, 0);
    s25::apply_stacks(&mut g, t, Element::Fire, 2);
    play(&mut g, "mg_rainbow_corset", t, 1);
    s25::apply_stacks(&mut g, t, Element::Fire, 5);
    assert_eq!(s25::stacks(&g, t, Element::Fire), 2);
    assert_eq!(
        gear::damage(&mut g, t, 5, DamageElement::Fire, AttackType::Spell, false),
        4
    );
    gear::discard_all(&mut g, t, false);
    play(&mut g, "gg_emberheart_amulet", t, 1);
    assert_eq!(
        gear::damage(&mut g, t, 7, DamageElement::Fire, AttackType::Spell, false),
        0
    );
    assert_eq!(
        gear::damage(
            &mut g,
            t,
            2,
            DamageElement::Physical,
            AttackType::Melee,
            false
        ),
        2
    );
    play(&mut g, "sl_rotborn_amulet", t, 1);
    g.set(t, Stat::hp, 8);
    s25::set_life(&mut g, t, Life::Mech);
    assert_eq!(
        gear::damage(
            &mut g,
            t,
            3,
            DamageElement::Poison,
            AttackType::Spell,
            false
        ),
        0
    );
    assert_eq!(g.get(t, Stat::hp), 11);
    s25::set_life(&mut g, t, Life::Undead);
    assert_eq!(
        gear::damage(&mut g, t, 3, DamageElement::Poison, AttackType::Spell, true),
        2
    );
}
#[test]
fn defense_only_cloak_and_additive_dodge_are_live_readonly_properties() {
    let mut g = game();
    let t = place(&mut g, 1, 0);
    play(&mut g, "sl_shadow_cloak", t, 1);
    play(&mut g, "sl_ring_of_shadows", t, 1);
    play(&mut g, "tf_fury_amulet", t, 1);
    s25::apply_buff(&mut g, t, BuffKind::Dodge, 20, 2);
    assert_eq!(s25::dodge_chance(&g, t), 70);
    actions::set_stance(&mut g, t, true);
    assert!(!s25::targetable(&g, t, t));
    assert!(!actions::ready(&g, t));
    assert!(actions::can_change(&g, t, false));
    let before = g.hash();
    assert_eq!(gear::keyword(&g, t, "UNTARGETABLE"), 1);
    assert_eq!(before, g.hash());
    actions::set_stance(&mut g, t, false);
    assert!(s25::targetable(&g, t, t));
    assert!(actions::ready(&g, t));
}
#[test]
fn warding_reduces_spell_type_before_per_hit_armor_and_physical_weapons_do_not_override_natural_magic(
) {
    let mut g = game();
    let t = place(&mut g, 1, 0);
    play(&mut g, "mg_ring_of_warding", t, 1);
    assert_eq!(
        gear::damage(
            &mut g,
            t,
            7,
            DamageElement::Physical,
            AttackType::Spell,
            false
        ),
        2
    );
    assert_eq!(
        gear::damage(&mut g, t, 7, DamageElement::Magic, AttackType::Melee, false),
        5
    );
    assert_eq!(
        gear::damage(&mut g, t, 7, DamageElement::Magic, AttackType::Spell, true),
        7
    );
}
#[test]
fn manual_attacks_share_the_end_turn_budget_and_speed_gear_grants_only_the_extra_action() {
    let mut g = game();
    let a = place(&mut g, 1, 0);
    let b = place(&mut g, 2, 0);
    play(&mut g, "gg_grill_fork", a, 1);
    let raw: [i16; 3] = GameMove::S25Attack(a, b).into();
    assert_eq!(raw, [8, a, b]);
    g.next(8, a, b, true);
    assert_eq!(g.get(b, Stat::hp), 16);
    assert_eq!(s25::stacks(&g, b, Element::Shred), 1);
    assert_eq!(actions::remaining(&g, a), 0);
    assert!(!actions::can_attack(&g, a, b));
    play(&mut g, "tf_stamina_potion", a, 1);
    assert_eq!(actions::remaining(&g, a), 1);
    g.next(8, a, b, true);
    assert_eq!(g.get(b, Stat::hp), 12);
    assert_eq!(actions::remaining(&g, a), 0);
    let face = g.get(2, Stat::hp);
    g.next(0, 0, 0, true);
    assert_eq!(
        g.get(2, Stat::hp),
        face,
        "end turn cannot replay spent attacks"
    );
}
#[test]
fn mass_dispel_only_removes_permanent_enemy_equipment_without_resetting_buffs_or_potions() {
    let mut g = game();
    let ally = place(&mut g, 1, 0);
    let enemy = place(&mut g, 2, 0);
    play(&mut g, "il_imperial_sword", ally, 1);
    g.turn = 2;
    let e = play(&mut g, "il_imperial_sword", enemy, 2);
    let p = play(&mut g, "tf_stamina_potion", enemy, 2);
    s25::apply_buff(&mut g, enemy, BuffKind::Attack, 2, 3);
    g.turn = 1;
    play(&mut g, "mg_special_mass_dispel", 0, 1);
    assert!(grave::contains(&g, e));
    assert_eq!(gear::worn(&g, enemy, Slot::Potion), Some(p));
    assert_eq!(g.get(enemy, Stat::atk), 5);
    assert_eq!(gear::pieces(&g, ally, false).len(), 1);
}
#[test]
fn steal_takes_one_random_permanent_piece_transfers_ownership_and_keeps_potion() {
    let mut g = game();
    let enemy = place(&mut g, 2, 0);
    g.turn = 2;
    let a = play(&mut g, "il_imperial_sword", enemy, 2);
    let b = play(&mut g, "il_imperial_shield", enemy, 2);
    let p = play(&mut g, "tf_stamina_potion", enemy, 2);
    g.turn = 1;
    play(&mut g, "sl_special_steal", enemy, 1);
    assert_eq!(g.get(enemy, Stat::delayed), 1);
    assert_eq!([a, b].iter().filter(|id| g.get_owner(**id) == 1).count(), 1);
    assert_eq!(gear::worn(&g, enemy, Slot::Potion), Some(p));
    assert_eq!(gear::pieces(&g, enemy, true).len(), 1);
}
#[test]
fn grave_robbing_uses_exact_order_or_ranked_auto_and_cannot_take_worn_live_or_duplicate_uids() {
    let mut g = game();
    let t = place(&mut g, 1, 0);
    let low = play(&mut g, "il_imperial_sword", t, 1);
    gear::discard(&mut g, low);
    let high = play(&mut g, "mg_flame_staff", t, 1);
    gear::discard(&mut g, high);
    let live = play(&mut g, "il_imperial_shield", t, 1);
    let discarded = g.get_player(1).hand_iter().next().unwrap();
    g.die(discarded);
    let c = card(&mut g, "sl_special_grave_robbing", 1);
    assert!(
        grave::valid_choices(&g, c, &[high, low]),
        "rob={} selected={} graves={:?} hand={} contains={} {} classes={} {}",
        gear::is_grave_rob(&g, c),
        grave::is_necromancy(&g, c),
        g.s25.graves,
        g.get_player(1).hand_len(),
        grave::contains(&g, high),
        grave::contains(&g, low),
        grave::class(&g, high) == s25::SourceClass::Gear,
        grave::class(&g, low) == s25::SourceClass::Gear
    );
    assert!(!grave::valid_choices(&g, c, &[live]));
    assert!(!grave::valid_choices(&g, c, &[low, low]));
    std::rc::Rc::make_mut(&mut g.s25).pending_grave_choices = Some(vec![high, low]);
    g.next(1, c, 0, true);
    let hand: Vec<_> = g.get_player(1).hand_iter().collect();
    assert_eq!(&hand[hand.len() - 2..], &[high, low]);
    assert!(g.s25.pending_grave_choices.is_none());
}
#[test]
fn forest_stampede_hits_before_changing_stance_and_never_flips_a_dead_or_new_body() {
    let mut g = game();
    let a = place(&mut g, 2, 0);
    let b = place(&mut g, 2, 1);
    actions::set_stance(&mut g, a, true);
    actions::set_stance(&mut g, b, true);
    g.set(b, Stat::hp, 2);
    play(&mut g, "tf_special_forest_stampede", 0, 1);
    assert_eq!(g.get(a, Stat::hp), 17);
    assert!(!actions::defending(&g, a));
    assert!(grave::contains(&g, b));
    assert!(actions::defending(&g, b));
}
#[test]
fn native_api_rejects_wrong_side_equipment_and_attack_without_mutation() {
    let mut engine = NativeEngine::default();
    let start=engine.request(json!({"cmd":"start","seed":53,"starting_side":0,"catalog_id":"iconic_s25_development_v1","decks":[vec![1500;30],vec![1500;30]],"marks":[6,7]}));
    assert_eq!(start["ok"], true);
    let spawn = engine.request(
        json!({"cmd":"sandbox","operation":"spawn","side":0,"zone":"creature","code":1502,"slot":0}),
    );
    assert_eq!(spawn["ok"], true);
    let uid = spawn["state"]["players"][0]["creatures"][0]["uid"]
        .as_i64()
        .unwrap();
    let hash = spawn["state"]["hash"].clone();
    let bad = engine
        .request(json!({"cmd":"action","type":"attack","side":1,"source_uid":uid,"target_uid":1}));
    assert_eq!(bad["ok"], false);
    assert_eq!(
        engine.request(json!({"cmd":"state"}))["state"]["hash"],
        hash
    );
}
#[test]
fn intended_poison_wards_and_wine_keyword_are_explicit_corrections_and_lethal_wards_still_fire() {
    for item in ["bc_flaming_corset", "tf_jagged_armor", "tf_scrap_shield"] {
        let mut g = game();
        let a = place(&mut g, 1, 0);
        let b = place(&mut g, 2, 0);
        g.turn = 2;
        play(&mut g, item, b, 2);
        g.turn = 1;
        g.set(b, Stat::hp, 1);
        g.next(8, a, b, true);
        assert!(grave::contains(&g, b));
        assert_eq!(
            s25::stacks(
                &g,
                a,
                if item == "bc_flaming_corset" {
                    Element::Fire
                } else {
                    Element::Poison
                }
            ),
            1,
            "{item} lethal retaliation"
        );
    }
    let mut g = game();
    let a = place(&mut g, 1, 0);
    let p = play(&mut g, "bc_murkwater_wine", a, 1);
    assert_eq!(gear::keyword(&g, a, "STUN"), 50);
    gear::discard(&mut g, p);
    assert_eq!(gear::keyword(&g, a, "STUN"), 0);
}
#[test]
fn weapon_element_and_surge_aura_follow_live_stance_and_speed_independently_of_quanta_affinity() {
    let mut g = game();
    let a = place(&mut g, 1, 0);
    let b = place(&mut g, 2, 0);
    play(&mut g, "mg_flame_staff", a, 1);
    s25::apply_buff(&mut g, 1, BuffKind::ElementAttack(6), 1, 0);
    s25::apply_buff(&mut g, 1, BuffKind::ElementProc(6), 100, 0);
    assert_eq!(gear::active_element(&g, a), DamageElement::Fire);
    assert_eq!(g.trueatk(a), 7);
    g.next(8, a, b, true);
    assert!(s25::stacks(&g, b, Element::Fire) >= 2);
    actions::set_stance(&mut g, a, true);
    assert_eq!(gear::active_element(&g, a), DamageElement::Physical);
    assert_eq!(g.trueatk(a), 6);
}
#[test]
fn observed_and_silent_equipment_actions_keep_private_state_and_next_rng_equal() {
    let mut g = game();
    let a = place(&mut g, 1, 0);
    let b = place(&mut g, 2, 0);
    let c = card(&mut g, "bc_flame_baton", 1);
    let mut copy = g.clonegame();
    g.next(1, c, a, true);
    copy.next(1, c, a, false);
    g.next(8, a, b, true);
    copy.next(8, a, b, false);
    assert_eq!(g.hash(), copy.hash());
    assert_eq!(g.next32(), copy.next32());
    let before = g.hash();
    gear::discard_all(&mut copy, a, false);
    assert_eq!(g.hash(), before);
    assert_ne!(g.hash(), copy.hash());
}

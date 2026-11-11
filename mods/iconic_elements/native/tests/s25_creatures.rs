#![cfg(feature = "iconic-s25-development")]
use etg::{
    card::CardSet,
    game::{Game, GameMove, Kind, Stat},
    iconic_s25::{
        self as s25, actions, creatures,
        equipment::{self as gear, AttackType, DamageElement},
        grave, Element, SourceClass,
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
fn all_explicit_profiles_spawn_in_class_rows_default_to_defense_and_sleep_until_owner_upkeep() {
    let defs: Vec<_> = s25::DEFINITIONS
        .iter()
        .filter(|d| d.body.is_some())
        .collect();
    assert_eq!(defs.len(), 104);
    for d in defs {
        let mut g = game();
        let id = hand(&mut g, d.source_id, 1);
        assert!(!g.requires_target(id));
        assert!(g.canactive(id));
        g.next(1, id, 0, true);
        assert!(g.get_kind(id) == Kind::Creature);
        let slot = g.getIndex(id);
        assert_eq!(
            slot,
            if grave::class(&g, id) == SourceClass::Icon {
                7
            } else {
                0
            },
            "{}",
            d.source_id
        );
        assert!(actions::defending(&g, id));
        if creatures::own_keyword(&g, id, "HASTE") == 0 {
            assert!(g.s25.awakening.contains(&id));
            assert!(!actions::ready(&g, id));
        } else {
            assert!(!g.s25.awakening.contains(&id));
        }
        s25::owner_start(&mut g, 2);
        assert_eq!(
            g.s25.awakening.contains(&id),
            creatures::own_keyword(&g, id, "HASTE") == 0
        );
        s25::owner_start(&mut g, 1);
        assert!(!g.s25.awakening.contains(&id));
        assert_eq!(
            actions::ready(&g, id),
            gear::keyword(&g, id, "UNTARGETABLE") == 0
        );
    }
}
#[test]
fn full_minion_row_does_not_spill_into_free_icon_rows_or_consume_quanta() {
    let mut g = game();
    for slot in 0..7 {
        bare(&mut g, 1, slot);
    }
    let id = hand(&mut g, "il_legion_recruit", 1);
    let before = g.hash();
    let next = g.clonegame().next32();
    assert!(!g.cast_has_space(id, 0));
    assert!(!g.canactive(id));
    assert_eq!(g.hash(), before);
    assert_eq!(g.next32(), next);
    g.die(id);
    let icon = hand(&mut g, "il_blademaster_rio", 1);
    assert!(g.canactive(icon));
    g.next(1, icon, 0, true);
    assert_eq!(g.getIndex(icon), 7);
}
#[test]
fn stance_profiles_change_live_attack_shield_speed_type_and_keywords_without_spending_actions() {
    let mut g = game();
    let rio = field(&mut g, "il_blademaster_rio", 1, 7);
    assert_eq!(
        (
            g.trueatk(rio),
            s25::armor_value(&g, rio),
            s25::attack_steps(&g, rio)
        ),
        (4, 3, 1)
    );
    assert_eq!(gear::keyword(&g, rio, "PARRY"), 100);
    assert_eq!(gear::keyword(&g, rio, "RESIST_MELEE"), 50);
    g.next(7, rio, 0, true);
    assert!(!actions::defending(&g, rio));
    assert_eq!(
        (
            g.trueatk(rio),
            s25::armor_value(&g, rio),
            s25::attack_steps(&g, rio)
        ),
        (4, 1, 2)
    );
    assert_eq!(gear::keyword(&g, rio, "PARRY"), 0);
    assert_eq!(gear::keyword(&g, rio, "RESIST_MELEE"), 50);
    assert_eq!(actions::spent(&g, rio), 0);
    let princess = field(&mut g, "il_fairy_princess_crissi", 1, 8);
    assert_eq!(gear::active_attack_type(&g, princess), AttackType::Spell);
    assert_eq!(s25::dodge_chance(&g, princess), 30);
    actions::set_stance(&mut g, princess, false);
    assert_eq!(g.trueatk(princess), 7);
    assert_eq!(s25::dodge_chance(&g, princess), 0);
}
#[test]
fn empress_last_body_protection_is_enemy_only_and_defense_recruit_discount_is_charged_once() {
    let mut g = game();
    let empress = field(&mut g, "il_empress_rachel", 1, 7);
    let ally = field(&mut g, "il_legion_recruit", 1, 0);
    let foe = bare(&mut g, 2, 0);
    assert!(!s25::targetable(&g, foe, empress));
    assert!(s25::targetable(&g, ally, empress));
    assert_eq!(
        gear::damage(
            &mut g,
            empress,
            50,
            DamageElement::Physical,
            AttackType::Spell,
            true
        ),
        0
    );
    s25::owner_start(&mut g,1);
    let recruit = hand(&mut g, "il_legion_recruit", 1);
    assert_eq!(creatures::cost(&g, recruit), 0);
    g.get_player_mut(1).quanta = [0; 12];
    assert!(g.canactive(recruit));
    g.next(1, recruit, 0, true);
    assert!(g.getIndex(recruit) >= 0);
    assert_eq!(g.get_player(1).quanta, [0; 12]);
    actions::set_stance(&mut g, empress, false);
    let other = hand(&mut g, "il_legion_recruit", 1);
    assert_eq!(creatures::cost(&g, other), 0,"turn-start discount survives a later stance change");
    s25::owner_start(&mut g,1);
    assert_eq!(creatures::cost(&g, other), 1);
    assert!(!g.canactive(other));
    g.die(ally);
    g.die(recruit);
    assert!(s25::targetable(&g, foe, empress));
}
#[test]
fn valor_inspire_companion_and_formation_follow_live_carrier_stance_identity_and_geometry() {
    let mut g = game();
    let empress = field(&mut g, "il_empress_rachel", 1, 7);
    let gem = field(&mut g, "il_gem_and_zozo", 1, 8);
    assert_eq!(g.trueatk(gem), 6);
    actions::set_stance(&mut g, empress, false);
    assert_eq!(g.trueatk(empress), 4, "Valor excludes its own carrier");
    assert_eq!(g.trueatk(gem), 7);
    g.die(empress);
    assert_eq!(g.trueatk(gem), 3);
    let recruit = field(&mut g, "il_legion_recruit", 1, 0);
    bare(&mut g, 1, 1);
    bare(&mut g, 1, 2);
    assert_eq!(s25::armor_value(&g, recruit), 3);
    let princess = field(&mut g, "il_fairy_princess_crissi", 1, 9);
    assert_eq!(s25::armor_value(&g, recruit), 4);
    assert_eq!(
        s25::armor_value(&g, princess),
        3,
        "Inspire excludes its own carrier"
    );
    g.die(princess);
    assert_eq!(s25::armor_value(&g, recruit), 3);
}
#[test]
fn typed_element_type_and_source_life_resistance_steps_compose_with_bane_and_bounty() {
    let mut g = game();
    let huntress = field(&mut g, "il_huntress", 1, 0);
    let jason = field(&mut g, "il_beast_tamer_jason", 2, 7);
    actions::set_stance(&mut g, huntress, false);
    actions::set_stance(&mut g, jason, false);
    assert_eq!(
        creatures::offense(&g, huntress, jason, g.trueatk(huntress)),
        4
    );
    g.next(8, huntress, jason, true);
    assert_eq!(g.get(jason, Stat::hp), 4);
    let mut g = game();
    let hunter = field(&mut g, "il_vampire_hunter", 1, 0);
    let victim = bare(&mut g, 2, 0);
    s25::set_life(&mut g, victim, s25::Life::Undead);
    actions::set_stance(&mut g, hunter, false);
    g.next(8, hunter, victim, true);
    assert_eq!(g.get(victim, Stat::hp), 25, "ceil(3*1.5) magic damage");
}
#[test]
fn one_free_normal_parry_obeys_live_defenses_and_cannot_chain_a_second_parry() {
    let mut g = game();
    let sellsword = field(&mut g, "il_sellsword", 1, 0);
    let rio = field(&mut g, "il_blademaster_rio", 2, 7);
    actions::set_stance(&mut g, sellsword, false);
    g.next(8, sellsword, rio, true);
    assert_eq!(g.get(rio, Stat::hp), 6);
    assert_eq!(g.get(sellsword, Stat::hp), 1);
    assert_eq!(actions::spent(&g, sellsword), 1);
    assert_eq!(actions::spent(&g, rio), 0);
    let mut g = game();
    let sellsword = field(&mut g, "il_sellsword", 1, 0);
    let rio = field(&mut g, "il_blademaster_rio", 2, 7);
    g.next(8, sellsword, rio, true);
    assert_eq!(g.get(rio, Stat::hp), 7);
    assert_eq!(g.get(sellsword, Stat::hp), 3);
    assert_eq!(actions::spent(&g, rio), 0);
}
#[test]
fn sweep_has_explicit_direction_and_uses_primary_pre_armor_damage_without_crossing_native_rows() {
    let mut initial = game();
    let actor = field(&mut initial, "il_mercenary_charlie", 1, 7);
    actions::set_stance(&mut initial, actor, false);
    let center = bare(&mut initial, 2, 0);
    let left = bare(&mut initial, 2, 1);
    let right = bare(&mut initial, 2, 2);
    let far_right = bare(&mut initial, 2, 4);
    let other_row = bare(&mut initial, 2, 7);
    let mut right_game = initial.clonegame();
    right_game.next(8, actor, center, true);
    assert_eq!(
        [center, left, right, far_right, other_row].map(|id| right_game.get(id, Stat::hp)),
        [24, 30, 24, 24, 30]
    );
    let raw: [i16; 3] = GameMove::S25SweepLeft(actor, center).into();
    assert_eq!(raw, [9, actor, center]);
    initial.next(9, actor, center, true);
    assert_eq!(
        [center, left, right, far_right, other_row].map(|id| initial.get(id, Stat::hp)),
        [24, 24, 30, 30, 30]
    );
}
#[test]
fn source_element_proc_standard_and_weapon_override_use_operating_stance_and_actual_class() {
    let mut g = game();
    let appa = field(&mut g, "il_appa_goldfang", 1, 7);
    let enemy = bare(&mut g, 2, 0);
    actions::set_stance(&mut g, appa, false);
    assert_eq!(creatures::proc(&g, appa), (150, 1));
    play(&mut g, "mg_flame_staff", appa);
    assert_eq!(gear::active_element(&g, appa), DamageElement::Fire);
    g.next(8, appa, enemy, true);
    assert_eq!(s25::stacks(&g, enemy, Element::Fire), 3);
    assert_eq!(s25::stacks(&g, enemy, Element::Shred), 0);
}
#[test]
fn counter_and_sweep_resolution_is_copy_on_write_and_observation_independent() {
    let mut a = game();
    let source = field(&mut a, "il_sellsword", 1, 0);
    let target = field(&mut a, "il_blademaster_rio", 2, 7);
    let mut b = a.clonegame();
    a.next(8, source, target, true);
    b.next(8, source, target, false);
    assert_eq!(a.hash(), b.hash());
    assert_eq!(a.next32(), b.next32());
    assert!(b.take_observations().is_empty());
    let before = a.hash();
    actions::set_stance(&mut b, target, false);
    assert_eq!(a.hash(), before);
    assert_ne!(a.hash(), b.hash());
}
#[test]
fn converted_creatures_obey_front_screening_and_spend_remaining_end_actions_on_bodies_before_the_identity(
) {
    let mut g = game();
    let actor = field(&mut g, "il_blademaster_rio", 1, 7);
    actions::set_stance(&mut g, actor, false);
    let front = bare(&mut g, 2, 0);
    let back = bare(&mut g, 2, 7);
    assert!(!actions::can_attack(&g, actor, back));
    assert!(!actions::can_attack(&g, actor, 2));
    g.next(0, 0, 0, true);
    assert_eq!(g.get(front, Stat::hp), 22);
    assert_eq!(g.get(back, Stat::hp), 30);
    assert_eq!(g.get(2, Stat::hp), 100);
    assert_eq!(actions::spent(&g, actor), 2);
    let mut g = game();
    let actor = field(&mut g, "il_blademaster_rio", 1, 7);
    actions::set_stance(&mut g, actor, false);
    assert!(actions::can_attack(&g, actor, 2));
    g.next(8, actor, 2, true);
    g.next(0, 0, 0, true);
    assert_eq!(
        g.get(2, Stat::hp),
        92,
        "manual face attack and one remaining automatic swing"
    );
}
#[test]
fn typed_preview_and_invalid_direction_leave_native_revision_observations_and_next_action_unchanged(
) {
    use iconic_elements_native::backend::NativeEngine;
    use serde_json::json;
    let mut engine = NativeEngine::default();
    let start=engine.request(json!({"cmd":"start","seed":73,"starting_side":0,"catalog_id":"iconic_s25_development_v1","decks":[vec![1500;30],vec![1500;30]],"marks":[4,4]}));
    assert_eq!(start["ok"], true);
    let spawn=engine.request(json!({"cmd":"sandbox","operation":"spawn","side":0,"zone":"creature","slot":7,"code":code("il_blademaster_rio")}));
    assert_eq!(spawn["ok"], true);
    let uid = spawn["state"]["players"][0]["creatures"][0]["uid"]
        .as_i64()
        .unwrap();
    let before = engine.request(json!({"cmd":"state"}));
    let mut twin = engine.clone();
    for raw in [
        json!({"cmd":"s25_preview_damage","target_uid":uid,"amount":11,"element":"PHYSICAL","attack_type":"MELEE"}),
        json!({"cmd":"s25_preview_damage","target_uid":uid,"amount":11,"element":"MAGIC","attack_type":"SPELL"}),
    ] {
        let preview = engine.request(raw);
        assert_eq!(preview["ok"], true);
        assert_eq!(engine.request(json!({"cmd":"state"})), before);
    }
    let bad=engine.request(json!({"cmd":"action","type":"attack","side":0,"source_uid":uid,"target_uid":2,"direction":0}));
    assert_eq!(bad["ok"], false);
    assert_eq!(engine.request(json!({"cmd":"state"})), before);
    let action = json!({"cmd":"action","type":"attack","side":0,"source_uid":uid,"target_uid":2});
    assert_eq!(engine.request(action.clone()), twin.request(action));
}
#[test]
fn added_factions_keep_common_proc_standards_typed_wards_and_imperial_discount_scope() {
    let mut g = game();
    field(&mut g, "il_empress_rachel", 1, 7);
    for (slot, name) in [
        "mg_novice_flame_mage",
        "mg_novice_frost_mage",
        "mg_novice_storm_mage",
    ]
    .into_iter()
    .enumerate()
    {
        let mage = field(&mut g, name, 1, slot);
        assert_eq!(
            creatures::cost(&g, mage),
            1,
            "Imperial discount cannot recruit Mages Guild minions"
        );
        actions::set_stance(&mut g, mage, false);
        assert_eq!(
            creatures::proc(&g, mage),
            (50, 1),
            "Common standard overrides source authored proc noise"
        );
        actions::set_stance(&mut g, mage, true);
        assert_eq!(gear::keyword(&g, mage, "RESIST_SPELL"), 25);
    }
    let flame = g.get_player(1).creatures[0];
    assert_eq!(
        gear::pre_armor_damage(&g, flame, 11, DamageElement::Fire, AttackType::Spell),
        5
    );
    assert_eq!(
        gear::pre_armor_damage(&g, flame, 11, DamageElement::Magic, AttackType::Spell),
        9
    );
    assert_eq!(
        gear::pre_armor_damage(&g, flame, 11, DamageElement::Fire, AttackType::Melee),
        6
    );
}
#[test]
fn natural_defense_spells_and_weapon_retyping_control_magic_potion_without_erasing_natural_elements(
) {
    let mut g = game();
    let mage = field(&mut g, "mg_novice_flame_mage", 1, 0);
    play(&mut g, "mg_magic_potion", mage);
    assert_eq!(g.trueatk(mage), 4);
    actions::set_stance(&mut g, mage, false);
    assert_eq!(g.trueatk(mage), 6);
    play(&mut g, "il_imperial_bow", mage);
    assert_eq!(gear::active_attack_type(&g, mage), AttackType::Ranged);
    assert_eq!(gear::active_element(&g, mage), DamageElement::Fire);
    assert_eq!(
        g.trueatk(mage),
        4,
        "Ranged bow turns off conditional SPELL potion, without turning Fire physical"
    );
}
#[test]
fn heal_attacks_restore_living_ignore_mechs_and_burn_undead_through_ordinary_typed_armor() {
    for (life, expected) in [
        (s25::Life::Living, 21),
        (s25::Life::Mech, 20),
        (s25::Life::Undead, 18),
    ] {
        let mut g = game();
        let healer = field(&mut g, "gg_grilldaddy_seth", 1, 7);
        let target = bare(&mut g, 1, 0);
        g.set(target, Stat::hp, 20);
        s25::set_life(&mut g, target, life);
        assert!(actions::can_attack(&g, healer, target));
        g.next(8, healer, target, true);
        assert_eq!(g.get(target, Stat::hp), expected);
    }
    let mut g = game();
    let healer = field(&mut g, "gg_grilldaddy_seth", 1, 7);
    let enemy = bare(&mut g, 2, 0);
    s25::set_life(&mut g, enemy, s25::Life::Undead);
    g.turn = 2;
    play(&mut g, "il_imperial_shield", enemy);
    g.turn = 1;
    g.next(8, healer, enemy, true);
    assert_eq!(
        g.get(enemy, Stat::hp),
        30,
        "1 HEAL reverses to ceil(1.5)=2 then the two-point armor absorbs it"
    );
}
#[test]
fn automatic_healing_prefers_a_badly_hurt_living_ally_then_an_enemy_undead_and_never_the_face() {
    let mut g = game();
    let healer = field(&mut g, "gg_grilldaddy_seth", 1, 7);
    let ally = bare(&mut g, 1, 0);
    let enemy = bare(&mut g, 2, 0);
    s25::set_life(&mut g, enemy, s25::Life::Undead);
    g.set(ally, Stat::hp, 10);
    assert_eq!(actions::automatic_target(&g, healer), Some(ally));
    g.set(ally, Stat::hp, 29);
    assert_eq!(actions::automatic_target(&g, healer), Some(enemy));
    assert!(!actions::can_attack(&g, healer, 2));
    g.die(enemy);
    assert_eq!(actions::automatic_target(&g, healer), Some(ally));
    g.set(ally, Stat::hp, 30);
    assert_eq!(actions::automatic_target(&g, healer), None);
    assert!(
        !actions::can_attack(&g, healer, 2),
        "HEAL never becomes face damage when the screen disappears"
    );
}
#[test]
fn converted_poison_and_full_fire_immunity_end_the_hit_before_riders_or_free_counters() {
    let mut g = game();
    let poison = field(&mut g, "tf_chef_ironhide", 1, 7);
    actions::set_stance(&mut g, poison, false);
    let target = field(&mut g, "il_sellsword", 2, 0);
    g.set(target, Stat::hp, 2);
    g.turn = 2;
    play(&mut g, "sl_rotborn_amulet", target);
    g.turn = 1;
    g.next(8, poison, target, true);
    assert_eq!(g.get(target, Stat::hp), 5);
    assert_eq!(g.get(poison, Stat::hp), 7);
    assert_eq!(s25::stacks(&g, target, Element::Poison), 0);
    assert_eq!(actions::spent(&g, poison), 1);
    let mut g = game();
    let fire = field(&mut g, "mg_novice_flame_mage", 1, 0);
    actions::set_stance(&mut g, fire, false);
    play(&mut g, "gg_garden_shovel", fire);
    let target = bare(&mut g, 2, 0);
    g.turn = 2;
    play(&mut g, "gg_emberheart_amulet", target);
    g.turn = 1;
    g.next(8, fire, target, true);
    assert_eq!(g.get(target, Stat::hp), 30);
    assert_eq!(g.get(target, Stat::delayed), 0);
    assert_eq!(s25::stacks(&g, target, Element::Fire), 0);
}
#[test]
fn matching_elemental_wards_reduce_pip_ticks_with_source_truncation_and_do_not_turn_type_resists_into_wards(
) {
    let mut g = game();
    let grill = field(&mut g, "gg_grilldaddy_seth", 1, 7);
    actions::set_stance(&mut g, grill, false);
    s25::apply_stacks(&mut g, grill, Element::Fire, 3);
    s25::owner_start(&mut g, 1);
    assert_eq!(
        g.get(grill, Stat::hp),
        9,
        "floor(3*(1-0.5)) = one burn damage"
    );
    assert_eq!(s25::stacks(&g, grill, Element::Fire), 2);
    let mage = field(&mut g, "mg_novice_storm_mage", 1, 0);
    assert_eq!(creatures::tick_damage(&g, mage, DamageElement::Storm, 3), 1);
    assert_eq!(creatures::tick_damage(&g, mage, DamageElement::Fire, 3), 3);
    let rio = field(&mut g, "il_blademaster_rio", 1, 8);
    assert_eq!(
        creatures::tick_damage(&g, rio, DamageElement::Physical, 3),
        3,
        "melee resistance is not an elemental pip ward"
    );
}

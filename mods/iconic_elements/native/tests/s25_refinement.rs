#![cfg(feature = "iconic-s25-runtime")]
use etg::{
    card::CardSet,
    game::{Flag, Game, Kind, Stat},
    iconic_s25::{self as s, Element},
    skill::{Event, ProcData, Skill},
};
fn code(name: &str) -> i16 {
    s::DEFINITIONS
        .iter()
        .find(|d| d.source_id == name)
        .unwrap()
        .code
}
fn game() -> Game {
    let mut g = Game::new(73, CardSet::Original, 2, 0);
    g.use_iconic_s25_runtime();
    for side in 1..=2 {
        g.set_leader(side, side);
        g.init_player(side, 100, 100, 4, 1, 1, 1, vec![1400; 40]);
    }
    g
}
fn place(g: &mut Game, name: &str, side: i16) -> i16 {
    let id = g.new_thing(code(name), side);
    assert!(s::creatures::spawn(g, id, side));
    std::rc::Rc::make_mut(&mut g.s25)
        .awakening
        .retain(|x| *x != id);
    g.set(id,Stat::casts,1);
    id
}
#[test]
fn extension_adds_197_base_cards_to_the_exact_pinned_classic_catalogue() {
    assert_eq!(s::SEALED_SET.data.len(), 675);
    for c in etg::card::OrigSet.data {assert!(s::SEALED_SET.data.iter().any(|r|r.code==c.code && r.cost==c.cost && r.skill()==c.skill()));}
    for c in s::SEALED_SET.data.iter().filter(|c|(2500..2697).contains(&c.code)){assert!(!c.upped());}
    assert_eq!(s::RESOURCE_CODES.len(), 13);
}
#[test]
fn poison_and_freeze_use_canonical_statuses_and_burn_deals_three_two_one() {
    let mut g = game();
    let id = place(&mut g, "il_legion_recruit", 1);
    g.set(id, Stat::maxhp, 50);
    g.set(id, Stat::hp, 50);
    s::apply_stacks(&mut g, id, Element::Poison, 2);
    s::apply_stacks(&mut g, id, Element::Frost, 2);
    assert_eq!(g.get(id, Stat::poison), 2);
    assert_eq!(g.get(id, Stat::frozen), 2);
    assert_eq!(s::stacks(&g, id, Element::Poison), 0);
    assert_eq!(s::stacks(&g, id, Element::Frost), 0);
    s::apply_stacks(&mut g, 2, Element::Fire, 3);
    for (hp, remaining) in [(97, 2), (95, 1), (94, 0)] {
        s::refinement::player_burn(&mut g, 2);
        assert_eq!(g.get(2, Stat::hp), hp);
        assert_eq!(s::stacks(&g, 2, Element::Fire), remaining);
    }
    g.v_attack(id, &ProcData::default());
    assert_eq!(g.get(id, Stat::poison), 2);
    assert_eq!(g.get(id, Stat::hp), 48);
    assert_eq!(g.get(id, Stat::frozen), 1);
}
#[test]
fn momentum_uses_original_shield_bypass() {
    let mut g = game();
    let id = place(&mut g, "bc_skydancer", 1);
    assert!(g.get(id, Flag::momentum));
    let shield = g.new_thing(code("il_imperial_sword"), 2);
    g.set_kind(shield, Kind::Shield);
    g.set(shield, Stat::hp, 50);
    g.get_player_mut(2).shield = shield;
    let attack = g.trueatk(id);
    g.v_attack(id, &ProcData::default());
    assert_eq!(g.get(2, Stat::hp), 100 - attack);
}
#[test]
fn recruiters_use_paid_native_summon_and_never_free_upkeep() {
 for (recruiter,minion,element) in [("sl_bonehunter_squatch","sl_skeleton_warrior",2),("il_empress_rachel","il_legion_recruit",4)] {
  let mut g=game();let actor=place(&mut g,recruiter,1);
  s::owner_start(&mut g,1);
  assert_eq!(g.get_player(1).creatures.iter().filter(|id|**id!=0).count(),1);
  assert!(!g.canactive(actor));assert_eq!(g.get(actor,Stat::cast),2);
  assert_eq!(g.get(actor,Stat::castele),element);
  g.get_player_mut(1).quanta[(element-1) as usize]=2;
  assert!(g.canactive(actor));g.next(1,actor,0,true);
  assert_eq!(g.get_player(1).quanta[(element-1) as usize],0);
  assert!(!g.canactive(actor));
  assert!(g.get_player(1).creatures.into_iter().any(|id|id!=0 && g.get(id,Stat::card)==code(minion)));
 }
}
#[test]
fn recyclers_install_and_execute_original_salvage() {
    let mut g = game();
    let id = place(&mut g, "tf_recycler_angie", 1);
    assert!(g.hasskill(id, Event::Destroy, Skill::salvage));
    g.turn = 2;
    let pillar = g.new_thing(1500, 2);
    g.addPerm(2, pillar);
    let before = g.get_player(1).hand_len();
    Skill::destroy.proc(&mut g, 2, pillar, &mut ProcData::default());
    assert_eq!(g.get_player(1).hand_len(), before + 1);
    assert!(!s::grave_actions::can_recycle(&g, id, pillar));
}
#[test]
fn catapult_matches_original_formula_and_launchable_lucy_survives() {
    for (payload, survives) in [("il_legion_recruit", false), ("il_lucy_furr", true)] {
        let mut g = game();
        let actor = place(&mut g, "il_imperial_trebuchet", 1);
        let id = place(&mut g, payload, 1);
        g.set(id, Stat::hp, 7);
        g.set(id, Stat::maxhp, 7);
        g.set(id, Stat::poison, 2);
        g.get_player_mut(1).quanta[3] = 2;
        s::refinement::catapult(&mut g, actor, id);
        assert_eq!(g.get(2, Stat::hp), 93);
        assert_eq!(g.get(2, Stat::poison), 2);
        assert_eq!(g.getIndex(id) >= 0, survives);
    }
}
#[test]
fn pickpocket_is_a_paid_activation_and_never_a_free_hit_rider() {
 let mut g=game();let actor=place(&mut g,"sl_bandit_chris",1);g.get_player_mut(1).hand=[0;8];
 let before=g.get_player(2).hand;
 for _ in 0..10{s::special_actions::hit_riders(&mut g,actor,2);}
 assert_eq!(g.get_player(2).hand,before);assert!(!s::refinement::can_choose_pickpocket(&g,actor,0));
 g.get_player_mut(1).quanta[10]=4;
 assert!(s::refinement::can_choose_pickpocket(&g,actor,0));s::refinement::choose_pickpocket(&mut g,actor,0);
 let stolen=g.get_player(1).hand_iter().next().unwrap();assert!(before.contains(&stolen));
 assert_eq!(g.get_player(1).quanta[10],0);assert!(!s::refinement::can_choose_pickpocket(&g,actor,0));
 assert_eq!(g.get_owner(stolen),1);
}
#[test]
fn mage_profiles_have_one_elemental_identity_without_defense_or_mage_count_passives() {
    for (name, element) in [
        ("mg_fire_mage_mik", s::equipment::DamageElement::Fire),
        ("mg_ice_mage_ram", s::equipment::DamageElement::Frost),
        ("mg_heal_mage_misha", s::equipment::DamageElement::Heal),
    ] {
        let d = s::DEFINITIONS.iter().find(|d| d.source_id == name).unwrap();
        let p = d.body.unwrap();
        assert_eq!(p.attack_ability.unwrap().element, element);
        assert!(p.defense_ability.is_none());
        assert!(p.passive_ability.is_none());
    }
}
fn prepare_pick() -> (Game, i16) {
    let mut g = game();
    let actor = place(&mut g, "sl_bandit_chris", 1);
    g.get_player_mut(1).hand = [0; 8];
    g.get_player_mut(1).quanta[10]=4;
    (g, actor)
}
fn hit_until_stolen(g: &mut Game, _actor: i16) -> i16 {
 g.get_player(1).hand_iter().next().expect("paid theft resolved immediately")
}
#[test]
fn precognition_selects_an_exact_existing_enemy_card() {
    let (mut g, actor) = prepare_pick();
    g.set(1, Flag::precognition, true);
    let chosen = g.get_player(2).hand[3];
    assert!(s::refinement::hand_visible(&g, 1, chosen));
    s::refinement::choose_pickpocket(&mut g, actor, chosen);
    assert_eq!(hit_until_stolen(&mut g, actor), chosen);
    assert_eq!(g.get_owner(chosen), 1);
}
#[test]
fn mixed_visibility_allows_exact_visible_selection_and_hidden_clicks_share_one_random_distribution()
{
    let (mut base, actor) = prepare_pick();
    let hand = base.get_player(2).hand;
    let visible = hand[0];
    base.set(visible, Flag::precognition, true);
    assert!(s::refinement::hand_visible(&base, 1, visible));
    assert!(!s::refinement::hand_visible(&base, 1, hand[1]));
    let mut exact = base.clonegame();
    s::refinement::choose_pickpocket(&mut exact, actor, visible);
    assert_eq!(hit_until_stolen(&mut exact, actor), visible);
    let mut a = base.clonegame();
    let mut b = base.clonegame();
    s::refinement::choose_pickpocket(&mut a, actor, hand[1]);
    s::refinement::choose_pickpocket(&mut b, actor, hand[2]);
    assert_eq!(
        a.hash(),
        b.hash(),
        "hidden positions normalize to the same random choice"
    );
    assert_eq!(
        hit_until_stolen(&mut a, actor),
        hit_until_stolen(&mut b, actor)
    );
    assert_eq!(a.next32(), b.next32());
}
#[test]
fn theft_uses_visibility_at_atomic_activation_and_rejects_departed_cards() {
 let (mut base,actor)=prepare_pick();let chosen=base.get_player(2).hand[0];
 base.set(1,Flag::precognition,true);base.set(1,Flag::precognition,false);
 let mut random=base.clonegame();s::refinement::choose_pickpocket(&mut base,actor,chosen);s::refinement::choose_pickpocket(&mut random,actor,0);
 assert_eq!(hit_until_stolen(&mut base,actor),hit_until_stolen(&mut random,actor));assert_eq!(base.next32(),random.next32());
 let (mut stale,actor)=prepare_pick();stale.remove(chosen);
 assert!(!s::refinement::can_choose_pickpocket(&stale,actor,chosen));assert_eq!(stale.get_player(1).quanta[10],4);
}
#[test]
fn choose_pickpocket_rejects_opponent_actor_and_unknown_or_friendly_hand_uids() {
    let (g, actor) = prepare_pick();
    assert!(s::refinement::can_choose_pickpocket(&g, actor, 0));
    assert!(!s::refinement::can_choose_pickpocket(&g, actor, 32767));
    assert!(!s::refinement::can_choose_pickpocket(&g, actor, actor));
    let mut enemy = g.clonegame();
    enemy.turn = 2;
    assert!(!s::refinement::can_choose_pickpocket(&enemy, actor, 0));
}

#[test]
fn gravity_healer_uses_paid_native_cast_and_has_no_automatic_upkeep_heal() {
 let mut g=game();let id=place(&mut g,"gg_chef_liz",1);g.set(1,Stat::hp,70);
 let amount=g.trueatk(id).max(1)*2;assert!(!g.canactive(id));g.get_player_mut(1).quanta[2]=2;
 assert!(g.canactive(id) && g.can_target(id,1));g.next(1,id,1,true);
 assert_eq!(g.get(1,Stat::hp),(70+amount).min(100));assert_eq!(g.get_player(1).quanta[2],0);assert!(!g.canactive(id));
 g.set(1,Stat::hp,70);s::refinement::attack(&mut g,id,&ProcData::default());assert_eq!(g.get(1,Stat::hp),70);
}
#[test]
fn earth_catapult_requires_two_earth_and_has_original_three_attack() {
    let mut g = game();
    let actor = place(&mut g, "il_imperial_trebuchet", 1);
    let payload = place(&mut g, "il_lucy_furr", 1);
    s::special_actions::choose_launch(&mut g, actor, payload);
    assert_eq!(g.trueatk(actor), 3);
    assert!(!s::special_actions::can_launch(&g, actor, 2));
    g.get_player_mut(1).quanta[3] = 2;
    assert!(s::special_actions::can_launch(&g, actor, 2));
    s::special_actions::launch(&mut g, actor, 2);
    assert_eq!(g.get_player(1).quanta[3], 0);
    assert!(g.getIndex(payload) >= 0);
}

#[test]
fn elemental_mages_cast_existing_original_skills_with_their_real_cost_and_cooldown() {
    for (name, skill, cost, element) in [
        ("mg_fire_mage_mik", Skill::v_firebolt(3), 3, 6),
        ("mg_ice_mage_ram", Skill::v_icebolt(2), 2, 7),

    ] {
        let mut g = game();
        let actor = place(&mut g, name, 1);
        let target = place(&mut g, "il_legion_recruit", 2);
        g.set(target, Stat::maxhp, 100);
        g.set(target, Stat::hp, 100);
        g.get_player_mut(1).quanta[(element - 1) as usize] = 30;
        assert_eq!(g.getSkill(actor, Event::Cast), &[skill]);
        assert_eq!(g.get(actor, Stat::cast), cost);
        assert_eq!(g.get(actor, Stat::castele), element);
        assert!(g.canactive(actor));
        assert!(g.can_target(actor, target));
        g.next(1, actor, target, true);
        assert!(g.get(target, Stat::hp) < 100);
        assert_eq!(
            g.get_player(1).quanta[(element - 1) as usize],
            30 - cost as u8
        );
        assert!(!g.canactive(actor));
    }
}
#[test]
fn cloak_overrides_whole_hand_and_partial_reveals() {
    let (mut g, actor) = prepare_pick();
    let uid = g.get_player(2).hand[0];
    g.set(1, Flag::precognition, true);
    g.set(uid, Flag::precognition, true);
    let cloak = g.new_thing(1400, 2);
    g.set(cloak, Flag::cloak, true);
    g.addPerm(2, cloak);
    assert!(!s::refinement::hand_visible(&g, 1, uid));
    s::refinement::choose_pickpocket(&mut g, actor, uid);
    assert!(g.s25.pickpocket_choices.is_empty());
    assert_eq!(g.get_player(1).hand_len(),1);
}
#[test]
fn burn_deals_its_full_sum_through_creature_armor_then_loses_one_stack() {
    let mut g = game();
    let id = place(&mut g, "il_legion_recruit", 1);
    g.set(id, Stat::maxhp, 50);
    g.set(id, Stat::hp, 50);
    s::apply_buff(&mut g, id, s::BuffKind::Armor, 10, 3);
    s::apply_stacks(&mut g, id, Element::Fire, 3);
    s::owner_start(&mut g, 1);
    assert_eq!(g.get(id, Stat::hp), 47);
    assert_eq!(s::stacks(&g, id, Element::Fire), 2);
}

#[test]
fn all_extension_creatures_follow_original_first_free_slot_order() {
    let mut g=game();
    let icon=place(&mut g,"mg_fire_mage_mik",1);
    let minion=place(&mut g,"il_legion_recruit",1);
    assert_eq!(g.get_player(1).creatures[0],icon);
    assert_eq!(g.get_player(1).creatures[1],minion);
    g.remove(icon);
    let replacement=place(&mut g,"sl_skeleton_warrior",1);
    assert_eq!(g.get_player(1).creatures[0],replacement);
    assert_eq!(g.get_player(1).creatures[1],minion);
    for slot in 2..23 {
        let id=place(&mut g,"il_legion_recruit",1);
        assert_eq!(g.get_player(1).creatures[slot],id);
    }
    let extra=g.new_thing(code("mg_fire_mage_mik"),1);
    assert!(!s::creatures::spawn(&mut g,extra,1));
}

#[test]
fn current_profiles_drop_auto_brace_and_every_active_has_a_positive_cost() {
 let mut g=game();let mut active=0;
 for d in s::DEFINITIONS {
  assert!(d.cost>=2 && d.cost<=15,"{} cost {}",d.name,d.cost);
  if let Some(b)=d.body {
   assert!(b.defense_ability.is_none());assert!(!d.text.to_lowercase().contains("brace"));
   for a in [b.attack_ability,b.passive_ability].into_iter().flatten(){assert_ne!(a.keyword,"AUTO_BRACE");}
   let id=g.new_thing(d.code,1);
   if !g.getSkill(id,Event::Cast).is_empty(){active+=1;assert!(g.get(id,Stat::cast)>0);}
  }
 }
 assert!(active>10);
}

#[test]
fn novices_have_psionic_printed_traits_and_no_paid_activation() {
 for name in ["mg_novice_flame_mage","mg_novice_frost_mage","mg_novice_storm_mage"] {
  let mut g=game();let id=place(&mut g,name,1);
  assert!(g.get(id,Flag::psionic));assert!(g.getSkill(id,Event::Cast).is_empty());assert_eq!(g.get(id,Stat::cast),0);
  let fresh=g.new_thing(code(name),1);assert!(g.get(fresh,Flag::psionic));
 }
}
#[test]
fn rio_and_jason_pay_three_earth_and_do_not_gain_free_hit_riders() {
 let mut g=game();g.get_player_mut(1).quanta=[10;12];
 let rio=place(&mut g,"il_blademaster_rio",1);let jason=place(&mut g,"il_beast_tamer_jason",1);let target=place(&mut g,"il_legion_recruit",2);
 assert!(g.getSkill(rio,Event::Hit).is_empty());assert!(g.getSkill(jason,Event::Hit).is_empty());
 for id in [rio,jason] {assert_eq!(g.get(id,Stat::cast),3);assert_eq!(g.get(id,Stat::castele),4);}
 g.next(1,rio,0,true);assert_eq!(g.get_player(1).quanta[3],7);assert_eq!(g.get(rio,Stat::adrenaline),1);
 g.next(1,jason,target,true);assert_eq!(g.get_player(1).quanta[3],4);assert_eq!(g.get(target,Stat::delayed),1);
 s::refinement::owner_start(&mut g,2);assert_eq!(g.get(rio,Stat::adrenaline),1);
 s::refinement::owner_start(&mut g,1);assert_eq!(g.get(rio,Stat::adrenaline),0);
}
#[test]
fn staffs_grant_and_restore_native_activations_without_recoloring_normal_attacks() {
 for (name,skill,cost,element) in [("mg_flame_staff",Skill::v_firebolt(3),3,6),("mg_storm_staff",Skill::lightning,2,12),("mg_frost_staff",Skill::v_icebolt(2),2,7),("mg_heal_staff",Skill::mend,1,8)] {
  let mut g=game();let id=place(&mut g,"il_empress_rachel",1);let before=g.getSkill(id,Event::Cast).to_vec();let old_cost=g.get(id,Stat::cast);let old_element=g.get(id,Stat::castele);let trace=s::equipment::active_element(&g,id);
  let item=g.new_thing(code(name),1);s::equipment::equip(&mut g,item,id);
  assert_eq!(g.getSkill(id,Event::Cast),&[skill]);assert_eq!(g.get(id,Stat::cast),cost);assert_eq!(g.get(id,Stat::castele),element);assert_eq!(s::equipment::active_element(&g,id),trace);
  s::equipment::detach(&mut g,item);assert_eq!(g.getSkill(id,Event::Cast),&before);assert_eq!(g.get(id,Stat::cast),old_cost);assert_eq!(g.get(id,Stat::castele),old_element);
 }
}
#[test]
fn barrier_expires_after_two_owner_upkeeps_preserving_permanent_traits_and_corset_overlap() {
 let mut g=game();let a=place(&mut g,"il_legion_recruit",1);let b=place(&mut g,"il_legion_recruit",1);let enemy=place(&mut g,"il_legion_recruit",2);g.set(b,Flag::immaterial,true);
 let barrier=s::DEFINITIONS.iter().position(|d|d.source_id=="mg_special_arcane_barrier").unwrap() as i16;let spell=g.new_thing(code("mg_special_arcane_barrier"),1);s::resolve(barrier,&mut g,spell,0);
 assert!(g.get(a,Flag::immaterial));assert!(g.get(b,Flag::immaterial));assert!(!g.get(enemy,Flag::immaterial));
 s::refinement::owner_start(&mut g,2);assert!(g.get(a,Flag::immaterial));s::refinement::owner_start(&mut g,1);assert!(g.get(a,Flag::immaterial));s::refinement::owner_start(&mut g,1);assert!(!g.get(a,Flag::immaterial));assert!(g.get(b,Flag::immaterial));
 let item=g.new_thing(code("tf_enchanted_earth_corset"),1);s::equipment::equip(&mut g,item,a);assert!(g.get(a,Flag::immaterial));s::refinement::immaterial(&mut g,a,2);s::equipment::detach(&mut g,item);assert!(g.get(a,Flag::immaterial));s::refinement::owner_start(&mut g,1);s::refinement::owner_start(&mut g,1);assert!(!g.get(a,Flag::immaterial));
}
#[test]
fn pinned_classic_cards_keep_their_combat_and_rng_in_the_extension_runtime() {
 use etg::game::{GameMove,Phase};
 let mut original=Game::new(1327,CardSet::Original,2,0);let mut extended=Game::new(1327,CardSet::Original,2,0);extended.use_iconic_s25_runtime();
 for g in [&mut original,&mut extended] {
  for owner in 1..=2 {g.set_leader(owner,owner);g.init_player(owner,100,100,6,1,1,1,vec![1600;40]);}
  g.phase=Phase::Play;
  for (owner,card) in [(1,1502),(2,1602),(1,1320),(2,1301)] {let uid=g.new_thing(card,owner);g.addCrea(owner,uid);}
 }
 for _ in 0..6 {
  for g in [&mut original,&mut extended] {g.r#move(GameMove::End(0));}
  assert_eq!(original.turn,extended.turn);assert_eq!(original.winner,extended.winner);
  for owner in 1..=2 {
   assert_eq!(original.get(owner,Stat::hp),extended.get(owner,Stat::hp));assert_eq!(original.get_player(owner).quanta,extended.get_player(owner).quanta);assert_eq!(original.get_player(owner).creatures,extended.get_player(owner).creatures);
  }
  assert_eq!(original.upto(1000000),extended.upto(1000000));
 }
}

#[test]
fn fresh_refined_creatures_are_targetable_and_attack_without_an_extra_sleep_turn() {
 let mut g=game();g.get_player_mut(1).quanta=[30;12];
 let target=g.new_thing(code("il_legion_recruit"),2);
 assert!(s::creatures::spawn(&mut g,target,2));
 assert!(!g.s25.awakening.contains(&target));
 let spell_code=etg::card::OrigSet.data.iter().find(|c|c.name()=="Fire Bolt" && !c.upped()).unwrap().code;
 let spell=g.new_thing(spell_code,1);assert!(g.addCard(1,spell)>=0);
 assert!(g.canactive(spell));assert!(g.can_target(spell,target));
 let hp=g.truehp(target);g.next(1,spell,target,true);
 assert!(g.getIndex(target)<0 || g.truehp(target)<hp);
 let fresh=g.new_thing(code("il_legion_recruit"),1);
 assert!(s::creatures::spawn(&mut g,fresh,1));
 assert!(!g.s25.awakening.contains(&fresh));
 assert_eq!(g.get(fresh,Stat::casts),0); // Preserve Classic's activation readiness.
 let before=g.get(2,Stat::hp);let damage=g.trueatk(fresh);
 s::refinement::attack(&mut g,fresh,&ProcData::default());
 assert_eq!(g.get(2,Stat::hp),before-damage);
 g.set(fresh,Flag::immaterial,true);
 let enemy_spell=g.new_thing(spell_code,2);assert!(g.addCard(2,enemy_spell)>=0);
 assert!(!g.can_target(enemy_spell,fresh)); // Genuine protection still applies.
}

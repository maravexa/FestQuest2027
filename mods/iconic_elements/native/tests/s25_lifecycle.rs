#![cfg(feature = "iconic-s25-development")]
use etg::{
    card::CardSet,
    game::{Game, Kind, Stat},
    iconic_s25::{
        self as s25, actions, creatures,
        equipment::{self as gear,AttackType,DamageElement},
        grave, lifecycle as life, upkeep, Element, Life,
    },
};
fn game() -> Game {
    let mut g = Game::new(73, CardSet::Original, 2, 0);
    g.use_iconic_s25_development();
    for side in 1..=2 {
        g.set_leader(side, side);
        g.init_player(side, 100, 100, 5, 1, 1, 1, vec![1500; 90]);
        g.get_player_mut(side).quanta = [40; 12];
        g.get_player_mut(side).hand = [0; 8];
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


use etg::skill::{Event,Skill};
use iconic_elements_native::backend::NativeEngine;
use serde_json::json;
#[test]
fn recruit_prices_are_captured_before_upkeep_and_survive_later_stance_changes_and_deaths() {
 let mut g=game();let empress=field(&mut g,"il_empress_rachel",1,7);let bone=field(&mut g,"sl_bonehunter_squatch",1,8);
 let recruit=hand(&mut g,"il_legion_recruit",1);let skeleton=hand(&mut g,"sl_skeleton_warrior",1);
 assert_eq!((creatures::cost(&g,recruit),creatures::cost(&g,skeleton)),(1,1),"new carriers do not discount an already running turn");
 s25::owner_start(&mut g,1);assert_eq!((creatures::cost(&g,recruit),creatures::cost(&g,skeleton)),(0,0));
 actions::set_stance(&mut g,empress,false);g.die(bone);assert_eq!((creatures::cost(&g,recruit),creatures::cost(&g,skeleton)),(0,0));
 let corpse=field(&mut g,"sl_skeleton_warrior",1,0);g.die(corpse);assert_eq!(s25::grave_actions::restless_cost(&g,corpse),1);
 s25::owner_start(&mut g,1);assert_eq!((creatures::cost(&g,recruit),creatures::cost(&g,skeleton)),(1,1));assert_eq!(s25::grave_actions::restless_cost(&g,corpse),2);
}
#[test]
fn a_recruiter_that_dies_to_its_upkeep_still_grants_the_captured_turn_price() {
 let mut g=game();let bone=field(&mut g,"sl_bonehunter_squatch",1,7);g.set(bone,Stat::hp,1);s25::apply_stacks(&mut g,bone,Element::Poison,3);
 s25::owner_start(&mut g,1);assert!(grave::contains(&g,bone));let skeleton=hand(&mut g,"sl_skeleton_warrior",1);assert_eq!(creatures::cost(&g,skeleton),0);
}
#[test]
fn bone_armour_observes_any_real_creature_death_once_and_feral_speed_is_friendly_only() {
 let mut g=game();let own=field(&mut g,"sl_bonehunter_squatch",1,7);let enemy=field(&mut g,"sl_bonehunter_squatch",2,7);
 let cat=field(&mut g,"tf_mama_trash_cat",1,0);let foe_cat=field(&mut g,"tf_mama_trash_cat",2,0);let friend=bare(&mut g,1,1);let foe=bare(&mut g,2,1);
 g.die(friend);assert_eq!((life::overshield(&g,own),life::overshield(&g,enemy)),(1,1));assert_eq!((s25::attack_steps(&g,cat),s25::attack_steps(&g,foe_cat)),(2,1));
 g.die(friend);assert_eq!(life::overshield(&g,own),1);g.die(foe);assert_eq!(life::overshield(&g,own),2);assert_eq!(s25::attack_steps(&g,cat),2);assert_eq!(s25::attack_steps(&g,foe_cat),2);
 g.die(own);assert_eq!(life::overshield(&g,own),0);assert_eq!(life::overshield(&g,enemy),3);
}
#[test]
fn a_predeath_bounce_veto_and_hand_discard_do_not_pay_death_buffs() {
 let mut g=game();let bone=field(&mut g,"sl_bonehunter_squatch",1,7);let cat=field(&mut g,"tf_mama_trash_cat",1,0);let victim=bare(&mut g,1,1);g.setSkill(victim,Event::Predeath,&[Skill::bounce]);
 g.die(victim);assert!(!grave::contains(&g,victim));assert_eq!(life::overshield(&g,bone),0);assert_eq!(s25::attack_steps(&g,cat),1);
 let discarded=hand(&mut g,"sl_skeleton_warrior",1);g.die(discarded);assert!(grave::contains(&g,discarded));assert_eq!(life::overshield(&g,bone),0);
}
#[test]
fn overshield_erodes_before_repeating_base_armor_does_not_refill_and_true_damage_bypasses_it() {
 let mut g=game();let wolf=field(&mut g,"tf_armored_wolf",1,0);life::add_shield(&mut g,wolf,2);let hp=g.truehp(wolf);
 gear::attack_damage(&mut g,wolf,1,DamageElement::Magic,AttackType::Spell);assert_eq!(g.truehp(wolf),hp);assert_eq!(life::overshield(&g,wolf),1);
 s25::owner_start(&mut g,1);assert_eq!(life::overshield(&g,wolf),1,"upkeep never refills spent bone armour");
 g.s25_direct_damage(wolf,1);assert_eq!(g.truehp(wolf),hp-1);assert_eq!(life::overshield(&g,wolf),1);
 gear::attack_damage(&mut g,wolf,1,DamageElement::Magic,AttackType::Spell);assert_eq!(life::overshield(&g,wolf),0);assert_eq!(g.truehp(wolf),hp-1);
}
#[test]
fn ward_converts_before_armor_or_direct_damage_and_only_living_can_use_it() {
 for (kind,ordinary,direct) in [(Life::Living,6,4),(Life::Undead,5,2),(Life::Mech,5,2)] {
  let mut g=game();let witch=field(&mut g,"tf_earth_witch_kat",1,7);s25::set_life(&mut g,witch,kind);
  gear::attack_damage(&mut g,witch,3,DamageElement::Magic,AttackType::Spell);assert_eq!(g.truehp(witch),ordinary,"life={kind:?}");
  let mut g=game();let witch=field(&mut g,"tf_earth_witch_kat",1,7);s25::set_life(&mut g,witch,kind);g.s25_direct_damage(witch,3);assert_eq!(g.truehp(witch),direct,"life={kind:?}");
 }
 let mut g=game();let witch=field(&mut g,"tf_oak_witch_hannah",1,7);gear::attack_damage(&mut g,witch,1,DamageElement::Magic,AttackType::Spell);assert_eq!((g.truehp(witch),s25::overheal_value(&g,witch)),(6,1),"a fully converted hit can grow even when base armor would have blocked it");
}
#[test]
fn fire_blocked_ward_and_reaper_healing_never_reappears_as_missing_hp_overflow() {
 let mut g=game();let witch=field(&mut g,"tf_oak_witch_hannah",1,7);g.set(witch,Stat::hp,3);std::rc::Rc::make_mut(&mut g.s25).suppression.push((witch,2));
 g.s25_direct_damage(witch,2);assert_eq!((g.truehp(witch),s25::overheal_value(&g,witch)),(2,0));
 let vampire=field(&mut g,"sl_minor_vampire",1,0);g.set(vampire,Stat::hp,1);std::rc::Rc::make_mut(&mut g.s25).suppression.push((vampire,1));life::primary_kill(&mut g,vampire);assert_eq!((g.truehp(vampire),s25::overheal_value(&g,vampire)),(1,0));
}
#[test]
fn lifesteal_is_one_fixed_proc_on_real_shield_or_hp_damage_not_on_undead_or_a_fully_converted_hit() {
 for target_life in [Life::Living,Life::Mech,Life::Undead] {
  let mut g=game();let hound=field(&mut g,"sl_luna_bloodhound",1,7);actions::set_stance(&mut g,hound,false);g.set(hound,Stat::hp,3);let target=bare(&mut g,2,0);s25::set_life(&mut g,target,target_life);
  g.next(8,hound,target,true);assert_eq!(g.truehp(hound),if target_life==Life::Undead{3}else{4});
 }
 let mut g=game();let hound=field(&mut g,"sl_luna_bloodhound",1,7);actions::set_stance(&mut g,hound,false);g.set(hound,Stat::hp,3);g.set(hound,Stat::atk,-3);assert_eq!(g.trueatk(hound),1);let witch=field(&mut g,"tf_earth_witch_kat",2,7);g.next(8,hound,witch,true);assert_eq!(g.truehp(hound),3,"one damage entirely converted by the ward did not hurt shield or HP");
}
#[test]
fn bloodlust_and_reaper_pay_once_for_a_primary_kill_and_bloodlust_identity_survives_recall_and_raise() {
 let mut g=game();let beast=field(&mut g,"tf_wild_beast_crispy",1,7);actions::set_stance(&mut g,beast,false);let target=bare(&mut g,2,0);g.set(target,Stat::hp,1);let before=g.get(beast,Stat::atk);
 g.next(8,beast,target,true);assert_eq!(g.get(beast,Stat::atk),before+1);assert_eq!(life::permanent_attack(&g,beast),1);
 play(&mut g,"mg_special_recall",beast);assert_eq!(g.get(beast,Stat::atk),creatures::profile(&g,beast).unwrap().attack+1);
 g.next(1,beast,0,true);g.die(beast);assert!(grave::raise(&mut g,1,beast,Life::Living));assert_eq!(g.get(beast,Stat::atk),creatures::profile(&g,beast).unwrap().attack+1);
 let mut g=game();let vampire=field(&mut g,"sl_minor_vampire",1,0);actions::set_stance(&mut g,vampire,false);g.set(vampire,Stat::hp,1);let target=bare(&mut g,2,0);g.set(target,Stat::hp,1);g.next(8,vampire,target,true);assert_eq!(g.truehp(vampire),2,"Undead reaper restores without ordinary Heal reversal");
}
#[test]
fn kill_shield_is_an_eroding_buffer_and_dead_attackers_receive_no_kill_rewards() {
 let mut g=game();let wolf=field(&mut g,"tf_armored_wolf",1,0);actions::set_stance(&mut g,wolf,false);let target=bare(&mut g,2,0);g.set(target,Stat::hp,1);g.next(8,wolf,target,true);assert_eq!(life::overshield(&g,wolf),2);
 g.die(wolf);life::primary_kill(&mut g,wolf);assert_eq!(life::overshield(&g,wolf),0);
}
#[test]
fn a_landed_bite_turns_only_living_enemies_undead_and_clears_their_immune_pips_without_editing_definitions() {
 let mut g=game();let vampire=field(&mut g,"sl_minor_vampire",1,0);actions::set_stance(&mut g,vampire,false);let target=bare(&mut g,2,0);s25::apply_stacks(&mut g,target,Element::Poison,2);s25::apply_stacks(&mut g,target,Element::Bleed,2);
 g.next(8,vampire,target,true);assert!(s25::life(&g,target)==Life::Undead);assert_eq!((s25::stacks(&g,target,Element::Poison),s25::stacks(&g,target,Element::Bleed)),(0,0));let fresh=bare(&mut g,2,1);assert!(s25::life(&g,fresh)==Life::Living);
}
#[test]
fn herdstrike_freezes_its_hp_term_when_first_used_but_metadata_stays_live_and_cap_does_not_grant_extra_actions() {
 for hp in [3,200] {
  let mut g=game();let herd=field(&mut g,"tf_trashcat_litter",1,0);actions::set_stance(&mut g,herd,false);g.set(herd,Stat::hp,hp);g.set(herd,Stat::maxhp,hp);let guard=field(&mut g,"il_royal_guard",2,7);g.set(guard,Stat::atk,1);
  let budget=(hp+1).min(100);g.next(8,herd,guard,true);assert_eq!(g.truehp(herd),hp-1);assert_eq!(actions::remaining(&g,herd),budget-1);assert_eq!(s25::attack_steps(&g,herd),hp.min(100));
  s25::owner_start(&mut g,1);assert!(!g.s25.herd_budgets.iter().any(|r|r.0==herd));
 }
}
#[test]
fn defense_banking_holds_automatically_and_take_root_uses_only_unspent_available_actions_before_stun_decays() {
 let mut g=game();let witch=field(&mut g,"tf_earth_witch_kat",1,7);let enemy=bare(&mut g,2,0);assert!(actions::automatic_target(&g,witch).is_none());let before=g.truehp(witch);g.next(0,0,0,true);assert_eq!(g.truehp(witch),before+1);assert_eq!(actions::spent(&g,witch),0);assert_eq!(g.truehp(enemy),30);
 let mut g=game();let witch=field(&mut g,"tf_oak_witch_hannah",1,7);g.delay(witch,1);g.next(0,0,0,true);assert_eq!(s25::overheal_value(&g,witch),0,"stun consumed the only sub-turn before its END decay");
 let mut g=game();let witch=field(&mut g,"tf_oak_witch_hannah",1,7);play(&mut g,"tf_stamina_potion",witch);let enemy=bare(&mut g,2,0);g.next(8,witch,enemy,true);g.next(0,0,0,true);assert_eq!(s25::overheal_value(&g,witch),1,"one of two actions was banked");
}
#[test]
fn multiply_banks_only_a_whole_unspent_defense_turn_and_next_owner_upkeep_consumes_it_once() {
 let mut g=game();let deer=field(&mut g,"tf_deer_herd",1,0);g.next(0,0,0,true);assert_eq!(g.s25.multiply.iter().find(|r|r.0==deer).map(|r|r.1),Some(1));assert_eq!(g.truehp(deer),3);g.next(0,0,0,true);assert_eq!(g.truehp(deer),4);assert!(!g.s25.multiply.iter().any(|r|r.0==deer));
 let mut g=game();let deer=field(&mut g,"tf_deer_herd",1,0);let enemy=bare(&mut g,2,0);g.next(8,deer,enemy,true);g.next(0,0,0,true);assert!(!g.s25.multiply.iter().any(|r|r.0==deer));
}
#[test]
fn passive_growth_runs_before_team_mending_and_corpse_returns_clear_all_accrual_buffers() {
 let mut g=game();let litter=field(&mut g,"tf_trashcat_litter",1,0);g.set(litter,Stat::hp,2);field(&mut g,"bc_minstrel_libby",1,7);upkeep::owner_start(&mut g,1);assert_eq!((g.truehp(litter),s25::overheal_value(&g,litter)),(3,1),"growth reaches printed HP before mending, so mending cannot refill its surplus");
 life::add_shield(&mut g,litter,2);g.die(litter);assert!(grave::raise(&mut g,1,litter,Life::Living));assert_eq!((life::overshield(&g,litter),s25::overheal_value(&g,litter)),(0,0));
}
#[test]
fn lifecycle_commands_keep_observation_rng_and_copy_on_write_equal() {
 let mut g=game();let beast=field(&mut g,"tf_wild_beast_crispy",1,7);actions::set_stance(&mut g,beast,false);field(&mut g,"sl_bonehunter_squatch",1,8);let target=bare(&mut g,2,0);g.set(target,Stat::hp,1);let original=g.clonegame();let hash=original.hash();let mut quiet=g.clonegame();
 g.next(8,beast,target,true);quiet.next(8,beast,target,false);g.next(0,0,0,true);quiet.next(0,0,0,false);assert_eq!(g.hash(),quiet.hash());assert_eq!(g.next32(),quiet.next32());assert_eq!(original.hash(),hash);
}
#[test]
fn ward_preview_resolves_on_a_clone_and_keeps_original_revision_observations_and_hp_unchanged() {
 let mut e=NativeEngine::default();let code=code("tf_earth_witch_kat");assert_eq!(e.request(json!({"cmd":"start","catalog_id":"iconic_s25_development_v1","decks":[vec![code;40],vec![code;40]],"marks":[3,3],"seed":73,"starting_side":0}))["ok"],true);let spawned=e.request(json!({"cmd":"sandbox","operation":"spawn","side":0,"zone":"creature","slot":7,"code":code}));let uid=spawned["state"]["players"][0]["creatures"][0]["uid"].clone();let before=e.request(json!({"cmd":"state"}));let preview=e.request(json!({"cmd":"s25_preview_damage","target_uid":uid,"amount":1,"element":"MAGIC","attack_type":"SPELL"}));assert_eq!(preview["hp_after"],6);assert_eq!(preview["overheal_after"],1);assert_eq!(e.request(json!({"cmd":"state"})),before);
}

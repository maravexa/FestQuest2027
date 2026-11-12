//! Sealed-season adaptations built on Original combat and status contracts.
use super::{Element, creatures, equipment};
use crate::{
	game::{Flag, Fx, Game, Kind, Stat},
	skill::{Event, ProcData, Skill},
};
use alloc::rc::Rc;
pub fn enabled(g: &Game) -> bool {
	core::ptr::eq(g.get_cards().data, super::SEALED_SET.data)
}
pub fn spawn(g: &mut Game, id: i16) {
 if super::definition(g.get(id,Stat::card)).is_some_and(|d|d.source_id.starts_with("mg_novice_")) {g.set(id,Flag::psionic,true);}
	if creatures::own_keyword(g, id, "HASTE") > 0 {
		g.set(id, Stat::casts, 1);
	}
	if creatures::own_keyword(g, id, "LAUNCHER") > 0 {
		g.set(id, Stat::cast, 2);
		g.set(id, Stat::castele, 4);
	}
	if creatures::own_keyword(g, id, "MOMENTUM") > 0 {
		g.set(id, Flag::momentum, true);
	}
	if creatures::own_keyword(g, id, "RECYCLE") > 0 {
		g.addskills(id, Event::Destroy, &[Skill::salvage]);
	}
}
pub fn hit(g: &mut Game, id: i16, target: i16) {
	equipment::on_hit(g, id, target, false);
	super::special_actions::hit_riders(g, id, target);
}
pub fn player_burn(g: &mut Game, owner: i16) {
	let count = super::stacks(g, owner, Element::Fire);
	if count > 0 {
		g.s25_direct_damage(owner, count);
		let state = Rc::make_mut(&mut g.s25);
		for a in state.ailments.iter_mut().filter(|a| a.target == owner && a.element == Element::Fire) {
			a.stacks -= 1;
		}
		state.ailments.retain(|a| a.stacks > 0);
	}
}
pub fn attack(g: &mut Game, id: i16, data: &ProcData) {
	if g.s25.awakening.contains(&id) {
		g.set(id, Stat::casts, 0);
		return;
	}
	if equipment::active_element(g, id) == equipment::DamageElement::Heal {
		// Healing is an explicit paid activation; upkeep only advances its statuses.
		g.maybeDecrStatus(id, Stat::frozen);
		g.maybeDecrStatus(id, Stat::delayed);
	} else {
		g.v_attack(id, data);
	}
}
pub fn catapult(g: &mut Game, actor: i16, payload: i16) {
	assert!(g.spend(g.get_owner(actor), 4, 2));
	super::actions::spend(g, actor);
    g.set(actor,Stat::casts,0);
	if creatures::own_keyword(g, payload, "LAUNCHABLE") == 0 {
		Skill::catapult.proc(g, actor, payload, &mut ProcData::default());
		return;
	}
	// Original's exact payload formula and carried statuses, preserving this payload.
	let foe = g.get_foe(g.get_owner(actor));
	let hp = g.truehp(payload).max(0);
	let frozen = g.get(payload, Stat::frozen);
	let poison = g.get(payload, Stat::poison);
	g.fx(payload, Fx::Catapult);
	g.fx(payload, Fx::EndPos(foe));
	g.dmg(foe, (hp * (if frozen != 0 { 151 } else { 101 }) + 99) / (hp + 100));
	g.poison(foe, poison);
	if frozen != 0 {
		g.freeze(foe, 3);
	}
}

/// Card-local Precognition is a partial reveal; player Precognition reveals the whole hand.
/// Cloak suppresses both. Neither client input nor remembered card names grants visibility.
pub fn hand_visible(g: &Game, viewer: i16, uid: i16) -> bool {
	if !g.has_id(uid) || !g.has_id(viewer) {
		return false;
	}
	let owner = g.get_owner(uid);
	g.get_player(owner).hand.contains(&uid)
		&& (viewer == owner
			|| !g.is_cloaked(owner)
				&& (g.get(viewer, Flag::precognition) || g.get(uid, Flag::precognition)))
}
pub fn can_choose_pickpocket(g: &Game, actor: i16, target: i16) -> bool {
	enabled(g)
		&& g.winner == 0
		&& g.phase == crate::game::Phase::Play
		&& g.has_id(actor)
		&& creatures::live(g, actor)
		&& g.get_owner(actor) == g.turn
		&& super::actions::ready(g, actor)
        && g.get(actor,Stat::casts)>0 && g.canspend(g.turn,g.get(actor,Stat::castele),g.get(actor,Stat::cast))
		&& creatures::own_keyword(g, actor, "PICKPOCKET") > 0
		&& g.get_player(g.turn).hand_len() < 8
		&& g.get_player(g.get_foe(g.turn)).hand_len() > 0
		&& (target == 0 || g.get_player(g.get_foe(g.turn)).hand.contains(&target))
}
pub fn choose_pickpocket(g: &mut Game, actor: i16, target: i16) {
	assert!(can_choose_pickpocket(g, actor, target));
	let target = if target != 0 && hand_visible(g, g.turn, target) { target } else { 0 };
	let epoch = if target == 0 { 0 } else { super::incarnation(g, target) };
	let state = Rc::make_mut(&mut g.s25);
	state.pickpocket_choices.retain(|r| r.0 != actor);
	state.pickpocket_choices.push((actor, target, epoch));
    let owner=g.get_owner(actor);assert!(g.spend(owner,g.get(actor,Stat::castele),g.get(actor,Stat::cast)));
    g.set(actor,Stat::casts,0);super::actions::spend(g,actor);steal_hand(g,actor);
}
pub fn steal_hand(g: &mut Game, actor: i16) {
	let chance = creatures::own_keyword(g, actor, "PICKPOCKET");
	let owner = g.get_owner(actor);
	let enemy = g.get_foe(owner);
	let choices: alloc::vec::Vec<_> =
		g.get_player(enemy).hand.into_iter().filter(|uid| *uid != 0).collect();
	if chance <= 0
		|| g.get_player(owner).hand_len() >= 8
		|| choices.is_empty()
	{
		return;
	}
	let selected = g.s25.pickpocket_choices.iter().find(|r| r.0 == actor).copied();
	let selected = selected.filter(|r| {
		r.1 != 0
			&& choices.contains(&r.1)
			&& super::incarnation(g, r.1) == r.2
			&& hand_visible(g, owner, r.1)
	});
	let uid = selected.map(|r| r.1).unwrap_or_else(|| choices[g.upto(choices.len() as u32) as usize]);
	Rc::make_mut(&mut g.s25).pickpocket_choices.retain(|r| r.0 != actor);
	g.remove(uid);
	g.set_owner(uid, owner);
	g.addCard(owner, uid);
}

/// A lease belongs to an incarnation, and expires at an owner upkeep. Existing traits survive.
#[derive(Clone,Hash)]
pub struct Lease {uid:i16,birth:u64,owner:i16,left:u8,adrenaline:bool,prior:i16}
pub fn immaterial(g:&mut Game,id:i16,turns:u8) {
 if let Some(lease)=Rc::make_mut(&mut g.s25).leases.iter_mut().find(|l|l.uid==id && !l.adrenaline) {lease.left=lease.left.max(turns);}
 else {let lease=Lease{uid:id,birth:super::incarnation(g,id),owner:g.get_owner(id),left:turns,adrenaline:false,prior:base_immaterial(g,id) as i16};Rc::make_mut(&mut g.s25).leases.push(lease);}
 g.set(id,Flag::immaterial,true);
}
pub fn adrenaline(g:&mut Game,id:i16) {
 if !g.s25.leases.iter().any(|l|l.uid==id && l.adrenaline) {let lease=Lease{uid:id,birth:super::incarnation(g,id),owner:g.get_owner(id),left:1,adrenaline:true,prior:g.get(id,Stat::adrenaline)};Rc::make_mut(&mut g.s25).leases.push(lease);}
 g.set(id,Stat::adrenaline,1);
}
pub fn owner_start(g:&mut Game,owner:i16) {
 for lease in Rc::make_mut(&mut g.s25).leases.iter_mut().filter(|l|l.owner==owner) {lease.left=lease.left.saturating_sub(1);}
 let expired:alloc::vec::Vec<_>=g.s25.leases.iter().filter(|l|l.left==0).cloned().collect();
 Rc::make_mut(&mut g.s25).leases.retain(|l|l.left>0);
 for l in expired {if g.has_id(l.uid) && super::incarnation(g,l.uid)==l.birth {
  if l.adrenaline {g.set(l.uid,Stat::adrenaline,l.prior);}
  else {g.set(l.uid,Flag::immaterial,l.prior!=0 || equipment::corset(g,l.uid));}
 }}
}

impl Lease {pub fn is_immaterial(&self,id:i16)->bool {self.uid==id && !self.adrenaline && self.left>0}}

pub fn base_immaterial(g:&Game,id:i16)->bool {
 if let Some(l)=g.s25.leases.iter().find(|l|l.uid==id && !l.adrenaline) {return l.prior!=0;}
 if let Some(a)=g.s25.attachments.iter().find(|a|a.holder==id && equipment::is_corset(g,a.uid)) {return a.prior_immaterial;}
 g.get(id,Flag::immaterial)
}

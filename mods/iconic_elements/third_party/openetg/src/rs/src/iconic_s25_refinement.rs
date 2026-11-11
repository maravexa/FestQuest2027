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
pub fn recruit(g: &mut Game, owner: i16) {
	let sources = g.get_player(owner).creatures;
	for actor in sources.into_iter().filter(|id| *id != 0) {
		for (key, name) in
			[("RECRUIT_SKELETON", "sl_skeleton_warrior"), ("RECRUIT_IMPERIAL", "il_legion_recruit")]
		{
			if creatures::own_keyword(g, actor, key) <= 0 || !creatures::live(g, actor) {
				continue;
			}
			if let Some(d) = super::DEFINITIONS.iter().find(|d| d.source_id == name) {
				if g.get_player(owner).creatures.contains(&0) {
					let uid = g.new_thing(d.code, owner);
					creatures::spawn(g, uid, owner);
				}
			}
		}
	}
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
		if super::actions::ready(g, id) {
			let owner = g.get_owner(id);
			let target = super::actions::automatic_target(g, id).or_else(|| {
				if g.get(owner, Stat::hp) < g.get(owner, Stat::maxhp) { Some(owner) } else { None }
			});
			if let Some(target) = target {
				super::actions::attack(g, id, target);
			}
		}
		g.maybeDecrStatus(id, Stat::frozen);
		g.maybeDecrStatus(id, Stat::delayed);
	} else {
		g.v_attack(id, data);
	}
}
pub fn catapult(g: &mut Game, actor: i16, payload: i16) {
	assert!(g.spend(g.get_owner(actor), 4, 2));
	super::actions::spend(g, actor);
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
		|| g.upto(100) >= chance as u32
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

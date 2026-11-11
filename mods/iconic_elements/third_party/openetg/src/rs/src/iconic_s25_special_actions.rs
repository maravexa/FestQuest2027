//! Source explicit choices and the final creature hit/turn roles. No scripted effects.
use super::{Life, SourceClass, actions, creatures, equipment as gear, grave, lifecycle};
use crate::game::{Game, Stat};
use alloc::{rc::Rc, vec::Vec};
pub fn woven(g: &Game, id: i16) -> bool {
	g.s25.weaving.contains(&id)
}
pub fn owner_start(g: &mut Game, owner: i16) {
	let ids = g.get_player(owner).creatures;
	let choices: Vec<_> =
		g.s25.launch_choices.iter().filter(|r| g.get_owner(r.0) == owner).map(|r| r.0).collect();
	let state = Rc::make_mut(&mut g.s25);
	state.weaving.retain(|id| !ids.contains(id));
	state.launch_choices.retain(|r| !choices.contains(&r.0));
	state.disable_choices.retain(|r| !ids.contains(&r.0));
 state.pickpocket_choices.retain(|r| !ids.contains(&r.0));
	for id in ids.into_iter().filter(|id| *id != 0) {
		let n = creatures::own_keyword(g, id, "DOUBLE_ABILITY");
		if creatures::live(g, id) && n > 0 && g.upto(100) < n as u32 {
			Rc::make_mut(&mut g.s25).weaving.push(id);
		}
	}
}
/// Standing drain consumes fresh mark income only; a bank and temporary grants are untouched.
pub fn fresh_income(g: &Game, owner: i16, amount: i16) -> i16 {
	let tax: i16 = (1..=g.players_len())
		.filter(|side| *side != owner)
		.flat_map(|side| g.get_player(side).creatures)
		.filter(|id| creatures::live(g, *id))
		.map(|id| creatures::own_keyword(g, id, "SP_DRAIN"))
		.sum();
	(amount - tax).max(0)
}
pub fn raise_cost(g: &Game, target: i16) -> i16 {
    if super::refinement::enabled(g){return 3;}
	(g.get(target, Stat::cost) - 1).max(0)
}
pub fn can_raise(g: &Game, actor: i16, target: i16) -> bool {
	actions::ready(g, actor)
        && (!super::refinement::enabled(g) || g.get(actor,Stat::casts)>0)
		&& creatures::own_keyword(g, actor, "RAISE_DEAD") > 0
		&& grave::contains(g, target)
		&& matches!(grave::class(g, target), SourceClass::Minion | SourceClass::Icon)
		&& grave::open_slot(g, g.turn, target).is_some()
		&& g.canspend(g.turn, g.get(actor, Stat::costele), raise_cost(g, target))
}
pub fn raise(g: &mut Game, actor: i16, target: i16) {
	if !can_raise(g, actor, target) {
		return;
	}
	let owner = g.turn;
	let cost = raise_cost(g, target);
	let element = g.get(actor, Stat::costele);
	if g.spend(owner, element, cost) {
		actions::spend(g, actor);
        if super::refinement::enabled(g){g.set(actor,Stat::casts,0);}
		assert!(grave::raise(g, owner, target, Life::Undead));
	}
}
pub fn can_choose_launch(g: &Game, actor: i16, payload: i16) -> bool {
	actions::ready(g, actor)
		&& creatures::own_keyword(g, actor, "LAUNCHER") > 0
		&& creatures::live(g, payload)
		&& actor != payload
		&& g.get_owner(actor) == g.get_owner(payload)
		&& (creatures::own_keyword(g, payload, "LAUNCHABLE") > 0 || super::targetable(g, actor, payload))
}
pub fn choose_launch(g: &mut Game, actor: i16, payload: i16) {
	if !can_choose_launch(g, actor, payload) {
		return;
	}
	let epoch = super::incarnation(g, payload);
	let s = Rc::make_mut(&mut g.s25);
	s.launch_choices.retain(|r| r.0 != actor);
	s.launch_choices.push((actor, payload, epoch));
}
pub fn launch_payload(g: &Game, actor: i16) -> Option<i16> {
	g.s25.launch_choices.iter().find(|r| r.0 == actor && super::incarnation(g, r.1) == r.2).map(|r| r.1)
}
pub fn can_launch(g: &Game, actor: i16, target: i16) -> bool {
 if super::refinement::enabled(g){return g.get(actor,Stat::casts)>0 && g.canspend(g.get_owner(actor),4,2) && target==g.get_foe(g.get_owner(actor)) && launch_payload(g,actor).is_some_and(|p|can_choose_launch(g,actor,p));}
	launch_payload(g, actor).is_some_and(|payload| can_choose_launch(g, actor, payload))
		&& actions::can_attack(g, actor, target)
		&& g.get_owner(actor) != g.get_owner(target)
}
pub fn launch(g: &mut Game, actor: i16, target: i16) {
	if !can_launch(g, actor, target) {
		return;
	}
	let payload = launch_payload(g, actor).unwrap();
 if super::refinement::enabled(g){Rc::make_mut(&mut g.s25).launch_choices.retain(|r|r.0!=actor);super::refinement::catapult(g,actor,payload);return;}
	let hp = g.truehp(payload);
	let recoil = creatures::own_keyword(g, actor, "LAUNCHER").max(2);
	Rc::make_mut(&mut g.s25).launch_choices.retain(|r| r.0 != actor);
	// Source LAUNCHABLE is an actual keyword, not an inference from a description.
	if creatures::own_keyword(g, payload, "LAUNCHABLE") == 0 {
		g.die(payload);
	}
	g.incrAtk(actor, hp);
	actions::attack(g, actor, target);
	g.incrAtk(actor, -hp);
	if creatures::live(g, actor) {
		let already = creatures::own_keyword(g, actor, "RECOIL");
		g.delay(actor, (recoil - already).max(0));
	}
}
pub fn can_choose_disable(g: &Game, actor: i16, item: i16) -> bool {
	if !actions::ready(g, actor) || creatures::own_keyword(g, actor, "DISABLE_GEAR") == 0 {
		return false;
	}
	if item == 0 {
		return true;
	}
	let mut view = g.clonegame();
	Rc::make_mut(&mut view.s25).disable_choices.retain(|r| r.0 != actor);
	g.s25.attachments.iter().any(|a| {
		a.uid == item
			&& gear::spec(g, item).is_some_and(|s| s.slot != gear::Slot::Potion)
			&& g.get_owner(a.holder) != g.get_owner(actor)
			&& actions::can_attack(&view, actor, a.holder)
	})
}
pub fn choose_disable(g: &mut Game, actor: i16, item: i16) {
	if !can_choose_disable(g, actor, item) {
		return;
	}
	let s = Rc::make_mut(&mut g.s25);
	s.disable_choices.retain(|r| r.0 != actor);
	if item != 0 {
		s.disable_choices.push((actor, item));
	}
}
pub fn disable_choice_valid(g: &Game, actor: i16, target: i16) -> bool {
	g.s25
		.disable_choices
		.iter()
		.find(|r| r.0 == actor)
		.is_none_or(|r| gear::pieces(g, target, true).contains(&r.1))
}
fn best_piece(g: &Game, items: &[i16]) -> Option<i16> {
	items.iter().copied().max_by_key(|id| {
		let s = gear::spec(g, *id).unwrap();
		(
			g.get(*id, Stat::cost)
				+ 2 * (s.damage_modifier.abs() + s.armor.abs() + s.health_modifier.abs() + s.speed.abs())
				+ if s.keyword.is_empty() { 0 } else { 4 },
			-(items.iter().position(|x| x == id).unwrap() as i16),
		)
	})
}
pub fn recoil(g: &mut Game, actor: i16) {
	let n = creatures::own_keyword(g, actor, "RECOIL");
	if n > 0 {
		g.delay(actor, n);
	}
}
pub fn cleanse_hit(g: &mut Game, actor: i16, target: i16) -> bool {
	let Some(a) = creatures::active(g, actor).filter(|a| a.keyword == "CLEANSE") else {
		return false;
	};
	let mut left =
		if a.keyword_value >= 0 { a.keyword_value } else { 1 } * if woven(g, actor) { 2 } else { 1 };
	// Ailments preserve insertion order, the source's stable stack-key order.
	let s = Rc::make_mut(&mut g.s25);
	for a in s.ailments.iter_mut().filter(|a| a.target == target) {
		let take = left.min(a.stacks);
		a.stacks -= take;
		left -= take;
	}
	s.ailments.retain(|a| a.stacks > 0);
	true
}
pub fn dispel(g: &mut Game, target: i16) {
	let hp = g.get(target, Stat::hp);
	gear::discard_all(g, target, false);
	let p = creatures::profile(g, target).copied();
	let mut printed = g.clonegame();
	printed.reset_card(target);
	let attack = p.map(|p| p.attack).unwrap_or_else(|| printed.get(target, Stat::atk));
	let maxhp = p.map(|p| p.hp).unwrap_or_else(|| printed.get(target, Stat::maxhp));
	let s = Rc::make_mut(&mut g.s25);
	s.buffs.retain(|b| b.target != target);
	s.overheal.retain(|r| r.0 != target);
	s.overshield.retain(|r| r.0 != target);
	s.kill_attack.retain(|r| r.0 != target);
	s.suppression.retain(|r| r.0 != target);
	s.frost_flags.retain(|id| *id != target);
	g.set(target, Stat::atk, attack);
	g.set(target, Stat::maxhp, maxhp);
	g.set(target, Stat::hp, hp.min(maxhp));
	g.set(target, Stat::frozen, 0);
	g.set(target, Stat::delayed, 0);
}
pub fn hit_riders(g: &mut Game, actor: i16, target: i16) {
	if creatures::active(g, actor).is_some_and(|a| a.keyword == "DISPEL") {
		dispel(g, target);
	}
	let mut items = gear::pieces(g, target, true);
	let chosen = g.s25.disable_choices.iter().find(|r| r.0 == actor).map(|r| r.1);
	Rc::make_mut(&mut g.s25).disable_choices.retain(|r| r.0 != actor);
	for index in 0..creatures::own_keyword(g, actor, "DISABLE_GEAR").min(items.len() as i16) {
		let item =
			if index == 0 { chosen.or_else(|| best_piece(g, &items)) } else { best_piece(g, &items) }
				.unwrap();
		items.retain(|x| *x != item);
		gear::discard(g, item);
	}
 let chance = creatures::own_keyword(g, actor, "PICKPOCKET");
 if super::refinement::enabled(g){return;}

	if chance > 0 && g.upto(100) < chance as u32 {
		let items = gear::pieces(g, target, true);
		if !items.is_empty() {
			let uid = items[g.upto(items.len() as u32) as usize];
			gear::detach(g, uid);
			let owner = g.get_owner(actor);
			g.set_owner(uid, owner);
			if g.addCard(owner, uid) < 0 {
				grave::record(g, uid);
			} else {
				grave::forget_live(g, uid);
			}
		}
	}
}
pub fn soul_trap(g: &mut Game, actor: i16, cost: i16) {
	if creatures::live(g, actor) && creatures::own_keyword(g, actor, "SOUL_TRAP") > 0 && cost > 0 {
		g.spend(g.get_owner(actor), g.get(actor, Stat::costele), -cost);
	}
}
pub fn momentum_capture(g: &Game, actor: i16, target: i16) -> Vec<(i16, u64)> {
 if super::refinement::enabled(g){return Vec::new();}
	if creatures::own_keyword(g, actor, "MOMENTUM") == 0
		|| g.getIndex(target) < 0
		|| g.getIndex(target) >= 7
	{
		return Vec::new();
	}
	let (_, col) = super::slot_position(g.getIndex(target) as usize);
	// Native back ranks straddle the front; choose one eligible body in the same column.
	g.get_player(g.get_owner(target))
		.creatures
		.into_iter()
		.filter(|uid| {
			*uid != 0
				&& g.getIndex(*uid) >= 7
				&& super::slot_position(g.getIndex(*uid) as usize).1 == col
				&& super::collateral_targetable(g, actor, *uid)
		})
		.map(|uid| (uid, super::incarnation(g, uid)))
		.collect()
}
pub fn momentum(
	g: &mut Game,
	actor: i16,
	targets: &[(i16, u64)],
	overkill: i16,
	e: gear::DamageElement,
	t: gear::AttackType,
) {
	if overkill <= 0 || !creatures::live(g, actor) {
		return;
	}
	let valid: Vec<_> = targets
		.iter()
		.copied()
		.filter(|(id, epoch)| {
			creatures::live(g, *id)
				&& super::incarnation(g, *id) == *epoch
				&& super::collateral_targetable(g, actor, *id)
		})
		.collect();
	if valid.is_empty() {
		return;
	}
	let (id, _) = if valid.len() == 1 { valid[0] } else { valid[g.upto(valid.len() as u32) as usize] };
	if super::roll_dodge(g, id) {
		return;
	}
	let amount = (overkill - if gear::keyword(g, id, "PARRY") > 0 { 2 } else { 0 }).max(0);
	gear::pending_attack_damage(g, id, amount, e, t);
	if g.truehp(id) <= 0 {
		g.die(id);
		if grave::contains(g, id) && creatures::live(g, actor) {
			lifecycle::add_shield(g, actor, creatures::own_keyword(g, actor, "OVERSHIELD_ON_KILL"));
		}
	}
}

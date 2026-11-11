//! Source life/death accruals and captured turn-boundary contracts.
use super::{actions, creatures, grave, BuffKind, Life, SourceClass};
use crate::game::{Game, Stat};
use alloc::{rc::Rc, vec::Vec};
#[derive(Clone, Copy, PartialEq, Eq, Hash)]
pub enum CostScope {
	ImperialMinion,
	SkeletonMinion,
	Gear,
}
pub fn cost(game: &Game, id: i16) -> i16 {
	let base = game.get(id, Stat::cost);
	let owner = game.get_owner(id);
	let scope = if super::definition(game.get(id, Stat::card)).is_some_and(|d| d.gear.is_some()) {
		Some(CostScope::Gear)
	} else if grave::class(game, id) == SourceClass::Minion {
		creatures::profile(game, id).and_then(|p| {
			if p.faction == "IMPERIAL_LEGION" {
				Some(CostScope::ImperialMinion)
			} else if p.subclass.eq_ignore_ascii_case("Skeleton") {
				Some(CostScope::SkeletonMinion)
			} else {
				None
			}
		})
	} else {
		None
	};
	(base
		- scope
			.map(|scope| {
				game.s25
					.cost_scopes
					.iter()
					.filter(|r| r.0 == owner && r.1 == scope)
					.map(|r| r.2)
					.sum::<i16>()
			})
			.unwrap_or(0))
	.max(0)
}
pub fn owner_start(game: &mut Game, owner: i16) {
	let owned: Vec<_> =
		game.s25.herd_budgets.iter().filter(|r| game.get_owner(r.0) == owner).map(|r| r.0).collect();
	Rc::make_mut(&mut game.s25).herd_budgets.retain(|r| !owned.contains(&r.0));
	let rows: Vec<_> = [
		("RECRUIT_IMPERIAL", CostScope::ImperialMinion),
		("RECRUIT_SKELETON", CostScope::SkeletonMinion),
		("SP_COST_REDUCTION_GEAR", CostScope::Gear),
	]
	.into_iter()
	.filter_map(|(key, scope)| {
  if super::refinement::enabled(game) && key!="SP_COST_REDUCTION_GEAR" {return None;}
		let amount = game
			.get_player(owner)
			.creatures
			.into_iter()
			.filter(|id| creatures::live(game, *id))
			.map(|id| creatures::own_keyword(game, id, key))
			.sum::<i16>();
		if amount > 0 {
			Some((owner, scope, amount))
		} else {
			None
		}
	})
	.collect();
	let state = Rc::make_mut(&mut game.s25);
	state.cost_scopes.retain(|r| r.0 != owner);
	state.cost_scopes.extend(rows);
}
pub fn overshield(game: &Game, id: i16) -> i16 {
	game.s25.overshield.iter().find(|r| r.0 == id).map(|r| r.1).unwrap_or(0)
}
pub fn add_shield(game: &mut Game, id: i16, amount: i16) {
	if amount <= 0 || !creatures::live(game, id) {
		return;
	}
	let state = Rc::make_mut(&mut game.s25);
	if let Some(row) = state.overshield.iter_mut().find(|r| r.0 == id) {
		row.1 = row.1.saturating_add(amount);
	} else {
		state.overshield.push((id, amount));
	}
}
/// Bonus shield is consumed before the repeating native base armor, and never regenerates.
pub fn soak(game: &mut Game, id: i16, amount: i16) -> i16 {
	if amount <= 0 {
		return amount;
	}
	let used = amount.min(overshield(game, id));
	if used > 0 {
		let state = Rc::make_mut(&mut game.s25);
		for row in state.overshield.iter_mut().filter(|r| r.0 == id) {
			row.1 -= used;
		}
		state.overshield.retain(|r| r.1 > 0);
	}
	amount - used
}
pub fn max_heal(game: &mut Game, id: i16, amount: i16) {
	if super::life(game, id) == Life::Living && game.get(id, Stat::hp) >= game.get(id, Stat::maxhp) {
		super::overheal(game, id, amount);
	} else {
		super::heal(game, id, amount);
	}
}
pub fn ward_amount(game: &Game, id: i16, amount: i16) -> i16 {
	if amount <= 0 || !creatures::live(game, id) || super::life(game, id) != Life::Living {
		return 0;
	}
	amount.min(creatures::own_keyword(game, id, "HEAL_ON_DMG").max(0))
}
pub fn ward(game: &mut Game, id: i16, amount: i16) -> i16 {
	let n = ward_amount(game, id, amount);
	if n > 0 {
		max_heal(game, id, n);
	}
	amount - n
}
pub fn normal_damage(game: &mut Game, id: i16, amount: i16, tick: bool) -> i16 {
	if amount <= 0 {
		return amount;
	}
	let resisted = super::modify_damage_raw(game, id, amount, tick);
	let converted = ward(game, id, resisted);
	let after = soak(game, id, converted);
	after.saturating_sub(super::armor_value(game, id)).max(0)
}
pub fn permanent_attack(game: &Game, id: i16) -> i16 {
	game.s25.kill_attack.iter().find(|r| r.0 == id).map(|r| r.1).unwrap_or(0)
}
pub fn restore_identity(game: &mut Game, id: i16) {
	let amount = permanent_attack(game, id);
	if amount > 0 {
		game.incrAtk(id, amount);
	}
}
pub fn on_death(game: &mut Game, dead: i16) {
	let owner = game.get_owner(dead);
	let survivors: Vec<_> = (1..=game.players_len())
		.flat_map(|side| game.get_player(side).creatures)
		.filter(|id| *id != dead && creatures::live(game, *id))
		.collect();
	for id in survivors {
		let shield = creatures::own_keyword(game, id, "OVERSHIELD_ON_DEATH");
		add_shield(game, id, shield);
		if game.get_owner(id) == owner {
			let speed = creatures::own_keyword(game, id, "FERAL_VENGEANCE");
			if speed > 0 {
				super::apply_buff(game, id, BuffKind::Speed, speed, 1);
			}
		}
	}
	let state = Rc::make_mut(&mut game.s25);
	state.weaving.retain(|id|*id!=dead);state.launch_choices.retain(|r|r.0!=dead);state.disable_choices.retain(|r|r.0!=dead);
 state.overshield.retain(|r| r.0 != dead);
	state.herd_budgets.retain(|r| r.0 != dead);
	state.multiply.retain(|r| r.0 != dead);
	state.pending_growth.retain(|r| r.0 != dead);
}
fn restore_and_overflow(game: &mut Game, id: i16, amount: i16) {
	let missing = (game.get(id, Stat::maxhp) - game.get(id, Stat::hp)).max(0);
	super::restore(game, id, amount);
	super::overheal(game, id, (amount - missing).max(0));
}
pub fn lifesteal(game: &mut Game, actor: i16, victim_undead: bool, damaging: bool) {
	if !damaging || victim_undead || !creatures::live(game, actor) {
		return;
	}
	let n = creatures::own_keyword(game, actor, "LIFESTEAL");
	if n > 0 {
		restore_and_overflow(game, actor, n);
	}
}
pub fn turn_undead(game: &mut Game, actor: i16, target: i16) {
	if creatures::live(game, actor)
		&& game.get_owner(actor) != game.get_owner(target)
		&& creatures::own_keyword(game, actor, "TURN_UNDEAD") > 0
		&& super::life(game, target) == Life::Living
	{
		super::set_life(game, target, Life::Undead);
	}
}
pub fn primary_kill(game: &mut Game, actor: i16) {
	if !creatures::live(game, actor) {
		return;
	}
	add_shield(game, actor, creatures::own_keyword(game, actor, "OVERSHIELD_ON_KILL"));
	let attack = creatures::own_keyword(game, actor, "BLOODLUST");
	if attack > 0 {
		game.incrAtk(actor, attack);
		let state = Rc::make_mut(&mut game.s25);
		if let Some(row) = state.kill_attack.iter_mut().find(|r| r.0 == actor) {
			row.1 = row.1.saturating_add(attack);
		} else {
			state.kill_attack.push((actor, attack));
		}
	}
	let heal = creatures::own_keyword(game, actor, "HEAL_ON_KILL");
	if heal > 0 {
		restore_and_overflow(game, actor, heal);
	}
}
pub fn commit_herd(game: &mut Game, id: i16) {
	if creatures::own_keyword(game, id, "HERDSTRIKE") > 0
		&& !game.s25.herd_budgets.iter().any(|r| r.0 == id)
	{
		let hp = game.truehp(id);
		Rc::make_mut(&mut game.s25).herd_budgets.push((id, hp));
	}
}
pub fn committed_steps(game: &Game, id: i16) -> i16 {
	let hp =
		game.s25.herd_budgets.iter().find(|r| r.0 == id).map(|r| r.1).unwrap_or_else(|| game.truehp(id));
	super::attack_steps_at_hp(game, id, hp)
}
pub fn finish_combat(game: &mut Game, id: i16) {
	if !creatures::live(game, id) {
		return;
	}
	let root = creatures::own_keyword(game, id, "OVERHEAL_PER_UNSPENT_TURN");
	let unspent = if actions::ready(game, id) { actions::remaining(game, id) } else { 0 };
	let epoch = super::incarnation(game, id);
	let bank = creatures::own_keyword(game, id, "MAX_HEAL");
	let unacted = actions::spent(game, id) == 0;
	let state = Rc::make_mut(&mut game.s25);
	state.pending_growth.retain(|r| r.0 != id);
	if root > 0 && unspent > 0 {
		state.pending_growth.push((id, epoch, root.saturating_mul(unspent)));
	}
	state.multiply.retain(|r| r.0 != id);
	if bank > 0 && unacted {
		state.multiply.push((id, bank));
	}
}
pub fn end_owner(game: &mut Game, owner: i16) {
	let payouts: Vec<_> =
		game.s25.pending_growth.iter().copied().filter(|r| game.get_owner(r.0) == owner).collect();
	Rc::make_mut(&mut game.s25).pending_growth.retain(|r| !payouts.iter().any(|p| p.0 == r.0));
	for (id, epoch, amount) in payouts {
		if creatures::live(game, id)
			&& super::incarnation(game, id) == epoch
			&& creatures::own_keyword(game, id, "OVERHEAL_PER_UNSPENT_TURN") > 0
		{
			super::overheal(game, id, amount);
		}
	}
}
pub fn individual_upkeep(game: &mut Game, id: i16) {
	if !creatures::live(game, id) {
		return;
	}
	let bank = game.s25.multiply.iter().find(|r| r.0 == id).map(|r| r.1).unwrap_or(0);
	Rc::make_mut(&mut game.s25).multiply.retain(|r| r.0 != id);
	let n = creatures::own_keyword(game, id, "MAX_HEAL");
	if n > 0 && bank > 0 {
		max_heal(game, id, bank.min(n));
	}
	let repair=creatures::own_keyword(game,id,"REPAIR");
 if repair>0 && super::life(game,id)==Life::Mech {super::restore(game,id,repair);}
 let growth = creatures::own_keyword(game, id, "OVERHEAL_PER_TURN");
	if growth > 0 {
		super::overheal(game, id, growth);
	}
}
pub fn holds_automatically(game: &Game, id: i16) -> bool {
	creatures::own_keyword(game, id, "MAX_HEAL") > 0
		|| creatures::own_keyword(game, id, "OVERHEAL_PER_UNSPENT_TURN") > 0
}

//! Native S25 action admission. Original opcodes and rules remain unchanged.
use crate::game::{Game, Kind, Phase, Stat};
use alloc::rc::Rc;
pub fn defending(game: &Game, id: i16) -> bool {
 if super::refinement::enabled(game){return false;}
	game.s25
		.stances
		.iter()
		.find(|row| row.0 == id)
		.map(|row| row.1)
		.unwrap_or(super::creatures::profile(game, id).is_some())
}
pub fn can_change(game: &Game, id: i16, defense: bool) -> bool {
 if super::refinement::enabled(game){return false;}
	if !game.is_iconic_s25()
		|| game.phase != Phase::Play
		|| game.winner != 0
		|| !game.has_id(id)
		|| game.get_kind(id) != Kind::Creature
		|| game.getIndex(id) < 0
		|| game.truehp(id) <= 0
		|| game.get_owner(id) != game.turn
		|| defending(game, id) == defense
	{
		return false;
	}
	let active_burrow = super::equipment::keyword(game, id, "UNTARGETABLE") > 0;
	let may_dive = super::creatures::profile(game, id).is_some_and(|p| {
		p.defense_ability.is_some_and(|a| a.keyword == "UNTARGETABLE")
			&& !p.attack_ability.is_some_and(|a| a.keyword == "UNTARGETABLE")
	});
	let free = !game.s25.awakening.contains(&id)
		&& !game.s25.frost_flags.contains(&id)
		&& game.get(id, Stat::frozen) == 0;
	// Surfacing is legal while burrowed; an exhausted attacker may only dive, keeping its spent ledger.
	(active_burrow || free && (remaining(game, id) > 0 || defense && may_dive))
		&& (spent(game, id) == 0 || remaining(game, id) > 0 || defense && may_dive)
}
pub fn set_stance(game: &mut Game, id: i16, defense: bool) {
	let state = Rc::make_mut(&mut game.s25);
	state.herd_budgets.retain(|r| r.0 != id);
	if let Some(row) = state.stances.iter_mut().find(|row| row.0 == id) {
		row.1 = defense;
	} else {
		state.stances.push((id, defense));
	}
}
pub fn spent(game: &Game, id: i16) -> i16 {
	game.s25.spent.iter().find(|r| r.0 == id).map(|r| r.1).unwrap_or(0)
}
pub fn remaining(game: &Game, id: i16) -> i16 {
	(super::lifecycle::committed_steps(game, id) - spent(game, id)).max(0)
}
pub fn ready(game: &Game, id: i16) -> bool {
	game.is_iconic_s25()
		&& game.phase == Phase::Play
		&& game.winner == 0
		&& game.has_id(id)
		&& game.get_kind(id) == Kind::Creature
		&& game.getIndex(id) >= 0
		&& game.get_owner(id) == game.turn
		&& !game.s25.awakening.contains(&id)
		&& !game.s25.frost_flags.contains(&id)
		&& game.get(id, Stat::frozen) == 0
		&& super::equipment::keyword(game, id, "UNTARGETABLE") == 0
		&& remaining(game, id) > 0
}
pub fn can_attack(game: &Game, id: i16, target: i16) -> bool {
	if !ready(game, id)
		|| !game.has_id(target)
		|| game.getIndex(target) < 0
		|| !super::targetable(game, id, target)
	{
		return false;
	}
	let own = game.get_owner(id) == game.get_owner(target);
	let healing = super::equipment::active_element(game, id) == super::equipment::DamageElement::Heal;
 if super::refinement::enabled(game){return false;}
	if healing && game.get_kind(target) == Kind::Player && !super::refinement::enabled(game) {
		return false;
	}
	if healing && own {
		return own && (game.get_kind(target) == Kind::Creature || super::refinement::enabled(game) && game.get_kind(target)==Kind::Player);
	}
	!own && super::special_actions::disable_choice_valid(game,id,target) && matches!(game.get_kind(target), Kind::Creature | Kind::Player)
		&& if super::creatures::profile(game, id).is_some() {
			let foes = game.get_player(game.get_foe(game.get_owner(id))).creatures;
			let eligible = |uid: i16| super::creatures::live(game, uid) && super::targetable(game, id, uid);
			if game.get_kind(target) == Kind::Player {
				!foes.into_iter().any(eligible)
			} else {
				let front = foes[..7].iter().copied().any(eligible);
				!front || game.getIndex(target) < 7 || super::equipment::keyword(game, id, "DIRECT") > 0
			}
		} else {
			true
		}
}
pub fn spend(game: &mut Game, id: i16) {
	let state = Rc::make_mut(&mut game.s25);
	if let Some(row) = state.spent.iter_mut().find(|r| r.0 == id) {
		row.1 += 1;
	} else {
		state.spent.push((id, 1));
	}
}
pub fn attack(game: &mut Game, id: i16, target: i16) {
	attack_direction(game, id, target, 1)
}
pub fn attack_direction(game: &mut Game, id: i16, target: i16, direction: i16) {
	if !can_attack(game, id, target) {
		return;
	}
	super::lifecycle::commit_herd(game, id);
	spend(game, id);
	if game.get_kind(target) == Kind::Player {
 if super::refinement::enabled(game) && super::equipment::active_element(game,id)==super::equipment::DamageElement::Heal {let multiplier=if super::creatures::own_keyword(game,id,"DOUBLE_HEALING")>0{2}else{1};super::heal(game,target,game.trueatk(id).max(1)*multiplier);return;}
 super::special_actions::recoil(game,id);
		let before = game.presentation_context(id, 1);
		game.v_attack(id, &crate::skill::ProcData::default());
		game.presentation_context(before.0, before.1);
	} else {
		resolve_hit(game, id, target, false, direction);
	}
}
/// The native Cast path already admitted targets and paid the printed activation cost.
pub fn heal_activation(game:&mut Game,id:i16,target:i16) {
    if game.get_kind(target)==Kind::Player {
        let multiplier=if super::creatures::own_keyword(game,id,"DOUBLE_HEALING")>0{2}else{1};
        super::heal(game,target,game.trueatk(id).max(1)*multiplier);
    } else {resolve_hit(game,id,target,false,1);}
}
fn resolve_hit(game: &mut Game, id: i16, target: i16, counter: bool, direction: i16) {
	if game.getIndex(id) < 0
		|| game.getIndex(target) < 0
		|| game.truehp(id) <= 0
		|| game.truehp(target) <= 0
	{
		return;
	}
	super::special_actions::recoil(game,id);
 let attacker_birth = super::incarnation(game, id);
	let birth = super::incarnation(game, target);
	let e = super::equipment::active_element(game, id);
	let t = super::equipment::active_attack_type(game, id);
	let amount = super::creatures::offense(game, id, target, game.trueatk(id).max(0));
	let amount = if e == super::equipment::DamageElement::Heal
		&& super::creatures::own_keyword(game, id, "DOUBLE_HEALING") > 0
	{
		amount.saturating_mul(2)
	} else {
		amount
	};
	let amount =
		if e == super::equipment::DamageElement::Heal && super::life(game, target) == super::Life::Undead {
			(amount.saturating_mul(3) + 1) / 2
		} else {
			amount
		};
	let momentum=super::special_actions::momentum_capture(game,id,target);
 let defeated_cost=game.get(target,Stat::cost);
 let splash = super::creatures::own_keyword(game, id, "SPLASH");
	let splash_damage =
		if splash > 0 { super::area::capture(game, id, target, false) } else { alloc::vec::Vec::new() };
	let splash_healing =
		if splash > 0 { super::area::capture(game, id, target, true) } else { alloc::vec::Vec::new() };
	let previous = game.presentation_context(id, 1);
	game.s25_attack_boundary(id, target, amount, true);
	if !super::roll_dodge(game, target) {
		if e == super::equipment::DamageElement::Fire
			&& super::equipment::keyword(game, target, "FIRE_IMMUNE") > 0
		{
		} else if e == super::equipment::DamageElement::Poison
			&& super::creatures::poison_immune(game, target)
		{
		} else if e == super::equipment::DamageElement::Poison && super::equipment::rotborn(game, target) {
			super::restore(game, target, amount);
		} else if super::special_actions::cleanse_hit(game,id,target) {
 } else if e == super::equipment::DamageElement::Heal
			&& super::life(game, target) != super::Life::Undead
		{
			super::heal(game, target, amount);
			if super::life(game, target) == super::Life::Living {
				super::area::heal(game, &splash_healing, amount, splash);
			}
		} else {
			let wards = super::equipment::wards(game, target);
			let stun_ward = super::creatures::own_keyword(game, target, "STUN_MELEE");
			let sweep = super::creatures::active(game, id).filter(|a| a.keyword == "SWEEP");
			let area: alloc::vec::Vec<_> = sweep
				.map(|a| {
					super::row_cells(
						game,
						game.get_owner(target),
						game.getIndex(target) as usize,
						a.sweep_distance,
					)
					.into_iter()
					.filter(|(uid, d)| {
						*uid != target
							&& d.signum() == direction
							&& super::collateral_targetable(game, id, *uid)
					})
					.map(|(uid, d)| (uid, d, super::incarnation(game, uid)))
					.collect()
				})
				.unwrap_or_default();
			let effective = super::equipment::pre_armor_damage(game, target, amount, e, t);
			let damaging = effective > super::lifecycle::ward_amount(game, target, effective);
			let victim_undead = super::life(game, target) == super::Life::Undead;
			let overkill=if momentum.is_empty(){0}else{
 let mut overkill_probe=game.clonegame();
 let ward=super::lifecycle::ward_amount(&overkill_probe,target,effective);
 super::lifecycle::ward(&mut overkill_probe,target,effective);
 (effective-ward-super::lifecycle::overshield(&overkill_probe,target)-super::armor_value(&overkill_probe,target)-overkill_probe.get(target,Stat::hp)).max(0)
 };
 super::equipment::pending_attack_damage(game, target, amount, e, t);
			let primary_lethal = game.truehp(target) <= 0;
			if game.getIndex(target) >= 0 && super::incarnation(game, target) == birth {
				super::equipment::on_hit(game, id, target, false);
 super::special_actions::hit_riders(game,id,target);
				super::lifecycle::lifesteal(game, id, victim_undead, damaging);
				super::area::damage(game, &splash_damage, effective, e, t, splash);
				if let Some(a) = sweep {
					for (uid, d, epoch) in area {
						if game.getIndex(uid) < 0 || super::incarnation(game, uid) != epoch {
							continue;
						}
						let raw = (effective - d.abs() * a.sweep_decay).max(0);
						super::area::damage(game, &[(uid, epoch)], raw, e, t, 100);
					}
				}
				let parry = super::equipment::keyword(game, target, "PARRY");
				if !counter
					&& t == super::equipment::AttackType::Melee
					&& game.getIndex(target) >= 0
					&& game.truehp(target) > 0
					&& game.getIndex(id) >= 0
					&& game.truehp(id) > 0
					&& (parry >= 100 || parry > 0 && game.upto(100) < parry as u32)
				{
					resolve_hit(game, target, id, true, 1);
				}
				if t == super::equipment::AttackType::Melee
					&& game.getIndex(id) >= 0
					&& super::incarnation(game, id) == attacker_birth
				{
					super::equipment::retaliate(game, id, &wards);
					if stun_ward > 0 && super::creatures::live(game, id) {
						game.delay(id, stun_ward);
					}
				}
				super::lifecycle::turn_undead(game, id, target);
				if game.getIndex(target) >= 0
					&& super::incarnation(game, target) == birth
					&& game.truehp(target) <= 0
				{
					game.die(target);
				}
				if primary_lethal
					&& super::incarnation(game, target) == birth
					&& super::grave::contains(game, target)
				{
					super::special_actions::momentum(game,id,&momentum,overkill,e,t);
 super::lifecycle::primary_kill(game, id);
 super::special_actions::soul_trap(game,id,defeated_cost);
				}
				super::equipment::stun_on_hit(game, id, target);
			}
		}
	}
	game.s25_attack_boundary(id, target, amount, false);
	game.presentation_context(previous.0, previous.1);
}

pub fn automatic_target(game: &Game, id: i16) -> Option<i16> {
	let owner = game.get_owner(id);
	let foe = game.get_foe(owner);
	if super::lifecycle::holds_automatically(game, id) {
		return None;
	}
	if super::creatures::active(game,id).is_some_and(|a|a.keyword=="CLEANSE"){
 return game.get_player(owner).creatures.into_iter().filter(|uid|*uid!=0 && can_attack(game,id,*uid)).map(|uid|(uid,game.s25.ailments.iter().filter(|a|a.target==uid).map(|a|a.stacks).sum::<i16>())).filter(|r|r.1>0).max_by_key(|r|r.1).map(|r|r.0);
 }
 if super::equipment::active_element(game, id) == super::equipment::DamageElement::Heal {
		let mut best = None;
		let mut missing = 0;
		for uid in game.get_player(owner).creatures.into_iter().filter(|uid| {
			*uid != 0 && can_attack(game, id, *uid) && super::life(game, *uid) == super::Life::Living
		}) {
			let gap = game.get(uid, Stat::maxhp) - game.get(uid, Stat::hp);
			if gap > missing {
				missing = gap;
				best = Some(uid);
			}
		}
		if best.is_some_and(|uid| missing * 2 >= game.get(uid, Stat::maxhp)) {
			return best;
		}
		return game
			.get_player(foe)
			.creatures
			.into_iter()
			.find(|uid| {
				*uid != 0 && super::life(game, *uid) == super::Life::Undead && can_attack(game, id, *uid)
			})
			.or(best);
	}

	game.get_player(foe)
		.creatures
		.into_iter()
		.find(|uid| *uid != 0 && can_attack(game, id, *uid))
		.or_else(|| if can_attack(game, id, foe) { Some(foe) } else { None })
}

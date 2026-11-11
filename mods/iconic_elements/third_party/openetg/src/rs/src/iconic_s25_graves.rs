//! Ordered, authoritative S25 grave membership. Orphaned native props are not graves.
use super::{Life, SourceClass, SOURCE_META};
use crate::{
	card,
	game::{Game, Kind, Stat},
};
use alloc::rc::Rc;
use alloc::vec::Vec;

pub fn class(game: &Game, id: i16) -> SourceClass {
	let code = card::AsUpped(card::AsShiny(game.get(id, Stat::card), false), false);
	SOURCE_META.iter().find(|row| row.0 == code).map(|row| row.1).unwrap_or_else(|| {
		if game.get_card(game.get(id, Stat::card)).kind == Kind::Creature {
			SourceClass::Minion
		} else {
			SourceClass::Special
		}
	})
}
pub fn common_minion(game: &Game, id: i16) -> bool {
	if class(game, id) != SourceClass::Minion {
		return false;
	}
	let code = card::AsUpped(card::AsShiny(game.get(id, Stat::card), false), false);
	SOURCE_META.iter().find(|row| row.0 == code).map(|row| row.2 == 0).unwrap_or_else(|| {
		let card = game.get_card(game.get(id, Stat::card));
		(1..=2).contains(&card.rarity) && card.flag() & crate::game::Flag::token == 0
	})
}
pub fn elsewhere(game: &Game, id: i16) -> bool {
	super::equipment::attached(game, id)
		|| game.getIndex(id) >= 0
		|| (1..=game.players_len()).any(|side| game.get_player(side).deck.contains(&id))
}
pub fn contains(game: &Game, id: i16) -> bool {
	game.has_id(id) && game.s25.graves.contains(&id) && !elsewhere(game, id)
}
pub fn record(game: &mut Game, id: i16) {
	if !game.has_id(id) || elsewhere(game, id) || game.s25.graves.contains(&id) {
		return;
	}
	Rc::make_mut(&mut game.s25).graves.push(id);
}
pub fn forget_live(game: &mut Game, id: i16) {
	if elsewhere(game, id) {
		Rc::make_mut(&mut game.s25).graves.retain(|uid| *uid != id);
	}
}
pub fn open_slot(game: &Game, owner: i16, id: i16) -> Option<usize> {
	let (start, end) = if super::refinement::enabled(game) { (0,23) } else if class(game, id) == SourceClass::Icon { (7, 23) } else { (0, 7) };
	(start..end).find(|slot| game.s25_slot_available(owner, *slot))
}
pub fn regrowth_target(game: &Game, source: i16, target: i16) -> bool {
	contains(game, target)
		&& game.get_owner(target) == game.get_owner(source)
		&& matches!(class(game, target), SourceClass::Icon | SourceClass::Minion)
		&& open_slot(game, game.get_owner(source), target).is_some()
}
pub fn clear_transient(game: &mut Game, id: i16) {
	let state = Rc::make_mut(&mut game.s25);
 state.weaving.retain(|uid|*uid!=id);state.launch_choices.retain(|r|r.0!=id);state.disable_choices.retain(|r|r.0!=id);
	state.life_overrides.retain(|row| row.0 != id);
	state.buffs.retain(|row| row.target != id);
	state.ailments.retain(|row| row.target != id);
	state.pulses.retain(|row| row.target != id);
	state.overheal.retain(|row| row.0 != id);
	state.suppression.retain(|row| row.0 != id);
	state.frost_flags.retain(|uid| *uid != id);
	state.awakening.retain(|uid| *uid != id);
	state.spent.retain(|row| row.0 != id);
	state.stances.retain(|row| row.0 != id);
	state.overshield.retain(|r| r.0 != id);
	state.herd_budgets.retain(|r| r.0 != id);
	state.multiply.retain(|r| r.0 != id);
	state.pending_growth.retain(|r| r.0 != id);
}
pub fn raise(game: &mut Game, owner: i16, id: i16, life: Life) -> bool {
	if !contains(game, id) || !matches!(class(game, id), SourceClass::Icon | SourceClass::Minion) {
		return false;
	}
	let Some(slot) = open_slot(game, owner, id) else {
		return false;
	};
	Rc::make_mut(&mut game.s25).graves.retain(|uid| *uid != id);
	clear_transient(game, id);
	game.reset_card(id);
	super::lifecycle::restore_identity(game, id);
	super::next_incarnation(game, id);
	game.s25_place_raised(owner, id, slot);
	super::set_life(game, id, life);
	Rc::make_mut(&mut game.s25).awakening.push(id);
	true
}
pub fn necromancy(game: &mut Game, source: i16) {
	if let Some(choices) = Rc::make_mut(&mut game.s25).pending_grave_choices.take() {
		let owner = game.get_owner(source);
		for id in choices {
			if contains(game, id) && common_minion(game, id) {
				raise(game, owner, id, Life::Undead);
			}
		}
		return;
	}
	let owner = game.get_owner(source);
	let foe = game.get_foe(owner);
	while game.get_player(owner).creatures[..7].contains(&0) {
		let mut chosen = None;
		let mut best = -1;
		// Preserve source automatic tie order: opposing grave first, then own, oldest first.
		for side in [foe, owner] {
			for &id in &game.s25.graves {
				if !contains(game, id) || game.get_owner(id) != side || !common_minion(game, id) {
					continue;
				}
				let printed = game.get_card(game.get(id, Stat::card));
				let code = card::AsUpped(card::AsShiny(printed.code, false), false);
				let armor = SOURCE_META.iter().find(|row| row.0 == code).map(|row| row.3).unwrap_or(0);
				let value = printed.attack as i16 + printed.health as i16 + armor;
				if value > best {
					best = value;
					chosen = Some(id);
				}
			}
		}
		let Some(id) = chosen else {
			break;
		};
		if !raise(game, owner, id, Life::Undead) {
			break;
		}
	}
}
pub fn candidates(game: &Game, source: i16) -> Vec<i16> {
	game.s25.graves.iter().copied().filter(|id| regrowth_target(game, source, *id)).collect()
}

pub fn is_necromancy(game: &Game, source: i16) -> bool {
	if !game.has_id(source) {
		return false;
	}
	match game.getSkill(source, crate::skill::Event::Cast).first() {
		Some(crate::skill::Skill::iconic_s25(index)) => super::DEFINITIONS[*index as usize]
			.globals
			.iter()
			.any(|op| matches!(op, super::GlobalOp::Necromancy(..) | super::GlobalOp::GraveRob(..))),
		_ => false,
	}
}
pub fn valid_choices(game: &Game, source: i16, choices: &[i16]) -> bool {
	if !is_necromancy(game, source) {
		return false;
	}
	if super::equipment::is_grave_rob(game, source) {
		return super::equipment::valid_grave_choices(game, source, choices);
	}
	let owner = game.get_owner(source);
	let free = (0..7).filter(|slot| game.s25_slot_available(owner, *slot)).count();
	choices.len() <= free
		&& choices.iter().enumerate().all(|(index, id)| {
			!choices[..index].contains(id) && contains(game, *id) && common_minion(game, *id)
		})
}

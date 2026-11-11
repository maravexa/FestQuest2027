//! Ordered source-creature upkeep and outgoing stance transitions.
use super::{actions, creatures, equipment, Life};
use crate::game::{Game, Stat};
pub fn end_owner(game: &mut Game, owner: i16) {
	for id in game.get_player(owner).creatures.into_iter().filter(|id| *id != 0) {
		if creatures::live(game, id) && creatures::own_keyword(game, id, "AUTO_BRACE") > 0 {
			actions::set_stance(game, id, true);
		}
	}
}
fn regenerate(game: &Game, id: i16) -> Option<(i16, bool)> {
	if let Some(a) = creatures::sources(game, id).find(|a| a.keyword == "REGENERATE") {
		return Some((
			if a.keyword_value >= 0 { a.keyword_value } else { a.damage_modifier }.max(1),
			a.overheals,
		));
	}
	equipment::pieces(game, id, true)
		.into_iter()
		.filter_map(|uid| equipment::spec(game, uid))
		.find(|s| s.keyword == "REGENERATE")
		.map(|s| {
			(if s.keyword_value >= 0 { s.keyword_value } else { s.damage_modifier }.max(1), s.overheals)
		})
}
pub fn owner_start(game: &mut Game, owner: i16) {
	let ids = game.get_player(owner).creatures;
	for id in ids.into_iter().filter(|id| *id != 0) {
		if !creatures::live(game, id) {
			continue;
		}
		if let Some((amount, overheals)) = regenerate(game, id) {
			// Regeneration skips Undead; native Heal immunity also keeps Mechs unchanged.
			if super::life(game, id) == Life::Living {
				let missing = (game.get(id, Stat::maxhp) - game.get(id, Stat::hp)).max(0);
				super::heal(game, id, amount);
				if overheals {
					super::overheal(game, id, (amount - missing).max(0));
				}
			}
		}
		let amount = creatures::own_keyword(game, id, "REGENERATE_ADJACENT");
		if amount > 0 {
			let recipients: alloc::vec::Vec<_> = ids
				.into_iter()
				.filter(|uid| *uid == id || *uid != 0 && creatures::adjacent(game, id, *uid))
				.collect();
			for uid in recipients {
				if creatures::live(game, uid) {
					super::heal(game, uid, amount);
				}
			}
		}
		super::lifecycle::individual_upkeep(game, id);
	}
	let mending: i16 = game
		.get_player(owner)
		.creatures
		.into_iter()
		.filter(|id| *id != 0 && creatures::live(game, *id))
		.map(|id| creatures::own_keyword(game, id, "MENDING"))
		.sum();
	if mending > 0 {
		for id in game.get_player(owner).creatures.into_iter().filter(|id| *id != 0) {
			if creatures::live(game, id) {
				super::heal(game, id, mending);
			}
		}
	}
}

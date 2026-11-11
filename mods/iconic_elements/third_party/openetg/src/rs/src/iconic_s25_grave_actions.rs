//! Exact grave activations. Admission precedes payment, action spend and UID movement.
use super::{actions, creatures, grave, Life, SourceClass};
use crate::{
	card,
	game::{Game, Kind, Phase, Stat},
};
use alloc::rc::Rc;
fn active(game: &Game) -> bool {
	game.is_iconic_s25() && game.phase == Phase::Play && game.winner == 0
}
fn printed_life(game: &Game, id: i16) -> Life {
	let code = card::AsUpped(card::AsShiny(game.get(id, Stat::card), false), false);
	super::SOURCE_LIFE.iter().find(|r| r.0 == code).map(|r| r.1).unwrap_or(Life::Living)
}
pub fn restless_cost(game: &Game, id: i16) -> i16 {
	if !game.has_id(id) {
		return 0;
	}
	creatures::cost(game, id).saturating_add(1)
}
pub fn can_restless(game: &Game, id: i16) -> bool {
	active(game)
		&& grave::contains(game, id)
		&& game.get_owner(id) == game.turn
		&& grave::class(game, id) == SourceClass::Minion
		&& creatures::own_keyword(game, id, "RESTLESS_BONES") > 0
		&& grave::open_slot(game, game.turn, id).is_some()
		&& game.canspend(game.turn, game.get(id, Stat::costele), restless_cost(game, id))
}
pub fn restless(game: &mut Game, id: i16) {
	if !can_restless(game, id) {
		return;
	}
	let owner = game.turn;
	let cost = restless_cost(game, id);
	let element = game.get(id, Stat::costele);
	let life = printed_life(game, id);
	// No mutable callback occurs between admission/payment and the guaranteed open-slot transaction.
	if game.spend(owner, element, cost) {
		assert!(grave::raise(game, owner, id, life));
	}
}
pub fn can_recycle(game: &Game, actor: i16, target: i16) -> bool {
 if super::refinement::enabled(game){return false;}
	active(game)
		&& actions::ready(game, actor)
		&& creatures::own_keyword(game, actor, "RECYCLE") > 0
		&& grave::contains(game, target)
		&& grave::class(game, target) == SourceClass::Gear
		&& game.get_player(game.turn).hand_len() < 8
}
pub fn recycle(game: &mut Game, actor: i16, target: i16) {
	if !can_recycle(game, actor, target) {
		return;
	}
	let owner = game.turn;
	actions::spend(game, actor);
	grave::clear_transient(game, target);
	game.set_owner(target, owner);
	game.reset_card(target);
	game.set_kind(target, Kind::Spell);
	Rc::make_mut(&mut game.s25).graves.retain(|uid| *uid != target);
	assert!(game.addCard(owner, target) >= 0);
}

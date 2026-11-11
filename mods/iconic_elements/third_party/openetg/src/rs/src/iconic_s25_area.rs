//! Captured splash recipients. Each body retains its own immunity, armor and incarnation.
use super::{
	creatures,
	equipment::{self, AttackType, DamageElement},
	Life,
};
use crate::game::Game;
use alloc::vec::Vec;
pub type Cell = (i16, u64);
pub fn capture(game: &Game, actor: i16, target: i16, healing: bool) -> Vec<Cell> {
	let (row, col) = super::slot_position(game.getIndex(target) as usize);
	let mut cells: Vec<_> = game
		.get_player(game.get_owner(target))
		.creatures
		.into_iter()
		.filter(|uid| {
			*uid != target
				&& creatures::live(game, *uid)
				&& (if healing {
					super::targetable(game, actor, *uid)
				} else {
					super::collateral_targetable(game, actor, *uid)
				})
		})
		.filter_map(|uid| {
			let (r, c) = super::slot_position(game.getIndex(uid) as usize);
			let same = r == row && (c - col).abs() == 1;
			if same || !healing && c == col && (r - row).abs() == 1 {
				Some((uid, super::incarnation(game, uid), (if same { 0 } else { 1 }, c - col, r)))
			} else {
				None
			}
		})
		.collect();
	cells.sort_by_key(|cell| cell.2);
	cells.into_iter().map(|(id, birth, _)| (id, birth)).collect()
}
fn valid(game: &Game, cell: Cell) -> bool {
	creatures::live(game, cell.0) && super::incarnation(game, cell.0) == cell.1
}
fn pip(element: DamageElement) -> Option<super::Element> {
	match element {
		DamageElement::Fire => Some(super::Element::Fire),
		DamageElement::Frost => Some(super::Element::Frost),
		DamageElement::Storm => Some(super::Element::Storm),
		DamageElement::Poison => Some(super::Element::Poison),
		DamageElement::Hex => Some(super::Element::Hex),
		DamageElement::Shred => Some(super::Element::Shred),
		DamageElement::Sanguine => Some(super::Element::Bleed),
		_ => None,
	}
}
pub fn damage(
	game: &mut Game,
	cells: &[Cell],
	effective: i16,
	element: DamageElement,
	attack_type: AttackType,
	pct: i16,
) {
	let raw = (i32::from(effective) * i32::from(pct) / 100).clamp(0, i16::MAX as i32) as i16;
	if raw <= 0 {
		return;
	}
	for &cell in cells {
		if !valid(game, cell) || super::roll_dodge(game, cell.0) {
			continue;
		}
		let id = cell.0;
		if element == DamageElement::Fire && equipment::keyword(game, id, "FIRE_IMMUNE") > 0
			|| element == DamageElement::Poison && creatures::poison_immune(game, id)
		{
			continue;
		}
		if element == DamageElement::Poison && equipment::rotborn(game, id) {
			super::restore(game, id, raw);
			continue;
		}
		equipment::pending_area_damage(game, id, raw, element, attack_type);
		if let Some(e) = pip(element) {
			super::add_pips(game, id, e, 1, pct);
		}
		if game.getIndex(id) >= 0 && super::incarnation(game, id) == cell.1 && game.truehp(id) <= 0 {
			game.die(id);
		}
	}
}
pub fn heal(game: &mut Game, cells: &[Cell], amount: i16, pct: i16) {
	let raw = (i32::from(amount) * i32::from(pct) / 100).clamp(0, i16::MAX as i32) as i16;
	if raw <= 0 {
		return;
	}
	for &cell in cells {
		if !valid(game, cell) {
			continue;
		}
		match super::life(game, cell.0) {
			Life::Living => super::heal(game, cell.0, raw),
			Life::Undead => {
				let amount = raw.saturating_sub(super::armor_value(game, cell.0)).max(0);
				game.s25_direct_damage(cell.0, amount);
			}
			Life::Mech => {}
		}
	}
}

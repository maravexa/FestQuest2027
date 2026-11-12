//! Reviewed source-creature profiles. Only explicit supported programs enter the development set.
use super::{
	actions,
	equipment::{self, AttackType, DamageElement},
	grave, Life, SourceClass,
};
use crate::game::{Game, Kind, Stat};
#[derive(Clone, Copy)]
pub struct Ability {
	pub attack_type: AttackType,
	pub element: DamageElement,
	pub keyword: &'static str,
	pub resistances: &'static [DamageElement],
	pub damage_modifier: i16,
	pub health_modifier: i16,
	pub shield_modifier: i16,
	pub speed_modifier: i16,
	pub keyword_value: i16,
	pub elemental_chance: i16,
	pub elemental_chance_bonus: i16,
	pub elemental_stack_immunity: bool,
	pub stack_count: i16,
	pub use_proc_standard: bool,
	pub area_radius: i16,
	pub fan_width: i16,
	pub sweep_distance: i16,
	pub sweep_decay: i16,
	pub damage_pattern: i16,
	pub overheals: bool,
}
#[derive(Clone, Copy)]
pub struct Profile {
	pub bare_keywords: &'static [&'static str],
	pub attack: i16,
	pub hp: i16,
	pub armor: i16,
	pub speed: i16,
	pub faction: &'static str,
	pub subclass: &'static str,
	pub companions: &'static [&'static str],
	pub attack_ability: Option<Ability>,
	pub defense_ability: Option<Ability>,
	pub passive_ability: Option<Ability>,
}
pub fn profile(game: &Game, id: i16) -> Option<&'static Profile> {
	if !game.has_id(id) {
		return None;
	}
	super::definition(game.get(id, Stat::card)).and_then(|d| d.body.as_ref())
}
pub fn active(game: &Game, id: i16) -> Option<&'static Ability> {
	let p = profile(game, id)?;
	if actions::defending(game, id) {
		p.defense_ability.as_ref().or(p.attack_ability.as_ref())
	} else {
		p.attack_ability.as_ref()
	}
}
pub fn sources(game: &Game, id: i16) -> impl Iterator<Item = &'static Ability> {
	profile(game, id).and_then(|p| p.passive_ability.as_ref()).into_iter().chain(active(game, id))
}
pub fn keyword(game: &Game, id: i16, key: &str) -> Option<i16> {
	let mut values = sources(game, id).filter(|a| a.keyword == key).map(|a| {
		if a.keyword_value >= 0 {
			a.keyword_value
		} else {
			match key {
				"UNDEAD_BANE" | "BEAST_BANE" | "SPLASH" | "PICKPOCKET" => 50,
 "LAUNCHER"=>2,
				"PARRY" => 100,
				"HEAL_ON_KILL" => 3,
				"DODGE" | "STUN" | "RESIST" | "RESIST_MELEE" | "RESIST_RANGED" | "RESIST_SPELL"
				| "RESIST_BEAST" | "RESIST_UNDEAD" => 0,
				_ => 1,
			}
		}
	});
	let Some(first) = values.next() else {
		return profile(game, id).filter(|p| p.bare_keywords.contains(&key)).map(|_| 1);
	};
	Some(if matches!(key, "DODGE" | "STUN") { first + values.sum::<i16>() } else { first })
}
pub fn live(game: &Game, id: i16) -> bool {
	id != 0 && game.get_kind(id) == Kind::Creature && game.getIndex(id) >= 0 && game.truehp(id) > 0
}
pub fn own_keyword(game: &Game, id: i16, key: &str) -> i16 {
	keyword(game, id, key).unwrap_or(0)
}
pub fn aura(game: &Game, id: i16, key: &str) -> i16 {
	game.get_player(game.get_owner(id))
		.creatures
		.into_iter()
		.filter(|uid| *uid != id && live(game, *uid))
		.map(|uid| own_keyword(game, uid, key))
		.sum()
}
pub fn adjacent(game: &Game, a: i16, b: i16) -> bool {
	if !live(game, a) || !live(game, b) || game.get_owner(a) != game.get_owner(b) {
		return false;
	}
	let (row, col) = super::slot_position(game.getIndex(a) as usize);
	let (r, c) = super::slot_position(game.getIndex(b) as usize);
	row == r && (col - c).abs() == 1
}
pub fn attack_adjustment(game: &Game, id: i16) -> i16 {
	let Some(p) = profile(game, id) else {
		return 0;
	};
	let stance = if !actions::defending(game, id) {
		p.attack_ability.map(|a| a.damage_modifier).unwrap_or(0)
	} else {
		0
	};
	let companion = if own_keyword(game, id, "COMPANION") > 0
		&& game.get_player(game.get_owner(id)).creatures.into_iter().any(|uid| {
			uid != id
				&& live(game, uid)
				&& super::definition(game.get(uid, Stat::card))
					.is_some_and(|d| p.companions.contains(&d.source_id))
		}) {
		own_keyword(game, id, "COMPANION")
	} else {
		0
	};
	let bodyweight = if !actions::defending(game, id) && own_keyword(game, id, "ATTACK_EQUALS_HP") > 0 {
		game.truehp(id) - p.attack
	} else if !actions::defending(game, id) && own_keyword(game, id, "ATTACK_EQUALS_HALF_HP") > 0 {
		game.truehp(id) / 2 - p.attack
	} else {
		0
	};
	let circle = own_keyword(game, id, "ATTACK_PER_MAGE")
		* game
			.get_player(game.get_owner(id))
			.creatures
			.into_iter()
			.filter(|uid| {
				*uid != id
					&& live(game, *uid)
					&& grave::class(game, *uid) == SourceClass::Icon
					&& profile(game, *uid)
						.is_some_and(|p| p.subclass.to_ascii_lowercase().ends_with("mage"))
			})
			.count() as i16;
	let casters = if own_keyword(game, id, "ATTACK_PER_CASTER") > 0 {
		(1..=game.players_len())
			.map(|owner| {
				game.get_player(owner)
					.creatures
					.into_iter()
					.filter(|uid| {
						live(game, *uid)
							&& active(game, *uid).is_some_and(|a| a.attack_type == AttackType::Spell)
					})
					.count() as i16
			})
			.sum::<i16>()
			* own_keyword(game, id, "ATTACK_PER_CASTER")
	} else {
		0
	};
	stance + bodyweight + companion + circle + casters + aura(game, id, "VALOR")
 + if !actions::defending(game,id) && own_keyword(game,id,"ATTACK_PLUS_HALF_HP")>0 {game.truehp(id)/2}else{0}
 + if super::special_actions::woven(game,id) && !actions::defending(game,id){p.attack_ability.map(|a|a.damage_modifier).unwrap_or(0)}else{0}
}
pub fn armor(game: &Game, id: i16) -> i16 {
	let Some(p) = profile(game, id) else {
		return 0;
	};
	p.armor
		+ if actions::defending(game, id) {
			p.defense_ability.map(|a| a.shield_modifier).unwrap_or(0) * if super::special_actions::woven(game,id){2}else{1}
		} else {
			0
		} + aura(game, id, "INSPIRE")
		+ own_keyword(game, id, "FORMATION")
			* game
				.get_player(game.get_owner(id))
				.creatures
				.into_iter()
				.filter(|uid| *uid != id && adjacent(game, id, *uid))
				.count() as i16
}
pub fn speed_adjustment(game: &Game, id: i16) -> i16 {
	active(game, id).map(|a| a.speed_modifier).unwrap_or(0)
}
pub fn stack_immune(game: &Game, id: i16) -> bool {
	sources(game, id).any(|a| a.elemental_stack_immunity)
}
pub fn spawn(game: &mut Game, id: i16, owner: i16) -> bool {
	let Some(slot) = grave::open_slot(game, owner, id) else {
		return false;
	};
	game.s25_place_raised(owner, id, slot);
	grave::forget_live(game, id);
 if super::refinement::enabled(game){super::refinement::spawn(game,id);}
	if !super::refinement::enabled(game) && own_keyword(game, id, "HASTE") == 0 {
		alloc::rc::Rc::make_mut(&mut game.s25).awakening.push(id);
	}
	true
}
pub fn cost(game: &Game, id: i16) -> i16 {
	super::lifecycle::cost(game, id)
}

fn reduce(amount: i16, pct: i16) -> i16 {
	((i32::from(amount) * i32::from(100 - pct.clamp(0, 100)) + 99) / 100) as i16
}
pub fn defense(
	game: &Game,
	id: i16,
	element: DamageElement,
	attack: Option<AttackType>,
	mut amount: i16,
) -> i16 {
	if let Some(a) = sources(game, id).find(|a| {
		a.keyword == "RESIST"
			&& (if a.resistances.is_empty() {
				a.element == element
			} else {
				a.resistances.contains(&element)
			})
	}) {
		amount = reduce(amount, a.keyword_value.max(0));
	}
	if let Some(n) = keyword(game, id, "RESIST_ALL") {
		amount = reduce(amount, n);
	}
	if let Some(attack) = attack {
		for (t, key) in [(AttackType::Melee, "RESIST_MELEE"), (AttackType::Ranged, "RESIST_RANGED")] {
			if attack == t {
				amount = reduce(amount, own_keyword(game, id, key));
			}
		}
	}
	amount
}
pub fn offense(game: &Game, id: i16, target: i16, mut amount: i16) -> i16 {
	if super::life(game, target) == Life::Undead {
		amount =
			((i32::from(amount) * i32::from(100 + own_keyword(game, id, "UNDEAD_BANE")) + 99) / 100) as i16;
	}
	if profile(game, target).is_some_and(|p| p.subclass.eq_ignore_ascii_case("beast")) {
		amount =
			((i32::from(amount) * i32::from(100 + own_keyword(game, id, "BEAST_BANE")) + 99) / 100) as i16;
	}
	if grave::class(game, target) == SourceClass::Icon {
		amount += own_keyword(game, id, "BOUNTY_HUNTER");
	}
	if profile(game, id).is_some_and(|p| p.subclass.eq_ignore_ascii_case("beast")) {
		amount = reduce(amount, own_keyword(game, target, "RESIST_BEAST"));
	}
	if super::life(game, id) == Life::Undead {
		amount = reduce(amount, own_keyword(game, target, "RESIST_UNDEAD"));
	}
	amount
}
pub fn proc(game: &Game, id: i16) -> (i16, i16) {
	let Some(a) = active(game, id) else {
		return (0, 1);
	};
	let chance = if a.use_proc_standard
		&& a.keyword != "STUN"
		&& matches!(
			a.element,
			DamageElement::Fire
				| DamageElement::Frost
				| DamageElement::Storm
				| DamageElement::Poison
				| DamageElement::Shred
				| DamageElement::Hex
				| DamageElement::Sanguine
		) {
		let code = crate::card::AsUpped(crate::card::AsShiny(game.get(id, Stat::card), false), false);
		let meta = super::SOURCE_META.iter().find(|r| r.0 == code).unwrap();
		if meta.1 == SourceClass::Icon {
			150
		} else if meta.2 == 0 {
			50
		} else {
			100
		}
	} else {
		a.elemental_chance
	};
	(chance, a.stack_count.max(1))
}

pub fn invulnerable(game: &Game, id: i16) -> bool {
	own_keyword(game, id, "UNTARGETABLE_UNTIL_LAST") > 0
		&& game.get_player(game.get_owner(id)).creatures.into_iter().any(|uid| uid != id && live(game, uid))
}
/// Pip reductions use the source elemental ward only, with truncation rather than direct-hit ceiling.
pub fn tick_damage(game: &Game, id: i16, element: DamageElement, amount: i16) -> i16 {
	let pct = sources(game, id)
		.find(|a| {
			a.keyword == "RESIST"
				&& (if a.resistances.is_empty() {
					a.element == element
				} else {
					a.resistances.contains(&element)
				})
		})
		.map(|a| a.keyword_value.clamp(0, 100))
		.unwrap_or(0);
	(i32::from(amount) * i32::from(100 - pct) / 100) as i16
}

/// Antidote's optional element list narrows its non-Poison ward and pip immunity.
pub fn antidote_covers(game: &Game, id: i16, element: DamageElement) -> bool {
	sources(game, id).find(|a| a.keyword == "ANTIDOTE").is_some_and(|a| {
		if a.resistances.is_empty() {
			matches!(element, DamageElement::Fire | DamageElement::Poison | DamageElement::Frost)
		} else {
			a.resistances.contains(&element)
		}
	})
}
pub fn poison_immune(game: &Game, id: i16) -> bool {
	own_keyword(game, id, "ANTIDOTE") > 0
}
pub fn pip_immune(game: &Game, id: i16, element: super::Element) -> bool {
	let typed = match element {
		super::Element::Fire => DamageElement::Fire,
		super::Element::Frost => DamageElement::Frost,
		super::Element::Storm => DamageElement::Storm,
		super::Element::Poison => DamageElement::Poison,
		super::Element::Bleed => DamageElement::Sanguine,
		super::Element::Hex => DamageElement::Hex,
		super::Element::Shred => DamageElement::Shred,
	};
	(element == super::Element::Poison && poison_immune(game, id)) || antidote_covers(game, id, typed)
}

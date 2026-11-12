//! Source-owned equipment and its authoritative attachment lifecycle.
use super::{actions, grave, BuffKind, Element, Life};
use crate::game::{Game, Kind, Stat, Flag};
use crate::skill::{Event,Skill};
use alloc::{rc::Rc, vec::Vec};
#[derive(Clone, Copy, Hash, PartialEq, Eq, Debug)]
pub enum Slot {
	Weapon,
	Shield,
	Armor,
	Amulet,
	Potion,
}
#[derive(Clone, Copy, Hash, PartialEq, Eq, Debug)]
pub enum AttackType {
	Melee,
	Ranged,
	Spell,
}
#[derive(Clone, Copy, Hash, PartialEq, Eq, Debug)]
pub enum DamageElement {
	Physical,
	Magic,
	Hex,
	Sanguine,
	None,
	Fire,
	Frost,
	Storm,
	Poison,
	Shred,
	Heal,
}
#[derive(Clone, Copy)]
pub struct Spec {
	pub slot: Slot,
	pub attack_type: AttackType,
	pub element: DamageElement,
	pub keyword: &'static str,
	pub attack: i16,
	pub hp: i16,
	pub armor: i16,
	pub speed: i16,
	pub damage_modifier: i16,
	pub health_modifier: i16,
	pub keyword_value: i16,
	pub elemental_chance_bonus: i16,
	pub elemental_stack_immunity: bool,
	pub overheals: bool,
	pub stack_count: i16,
}
#[derive(Clone, Hash)]
pub struct Attachment {
	pub holder: i16,
	pub uid: i16,
	pub left: u8,
 pub prior_cast:Option<(Vec<Skill>,i16,i16)>,
 pub prior_immaterial:bool,
}
pub fn spec(game: &Game, id: i16) -> Option<&'static Spec> {
	if !game.has_id(id) {
		return None;
	}
	super::definition(game.get(id, Stat::card)).and_then(|d| d.gear.as_ref())
}
pub fn worn(game: &Game, holder: i16, slot: Slot) -> Option<i16> {
	game.s25
		.attachments
		.iter()
		.find(|a| a.holder == holder && spec(game, a.uid).is_some_and(|s| s.slot == slot))
		.map(|a| a.uid)
}
pub fn attached(game: &Game, id: i16) -> bool {
	game.s25.attachments.iter().any(|a| a.uid == id)
}
pub fn pieces(game: &Game, holder: i16, permanent: bool) -> Vec<i16> {
	[Slot::Weapon, Slot::Shield, Slot::Armor, Slot::Amulet, Slot::Potion]
		.into_iter()
		.filter(|s| !permanent || *s != Slot::Potion)
		.filter_map(|s| worn(game, holder, s))
		.collect()
}
fn effective_keyword(game: &Game, uid: i16) -> &'static str {
	let d = super::definition(game.get(uid, Stat::card)).unwrap();
	if matches!(d.source_id, "tf_jagged_armor" | "tf_scrap_shield") {
		"PIP_MELEE"
	} else {
		d.gear.as_ref().unwrap().keyword
	}
}
pub fn keyword(game: &Game, id: i16, key: &str) -> i16 {
	let gear: i16 = pieces(game, id, false)
		.into_iter()
		.filter_map(|uid| {
			let s = spec(game, uid)?;
			if (s.slot != Slot::Potion || key == "STUN")
				&& effective_keyword(game, uid) == key
				&& (key != "UNTARGETABLE" || actions::defending(game, id))
			{
				Some(s.keyword_value.max(1))
			} else {
				None
			}
		})
		.sum();
	let own = super::creatures::keyword(game, id, key);
	if matches!(key, "DODGE" | "STUN") {
		gear + own.unwrap_or(0)
	} else if key.starts_with("RESIST") {
		own.unwrap_or(gear)
	} else {
		gear + own.unwrap_or(0)
	}
}
pub fn stat(game: &Game, id: i16, slot_stat: fn(&Spec) -> i16) -> i16 {
	pieces(game, id, false).into_iter().filter_map(|uid| spec(game, uid)).map(slot_stat).sum()
}
pub fn stack_immune(game: &Game, id: i16) -> bool {
	pieces(game, id, true).into_iter().filter_map(|uid| spec(game, uid)).any(|s| s.elemental_stack_immunity)
}
pub fn rotborn(game: &Game, id: i16) -> bool {
	super::life(game, id) != Life::Undead && keyword(game, id, "ROTBORN") > 0
}
pub fn equip_legal(game: &Game, source: i16, target: i16) -> bool {
	let Some(s) = spec(game, source) else {
		return false;
	};
	game.has_id(target)
		&& game.get_kind(target) == Kind::Creature
		&& game.getIndex(target) >= 0
		&& (game.get_owner(source) == game.get_owner(target)
			|| s.slot == Slot::Potion && s.element == DamageElement::Poison)
		&& super::targetable(game, source, target)
}
fn hp_change(game: &mut Game, id: i16, n: i16) {
	let max = (game.get(id, Stat::maxhp) + n).max(1);
	game.set(id, Stat::maxhp, max);
	let hp = if n > 0 {
		game.get(id, Stat::hp) + n
	} else {
		game.get(id, Stat::hp).min(super::healing_ceiling(game, id))
	};
	game.set(id, Stat::hp, hp);
}
pub fn detach(game: &mut Game, uid: i16) -> Option<i16> {
	let entry = game.s25.attachments.iter().find(|a| a.uid == uid)?.clone();
	let s = *spec(game, uid)?;
	Rc::make_mut(&mut game.s25).attachments.retain(|a| a.uid != uid);
 if super::refinement::enabled(game) {
  if let Some((skills,cost,element))=entry.prior_cast {game.set_owned_skill(entry.holder,Event::Cast,skills);game.set(entry.holder,Stat::cast,cost);game.set(entry.holder,Stat::castele,element);}
  if source_name(game,uid)=="tf_enchanted_earth_corset" {game.set(entry.holder,Flag::immaterial,entry.prior_immaterial || game.s25.leases_active(entry.holder));}
 }
	game.incrAtk(entry.holder, -s.attack);
	hp_change(game, entry.holder, -(s.hp + s.health_modifier));
	Some(entry.holder)
}
pub fn discard(game: &mut Game, uid: i16) {
	if detach(game, uid).is_some() {
		grave::record(game, uid);
	}
}
pub fn discard_all(game: &mut Game, holder: i16, permanent: bool) {
	for uid in pieces(game, holder, permanent) {
		discard(game, uid);
	}
}
pub fn equip(game: &mut Game, uid: i16, target: i16) {
	if !equip_legal(game, uid, target) {
		return;
	}
	let s = *spec(game, uid).unwrap();
	if let Some(old) = worn(game, target, s.slot) {
		discard(game, old);
	}
	let grant=if super::refinement::enabled(game) {staff(game,uid)} else {None};
 let prior_cast=grant.map(|_|(game.getSkill(target,Event::Cast).to_vec(),game.get(target,Stat::cast),game.get(target,Stat::castele)));
 let prior_immaterial=super::refinement::base_immaterial(game,target);
 Rc::make_mut(&mut game.s25).attachments.push(Attachment {
  prior_cast,prior_immaterial,
		holder: target,
		uid,
		left: if s.slot == Slot::Potion { 2 } else { 0 },
	});
	Rc::make_mut(&mut game.s25).graves.retain(|id| *id != uid);
	game.incrAtk(target, s.attack);
	hp_change(game, target, s.hp + s.health_modifier);
 if let Some((skills,cost,element))=grant {game.setSkill(target,Event::Cast,skills);game.set(target,Stat::cast,cost);game.set(target,Stat::castele,element);}
 if super::refinement::enabled(game) && source_name(game,uid)=="tf_enchanted_earth_corset" {game.set(target,Flag::immaterial,true);}
	if s.slot == Slot::Potion {
		potion(game, uid, target);
	} else if s.element == DamageElement::Poison && s.damage_modifier > 0 {
		super::apply_stacks(game, target, Element::Poison, s.damage_modifier);
	}
}
pub fn return_all(game: &mut Game, holder: i16) {
	let body_owner = game.get_owner(holder);
	for uid in pieces(game, holder, false) {
		detach(game, uid);
		let owner = game.get_owner(uid);
		let reserve = usize::from(owner == body_owner);
		if game.get_player(owner).hand_len() + reserve < 8 {
			game.addCard(owner, uid);
			grave::forget_live(game, uid);
		} else {
			grave::record(game, uid);
		}
	}
}
pub fn potion(game: &mut Game, uid: i16, holder: i16) {
	let s = *spec(game, uid).unwrap();
	if s.damage_modifier <= 0 {
		return;
	}
	match s.element {
		DamageElement::Poison => super::apply_stacks(game, holder, Element::Poison, s.damage_modifier),
		DamageElement::Heal => {
			let amount = s.damage_modifier;
			let missing = (game.get(holder, Stat::maxhp) - game.get(holder, Stat::hp)).max(0);
			super::heal(game, holder, amount);
			if super::life(game, holder) == Life::Living && game.getIndex(holder) >= 0 {
				super::overheal(game, holder, (amount - missing).max(0));
			}
		}
		_ => {}
	}
}
pub fn owner_start(game: &mut Game, owner: i16) {
	let pots: Vec<_> = game
		.s25
		.attachments
		.iter()
		.filter(|a| a.left > 0 && game.get_owner(a.holder) == owner)
		.cloned()
		.collect();
	for a in pots {
		if a.left <= 1 {
			discard(game, a.uid);
		} else {
			if let Some(row) = Rc::make_mut(&mut game.s25).attachments.iter_mut().find(|b| b.uid == a.uid) {
				row.left -= 1;
			}
			potion(game, a.uid, a.holder);
		}
	}
}

pub fn active_attack_type(game: &Game, id: i16) -> AttackType {
	if let Some(s) = worn(game, id, Slot::Weapon).and_then(|uid| spec(game, uid)) {
		if s.attack_type != AttackType::Melee {
			return s.attack_type;
		}
	}
	if let Some(a) = super::creatures::active(game, id) {
		return a.attack_type;
	}
	let code = crate::card::AsUpped(crate::card::AsShiny(game.get(id, Stat::card), false), false);
	if super::SOURCE_SPEED.iter().find(|r| r.0 == code).is_some_and(|r| r.2) {
		AttackType::Spell
	} else {
		AttackType::Melee
	}
}
pub fn active_element(game: &Game, id: i16) -> DamageElement {
	if !actions::defending(game, id) {
		if let Some(s) = worn(game, id, Slot::Weapon).and_then(|uid| spec(game, uid)) {
			if s.element != DamageElement::Physical && !(super::refinement::enabled(game) && worn(game,id,Slot::Weapon).is_some_and(|uid|staff(game,uid).is_some())) {
				return s.element;
			}
		}
	}
	super::creatures::active(game, id).map(|a| a.element).unwrap_or(DamageElement::Physical)
}
pub fn conditional_attack(game: &Game, id: i16) -> i16 {
	if active_attack_type(game, id) != AttackType::Spell {
		return 0;
	}
	worn(game, id, Slot::Potion)
		.and_then(|uid| spec(game, uid))
		.filter(|s| s.attack_type == AttackType::Spell)
		.map(|s| s.damage_modifier)
		.unwrap_or(0)
}
pub fn pre_armor_damage(
	game: &Game,
	target: i16,
	mut amount: i16,
	element: DamageElement,
	attack_type: AttackType,
) -> i16 {
	if element == DamageElement::Fire && keyword(game, target, "FIRE_IMMUNE") > 0
		|| element == DamageElement::Poison
			&& (rotborn(game, target) || super::creatures::poison_immune(game, target))
	{
		return 0;
	}
	if matches!(element, DamageElement::Poison | DamageElement::Sanguine) {
		amount = super::poison_amount(game, target, amount);
	}
	amount = super::creatures::defense(game, target, element, Some(attack_type), amount);
	if attack_type == AttackType::Spell {
		amount = ((i32::from(amount)
			* i32::from(100 - keyword(game, target, "RESIST_SPELL").clamp(0, 100))
			+ 99) / 100) as i16;
	}
	if super::creatures::antidote_covers(game, target, element) {
		amount = ((i32::from(amount)
			* i32::from(100 - super::creatures::own_keyword(game, target, "ANTIDOTE").clamp(0, 100))
			+ 99) / 100) as i16;
	}
	((i32::from(amount) * i32::from(100 - super::buff_value(game, target, BuffKind::Resist).clamp(0, 100))
		+ 99) / 100) as i16
}
fn resolve_damage(
	game: &mut Game,
	target: i16,
	amount: i16,
	element: DamageElement,
	attack_type: AttackType,
	true_damage: bool,
	native_spell: bool,
	defer_death: bool,
	collateral: bool,
) -> i16 {
	if amount <= 0 || !collateral && super::creatures::invulnerable(game, target) {
		return 0;
	}
	if element == DamageElement::Fire && keyword(game, target, "FIRE_IMMUNE") > 0 {
		return 0;
	}
	if element == DamageElement::Poison && super::creatures::poison_immune(game, target) {
		return 0;
	}
	if element == DamageElement::Poison && rotborn(game, target) {
		super::restore(game, target, amount);
		return 0;
	}
	let amount = if native_spell && !true_damage {
		let mut data = crate::skill::ProcData::default();
		data.dmg = amount;
		game.trigger_data(crate::skill::Event::Spelldmg, target, 0, &mut data);
		if data.get(crate::skill::ProcData::evade) {
			return 0;
		}
		data.dmg
	} else {
		amount
	};
	let amount = if true_damage {
		let amount = if matches!(element, DamageElement::Poison | DamageElement::Sanguine) {
			super::poison_amount(game, target, amount)
		} else {
			amount
		};
		super::creatures::defense(game, target, element, None, amount)
	} else {
		pre_armor_damage(game, target, amount, element, attack_type)
	};
	let amount = super::lifecycle::ward(game, target, amount);
	let amount = if true_damage {
		amount
	} else {
		super::lifecycle::soak(game, target, amount).saturating_sub(super::armor_value(game, target)).max(0)
	};
	game.s25_resolved_damage(target, amount, defer_death)
}
pub fn on_hit(game: &mut Game, attacker: i16, target: i16, melee: bool) {
	if (game.get_kind(target) != Kind::Creature && !(super::refinement::enabled(game) && game.get_kind(target)==Kind::Player)) || game.getIndex(target) < 0 {
		return;
	}
	for (key, element) in [
		("BURN_ON_HIT", Element::Fire),
		("SANGUINE_BLADES", Element::Bleed),
		("SHIELD_BREAK", Element::Shred),
		("POISON_BLADES", Element::Poison),
	] {
		let chance = keyword(game, attacker, key);
		if element != Element::Fire || keyword(game, target, "FIRE_IMMUNE") == 0 {
			super::add_pips(game, target, element, 1, chance);
		}
	}
	let elem = active_element(game, attacker);
	let element = match elem {
		DamageElement::Fire => Some(Element::Fire),
		DamageElement::Frost => Some(Element::Frost),
		DamageElement::Storm => Some(Element::Storm),
		DamageElement::Poison => Some(Element::Poison),
		DamageElement::Shred => Some(Element::Shred),
		DamageElement::Hex => Some(Element::Hex),
		DamageElement::Sanguine => Some(Element::Bleed),
		_ => None,
	};
	if let Some(element) = element {
		let (own_chance, own_stacks) = super::creatures::proc(game, attacker);
		let weapon = if !actions::defending(game, attacker) {
			worn(game, attacker, Slot::Weapon)
				.and_then(|uid| spec(game, uid))
				.filter(|s| s.element != DamageElement::Physical)
		} else {
			None
		};
		let proc_stacks = weapon
			.map(|s| {
				if s.elemental_chance_bonus != 0 {
					if super::creatures::active(game, attacker).is_some_and(|a| a.element == s.element) {
						s.stack_count.max(own_stacks)
					} else {
						s.stack_count
					}
				} else {
					s.stack_count
						+ if super::creatures::active(game, attacker)
							.is_some_and(|a| a.element == s.element)
						{
							own_stacks
						} else {
							0
						}
				}
			})
			.unwrap_or(own_stacks);
		let bonus = own_chance
			+ weapon.map(|s| s.elemental_chance_bonus).unwrap_or(0)
			+ super::buff_value(
				game,
				game.get_owner(attacker),
				BuffKind::ElementProc(element_channel(elem)),
			);
		if bonus > 0 && (element != Element::Fire || keyword(game, target, "FIRE_IMMUNE") == 0) {
			super::add_pips(
				game,
				target,
				element,
				proc_stacks * if super::special_actions::woven(game,attacker){2}else{1},
				if super::attack_steps(game, attacker) > 1 { (bonus + 1) / 2 } else { bonus },
			);
		}
	}
	if melee {
		let captured = wards(game, target);
		retaliate(game, attacker, &captured);
	}
}
pub fn steal(game: &mut Game, source: i16, target: i16) {
	game.delay(target, 1);
	let mut gear = pieces(game, target, true);
	game.shuffle(&mut gear);
	if let Some(&uid) = gear.first() {
		detach(game, uid);
		let owner = game.get_owner(source);
		game.set_owner(uid, owner);
		if game.addCard(owner, uid) < 0 {
			grave::record(game, uid);
		} else {
			grave::forget_live(game, uid);
		}
	}
}

pub fn is_grave_rob(game: &Game, source: i16) -> bool {
	super::definition(game.get(source, Stat::card))
		.is_some_and(|d| d.globals.iter().any(|op| matches!(op, super::GlobalOp::GraveRob(..))))
}
pub fn valid_grave_choices(game: &Game, source: i16, choices: &[i16]) -> bool {
	let owner = game.get_owner(source);
	let released = usize::from(game.get_player(owner).hand_iter().any(|id| id == source));
	choices.len() <= 8 - game.get_player(owner).hand_len() + released
		&& choices.iter().enumerate().all(|(n, id)| {
			!choices[..n].contains(id)
				&& grave::contains(game, *id)
				&& grave::class(game, *id) == super::SourceClass::Gear
		})
}
pub fn grave_rob(game: &mut Game, source: i16) {
	let owner = game.get_owner(source);
	let foe = game.get_foe(owner);
	let picks = if let Some(picks) = Rc::make_mut(&mut game.s25).pending_grave_choices.take() {
		picks
	} else {
		let mut list = Vec::new();
		for side in [foe, owner] {
			for &id in &game.s25.graves {
				if game.get_owner(id) == side
					&& grave::contains(game, id)
					&& grave::class(game, id) == super::SourceClass::Gear
				{
					list.push(id);
				}
			}
		}
		list.sort_by_key(|id| {
			let code = crate::card::AsUpped(crate::card::AsShiny(game.get(*id, Stat::card), false), false);
			let rarity = super::SOURCE_META.iter().find(|r| r.0 == code).unwrap().2 as i16;
			let s = spec(game, *id).unwrap();
			-(rarity * 100 + s.attack + s.hp + s.armor + s.speed)
		});
		list
	};
	for uid in picks {
		if game.get_player(owner).hand_full() {
			break;
		}
		if grave::contains(game, uid) {
			game.set_owner(uid, owner);
			game.addCard(owner, uid);
			grave::forget_live(game, uid);
		}
	}
}

pub fn damage(
	game: &mut Game,
	target: i16,
	amount: i16,
	element: DamageElement,
	attack_type: AttackType,
	true_damage: bool,
) -> i16 {
	resolve_damage(game, target, amount, element, attack_type, true_damage, true, false, false)
}
pub fn attack_damage(
	game: &mut Game,
	target: i16,
	amount: i16,
	element: DamageElement,
	attack_type: AttackType,
) -> i16 {
	resolve_damage(game, target, amount, element, attack_type, false, false, false, false)
}

pub fn pending_attack_damage(
	game: &mut Game,
	target: i16,
	amount: i16,
	element: DamageElement,
	attack_type: AttackType,
) -> i16 {
	resolve_damage(game, target, amount, element, attack_type, false, false, true, false)
}

pub fn element_channel(element: DamageElement) -> i8 {
	match element {
		DamageElement::Fire => 6,
		DamageElement::Frost => 7,
		DamageElement::Storm => 9,
		_ => 0,
	}
}

#[derive(Clone, Copy)]
pub struct Ward {
	pub element: DamageElement,
	pub attack_type: AttackType,
	pub damage: i16,
	pub stacks: i16,
}
pub fn wards(game: &Game, id: i16) -> Vec<Ward> {
	if let Some(a) = super::creatures::sources(game, id).find(|a| a.keyword == "PIP_MELEE") {
		return alloc::vec![Ward {
			element: a.element,
			attack_type: a.attack_type,
			damage: a.keyword_value.max(0),
			stacks: a.stack_count.max(1)
		}];
	}
	pieces(game, id, true)
		.into_iter()
		.find(|uid| effective_keyword(game, *uid) == "PIP_MELEE")
		.and_then(|uid| spec(game, uid))
		.map(|s| {
			alloc::vec![Ward {
				element: s.element,
				attack_type: s.attack_type,
				damage: s.keyword_value.max(0),
				stacks: s.stack_count.max(1)
			}]
		})
		.unwrap_or_default()
}
pub fn retaliate(game: &mut Game, attacker: i16, wards: &[Ward]) {
	for s in wards {
		if game.getIndex(attacker) < 0 || game.truehp(attacker) <= 0 {
			break;
		}
		if s.damage > 0 {
			attack_damage(game, attacker, s.damage, s.element, s.attack_type);
		}
		if game.getIndex(attacker) < 0 || game.truehp(attacker) <= 0 {
			break;
		}
		let e = match s.element {
			DamageElement::Fire => Some(Element::Fire),
			DamageElement::Frost => Some(Element::Frost),
			DamageElement::Storm => Some(Element::Storm),
			DamageElement::Poison => Some(Element::Poison),
			DamageElement::Shred => Some(Element::Shred),
			DamageElement::Hex => Some(Element::Hex),
			DamageElement::Sanguine => Some(Element::Bleed),
			_ => None,
		};
		if let Some(e) = e {
			super::apply_stacks(game, attacker, e, s.stacks);
		}
	}
}

/// Collateral bypasses Body Double's selection gate, while captured targeting still respects hard hiding and spawn protection.
pub fn pending_area_damage(
	game: &mut Game,
	target: i16,
	amount: i16,
	element: DamageElement,
	attack_type: AttackType,
) -> i16 {
	resolve_damage(game, target, amount, element, attack_type, false, false, true, true)
}

/// Ordinary Special collateral retains native spell-prevention events while bypassing direct Body Double selection.
pub fn area_spell_damage(
	game: &mut Game,
	target: i16,
	amount: i16,
	element: DamageElement,
	attack_type: AttackType,
) -> i16 {
	resolve_damage(game, target, amount, element, attack_type, false, true, false, true)
}

pub fn stun_on_hit(game: &mut Game, attacker: i16, target: i16) {
	if !super::creatures::live(game, attacker) || !super::creatures::live(game, target) {
		return;
	}
	let stun = keyword(game, attacker, "STUN").min(100);
	if stun > 0 && game.upto(100) < stun as u32 {
		game.delay(target, 1);
	}
}

fn source_name(game:&Game,id:i16)->&'static str {super::definition(game.get(id,Stat::card)).map(|d|d.source_id).unwrap_or("")}
pub fn corset(game:&Game,id:i16)->bool {pieces(game,id,true).into_iter().any(|uid|source_name(game,uid)=="tf_enchanted_earth_corset")}
pub fn staff(game:&Game,id:i16)->Option<(&'static [Skill],i16,i16)> {
 match source_name(game,id) {
 "mg_flame_staff"=>Some((&[Skill::v_firebolt(3)],3,6)),
 "mg_storm_staff"=>Some((&[Skill::lightning],2,12)),
 "mg_frost_staff"=>Some((&[Skill::v_icebolt(2)],2,7)),
 "mg_heal_staff"=>Some((&[Skill::mend],1,8)),_=>None}
}

pub fn is_corset(game:&Game,id:i16)->bool {source_name(game,id)=="tf_enchanted_earth_corset"}

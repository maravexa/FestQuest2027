//! Local S25 development extension. Original definitions and rules remain the default.
//! Programs are compiled from reviewed source-owned data, never accepted through JSON requests.
#[path = "iconic_s25_actions.rs"]
pub mod actions;
#[path = "iconic_s25_area.rs"]
pub mod area;
#[path = "iconic_s25_creatures.rs"]
pub mod creatures;
#[path = "iconic_s25_equipment.rs"]
pub mod equipment;
#[path = "iconic_s25_graves.rs"]
pub mod grave;
#[path = "iconic_s25_grave_actions.rs"]
pub mod grave_actions;
#[path = "iconic_s25_lifecycle.rs"]
pub mod lifecycle;
#[path="iconic_s25_special_actions.rs"]
pub mod special_actions;
#[path = "iconic_s25_upkeep.rs"]
pub mod upkeep;
#[path="iconic_s25_refinement.rs"]
pub mod refinement;

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum SourceClass {
	Icon,
	Minion,
	Gear,
	Special,
}
use crate::card::{self, Card, CardSet, Cards};
use crate::game::{Flag, Game, Kind, Stat};
use crate::skill::{Event, Skill};

#[derive(Clone, Copy)]
pub enum Target {
	Either,
	Enemy,
	AllEnemies,
	Ally,
	AllAllies,
	AllCreatures,
	None,
	OwnGrave,
}
#[derive(Clone, Copy)]
pub enum Op {
	Equip(i16),
	Strip(i16),
	Steal(i16),
	AttackStance(i16),
	Damage(i16),
	Revive(i16),
	Ritual(i16),
	PoisonDamage(i16),
	TrueDamage(i16),
	Delay(i16),
	Heal(i16),
	MaxHeal(i16),
	HealCleanse(i16),
	Cleanse(i16),
	Overheal(i16),
	Recall(i16),
	Buff(BuffKind, i16, i16),
	Pips(Element, i16, i16),
	BandDamage(i16, i16, i16),
	BandElement(Element, i16, i16, i16),
	NeighborDamage(i16),
	HealRepeat(i16, i16),
	EnemyDelay(i16),
}
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Life {
	Living,
	Undead,
	Mech,
}
#[derive(Clone, Default, Hash)]
pub struct State {
 pub leases:alloc::vec::Vec<refinement::Lease>,
 pub weaving:alloc::vec::Vec<i16>,
 pub launch_choices:alloc::vec::Vec<(i16,i16,u64)>,
 pub disable_choices:alloc::vec::Vec<(i16,i16)>,
 pub pickpocket_choices:alloc::vec::Vec<(i16,i16,u64)>,
	pub clock: u32,
	pub overshield: alloc::vec::Vec<(i16, i16)>,
	pub kill_attack: alloc::vec::Vec<(i16, i16)>,
	pub herd_budgets: alloc::vec::Vec<(i16, i16)>,
	pub multiply: alloc::vec::Vec<(i16, i16)>,
	pub pending_growth: alloc::vec::Vec<(i16, u64, i16)>,
	pub cost_scopes: alloc::vec::Vec<(i16, lifecycle::CostScope, i16)>,
	pub life_overrides: alloc::vec::Vec<(i16, Life)>,
	pub buffs: alloc::vec::Vec<Buff>,
	pub ailments: alloc::vec::Vec<Ailment>,
	pub pulses: alloc::vec::Vec<Pulse>,
	pub temporary: alloc::vec::Vec<TemporaryQuanta>,
	pub frost_flags: alloc::vec::Vec<i16>,
	pub overheal: alloc::vec::Vec<(i16, i16)>,
	pub suppression: alloc::vec::Vec<(i16, i16)>,
	pub graves: alloc::vec::Vec<i16>,
	pub awakening: alloc::vec::Vec<i16>,
	pub pending_grave_choices: Option<alloc::vec::Vec<i16>>,
	pub incarnations: alloc::vec::Vec<(i16, u64)>,
	pub spent: alloc::vec::Vec<(i16, i16)>,
	pub attachments: alloc::vec::Vec<equipment::Attachment>,
	pub stances: alloc::vec::Vec<(i16, bool)>,
}
impl State {
 pub fn leases_active(&self,id:i16)->bool {self.leases.iter().any(|l|l.is_immaterial(id))}
	pub fn is_empty(&self) -> bool {
		self.leases.is_empty() && self.clock == 0
 && self.weaving.is_empty() && self.launch_choices.is_empty() && self.disable_choices.is_empty() && self.pickpocket_choices.is_empty()
			&& self.overshield.is_empty()
			&& self.kill_attack.is_empty()
			&& self.herd_budgets.is_empty()
			&& self.multiply.is_empty()
			&& self.pending_growth.is_empty()
			&& self.cost_scopes.is_empty()
			&& self.life_overrides.is_empty()
			&& self.buffs.is_empty()
			&& self.ailments.is_empty()
			&& self.pulses.is_empty()
			&& self.temporary.is_empty()
			&& self.frost_flags.is_empty()
			&& self.overheal.is_empty()
			&& self.suppression.is_empty()
			&& self.graves.is_empty()
			&& self.awakening.is_empty()
			&& self.pending_grave_choices.is_none()
			&& self.incarnations.is_empty()
			&& self.stances.is_empty()
			&& self.attachments.is_empty()
			&& self.spent.is_empty()
	}
}
pub fn life(game: &Game, id: i16) -> Life {
	if let Some((_, life)) = game.s25.life_overrides.iter().find(|row| row.0 == id) {
		return *life;
	}
	let code = card::AsUpped(card::AsShiny(game.get(id, Stat::card), false), false);
	SOURCE_LIFE.iter().find(|row| row.0 == code).map(|row| row.1).unwrap_or(Life::Living)
}
pub fn set_life(game: &mut Game, id: i16, value: Life) {
	let state = alloc::rc::Rc::make_mut(&mut game.s25);
	state.life_overrides.retain(|row| row.0 != id);
	state.life_overrides.push((id, value));
	if value == Life::Undead {
		state.ailments.retain(|a| a.target != id || !matches!(a.element, Element::Poison | Element::Bleed));
	}
}
pub fn cleanse(game: &mut Game, id: i16) {
	alloc::rc::Rc::make_mut(&mut game.s25).ailments.retain(|a| a.target != id);
	alloc::rc::Rc::make_mut(&mut game.s25).suppression.retain(|row| row.0 != id);
	game.set(id, Stat::poison, 0);
	game.set(id, Stat::frozen, 0);
	game.set(id, Stat::neuro, 0);
	game.set(id, Flag::neuro, false);
	// Native delay represents source stun, not an elemental stack.
}
pub fn restore(game: &mut Game, id: i16, amount: i16) {
	let cap = healing_ceiling(game, id).min(game.get(id, Stat::maxhp));
	let restored = amount.min((cap - game.get(id, Stat::hp)).max(0));
	let blocked = spend_suppression(game, id, restored);
	game.dmg(id, -(restored - blocked));
}
pub fn heal(game: &mut Game, id: i16, amount: i16) {
	match life(game, id) {
		Life::Living => {
			let cap = healing_ceiling(game, id).min(game.get(id, Stat::maxhp));
			let heal = amount.min((cap - game.get(id, Stat::hp)).max(0));
			let suppressed = spend_suppression(game, id, heal);
			game.dmg(id, -(heal - suppressed));
		}
		Life::Undead => {
			game.s25_direct_damage(id, (amount.saturating_mul(3) + 1) / 2);
		}
		Life::Mech => {}
	}
}
pub fn legal_target(game: &Game, source: i16, target: i16) -> bool {
	let Some(Skill::iconic_s25(index)) = game.getSkill(source, Event::Cast).first() else {
		return true;
	};
	if refinement::enabled(game) && game.get_kind(source)==Kind::Creature && equipment::active_element(game,source)==equipment::DamageElement::Heal {
  return game.has_id(target) && game.get_owner(target)==game.get_owner(source) && matches!(game.get_kind(target),Kind::Creature|Kind::Player);
 }
 if DEFINITIONS[*index as usize].gear.is_some() {
		return equipment::equip_legal(game, source, target);
	}
	if DEFINITIONS[*index as usize].effects.iter().any(|op| matches!(op, Op::Recall(_))) {
		if !game.has_id(target) {
			return false;
		}
		let owner = game.get_owner(target);
		let used = game.get_player(owner).hand_len();
		let released = usize::from(game.get_player(owner).hand_iter().any(|id| id == source));
		return used.saturating_sub(released) < 8;
	}
	true
}
#[derive(Clone, Copy)]
pub enum GlobalOp {
	Quanta(i16, i16),
	Drain(i16, i16),
	Noxmist(i16, i16),
	SurgeFire(i16, i16),
	SurgeFrost(i16, i16),
	SurgeStorm(i16, i16),
	Eclipse(i16, i16),
	Necromancy(i16, i16),
	GraveRob(i16, i16),
}
pub struct Definition {
	pub code: i16,
	pub source_id: &'static str,
	pub name: &'static str,
	pub element: i8,
	pub cost: i8,
	pub upgrade_cost: i8,
	pub target: Target,
	pub gear: Option<equipment::Spec>,
	pub body: Option<creatures::Profile>,
	pub damage_element: equipment::DamageElement,
	pub attack_type: equipment::AttackType,
	pub effects: &'static [Op],
	pub globals: &'static [GlobalOp],
	pub text: &'static str,
	pub skills: &'static [(Event, &'static [Skill])],
}
include!(concat!(env!("OUT_DIR"), "/iconic_s25.rs"));
pub fn definition(code: i16) -> Option<&'static Definition> {
	let code = card::AsUpped(card::AsShiny(code, false), false);
	if !(2500..2697).contains(&code) {
		return None;
	}
	DEFINITIONS.iter().find(|d| d.code == code)
}
pub fn targeted(index: i16) -> bool {
	matches!(
		DEFINITIONS[index as usize].target,
		Target::Enemy | Target::Ally | Target::OwnGrave | Target::Either
	)
}
pub fn resolve(index: i16, game: &mut Game, source: i16, target: i16) {
	let definition = &DEFINITIONS[index as usize];
 if refinement::enabled(game) && definition.source_id=="mg_special_arcane_barrier" {
  for id in game.get_player(game.get_owner(source)).creatures.into_iter().filter(|id|*id!=0) {refinement::immaterial(game,id,2);}
  return;
 }
 if refinement::enabled(game) && definition.body.is_some() && game.get_kind(source)==Kind::Creature {
  if definition.source_id=="il_blademaster_rio" {refinement::adrenaline(game,source);}
  else if definition.source_id=="il_beast_tamer_jason" {game.delay(target,1);}
  else if equipment::active_element(game,source)==equipment::DamageElement::Heal {actions::heal_activation(game,source,target);}else{refinement::hit(game,source,target);}
  return;
 }
	if definition.gear.is_some() {
		equipment::equip(game, source, target);
		return;
	}
	let enemy = game.get_foe(game.get_owner(source));
	// Freeze the target order before effects: deaths/replacements do not retarget later effects.
	let targets: alloc::vec::Vec<i16> = match definition.target {
		Target::Enemy | Target::Ally | Target::OwnGrave | Target::Either => alloc::vec![target],
		Target::None => alloc::vec::Vec::new(),
		Target::AllCreatures => game
			.get_player(game.get_owner(source))
			.creatures
			.iter()
			.chain(game.get_player(enemy).creatures.iter())
			.copied()
			.filter(|&id| id != 0)
			.collect(),
		Target::AllAllies => game
			.get_player(game.get_owner(source))
			.creatures
			.iter()
			.copied()
			.filter(|&id| id != 0)
			.collect(),
		Target::AllEnemies => {
			game.get_player(enemy).creatures.iter().copied().filter(|&id| id != 0).collect()
		}
	};
	let targets: alloc::vec::Vec<_> =
		targets.into_iter().filter(|id| targetable(game, source, *id)).collect();
	let targets: alloc::vec::Vec<_> = targets.into_iter().map(|id| (id, incarnation(game, id))).collect();
	for (id, birth) in targets {
		if incarnation(game, id) != birth {
			continue;
		}
		let primary_evaded = matches!(definition.target, Target::Enemy | Target::AllEnemies)
			&& !definition.effects.iter().any(|e| matches!(e, Op::Strip(..)))
			&& roll_dodge(game, id);
		let owner = game.get_owner(id);
		let original_slot = game.getIndex(id);
		let band = if original_slot >= 0 {
			row_band(game, owner, original_slot as usize)
				.into_iter()
				.filter(|(uid, _)| *uid == id || collateral_targetable(game, source, *uid))
				.map(|(uid, distance)| (uid, distance, incarnation(game, uid)))
				.collect()
		} else {
			alloc::vec::Vec::new()
		};
		for effect in definition.effects {
			match *effect {
				Op::Equip(_) => {}
				Op::AttackStance(_) => {
					if game.getIndex(id) >= 0 && incarnation(game, id) == birth {
						actions::set_stance(game, id, false);
					}
					continue;
				}
				Op::Revive(_) => {
					if grave::regrowth_target(game, source, id) {
						grave::raise(game, game.get_owner(source), id, Life::Living);
					}
					continue;
				}
				Op::BandElement(element, core, near, far) => {
					for &(uid, distance, epoch) in &band {
						if game.getIndex(uid) >= 0
							&& incarnation(game, uid) == epoch
							&& !(if uid == id { primary_evaded } else { roll_dodge(game, uid) })
						{
							equipment::area_spell_damage(
								game,
								uid,
								match distance.abs() {
									0 => core,
									1 => near,
									_ => far,
								},
								definition.damage_element,
								definition.attack_type,
							);
							if game.getIndex(uid) >= 0
								&& incarnation(game, uid) == epoch
								&& !(element == Element::Fire
									&& equipment::keyword(game, uid, "FIRE_IMMUNE") > 0)
							{
								add_pips(game, uid, element, 1, if distance.abs() <= 1 { 100 } else { 50 });
							}
						}
					}
					continue;
				}
				Op::BandDamage(core, near, far) => {
					for &(uid, distance, epoch) in &band {
						if game.getIndex(uid) >= 0
							&& incarnation(game, uid) == epoch
							&& !(if uid == id { primary_evaded } else { roll_dodge(game, uid) })
						{
							equipment::area_spell_damage(
								game,
								uid,
								match distance.abs() {
									0 => core,
									1 => near,
									_ => far,
								},
								definition.damage_element,
								definition.attack_type,
							);
						}
					}
					continue;
				}
				Op::NeighborDamage(amount) => {
					for &(uid, distance, epoch) in &band {
						if distance.abs() == 1
							&& incarnation(game, uid) == epoch
							&& game.getIndex(uid) >= 0
							&& !roll_dodge(game, uid)
						{
							equipment::area_spell_damage(
								game,
								uid,
								amount,
								definition.damage_element,
								definition.attack_type,
							);
						}
					}
					continue;
				}
				_ => {}
			}
			if primary_evaded {
				continue;
			}
			// A lethal earlier effect cannot apply a later status to its death replacement.
			if !game.has_id(id)
				|| incarnation(game, id) != birth
				|| game.getIndex(id) < 0
				|| game.get_kind(id) != Kind::Creature
				|| game.get_owner(id)
					!= match definition.target {
						Target::Ally | Target::AllAllies => game.get_owner(source),
						Target::AllCreatures => game.get_owner(id),
						_ => enemy,
					} {
				continue;
			}
			match *effect {
				Op::Ritual(_) => {
					let amount = game.get(id, Stat::hp);
					game.die(id);
					grant_temporary(game, game.get_owner(source), amount);
				}
				Op::PoisonDamage(amount) => {
					equipment::damage(
						game,
						id,
						amount,
						definition.damage_element,
						definition.attack_type,
						false,
					);
				}
				Op::Damage(amount) => {
					equipment::damage(
						game,
						id,
						amount,
						definition.damage_element,
						definition.attack_type,
						false,
					);
				}
				Op::TrueDamage(amount) => {
					equipment::damage(
						game,
						id,
						amount,
						definition.damage_element,
						definition.attack_type,
						true,
					);
				}
				Op::Strip(_) => equipment::discard_all(game, id, true),
				Op::Steal(_) => equipment::steal(game, source, id),
				Op::AttackStance(..) => unreachable!(),
				Op::Delay(turns) => game.delay(id, turns),
				Op::EnemyDelay(turns) => {
					if game.get_owner(id) == enemy {
						game.delay(id, turns);
					}
				}
				Op::Buff(kind, amount, turns) => apply_buff(game, id, kind, amount, turns),
				Op::Pips(element, amount, _) => {
					if element != Element::Fire || equipment::keyword(game, id, "FIRE_IMMUNE") == 0 {
						apply_stacks(game, id, element, amount);
					}
				}
				Op::HealRepeat(amount, left) => {
					pulse(game, game.get_owner(id), id, PulseKind::Heal, amount, left, 0)
				}
				Op::Equip(..)
				| Op::Revive(..)
				| Op::BandElement(..)
				| Op::BandDamage(..)
				| Op::NeighborDamage(..) => {
					unreachable!()
				}
				Op::Heal(amount) => heal(game, id, amount),
				Op::MaxHeal(_) => heal(game, id, game.get(id, Stat::maxhp)),
				Op::HealCleanse(amount) => {
					let living = life(game, id);
					heal(game, id, amount);
					if living != Life::Undead && game.getIndex(id) >= 0 {
						cleanse(game, id);
					}
				}
				Op::Cleanse(_) => cleanse(game, id),
				Op::Overheal(amount) => overheal(game, id, amount),
				Op::Recall(_) => {
					let owner = game.get_owner(id);
					if !game.get_player(owner).hand_full() {
						equipment::return_all(game, id);
						game.remove_observed(id);
						game.reset_card(id);
						lifecycle::restore_identity(game, id);
						next_incarnation(game, id);
						grave::clear_transient(game, id);
						game.addCard(owner, id);
					}
				}
			}
		}
	}
	for effect in definition.globals {
		resolve_global(game, source, *effect);
	}
}
// AI values only rank legal native actions; resolution always uses the same program above.
pub fn ai_value(index: i16) -> i32 {
	DEFINITIONS[index as usize]
		.effects
		.iter()
		.map(|effect| match effect {
			Op::Damage(n) | Op::TrueDamage(n) => i32::from(*n),
			Op::Delay(n) => i32::from(*n) * 2,
			_ => 4,
		})
		.sum()
}

#[derive(Clone, Copy, Hash, PartialEq, Eq, Debug)]
pub enum Element {
	Fire,
	Frost,
	Storm,
	Poison,
	Hex,
	Shred,
	Bleed,
}
#[derive(Clone, Copy, Hash, PartialEq, Eq, Debug)]
pub enum BuffKind {
	Attack,
	Hp,
	Armor,
	Resist,
	Dodge,
	Speed,
	SpellAttack,
	ElementAttack(i8),
	ElementProc(i8),
}
#[derive(Clone, Hash)]
pub struct Buff {
	pub target: i16,
	pub kind: BuffKind,
	pub amount: i16,
	pub expires: u32,
}
#[derive(Clone, Hash)]
pub struct Ailment {
	pub target: i16,
	pub element: Element,
	pub stacks: i16,
}
#[derive(Clone, Copy, Hash)]
pub enum PulseKind {
	Heal,
	Damage,
	Quanta,
	Drain,
}
#[derive(Clone, Hash)]
pub struct Pulse {
	pub incarnation: u64,
	pub owner: i16,
	pub target: i16,
	pub kind: PulseKind,
	pub amount: i16,
	pub left: i16,
	pub element: i8,
}
pub fn stacks(game: &Game, id: i16, element: Element) -> i16 {
	game.s25.ailments.iter().filter(|a| a.target == id && a.element == element).map(|a| a.stacks).sum()
}
pub fn buff_value(game: &Game, id: i16, kind: BuffKind) -> i16 {
	let values = game.s25.buffs.iter().filter(|b| b.target == id && b.kind == kind).map(|b| b.amount);
	if matches!(kind, BuffKind::Dodge | BuffKind::Resist) {
		values.max().unwrap_or(0)
	} else {
		values.sum()
	}
}
pub fn apply_buff(game: &mut Game, id: i16, kind: BuffKind, amount: i16, turns: i16) {
	if amount == 0 {
		return;
	}
	if kind == BuffKind::Attack {
		game.incrAtk(id, amount);
	} else if kind == BuffKind::Hp {
		game.set(id, Stat::maxhp, game.get(id, Stat::maxhp) + amount);
		game.set(id, Stat::hp, game.get(id, Stat::hp) + amount);
	}
	let expires =
		if turns < 0 { u32::MAX } else { game.s25.clock + if turns == 0 { 1 } else { turns as u32 * 2 } };
	let state = alloc::rc::Rc::make_mut(&mut game.s25);
	if matches!(kind, BuffKind::Dodge | BuffKind::Resist) {
		if let Some(current) = state.buffs.iter_mut().find(|b| b.target == id && b.kind == kind) {
			current.amount = if kind == BuffKind::Dodge {
				current.amount.saturating_add(amount)
			} else {
				current.amount.max(amount)
			};
			current.expires = current.expires.max(expires);
			return;
		}
	}
	state.buffs.push(Buff { target: id, kind, amount, expires });
}
pub fn add_pips(game: &mut Game, id: i16, element: Element, amount: i16, chance: i16) {
	if chance <= 0
		|| amount <= 0
		|| life(game, id) == Life::Undead && matches!(element, Element::Poison | Element::Bleed)
	{
		return;
	}
	let applications = chance / 100 + i16::from(chance % 100 > 0 && game.upto(100) < (chance % 100) as u32);
	if applications == 0 {
		return;
	}
	apply_stacks(game, id, element, amount.saturating_mul(applications));
}
pub fn apply_stacks(game: &mut Game, id: i16, element: Element, count: i16) {
 if refinement::enabled(game) && count>0 {
  if element==Element::Poison {game.poison(id,count);return;}
  if element==Element::Frost {game.freeze(id,game.get(id,Stat::frozen).saturating_add(count));return;}
 }
	if count <= 0
		|| (equipment::stack_immune(game, id)
			|| creatures::stack_immune(game, id)
			|| creatures::pip_immune(game, id, element))
		|| life(game, id) == Life::Undead && matches!(element, Element::Poison | Element::Bleed)
	{
		return;
	}
	let state = alloc::rc::Rc::make_mut(&mut game.s25);
	if let Some(row) = state.ailments.iter_mut().find(|a| a.target == id && a.element == element) {
		row.stacks = row.stacks.saturating_add(count);
	} else {
		state.ailments.push(Ailment { target: id, element, stacks: count });
	}
	if element == Element::Bleed {
		let cap = healing_ceiling(game, id);
		if game.get(id, Stat::hp) > cap {
			game.set(id, Stat::hp, cap);
		}
		if game.truehp(id) <= 0 {
			game.die(id);
		}
	}
}
pub fn armor_value(game: &Game, id: i16) -> i16 {
	(buff_value(game, id, BuffKind::Armor)
		+ equipment::stat(game, id, |s| s.armor)
		+ creatures::armor(game, id)
		- stacks(game, id, Element::Shred))
	.max(0)
}
pub fn modify_damage_raw(game: &Game, id: i16, damage: i16, tick: bool) -> i16 {
	if damage <= 0 {
		return damage;
	}
	let product = i32::from(damage) * i32::from(100 - buff_value(game, id, BuffKind::Resist).clamp(0, 100));
	(((product + if tick { 0 } else { 99 }) / 100).min(i16::MAX as i32) as i16).max(0)
}
pub fn modify_damage(game: &Game, id: i16, damage: i16, tick: bool) -> i16 {
	if damage <= 0 {
		return damage;
	}
	modify_damage_raw(game, id, damage, tick).saturating_sub(armor_value(game, id)).max(0)
}
pub fn begin_handoff(game: &mut Game) {
	upkeep::end_owner(game, game.turn);
	lifecycle::end_owner(game, game.turn);
	alloc::rc::Rc::make_mut(&mut game.s25).clock += 1;
	let clock = game.s25.clock;
	let expired: alloc::vec::Vec<_> =
		game.s25.temporary.iter().filter(|q| q.expires <= clock).cloned().collect();
	alloc::rc::Rc::make_mut(&mut game.s25).temporary.retain(|q| q.expires > clock);
	for lease in expired {
		let available = game.get_player(lease.owner).quanta[(lease.element - 1) as usize] as i16;
		game.spend(lease.owner, lease.element as i16, lease.amount.min(available));
	}
}
pub fn owner_start(game: &mut Game, owner: i16) {
 if refinement::enabled(game) {refinement::owner_start(game,owner);}
	let previous = game.presentation_context(0, 2);
	lifecycle::owner_start(game, owner);
 special_actions::owner_start(game,owner);
	let owned: alloc::vec::Vec<_> =
		game.s25.spent.iter().filter(|r| game.get_owner(r.0) == owner).map(|r| r.0).collect();
	alloc::rc::Rc::make_mut(&mut game.s25).spent.retain(|r| !owned.contains(&r.0));
	let waking: alloc::vec::Vec<_> =
		game.s25.awakening.iter().copied().filter(|id| game.get_owner(*id) == owner).collect();
	alloc::rc::Rc::make_mut(&mut game.s25).awakening.retain(|id| !waking.contains(id));
	for id in waking {
		if game.getIndex(id) >= 0 {
			game.set(id, Stat::casts, 1);
		}
	}
	let units = game.get_player(owner).creatures;
	alloc::rc::Rc::make_mut(&mut game.s25).frost_flags.retain(|id| !units.contains(id));
	for id in units.into_iter().filter(|id| *id != 0) {
		let before = game.presentation_state();
		for element in [Element::Fire, Element::Frost, Element::Storm, Element::Poison] {
			if game.getIndex(id) < 0 {
				break;
			}
			let count = stacks(game, id, element);
			if count <= 0 {
				continue;
			}
			match element {
				Element::Fire | Element::Storm => {
					if element != Element::Fire || equipment::keyword(game, id, "FIRE_IMMUNE") == 0 {
						let e = if element == Element::Fire {
							equipment::DamageElement::Fire
						} else {
							equipment::DamageElement::Storm
						};
						if refinement::enabled(game) && element==Element::Fire{game.s25_direct_damage(id,count);}else{game.dmg(id, creatures::tick_damage(game, id, e, count));}
					}
				}
				Element::Poison => {
					if life(game, id) != Life::Undead && !creatures::poison_immune(game, id) {
						if equipment::rotborn(game, id) {
							restore(
								game,
								id,
								creatures::tick_damage(game, id, equipment::DamageElement::Poison, count),
							);
						} else {
							game.s25_direct_damage(
								id,
								creatures::tick_damage(game, id, equipment::DamageElement::Poison, count),
							);
						}
					}
				}
				Element::Frost => {
					if count >= 2 || game.upto(2) == 0 {
						alloc::rc::Rc::make_mut(&mut game.s25).frost_flags.push(id);
					}
				}
				_ => {}
			}
		}
		let state = alloc::rc::Rc::make_mut(&mut game.s25);
		for a in state.ailments.iter_mut().filter(|a| a.target == id) {
			a.stacks -= 1;
		}
		state.ailments.retain(|a| a.stacks > 0);
		game.observe_state_changes(&before);
	}
	for id in units.into_iter().filter(|id| *id != 0) {
		if game.getIndex(id) < 0 {
			continue;
		}
		let budget = stacks(game, id, Element::Fire);
		let state = alloc::rc::Rc::make_mut(&mut game.s25);
		state.suppression.retain(|row| row.0 != id);
		if budget > 0 {
			state.suppression.push((id, budget));
		}
	}
	equipment::owner_start(game, owner);
	let pulses = game.s25.pulses.clone();
	for pulse in pulses.iter().filter(|p| p.owner == owner) {
		if pulse.target == owner && matches!(pulse.kind, PulseKind::Quanta | PulseKind::Drain) {
			let amount = if matches!(pulse.kind, PulseKind::Drain) { pulse.amount } else { -pulse.amount };
			game.spend(owner, pulse.element as i16, amount);
		} else if pulse_valid(game, pulse) {
			match pulse.kind {
				PulseKind::Heal => heal(game, pulse.target, pulse.amount),
				PulseKind::Damage => {
					equipment::damage(
						game,
						pulse.target,
						pulse.amount,
						equipment::DamageElement::Poison,
						equipment::AttackType::Spell,
						true,
					);
				}
				_ => {}
			}
		}
	}
	let state = alloc::rc::Rc::make_mut(&mut game.s25);
	for p in state.pulses.iter_mut().filter(|p| p.owner == owner) {
		p.left -= 1;
	}
	state.pulses.retain(|p| p.left > 0);
	let clock = game.s25.clock;
	let expired: alloc::vec::Vec<_> =
		game.s25.buffs.iter().filter(|b| b.expires <= clock).cloned().collect();
	alloc::rc::Rc::make_mut(&mut game.s25).buffs.retain(|b| b.expires > clock);
	for buff in expired {
		if game.has_id(buff.target) && game.getIndex(buff.target) >= 0 {
			match buff.kind {
				BuffKind::Attack => game.incrAtk(buff.target, -buff.amount),
				BuffKind::Hp => {
					let max = (game.get(buff.target, Stat::maxhp) - buff.amount).max(1);
					game.set(buff.target, Stat::maxhp, max);
					let ceiling = max + overheal_value(game, buff.target);
					if game.get(buff.target, Stat::hp) > ceiling {
						game.set(buff.target, Stat::hp, ceiling);
					}
				}
				_ => {}
			}
		}
	}
	upkeep::owner_start(game, owner);
 if refinement::enabled(game){refinement::player_burn(game,owner);}
	game.presentation_context(previous.0, previous.1);
}
pub fn pulse(
	game: &mut Game,
	owner: i16,
	target: i16,
	kind: PulseKind,
	amount: i16,
	left: i16,
	element: i8,
) {
	if left > 0 {
		let birth = incarnation(game, target);
		if matches!(kind, PulseKind::Heal) {
			let state = alloc::rc::Rc::make_mut(&mut game.s25);
			if let Some(current) = state
				.pulses
				.iter_mut()
				.find(|p| p.target == target && p.incarnation == birth && matches!(p.kind, PulseKind::Heal))
			{
				current.amount = current.amount.max(amount);
				current.left = current.left.max(left);
				current.owner = owner;
				return;
			}
		}
		alloc::rc::Rc::make_mut(&mut game.s25).pulses.push(Pulse {
			incarnation: birth,
			owner,
			target,
			kind,
			amount,
			left,
			element,
		});
	}
}
pub fn slot_position(slot: usize) -> (i16, i16) {
	const CENTER: [i16; 7] = [3, 2, 4, 1, 5, 0, 6];
	const OUTER: [i16; 8] = [3, 4, 2, 5, 1, 6, 0, 7];
	if slot < 7 {
		(1, CENTER[slot])
	} else if slot < 15 {
		(0, OUTER[slot - 7])
	} else {
		(2, OUTER[slot - 15])
	}
}
pub fn row_band(game: &Game, owner: i16, slot: usize) -> alloc::vec::Vec<(i16, i16)> {
	row_cells(game, owner, slot, 2)
}
pub fn row_cells(game: &Game, owner: i16, slot: usize, max_distance: i16) -> alloc::vec::Vec<(i16, i16)> {
	let (row, column) = slot_position(slot);
	let mut result = alloc::vec::Vec::new();
	for (index, id) in game.get_player(owner).creatures.into_iter().enumerate() {
		if id != 0 {
			let (r, c) = slot_position(index);
			if r == row && (c - column).abs() <= max_distance {
				result.push((id, c - column));
			}
		}
	}
	result.sort_by_key(|entry| (entry.1.abs(), entry.1));
	result
}

pub fn roll_dodge(game: &mut Game, id: i16) -> bool {
	let chance = dodge_chance(game, id);
	chance > 0 && game.upto(100) < chance as u32
}
pub fn attack_adjustment(game: &Game, id: i16) -> i16 {
	if game.get(id, Stat::card) == 0 {
		return 0;
	}
	let code = card::AsUpped(card::AsShiny(game.get(id, Stat::card), false), false);
	let spell = equipment::active_attack_type(game, id) == equipment::AttackType::Spell;
	(if spell { buff_value(game, id, BuffKind::SpellAttack) } else { 0 })
		+ buff_value(
			game,
			game.get_owner(id),
			BuffKind::ElementAttack(equipment::element_channel(equipment::active_element(game, id))),
		) + creatures::attack_adjustment(game, id)
		+ equipment::conditional_attack(game, id)
		- stacks(game, id, Element::Hex)
}
pub fn attack_steps(game: &Game, id: i16) -> i16 {
	attack_steps_at_hp(game, id, game.truehp(id))
}
pub fn attack_steps_at_hp(game: &Game, id: i16, herd_hp: i16) -> i16 {
	let code = card::AsUpped(card::AsShiny(game.get(id, Stat::card), false), false);
	let speed = SOURCE_SPEED.iter().find(|r| r.0 == code).map(|r| r.1).unwrap_or(1);
	(speed.max(1)
		+ creatures::speed_adjustment(game, id)
		+ creatures::own_keyword(game, id, "HERDSTRIKE").saturating_mul(herd_hp)
		+ equipment::stat(game, id, |s| s.speed)
		+ buff_value(game, id, BuffKind::Speed)
		- stacks(game, id, Element::Frost)
		- game.get(id, Stat::delayed))
	.clamp(0, 100)
}

pub fn resolve_global(game: &mut Game, source: i16, effect: GlobalOp) {
	let owner = game.get_owner(source);
	let enemy = game.get_foe(owner);
	let mark = game.get_player(owner).mark;
	match effect {
		GlobalOp::GraveRob(..) => equipment::grave_rob(game, source),
		GlobalOp::Necromancy(..) => grave::necromancy(game, source),
		GlobalOp::Eclipse(amount, repeat) => {
			let ids: alloc::vec::Vec<_> = game
				.get_player(owner)
				.creatures
				.iter()
				.chain(game.get_player(enemy).creatures.iter())
				.copied()
				.filter(|id| *id != 0)
				.collect();
			for id in ids {
				if !targetable(game, source, id) {
					continue;
				}
				let code = card::AsUpped(card::AsShiny(game.get(id, Stat::card), false), false);
				if life(game, id) == Life::Undead || SOURCE_SHADOW.contains(&code) {
					apply_buff(game, id, BuffKind::Attack, amount, repeat);
					apply_buff(game, id, BuffKind::Armor, amount, repeat);
				}
			}
		}
		GlobalOp::Quanta(amount, repeat) => {
			game.spend(owner, mark as i16, -amount);
			pulse(game, owner, owner, PulseKind::Quanta, amount, repeat - 1, mark);
		}
		GlobalOp::Drain(amount, repeat) => {
			let mark = game.get_player(enemy).mark;
			pulse(game, enemy, enemy, PulseKind::Drain, amount, repeat, mark);
		}
		GlobalOp::Noxmist(amount, repeat) => {
			let enemies: alloc::vec::Vec<_> = game
				.get_player(enemy)
				.creatures
				.into_iter()
				.filter(|id| *id != 0 && targetable(game, source, *id))
				.collect();
			for id in enemies {
				if !roll_dodge(game, id) {
					pulse(game, enemy, id, PulseKind::Damage, amount, repeat, 0);
				}
			}
			for id in game.get_player(owner).creatures.into_iter().filter(|id| *id != 0) {
				apply_buff(game, id, BuffKind::Dodge, 30, 2);
			}
		}
		GlobalOp::SurgeFire(..) | GlobalOp::SurgeFrost(..) | GlobalOp::SurgeStorm(..) => {
			let (element, native) = match effect {
				GlobalOp::SurgeFire(..) => (Element::Fire, 6),
				GlobalOp::SurgeFrost(..) => (Element::Frost, 7),
				_ => (Element::Storm, 9),
			};
			let enemies: alloc::vec::Vec<_> = game
				.get_player(enemy)
				.creatures
				.into_iter()
				.filter(|id| *id != 0 && targetable(game, source, *id))
				.collect();
			for id in enemies {
				if !roll_dodge(game, id) {
					let e = match element {
						Element::Fire => equipment::DamageElement::Fire,
						Element::Frost => equipment::DamageElement::Frost,
						_ => equipment::DamageElement::Storm,
					};
					equipment::damage(game, id, 2, e, equipment::AttackType::Spell, false);
					if game.getIndex(id) >= 0
						&& !(element == Element::Fire && equipment::keyword(game, id, "FIRE_IMMUNE") > 0)
					{
						apply_stacks(game, id, element, 2);
					}
				}
			}
			apply_buff(game, owner, BuffKind::ElementAttack(native), 1, 0);
			apply_buff(game, owner, BuffKind::ElementProc(native), 100, 0);
		}
	}
}

#[derive(Clone, Hash)]
pub struct TemporaryQuanta {
	pub owner: i16,
	pub element: i8,
	pub amount: i16,
	pub expires: u32,
}
pub fn grant_temporary(game: &mut Game, owner: i16, amount: i16) {
	let before = game.get_player(owner).quanta;
	let mark = game.get_player(owner).mark;
	game.spend(owner, mark as i16, -amount);
	let after = game.get_player(owner).quanta;
	let expires = game.s25.clock + 1;
	for element in 0..12 {
		let added = after[element] as i16 - before[element] as i16;
		if added > 0 {
			alloc::rc::Rc::make_mut(&mut game.s25).temporary.push(TemporaryQuanta {
				owner,
				element: element as i8 + 1,
				amount: added,
				expires,
			});
		}
	}
}
pub fn consume_temporary(game: &mut Game, owner: i16, element: i8, mut amount: i16) {
	let state = alloc::rc::Rc::make_mut(&mut game.s25);
	for lease in state.temporary.iter_mut().filter(|q| q.owner == owner && q.element == element) {
		let spent = amount.min(lease.amount);
		lease.amount -= spent;
		amount -= spent;
		if amount == 0 {
			break;
		}
	}
	state.temporary.retain(|q| q.amount > 0);
}

/// Source stun taxes action steps. Existing native freeze remains a separate native lock.
pub fn attack_unit(game: &mut Game, id: i16, data: &crate::skill::ProcData) {
 if refinement::enabled(game) && creatures::profile(game,id).is_some(){refinement::attack(game,id,data);return;}
	if creatures::profile(game, id).is_some() {
		while actions::ready(game, id) {
			let Some(target) = actions::automatic_target(game, id) else {
				break;
			};
			actions::attack(game, id, target);
			if game.getIndex(id) < 0 || game.winner != 0 {
				break;
			}
		}
		lifecycle::finish_combat(game, id);
		if game.getIndex(id) >= 0 {
			game.set(id, Stat::casts, 1);
			game.maybeDecrStatus(id, Stat::frozen);
			game.maybeDecrStatus(id, Stat::delayed);
		}
		alloc::rc::Rc::make_mut(&mut game.s25).frost_flags.retain(|uid| *uid != id);
		return;
	}

	if game.s25.awakening.contains(&id) {
		game.set(id, Stat::casts, 0);
		game.maybeDecrStatus(id, Stat::frozen);
		game.maybeDecrStatus(id, Stat::delayed);
		alloc::rc::Rc::make_mut(&mut game.s25).frost_flags.retain(|uid| *uid != id);
		return;
	}
	let steps = if game.s25.frost_flags.contains(&id) || equipment::keyword(game, id, "UNTARGETABLE") > 0 {
		0
	} else {
		actions::remaining(game, id)
	};
	let delayed = game.get(id, Stat::delayed);
	let frozen = game.get(id, Stat::frozen);
	alloc::rc::Rc::make_mut(&mut game.s25).frost_flags.retain(|uid| *uid != id);
	if steps == 0 {
		game.set(id, Stat::casts, 1);
		game.maybeDecrStatus(id, Stat::frozen);
		game.maybeDecrStatus(id, Stat::delayed);
		return;
	}
	game.set(id, Stat::delayed, 0);
	for step in 0..steps {
		if game.getIndex(id) < 0 || frozen > 0 && step > 0 {
			break;
		}
		game.v_attack(id, data);
	}
	if game.getIndex(id) >= 0 {
		let remaining = game.get(id, Stat::delayed).max((delayed - 1).max(0));
		game.set(id, Stat::delayed, remaining);
	}
}

pub fn overheal_value(game: &Game, id: i16) -> i16 {
	game.s25.overheal.iter().find(|row| row.0 == id).map(|row| row.1).unwrap_or(0)
}
pub fn healing_ceiling(game: &Game, id: i16) -> i16 {
	(game.get(id, Stat::maxhp) + overheal_value(game, id) - stacks(game, id, Element::Bleed)).max(0)
}
pub fn overheal(game: &mut Game, id: i16, amount: i16) {
	let grant = if stacks(game, id, Element::Bleed) > 0 {
		amount.min((healing_ceiling(game, id) - game.get(id, Stat::hp)).max(0))
	} else {
		amount
	};
	if grant <= 0 {
		return;
	}
	if stacks(game, id, Element::Bleed) == 0 {
		let state = alloc::rc::Rc::make_mut(&mut game.s25);
		if let Some(row) = state.overheal.iter_mut().find(|row| row.0 == id) {
			row.1 += grant;
		} else {
			state.overheal.push((id, grant));
		}
	}
	game.set(id, Stat::hp, game.get(id, Stat::hp) + grant);
}
pub fn erode_overheal(game: &mut Game, id: i16, amount: i16) {
	let state = alloc::rc::Rc::make_mut(&mut game.s25);
	for row in state.overheal.iter_mut().filter(|row| row.0 == id) {
		row.1 = (row.1 - amount).max(0);
	}
	state.overheal.retain(|row| row.1 > 0);
}
pub fn spend_suppression(game: &mut Game, id: i16, amount: i16) -> i16 {
	let state = alloc::rc::Rc::make_mut(&mut game.s25);
	let mut spent = 0;
	if let Some(row) = state.suppression.iter_mut().find(|row| row.0 == id) {
		spent = amount.min(row.1);
		row.1 -= spent;
	}
	state.suppression.retain(|row| row.1 > 0);
	spent
}
pub fn poison_amount(game: &Game, id: i16, amount: i16) -> i16 {
	if life(game, id) == Life::Undead && amount > 0 {
		(amount + 1) / 2
	} else {
		amount
	}
}

pub fn grave_selection(game: &Game, source: i16) -> bool {
	if !game.has_id(source) {
		return false;
	}
	match game.getSkill(source, Event::Cast).first() {
		Some(Skill::iconic_s25(index)) => matches!(DEFINITIONS[*index as usize].target, Target::OwnGrave),
		_ => false,
	}
}

/// Sleep hides a new body from opponents until its next owner turn, not from allies.
pub fn targetable(game: &Game, source: i16, target: i16) -> bool {
	if !game.has_id(target) {
		return false;
	}
	if game.get_owner(source) != game.get_owner(target)
		&& creatures::own_keyword(game, target, "UNTARGETABLE_UNTIL_LAST") > 0
		&& game
			.get_player(game.get_owner(target))
			.creatures
			.into_iter()
			.any(|uid| uid != target && creatures::live(game, uid))
	{
		return false;
	}
	collateral_targetable(game, source, target)
}
pub fn collateral_targetable(game: &Game, source: i16, target: i16) -> bool {
	if !game.has_id(target) {
		return false;
	}
	if equipment::keyword(game, target, "UNTARGETABLE") > 0 {
		return false;
	}
	!(game.get_kind(target) == Kind::Creature
		&& game.s25.awakening.contains(&target)
		&& game.get_owner(target) != game.get_owner(source))
}

pub fn incarnation(game: &Game, id: i16) -> u64 {
	game.s25.incarnations.iter().find(|row| row.0 == id).map(|row| row.1).unwrap_or(0)
}
pub fn next_incarnation(game: &mut Game, id: i16) {
	let value = incarnation(game, id).checked_add(1).expect("S25 incarnation exhausted");
	let state = alloc::rc::Rc::make_mut(&mut game.s25);
	if let Some(row) = state.incarnations.iter_mut().find(|row| row.0 == id) {
		row.1 = value;
	} else {
		state.incarnations.push((id, value));
	}
}
pub fn pulse_valid(game: &Game, pulse: &Pulse) -> bool {
	game.has_id(pulse.target)
		&& game.get_kind(pulse.target) == Kind::Creature
		&& game.getIndex(pulse.target) >= 0
		&& incarnation(game, pulse.target) == pulse.incarnation
}

pub fn dodge_chance(game: &Game, id: i16) -> i16 {
	(buff_value(game, id, BuffKind::Dodge) + equipment::keyword(game, id, "DODGE")).clamp(0, 80)
}

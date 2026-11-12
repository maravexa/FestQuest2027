#![no_std]
#![allow(non_camel_case_types)]
#![allow(non_snake_case)]
#![allow(non_upper_case_globals)]

use alloc::borrow::Cow;
use alloc::boxed::Box;
use alloc::rc::Rc;
use alloc::string::{String, ToString};
use alloc::vec;
use alloc::vec::Vec;
use core::default::Default;
use core::fmt::{self, Display, Write};
use core::hash::{Hash, Hasher};
use core::iter::once;

use fxhash::FxHasher64;
#[cfg(target_arch = "wasm32")]
use wasm_bindgen::prelude::*;

use crate::card::{self, Card, Cards};
use crate::etg;
use crate::generated;
use crate::rng::Pcg32;
use crate::set_panic_hook;
use crate::skill::{Event, ProcData, Skill, SkillName, Skills};
use crate::text::SkillThing;

#[cfg_attr(target_arch = "wasm32", wasm_bindgen)]
#[derive(Clone, Copy, Hash, Eq, PartialEq)]
pub enum CardSet {
	Open,
	Original,
}

#[cfg_attr(target_arch = "wasm32", wasm_bindgen)]
#[derive(Clone, Copy, Default, Hash, Eq, PartialEq, Ord, PartialOrd)]
pub enum Kind {
	#[default]
	Weapon,
	Shield,
	Permanent,
	Spell,
	Creature,
	Player,
}

#[derive(Clone, Default)]
pub struct ThingData {
	pub kind: Kind,
	pub owner: i16,
	pub flag: Flag,
	pub status: Status,
	pub skill: Skills,
}

impl ThingData {
	fn hash(&self, hasher: &mut FxHasher64) {
		self.flag.0.hash(hasher);
		for &(k, v) in self.status.iter() {
			if v != 0 {
				k.hash(hasher);
				v.hash(hasher);
			}
		}
		for (k, v) in self.skill.iter() {
			if !v.is_empty() {
				k.hash(hasher);
				v.hash(hasher);
			}
		}
	}
}

#[derive(Clone, Default)]
pub struct PlayerData {
	pub foe: i16,
	pub leader: i16,
	pub weapon: i16,
	pub shield: i16,
	pub mark: i8,
	pub markpower: i8,
	pub deckpower: u8,
	pub drawpower: u8,
	/// Halfbloods draw twice only when beginning the draw step with at most two cards.
	pub low_hand_draw: bool,
	pub tax: u8,
	pub quanta: [u8; 12],
	pub creatures: [i16; 23],
	pub permanents: [i16; 16],
	pub hand: [i16; 8],
	pub deck: Rc<Vec<i16>>,
}

impl PlayerData {
	pub fn quanta(&self, q: i16) -> u8 {
		self.quanta[(q - 1) as usize]
	}

	pub fn deck_mut(&mut self) -> &mut Vec<i16> {
		Rc::make_mut(&mut self.deck)
	}

	pub fn hand_full(&self) -> bool {
		self.hand[7] != 0
	}

	pub fn hand_len(&self) -> usize {
		self.hand_iter().count()
	}

	pub fn hand_last(&self) -> i16 {
		if self.hand[0] == 0 {
			return 0;
		} else {
			let mut idx = 7;
			loop {
				if self.hand[idx] != 0 {
					return self.hand[idx];
				}
				idx -= 1;
			}
		}
	}

	pub fn hand_push(&mut self, id: i16) -> i32 {
		for (idx, handid) in self.hand.iter_mut().enumerate() {
			if *handid == 0 {
				*handid = id;
				return idx as i32;
			}
		}
		-1
	}

	pub fn hand_remove(&mut self, idx: usize) {
		for i in idx..7 {
			self.hand[i] = self.hand[i + 1];
		}
		self.hand[7] = 0;
	}

	pub fn hand_iter(&self) -> impl Iterator<Item = i16> + use<> {
		self.hand.into_iter().take_while(|&id| id != 0)
	}
}

#[cfg_attr(target_arch = "wasm32", wasm_bindgen)]
#[derive(Clone, Copy, Hash, Eq, PartialEq)]
pub enum Phase {
	Mulligan = 0,
	Play = 1,
	End = 2,
}

#[derive(Clone, Copy)]
pub enum GameMove {
	End(i16),
	Cast(i16, i16),
	Accept,
	Mulligan,
	Shuffle(i16),
	Foe(i16),
	Resign(i16),
    S25Stance(i16,bool),
 S25Attack(i16,i16),
 S25SweepLeft(i16,i16),
 S25Restless(i16),
 S25Recycle(i16,i16),
 S25Raise(i16,i16),
 S25ChooseLaunch(i16,i16),
 S25Launch(i16,i16),
 S25ChooseDisable(i16,i16),
}

impl From<GameMove> for [i16; 3] {
	fn from(cmd: GameMove) -> [i16; 3] {
		match cmd {
			GameMove::End(t) => [0, 0, t],
			GameMove::Cast(c, t) => [1, c, t],
			GameMove::Accept => [2, 0, 0],
			GameMove::Mulligan => [3, 0, 0],
			GameMove::Shuffle(t) => [4, 0, t],
			GameMove::Foe(t) => [5, 0, t],
			GameMove::Resign(c) => [6, c, 0],
            GameMove::S25Stance(c,defense)=>[7,c,i16::from(defense)],
 GameMove::S25Attack(c,t)=>[8,c,t],
 GameMove::S25SweepLeft(c,t)=>[9,c,t],
 GameMove::S25Restless(c)=>[10,c,0],
 GameMove::S25Recycle(c,t)=>[11,c,t],
 GameMove::S25Raise(c,t)=>[12,c,t],
 GameMove::S25ChooseLaunch(c,t)=>[13,c,t],
 GameMove::S25Launch(c,t)=>[14,c,t],
 GameMove::S25ChooseDisable(c,t)=>[15,c,t],
		}
	}
}

impl From<[i16; 3]> for GameMove {
	fn from(cmd: [i16; 3]) -> GameMove {
		match cmd[0] {
			0 => GameMove::End(cmd[2]),
			1 => GameMove::Cast(cmd[1], cmd[2]),
			2 => GameMove::Accept,
			3 => GameMove::Mulligan,
			4 => GameMove::Shuffle(cmd[2]),
			5 => GameMove::Foe(cmd[2]),
			6 => GameMove::Resign(cmd[1]),
            7 => GameMove::S25Stance(cmd[1],cmd[2]!=0),
 8 => GameMove::S25Attack(cmd[1],cmd[2]),
 9 => GameMove::S25SweepLeft(cmd[1],cmd[2]),
 10=>GameMove::S25Restless(cmd[1]),
 11=>GameMove::S25Recycle(cmd[1],cmd[2]),
 12=>GameMove::S25Raise(cmd[1],cmd[2]),
 13=>GameMove::S25ChooseLaunch(cmd[1],cmd[2]),
 14=>GameMove::S25Launch(cmd[1],cmd[2]),
 15=>GameMove::S25ChooseDisable(cmd[1],cmd[2]),
			_ => GameMove::Mulligan,
		}
	}
}

#[cfg_attr(target_arch = "wasm32", wasm_bindgen)]
#[derive(Clone, Copy)]
pub enum Sfx {
	creaPlay,
	devour,
	dive,
	freeze,
	lobo,
	mulligan,
	permPlay,
	poison,
	skelify,
	stasis,
}

#[derive(Clone, Copy)]
pub enum Fx {
	Abomination,
	Adrenaline,
	Aflatoxin,
	Appeased,
	Atk(i16),
	Bolt(i16, i8),
	Card(i16),
	Catapult,
	Clear,
	Death,
	Delay(i16),
	Destroy,
	Devoured,
	Dive,
	Dmg(i16),
	Draft,
	Earthquake,
	Endow,
	EndPos(i16),
	Embezzle,
	Enchant,
	Evade,
	Forced,
	Fractal,
	Free,
	Freeze(i16),
	Hatch,
	Heal(i16),
	Ignite,
	Improve,
	LastCard,
	Lightning,
	Liquid,
	Lives(i16),
	Lobotomize,
	Looted,
	Materialize,
	Momentum,
	Nightmare,
	Nullspell,
	Nymph,
	Oops,
	Paradox,
	Parallel,
	Poison(i16),
	Pull,
	Ren,
	Rewind,
	Salvage,
	Sfx(Sfx),
	Shatter,
	Shuffled,
	Silence,
	Sinkhole,
	Siphon,
	StartPos(i16),
	Quanta(i16, i8),
	Quintessence,
	Ready,
	Web,
}

pub struct Fxs(Vec<(i16, Fx)>);

impl Fxs {
	pub fn new() -> Fxs {
		Fxs(Vec::new())
	}

	pub fn js(&self) -> Vec<i16> {
		let mut ret = Vec::with_capacity(self.0.len() * 4);
		for &(id, fx) in self.0.iter() {
			ret.push(generated::id_fx(fx));
			ret.push(id);
			let (p1, p2) = match fx {
				Fx::Atk(x)
				| Fx::Card(x)
				| Fx::Delay(x)
				| Fx::Dmg(x)
				| Fx::EndPos(x)
				| Fx::Freeze(x)
				| Fx::Heal(x)
				| Fx::Lives(x)
				| Fx::Poison(x)
				| Fx::StartPos(x) => (x, 0),
				Fx::Sfx(sfx) => (sfx as i16, 0),
				Fx::Quanta(amt, e) | Fx::Bolt(amt, e) => (amt, e as i16),
				_ => (0, 0),
			};
			ret.push(p1);
			ret.push(p2);
		}
		ret
	}

	pub fn push(&mut self, id: i16, fx: Fx) {
		self.0.push((id, fx))
	}
}

#[cfg_attr(target_arch = "wasm32", wasm_bindgen)]
#[derive(Clone, Copy, Hash, Ord, PartialOrd, Eq, PartialEq)]
pub enum Stat {
	adrenaline,
	atk,
	card,
	cast,
	castele,
	casts,
	charges,
	cost,
	costele,
	delayed,
	dive,
	flooding,
	frozen,
	gpull,
	hp,
	lives,
	maxhp,
	mode,
	nova,
	nova2,
	poison,
	shardgolem,
	sosa,
	steam,
	storedpower,
	swarmhp,
	neuro,
}

#[derive(Clone, Default)]
pub struct Status(pub Vec<(Stat, i16)>);

pub struct StatusVacant<'a> {
	pub status: &'a mut Status,
	pub idx: usize,
	pub stat: Stat,
}

pub struct StatusOccupied<'a> {
	pub status: &'a mut Status,
	pub idx: usize,
}

impl<'a> StatusOccupied<'a> {
	pub fn get(&self) -> i16 {
		self.status.0[self.idx].1
	}

	pub fn remove(mut self) {
		self.status.0.remove(self.idx);
	}
}

pub enum StatusEntry<'a> {
	Vacant(StatusVacant<'a>),
	Occupied(StatusOccupied<'a>),
}

impl<'a> StatusEntry<'a> {
	pub fn or_insert(self, val: i16) -> &'a mut i16 {
		match self {
			StatusEntry::Vacant(hole) => {
				hole.status.0.insert(hole.idx, (hole.stat, val));
				&mut hole.status.0[hole.idx].1
			}
			StatusEntry::Occupied(spot) => &mut spot.status.0[spot.idx].1,
		}
	}
}

impl Status {
	pub fn get(&self, stat: Stat) -> i16 {
		match self.0.binary_search_by_key(&stat, |kv| kv.0) {
			Err(_) => 0,
			Ok(idx) => self.0[idx].1,
		}
	}

	pub fn get_mut(&mut self, stat: Stat) -> Option<&mut i16> {
		match self.0.binary_search_by_key(&stat, |kv| kv.0) {
			Err(_) => None,
			Ok(idx) => Some(&mut self.0[idx].1),
		}
	}

	pub fn insert(&mut self, stat: Stat, val: i16) {
		match self.0.binary_search_by_key(&stat, |kv| kv.0) {
			Err(idx) => self.0.insert(idx, (stat, val)),
			Ok(idx) => self.0[idx].1 = val,
		}
	}

	pub fn entry<'a>(&'a mut self, stat: Stat) -> StatusEntry<'a> {
		match self.0.binary_search_by_key(&stat, |kv| kv.0) {
			Err(idx) => StatusEntry::Vacant(StatusVacant { status: self, idx, stat }),
			Ok(idx) => StatusEntry::Occupied(StatusOccupied { status: self, idx }),
		}
	}

	pub fn iter(&self) -> impl Iterator<Item = &(Stat, i16)> {
		self.0.iter()
	}

	pub fn iter_mut(&mut self) -> impl Iterator<Item = &mut (Stat, i16)> {
		self.0.iter_mut()
	}
}

#[derive(Copy, Clone, Default)]
pub struct Flag(pub u64);

impl Flag {
	pub const additive: u64 = 1 << 0;
	pub const aflatoxin: u64 = 1 << 1;
	pub const airborne: u64 = 1 << 2;
	pub const appeased: u64 = 1 << 3;
	pub const aquatic: u64 = 1 << 4;
	pub const burrowed: u64 = 1 << 5;
	pub const cloak: u64 = 1 << 6;
	pub const drawlock: u64 = 1 << 7;
	pub const golem: u64 = 1 << 8;
	pub const immaterial: u64 = 1 << 9;
	pub const momentum: u64 = 1 << 10;
	pub const mutant: u64 = 1 << 11;
	pub const neuro: u64 = 1 << 12;
	pub const nocturnal: u64 = 1 << 13;
	pub const out: u64 = 1 << 14;
	pub const patience: u64 = 1 << 15;
	pub const pendstate: u64 = 1 << 16;
	pub const pillar: u64 = 1 << 17;
	pub const poisonous: u64 = 1 << 18;
	pub const precognition: u64 = 1 << 19;
	pub const protectdeck: u64 = 1 << 20;
	pub const psionic: u64 = 1 << 21;
	pub const ranged: u64 = 1 << 22;
	pub const ready: u64 = 1 << 23;
	pub const reflective: u64 = 1 << 24;
	pub const resigned: u64 = 1 << 25;
	pub const sabbath: u64 = 1 << 26;
	pub const sanctuary: u64 = 1 << 27;
	pub const stackable: u64 = 1 << 28;
	pub const token: u64 = 1 << 29;
	pub const tunnel: u64 = 1 << 30;
	pub const vindicated: u64 = 1 << 31;
	pub const voodoo: u64 = 1 << 32;
	pub const bug: u64 = 1 << 33;

	pub fn get(self, key: u64) -> bool {
		self.0 & key != 0
	}
}

pub struct FlagIter(u64);

impl Iterator for FlagIter {
	type Item = u64;

	fn next(&mut self) -> Option<Self::Item> {
		if self.0 != 0 {
			let result = 1 << self.0.trailing_zeros();
			self.0 &= !result;
			Some(result)
		} else {
			None
		}
	}
}

impl IntoIterator for Flag {
	type Item = u64;
	type IntoIter = FlagIter;

	fn into_iter(self) -> Self::IntoIter {
		FlagIter(self.0)
	}
}

pub trait ThingGetter {
	type Value;

	fn get(self, ctx: &Game, id: i16) -> Self::Value;
	fn set(self, ctx: &mut Game, id: i16, val: Self::Value);
}

impl ThingGetter for Stat {
	type Value = i16;

	fn get(self, ctx: &Game, id: i16) -> Self::Value {
		ctx.get_thing(id).status.get(self)
	}

	fn set(self, ctx: &mut Game, id: i16, val: Self::Value) {
		*ctx.get_mut(id, self) = val;
	}
}

impl ThingGetter for u64 {
	type Value = bool;

	fn get(self, ctx: &Game, id: i16) -> Self::Value {
		ctx.get_thing(id).flag.get(self)
	}

	fn set(self, ctx: &mut Game, id: i16, val: Self::Value) {
		if val {
			ctx.get_thing_mut(id).flag.0 |= self;
		} else {
			ctx.get_thing_mut(id).flag.0 &= !self;
		}
	}
}

pub struct SkillsName<'a> {
	pub ctx: &'a Game,
	pub sk: &'a [Skill],
	pub id: i16,
}

impl<'a> Display for SkillsName<'a> {
	fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
		for &sk in self.sk {
			SkillName { ctx: self.ctx, sk, id: self.id }.fmt(f)?;
		}
		Ok(())
	}
}

#[cfg_attr(target_arch = "wasm32", wasm_bindgen)]
pub struct Game {
	rng: Pcg32,
	pub turn: i16,
	pub winner: i16,
	pub phase: Phase,
	plprops: Vec<Rc<PlayerData>>,
	props: Vec<Rc<ThingData>>,
	attacks: Vec<(i16, i16)>,
	// Cleared aura casualties still reserve their slots until their death dispatch.
	aura_pending_slots: Vec<(i16, usize)>,
	cards: &'static Cards,
	card_overrides: Rc<Vec<Card>>,
    pub s25: Rc<crate::iconic_s25::State>,
	fx: Option<Fxs>,
	// Presentation-only observations; clones used by AI never collect them.
	observations: Option<Vec<i16>>,
	observation_states: Vec<[i16; 8]>,
	observation_units: Vec<Option<ThingData>>,
	observation_last_slots: Vec<(i16, i16)>,
	observation_flags: Vec<u64>,
	quanta_source: i16,
	pub(crate) defer_attack_quanta: i16,
	presentation_context: (i16, i16),
	presentation_ability: String,
	observation_abilities: Vec<String>,
	last_damage_context: Vec<(i16, i16, i16)>,
}

impl Clone for Game {
	fn clone(&self) -> Game {
		Game {
			rng: self.rng.clone(),
			turn: self.turn,
			winner: self.winner,
			phase: self.phase,
			plprops: self.plprops.clone(),
			props: self.props.clone(),
			attacks: self.attacks.clone(),
			aura_pending_slots: self.aura_pending_slots.clone(),
			cards: self.cards,
			card_overrides: self.card_overrides.clone(),
            s25:self.s25.clone(),
			fx: None,
			observations: None,
			observation_states: Vec::new(),
			observation_units: Vec::new(),
			observation_last_slots: Vec::new(),
			observation_flags: Vec::new(),
			quanta_source: 0,
			defer_attack_quanta: 0,
			presentation_context: (0, 0),
			presentation_ability: String::new(),
			observation_abilities: Vec::new(),
			last_damage_context: Vec::new(),
		}
	}
}

#[cfg_attr(target_arch = "wasm32", wasm_bindgen)]
impl Game {
	#[cfg_attr(target_arch = "wasm32", wasm_bindgen(constructor))]
	pub fn new(seed: u32, set: CardSet, players: u8, now: u32) -> Game {
		set_panic_hook();
		let mut plprops = Vec::with_capacity(players as usize);
		let mut props = Vec::with_capacity(players as usize * 60);
		for id in 1..=players as i16 {
			plprops.push(Rc::new(PlayerData::default()));
			let mut pl: ThingData = Default::default();
			pl.owner = id;
			pl.kind = Kind::Player;
			pl.status.insert(Stat::casts, 1);
			props.push(Rc::new(pl));
		}

		Game {
			rng: seed.into(),
			turn: 1,
			winner: 0,
			phase: if set == CardSet::Original { Phase::Play } else { Phase::Mulligan },
			plprops,
			props,
			attacks: Vec::new(),
			aura_pending_slots: Vec::new(),
			cards: card::cardSetCards(set),
			card_overrides: Rc::new(Vec::new()),
            s25:Rc::new(Default::default()),
			fx: None,
			observations: None,
			observation_states: Vec::new(),
			observation_units: Vec::new(),
			observation_last_slots: Vec::new(),
			observation_flags: Vec::new(),
			quanta_source: 0,
			defer_attack_quanta: 0,
			presentation_context: (0, 0),
			presentation_ability: String::new(),
			observation_abilities: Vec::new(),
			last_damage_context: Vec::new(),
		}
	}

	pub fn get_stat(&self, id: i16, k: i32) -> i16 {
		if let Some(k) = generated::stat_id(k) {
			self.get(id, k)
		} else if let Some(k) = generated::flag_id(k) {
			self.get(id, k) as i16
		} else {
			0
		}
	}

	pub fn get_mark(&self, id: i16) -> i8 {
		self.get_player(id).mark
	}

	pub fn get_drawpower(&self, id: i16) -> i16 {
		self.get_player(id).drawpower as i16
	}

	pub fn get_deckpower(&self, id: i16) -> i16 {
		self.get_player(id).deckpower as i16
	}

	pub fn get_markpower(&self, id: i16) -> i8 {
		self.get_player(id).markpower
	}

	fn props_idx(&self, id: i16) -> usize {
		id as usize - 1
	}

	pub fn get_owner(&self, id: i16) -> i16 {
		self.props[self.props_idx(id)].owner
	}

	pub fn get_kind(&self, id: i16) -> Kind {
		self.props[self.props_idx(id)].kind
	}

	pub fn get_foe(&self, id: i16) -> i16 {
		if let Some(pl) = self.plprops.get(self.props_idx(id)) { pl.foe } else { 0 }
	}

	pub fn get_weapon(&self, id: i16) -> i16 {
		if let Some(pl) = self.plprops.get(self.props_idx(id)) { pl.weapon } else { 0 }
	}

	pub fn get_shield(&self, id: i16) -> i16 {
		if let Some(pl) = self.plprops.get(self.props_idx(id)) { pl.shield } else { 0 }
	}

	pub fn clonegame(&self) -> Game {
		self.clone()
	}

	pub fn full_hand(&self, id: i16) -> bool {
		self.get_player(id).hand_full()
	}

	pub fn empty_hand(&self, id: i16) -> bool {
		self.get_player(id).hand[0] == 0
	}

	pub fn has_id(&self, id: i16) -> bool {
		id > 0 && (id as usize) <= self.props.len()
	}

	pub fn get_hand(&self, id: i16) -> Box<[i16]> {
		let pl = self.get_player(id);
		pl.hand[..pl.hand_len()].into()
	}

	pub fn deck_length(&self, id: i16) -> usize {
		self.get_player(id).deck.len()
	}

	pub fn get_quanta(&self, id: i16, ele: i16) -> u8 {
		self.get_player(id).quanta(ele)
	}

	pub fn tax_left(&self, id: i16) -> u8 {
		let player = self.get_player(id);
		player.tax - (7 - player.hand_len() as u8)
	}

	pub fn tax(&self, id: i16) -> u8 {
		self.get_player(id).tax
	}

	pub fn enable_player_precog(&mut self, id: i16) {
		self.set(id, Flag::precognition, true);
		self.addskills(id, Event::Turnstart, &[Skill::reveal]);
	}

	pub fn count_creatures(&self, id: i16) -> i16 {
		self.get_player(id).creatures.into_iter().map(|cr| (cr != 0) as i16).sum()
	}

	pub fn count_permanents(&self, id: i16) -> i16 {
		self.get_player(id).permanents.into_iter().map(|cr| (cr != 0) as i16).sum()
	}

	pub fn hand_overlay(&self, id: i16, p1id: i16) -> i32 {
		if self.get(id, Stat::casts) == 0 {
			12
		} else if self.get(id, Flag::sanctuary) {
			8
		} else if (self.get(id, Stat::nova) >= 2 || self.get(id, Stat::nova2) >= 1)
			&& (id != p1id
				|| self.get_player(id).hand_iter().any(|x| {
					[
						card::v_Nova,
						card::AsUpped(card::v_Nova, true),
						card::Nova,
						card::AsUpped(card::Nova, true),
					]
					.contains(&self.get(x, Stat::card))
				})) {
			1
		} else {
			0
		}
	}

	pub fn hp_text(&self, id: i16, p1id: i16, p2id: i16, expected: i32) -> String {
		let mut s = format!("{}/{}", self.get(id, Stat::hp), self.get(id, Stat::maxhp));
		if expected != 0 && !self.is_cloaked(p2id) {
			write!(s, " ({})", expected);
		}
		let poison = self.get(id, Stat::poison);
		if poison != 0 {
			if poison > 0 {
				write!(s, "\n\n{} 1:2", poison);
			} else {
				write!(s, "\n\n{} 1:7", -poison);
			}
		}
		if self.get(id, Flag::neuro) {
			s.push_str(if poison == 0 { "\n\n1:10" } else { " 1:10" });
		}
		if id != p1id && id != self.get_foe(p1id) {
			s.push_str("\n(Not targeted)");
		}
		s
	}

	pub fn hash(&self) -> u32 {
		let mut hasher: FxHasher64 = Default::default();
		self.phase.hash(&mut hasher);
		self.turn.hash(&mut hasher);
		self.winner.hash(&mut hasher);
		self.cards.set.hash(&mut hasher);
		if core::ptr::eq(self.cards, &crate::iconic_s25::DEVELOPMENT_SET) { crate::iconic_s25::CONTENT_DIGEST.hash(&mut hasher); }
		if !self.s25.is_empty() {self.s25.hash(&mut hasher);}
		for card in self.card_overrides.iter() {
			(card.code, card.element, card.attack, card.health, card.cost, card.costele, card.cast, card.castele).hash(&mut hasher);
		}
		for (k, v) in self.plprops.iter().enumerate() {
			k.hash(&mut hasher);
			v.creatures.hash(&mut hasher);
			v.permanents.hash(&mut hasher);
			v.hand.hash(&mut hasher);
			v.deck.hash(&mut hasher);
			v.quanta.hash(&mut hasher);
			if v.low_hand_draw { true.hash(&mut hasher); }
		}
		for (k, v) in self.props.iter().enumerate() {
			k.hash(&mut hasher);
			v.hash(&mut hasher);
		}
		if !self.aura_pending_slots.is_empty() { self.aura_pending_slots.hash(&mut hasher); }
		let h64 = hasher.finish();
		(h64 >> 32) as u32 ^ h64 as u32
	}

	pub fn set_leader(&mut self, id: i16, leader: i16) {
		self.get_player_mut(id).leader = leader;
	}

	pub fn get_leader(&self, id: i16) -> i16 {
		self.get_player(id).leader
	}

	pub fn init_player(
		&mut self,
		id: i16,
		hp: i16,
		maxhp: i16,
		mark: i8,
		drawpower: u8,
		deckpower: u8,
		markpower: i8,
		mut deck: Vec<i16>,
	) {
		let plen = self.players_len();
		let leader = self.get_leader(id);
		for i in 1..plen {
			let pid = (id - 1 + i) % plen + 1;
			if leader != self.get_leader(pid) {
				self.get_player_mut(id).foe = pid;
			}
		}
		let decklen = deck.len();
		for _ in 1..deckpower {
			for i in 0..decklen {
				deck.push(deck[i]);
			}
		}
		for code in deck.iter_mut() {
			*code = self.new_thing(*code, id);
		}
		{
			let mut pl = self.get_player_mut(id);
			pl.deck = Rc::new(deck);
			pl.mark = mark;
			pl.drawpower = drawpower;
			pl.deckpower = deckpower;
			pl.markpower = markpower;
			let mut thing = self.get_thing_mut(id);
			thing.status.insert(Stat::hp, hp);
			thing.status.insert(Stat::maxhp, maxhp);
		}
		self.drawhand(id, 7);
		if self.cards.set == CardSet::Open {
			if id > 1 {
				self.spend(id, mark as i16, -1);
			}
		} else {
			if self.get_player(id).hand_iter().all(|card| self.get(card, Stat::cost) != 0) {
				let pl = self.get_player_mut(id);
				let pldecklen = pl.deck.len();
				let oldhand = pl.hand;
				let mut newhand = [0; 8];
				for (idx, id) in
					pl.deck_mut().drain(if pldecklen <= 7 { 0 } else { pldecklen - 7 }..).enumerate()
				{
					newhand[idx] = id;
				}
				pl.deck_mut().extend(oldhand.into_iter().filter(|&card| card != 0));
				pl.hand = newhand;
				for id in pl.hand_iter() {
					self.set_kind(id, Kind::Spell);
				}
			}
		}
	}

	pub fn get_cast_skill(&self, id: i16) -> Option<String> {
		self.skill_text(id, Event::Cast).map(|s| s.to_string())
	}

	pub fn actinfo(&self, c: i16, t: i16) -> Option<String> {
		self.getSkill(c, Event::Cast).first().and_then(|&sk| {
			Some(match sk {
				Skill::firebolt => {
					format!(
						"{}",
						2 + (self.get_quanta(self.get_owner(c), etg::Fire) as i16
							- self.get(c, Stat::cost))
							/ 4
					)
				}
				Skill::drainlife => {
					format!(
						"{}",
						2 + (self.get_quanta(self.get_owner(c), etg::Darkness) as i16
							- self.get(c, Stat::cost))
							/ 5
					)
				}
				Skill::icebolt => {
					let bolts = (self.get_quanta(self.get_owner(c), etg::Water) as i16
						- self.get(c, Stat::cost))
						/ 5;
					format!("{} {}%", 2 + bolts, 35 + bolts * 5)
				}
				Skill::catapult => {
					let truehp = self.truehp(t).max(0);
					format!(
						"{}",
						(truehp * (if self.get(t, Stat::frozen) != 0 { 151 } else { 101 }) + 99)
							/ (truehp + 100)
					)
				}
				Skill::corpseexplosion => {
					format!("{}", 1 + self.truehp(t) / 8)
				}
				Skill::adrenaline => {
					let mut s = String::from("Extra: ");
					let num = etg::countAdrenaline(self.trueatk(t));
					for adrenaline in 2..=num {
						write!(s, "{},", self.trueatk_adrenaline(t, adrenaline));
					}
					if num > 1 {
						s.truncate(s.len() - 1);
					}
					s
				}
				_ => return None,
			})
		})
	}

	pub fn instance_text(&self, id: i16) -> String {
 if self.is_iconic_s25(){if let Some(d)=crate::iconic_s25::definition(self.get(id,Stat::card)){if d.body.is_some(){return format!("{}\n{}\n{} ATK | {} HP | {} Armor | {} Actions",d.name,d.text,self.trueatk(id),self.truehp(id),crate::iconic_s25::armor_value(self,id),crate::iconic_s25::attack_steps(self,id));}}}
		let thing = self.get_thing(id);
		let card = self.get_card(thing.status.get(Stat::card));
		if thing.kind == Kind::Spell {
			format!("{}\n{}:{}", card.name(), thing.status.get(Stat::cost), thing.status.get(Stat::costele))
		} else {
			let charges = thing.status.get(Stat::charges);
			let mut text = self.active_text(id);
			match thing.kind {
				Kind::Creature => {
					write!(text, "\n{} | {}", self.trueatk(id), self.truehp(id));
					if charges != 0 {
						write!(text, " \u{00d7}{}", charges);
					}
				}
				Kind::Permanent => {
					if thing.flag.get(Flag::pillar) {
						text.clear();
						write!(
							text,
							"\n1:{}\u{00d7}{}",
							if thing.flag.get(Flag::pendstate) {
								self.get_mark(thing.owner)
							} else {
								card.element
							},
							charges
						);
					} else if thing.skill.get(Event::OwnAttack).map(|sk| sk.as_ref()).unwrap_or(&[])
						== &[Skill::locket]
					{
						write!(text, "\n1:{}", thing.status.get(Stat::mode));
					} else if charges != 0 {
						write!(text, "\n{}", charges);
					}
				}
				Kind::Weapon => {
					write!(text, "\n{}", self.trueatk(id));
					if charges != 0 {
						write!(text, " \u{00d7}{}", charges);
					}
				}
				Kind::Shield => {
					if charges != 0 {
						write!(text, "\n\u{00d7}{}", charges);
					} else {
						write!(text, "\n{}", self.truedr(id, 0));
					}
				}
				_ => (),
			};
			text
		}
	}

	pub fn thingText(&self, id: i16) -> String {
		let thing = self.get_thing(id);
		let mut ret = String::new();
		if thing.kind != Kind::Player {
			let instkind = if thing.kind == Kind::Spell {
				self.get_card(self.get(id, Stat::card)).kind
			} else {
				thing.kind
			};
			if instkind == Kind::Creature || instkind == Kind::Weapon {
				write!(ret, "{}|{}/{}", self.trueatk(id), self.truehp(id), self.get(id, Stat::maxhp)).ok();
			} else if instkind == Kind::Shield {
				write!(ret, "{}", self.truedr(id, 0)).ok();
			}
			let skills = SkillThing::Thing(self, id).info();
			if ret.is_empty() {
				return skills;
			}
			if (!skills.is_empty()) {
				ret.push('\n');
				ret.push_str(&skills);
			}
		} else {
			write!(
				ret,
				"{}/{} {}cards\n{} drawpower\n",
				self.get(id, Stat::hp),
				self.get(id, Stat::maxhp),
				self.deck_length(id),
				self.get_drawpower(id)
			)
			.ok();
			if self.get(id, Stat::casts) == 0 {
				ret.push_str("silenced\n");
			}
			if self.get(id, Stat::gpull) != 0 {
				ret.push_str("gpull\n");
			}
			for k in self.get_thing(id).flag {
				ret.push_str(match k {
					Flag::aflatoxin => "aflatoxin\n",
					Flag::drawlock => "drawlock\n",
					Flag::neuro => "neuro\n",
					Flag::protectdeck => "protectdeck\n",
					Flag::sabbath => "sabbath\n",
					Flag::sanctuary => "sanctuary\n",
					_ => continue,
				});
			}
			for &(k, v) in self.get_thing(id).status.iter() {
				write!(
					ret,
					"{}{}",
					v,
					match k {
						Stat::nova => " nova\n",
						Stat::nova2 => " nova2\n",
						Stat::poison => " poison\n",
						Stat::sosa => " sosa\n",
						_ => continue,
					}
				)
				.ok();
			}
			ret.truncate(ret.len() - 1);
		}
		ret
	}

	pub fn next(&mut self, x: i16, c: i16, t: i16, fx: bool) -> Option<Vec<i16>> {
		self.fx = if fx { Some(Fxs::new()) } else { None };
		self.observations = if fx { Some(Vec::new()) } else { None };
		self.presentation_context = (0, 0);
		self.presentation_ability.clear();
		self.observation_abilities.clear();
		self.observation_states.clear();
		self.observation_units.clear();
		self.observation_last_slots.clear();
		self.observation_flags.clear();
		self.quanta_source = 0;
		self.last_damage_context.clear();
		self.r#move([x, c, t].into());
		self.fx.take().map(|fxs| fxs.js())
	}

	pub fn take_observations(&mut self) -> Vec<i16> {
		self.observations.take().unwrap_or_default()
	}

	pub fn take_observation_flags(&mut self) -> Vec<u64> { core::mem::take(&mut self.observation_flags) }

	pub fn take_observation_units(&mut self) -> Vec<Option<ThingData>> {
		core::mem::take(&mut self.observation_units)
	}

	// Presentation-only snapshots never mutate rules or RNG. Compare effective
	// state so a contributor change also invalidates continuously derived values.
	pub(crate) fn presentation_state(&self) -> Vec<(i16, u64)> {
		if self.observations.is_none() { return Vec::new(); }
		(3..=self.props.len() as i16).filter(|&id| self.getIndex(id) >= 0 && self.get_kind(id) != Kind::Spell).map(|id| {
			let mut h = FxHasher64::default();
			self.get_thing(id).hash(&mut h);
			self.trueatk(id).hash(&mut h);
			self.truehp(id).hash(&mut h);
			if self.get_kind(id) == Kind::Shield { self.truedr(id, 0).hash(&mut h); }
			(id, h.finish())
		}).collect()
	}

	pub(crate) fn observe_state_changes(&mut self, before: &[(i16, u64)]) {
		if self.observations.is_none() { return; }
		for (id, hash) in self.presentation_state() {
			if before.iter().any(|&(old, value)| old == id && value == hash) { continue; }
			self.observe(19, id, self.presentation_context.0, 3, 0);
		}
	}

	pub(crate) fn audio_observation_cursor(&self) -> usize {
		self.observations.as_ref().map(|e| e.len() / 15).unwrap_or(0)
	}

	pub(crate) fn audio_observation_changed(&self, start: usize) -> bool {
		self.observations.as_ref().map(|e| e[start * 15..].chunks_exact(15)
			.any(|row| !matches!(row[0], 5 | 6 | 20))).unwrap_or(false)
	}

	pub(crate) fn observe_audio_resolution(&mut self, source: i16, target: i16, start: usize, changed: bool, source_code: i16) {
		if self.observations.is_none() || !self.has_id(source) { return; }
		let target = if self.has_id(target) { target } else { source };
		// The range is presentation metadata, never a rules decision. Saturation
		// fails conservatively toward broader duplicate suppression.
		self.observe(20, target, source, if changed { 1 } else { 0 }, start.min(i16::MAX as usize) as i16);
		if let Some(events) = self.observations.as_mut() {
			let index = events.len() - 7;
			events[index] = source_code;
		}
	}

	pub fn take_observation_states(&mut self) -> Vec<[i16; 8]> {
		core::mem::take(&mut self.observation_states)
	}

	pub fn take_observation_abilities(&mut self) -> Vec<String> {
		core::mem::take(&mut self.observation_abilities)
	}

	pub(crate) fn presentation_context(&mut self, source: i16, cause: i16) -> (i16, i16) {
		let previous = self.presentation_context;
		if self.observations.is_some() { self.presentation_context = (source, cause); }
		previous
	}

	pub(crate) fn presentation_ability(&mut self, ability: String) -> String {
		if self.observations.is_none() { return String::new(); }
		core::mem::replace(&mut self.presentation_ability, ability)
	}

	fn observed_slot(&self, id: i16) -> i16 {
		let slot = self.getIndex(id) as i16;
		if slot >= 0 { slot } else { self.observation_last_slots.iter().rev().find(|(uid, _)| *uid == id).map(|(_, slot)| *slot).unwrap_or(-1) }
	}

	fn observe(&mut self, kind: i16, target: i16, source: i16, cause: i16, amount: i16) {
		if self.observations.is_none() { return; }
		self.observation_abilities.push(self.presentation_ability.clone());
		self.observation_units.push(if kind == 8 || kind == 19 { Some(self.get_thing(target).clone()) } else { None });
		self.observation_flags.push(self.get_thing(target).flag.0);
		self.observation_states.push([self.get(target, Stat::poison), self.get(target, Stat::frozen),
			self.get(target, Stat::delayed), self.get(target, Stat::charges), self.neuro_stacks(target), self.observed_slot(target), if self.has_id(source) {self.observed_slot(source)} else {-1}, if self.get_kind(target) == Kind::Shield {self.truedr(target, 0)} else {0}]);
		let owner = self.get_owner(target);
		let code = self.get(target, Stat::card);
		let source_owner = if self.has_id(source) { self.get_owner(source) } else { 0 };
		let source_code = if self.has_id(source) { self.get(source, Stat::card) } else { 0 };
		// Presentation uses the same effective HP exposed by live unit snapshots.
		// Raw HP can reach zero while a dynamic modifier (notably Scarab swarm HP)
		// still keeps the creature alive.
		let hp_after = self.truehp(target);
		let max_hp = self.get(target, Stat::maxhp);
		let attack_after = self.trueatk(target);
		let target_charges_after = self.get(target, Stat::charges);
		let source_frozen_after = if self.has_id(source) { self.get(source, Stat::frozen) } else { 0 };
		let source_delayed_after = if self.has_id(source) { self.get(source, Stat::delayed) } else { 0 };
		if let Some(events) = self.observations.as_mut() {
			events.extend_from_slice(&[kind, target, source, cause, amount, owner, code, source_owner, source_code,
				hp_after, max_hp, attack_after, source_frozen_after, source_delayed_after, target_charges_after]);
		}
	}

	pub(crate) fn observe_contributors(&mut self, source: i16, contributors: &[i16]) {
		for &target in contributors { self.observe(14, target, source, 3, 1); }
	}

	fn aura_values(&self, source: i16) -> Vec<(i16, i16, i16)> {
		if self.observations.is_none() || self.cardset() != CardSet::Original || !card::IsOf(self.get(source, Stat::card), card::v_Nightfall) { return Vec::new(); }
		self.players().iter().flat_map(|p| p.creatures).filter(|&cr| cr != 0 && self.get(cr, Flag::nocturnal)).map(|cr| (cr, self.truehp(cr), self.trueatk(cr))).collect()
	}

	fn observe_aura_recipients(&mut self, source: i16, before: &[(i16, i16, i16)]) {
		for &(cr, hp, atk) in before {
			if self.truehp(cr) != hp || self.trueatk(cr) != atk { self.observe_recipient(source, cr); }
		}
	}

	pub(crate) fn observe_copy(&mut self, source: i16, target: i16) { self.observe(18, target, source, 3, 0); }

	pub(crate) fn observe_recipient(&mut self, source: i16, target: i16) {
		self.observe(14, target, source, 4, 1);
	}

	pub fn derived_contributors(&self, id: i16) -> Vec<i16> {
		let hope = self.hasskill(id, Event::OwnAttack, Skill::v_hope);
		let swarm = self.hasskill(id, Event::OwnAttack, Skill::v_swarm);
		if !hope && !swarm { return Vec::new(); }
		self.get_player(self.get_owner(id)).creatures.iter().copied().filter(|&cr| cr != 0 &&
			(if hope { self.hasskill(cr, Event::OwnAttack, Skill::quanta(etg::Light as i8)) }
			else { cr != id && self.hasskill(cr, Event::OwnAttack, Skill::v_swarm) })).collect()
	}

	pub fn neuro_stacks(&self, id: i16) -> i16 {
		if self.get(id, Flag::neuro) { self.get(id, Stat::neuro).max(1) } else { 0 }
	}

	pub fn add_neuro(&mut self, id: i16) {
		self.set(id, Flag::neuro, true);
		if self.cardset() == CardSet::Original {
			// Elements 1.327 sets neuro=1 on each hit; ordinary poison still accumulates.
			self.set(id, Stat::neuro, 1);
		} else {
			self.incrStatus(id, Stat::neuro, 1);
		}
		self.observe(11, id, self.presentation_context.0, 2, 1);
	}

	pub(crate) fn observe_cure(&mut self, id: i16, source: i16) {
		self.observe(12, id, source, 3, self.get(id, Stat::poison));
	}

	pub fn clear_neuro(&mut self, id: i16) {
		self.set(id, Flag::neuro, false);
		self.set(id, Stat::neuro, 0);
	}

	pub(crate) fn observe_ability(&mut self, source: i16, target: i16) {
		if self.has_id(source) && self.has_id(target) {
			self.observe(9, target, source, 3, 0);
		}
	}

	fn observe_attack(&mut self, source: i16, target: i16, amount: i16) {
		self.observe(4, target, source, 1, amount);
	}

 pub(crate) fn s25_attack_boundary(&mut self,source:i16,target:i16,amount:i16,begin:bool){if begin{self.observe(5,source,source,1,0);self.observe_attack(source,target,amount);}else{self.observe(6,source,source,1,0);}}

	pub fn getIndex(&self, id: i16) -> i32 {
		if !self.has_id(id) {
			return -1;
		}
		let owner = self.get_owner(id);
		match self.get_kind(id) {
			Kind::Player => id as i32 - 1,
			Kind::Weapon => {
				if self.get_weapon(owner) == id {
					0
				} else {
					-1
				}
			}
			Kind::Shield => {
				if self.get_shield(owner) == id {
					0
				} else {
					-1
				}
			}
			Kind::Creature => self
				.get_player(owner)
				.creatures
				.into_iter()
				.position(|pid| pid == id)
				.map(|p| p as i32)
				.unwrap_or(-1),
			Kind::Permanent => self
				.get_player(owner)
				.permanents
				.into_iter()
				.position(|pid| pid == id)
				.map(|p| p as i32)
				.unwrap_or(-1),
			Kind::Spell => self
				.get_player(owner)
				.hand
				.into_iter()
				.position(|pid| pid == id)
				.map(|p| p as i32)
				.unwrap_or(-1),
		}
	}

	pub fn material(&self, id: i16, kind: Option<Kind>) -> bool {
		let ckind = self.get_kind(id);
		(if let Some(kind) = kind {
			if kind == Kind::Permanent { ckind <= kind } else { ckind == kind }
		} else {
			ckind != Kind::Player
		}) && (ckind == Kind::Spell || !self.get(id, Flag::immaterial | Flag::burrowed))
	}

	pub fn visible_instances(&self, p1id: i16, p2id: i16) -> Vec<i16> {
		let cloaked = self.is_cloaked(p2id);
		let mut ids = Vec::with_capacity(98);
		for id in [p1id, p2id] {
			let isp1 = id == p1id;
			let pl = self.get_player(id);
			if isp1 || !cloaked {
				ids.extend(pl.hand_iter());
				if pl.weapon != 0 {
					ids.push(pl.weapon);
				}
				if pl.shield != 0 {
					ids.push(pl.shield);
				}
				let creas = pl.creatures.into_iter().filter(|&cr| cr != 0);
				if isp1 {
					ids.extend(creas);
				} else {
					ids.extend(creas.rev());
				}
			}
			ids.extend(
				pl.permanents
					.iter()
					.cloned()
					.filter(|&pr| pr != 0 && (isp1 || !cloaked || self.get(pr, Flag::cloak))),
			);
		}
		ids
	}

	pub fn visible_status(&self, id: i16) -> u32 {
		let c = self.get_thing(id);
		if c.kind == Kind::Spell {
			0
		} else {
			(c.flag.get(Flag::psionic) as u32)
				| (c.flag.get(Flag::aflatoxin) as u32) << 1
				| ((!c.flag.get(Flag::aflatoxin) && (c.status.get(Stat::poison) > 0)) as u32) << 2
				| (c.flag.get(Flag::airborne) as u32) << 3
				| ((!c.flag.get(Flag::airborne) && c.flag.get(Flag::ranged)) as u32) << 4
				| (c.flag.get(Flag::momentum) as u32) << 5
				| ((c.status.get(Stat::adrenaline) > 0) as u32) << 6
				| ((c.status.get(Stat::poison) < 0) as u32) << 7
				| ((c.status.get(Stat::delayed) > 0) as u32) << 8
				| ((id == self.get(c.owner, Stat::gpull)) as u32) << 9
				| ((c.status.get(Stat::frozen) > 0) as u32) << 10
				| (self.hasskill(id, Event::Prespell, Skill::protectonce) as u32) << 11
		}
	}

	pub fn has_flooding(&self) -> bool {
		self.plprops.iter().any(|pl| pl.permanents.into_iter().any(|pr| pr != 0 && self.is_flooding(pr)))
	}

	pub fn is_cloaked(&self, id: i16) -> bool {
		self.get_player(id).permanents.into_iter().any(|pr| pr != 0 && self.get(pr, Flag::cloak))
	}

	pub fn requires_target(&self, id: i16) -> bool {
		let skill = self.getSkill(id, Event::Cast);
		!skill.is_empty() && skill[0].targeting(self.cardset()).is_some()
	}

	/// Capacity admission for explicit Original casts. Transformations and death
	/// replacements retain their own slots; passive spawn overflow stays unchanged.
	pub fn cast_has_space(&self, c: i16, t: i16) -> bool {
 if self.is_iconic_s25() && self.get_kind(c)==Kind::Spell && crate::iconic_s25::creatures::profile(self,c).is_some(){return crate::iconic_s25::grave::open_slot(self,self.get_owner(c),c).is_some();}

		if self.cardset() != CardSet::Original { return true; }
		let owner = self.get_owner(c);
		let room = |side| self.get_player(side).creatures.iter().enumerate()
			.any(|(slot, &id)| id == 0 && !self.aura_pending_slots.contains(&(side, slot)));
		if self.get_kind(c) == Kind::Spell && self.get_card(self.get(c, Stat::card)).kind == Kind::Creature {
			return room(owner);
		}
		self.getSkill(c, Event::Cast).iter().all(|skill| match skill {
			Skill::summon(_) | Skill::mitosis | Skill::deja | Skill::v_integrity => room(owner),
			Skill::v_flyingweapon => self.get_player(owner).weapon == 0 || room(owner),
			Skill::nova => self.get(owner, Stat::nova) < 2 || room(owner),
			Skill::nova2 => self.get(owner, Stat::nova2) < 1 || room(owner),
			Skill::v_hatch => !self.get(c, Flag::ready) || room(owner),
			Skill::parallel => {
				room(owner) || if t != 0 {
					card::IsOf(self.get(t, Stat::card), card::v_Chimera)
				} else {
					self.players().iter().flat_map(|pl| pl.creatures).any(|id|
						id != 0 && card::IsOf(self.get(id, Stat::card), card::v_Chimera) && self.can_target(c, id))
				}
			},
			Skill::v_nymph => if t != 0 { room(self.get_owner(t)) } else {
				self.players().iter().flat_map(|pl| pl.permanents).any(|id|
					id != 0 && room(self.get_owner(id)) && self.can_target(c, id))
			},
			_ => true,
		})
	}

	pub fn can_target(&self, c: i16, t: i16) -> bool {
        if self.is_iconic_s25() && crate::iconic_s25::grave_selection(self,c) {return crate::iconic_s25::grave::regrowth_target(self,c,t);}
        if self.is_iconic_s25() && !crate::iconic_s25::targetable(self,c,t) {return false;}
        if self.is_iconic_s25() && !crate::iconic_s25::legal_target(self,c,t) {return false;}
		if !self.cast_has_space(c, t) { return false; }
		self.getSkill(c, Event::Cast)
			.first()
			.and_then(|sk| sk.targeting(self.cardset()))
			.map(|tgt| tgt.full_check(self, c, t))
			.unwrap_or(false)
	}

	pub fn aisearch(&self) -> Box<[i16]> {
		use crate::aisearch::search;
		Box::<[i16; 3]>::new(search(self).into()) as Box<[i16]>
	}

	pub fn aieval(&self) -> i32 {
		use crate::aieval::eval;
		eval(self)
	}

	pub fn canactive(&self, id: i16) -> bool {
        if self.is_iconic_s25() && (self.s25.awakening.contains(&id) || self.s25.frost_flags.contains(&id)) {return false;}
		let owner = self.get_owner(id);
		self.turn == owner
			&& self.phase == Phase::Play
			&& self.getIndex(id) != -1
			&& self.cast_has_space(id, 0)
			&& if self.get_kind(id) == Kind::Spell {
				self.get(owner, Stat::casts) != 0
					&& self.canspend(owner, self.get(id, Stat::costele), if self.is_iconic_s25(){crate::iconic_s25::creatures::cost(self,id)}else{self.get(id,Stat::cost)})
			} else {
				!self.getSkill(id, Event::Cast).is_empty()
					&& self.get(id, Stat::casts) != 0
					&& self.get(id, Stat::delayed) == 0
					&& self.get(id, Stat::frozen) == 0
					&& self.canspend(owner, self.get(id, Stat::castele), self.get(id, Stat::cast))
			}
	}

	pub fn canspend(&self, id: i16, qtype: i16, amt: i16) -> bool {
		if amt <= 0 {
			return true;
		}
		let player = self.get_player(id);
		if qtype == 0 {
			let mut totalq = amt;
			for &q in &player.quanta {
				totalq -= q as i16;
				if totalq <= 0 {
					return true;
				}
			}
			false
		} else {
			player.quanta[(qtype - 1) as usize] as i16 >= amt
		}
	}

	pub fn expected_damage(&self, samples: i16) -> Vec<i16> {
		let mut expected = vec![0; self.players().len()];
		if self.winner == 0 {
			let mut seedrng = self.rng.clone();
			for _ in 0..samples {
				let mut gclone = self.clone();
				gclone.rng = Pcg32::from(seedrng.next32());
				for pl in 1..=gclone.players_len() {
					let player = gclone.get_player(pl);
					let sh = player.shield;
					for pr in player.permanents {
						if pr != 0
							&& (gclone.hasskill(pr, Event::Attack, Skill::patience)
								|| gclone.get(pr, Flag::patience))
						{
							gclone.remove(pr);
						}
					}
					if sh != 0 && gclone.hasskill(sh, Event::Shield, Skill::deckblock) {
						gclone.remove(sh);
					}
				}
				gclone.r#move(GameMove::End(0));
				if gclone.winner == 0 {
					gclone.r#move(GameMove::End(0));
				}
				for pl in 1..=gclone.players_len() {
					expected[pl as usize - 1] +=
						(self.get(pl, Stat::hp).max(-500) - gclone.get(pl, Stat::hp).max(-500)) as i16;
				}
			}
			for x in expected.iter_mut() {
				*x /= samples;
			}
		}
		expected
	}

	pub fn tracedeath(&mut self) {
		self.setSkill(1, Event::Death, &[Skill::_tracedeath]);
	}

	pub fn tgt_to_pos(&self, id: i16, p1id: i16, landscape: bool) -> u32 {
		let owner = self.get_owner(id);
		if landscape {
			let (x, y) = match self.get_kind(id) {
				Kind::Player => return if id == p1id { 49 | 551 << 12 } else { 49 | 49 << 12 },
				Kind::Weapon => (207, 492),
				Kind::Shield => (207, 562),
				kind => {
					let i = self.getIndex(id);
					if i == -1 {
						return 0;
					}
					let i = i as u32;
					match kind {
						Kind::Creature => {
							let row = if i < 8 {
								0
							} else if i < 15 {
								1
							} else {
								2
							};
							let column = if row == 2 { i + 1 } else { i } % 8;
							(column * 90 + if row == 1 { 249 } else { 204 }, 334 + row * 44)
						}
						Kind::Permanent => (280 + (i % 9) * 70, 492 + (i / 9) * 70),
						Kind::Spell => return 133 | (if owner != p1id { 36 } else { 336 } + i * 32) << 12,
						_ => return 0,
					}
				}
			};
			x | if owner != p1id { 594 - y } else { y } << 12
		} else {
			let (x, y) = match self.get_kind(id) {
				Kind::Player => return if id == p1id { 49 | 851 << 12 } else { 49 | 49 << 12 },
				Kind::Weapon => (183, 671),
				Kind::Shield => (183, 741),
				kind => {
					let i = self.getIndex(id);
					if i == -1 {
						return 0;
					}
					let i = i as u32;
					match kind {
						Kind::Creature => {
							let row = if i < 8 {
								0
							} else if i < 15 {
								1
							} else {
								2
							};
							let column = if row == 2 { i + 1 } else { i } % 8;
							(column * 91 + if row == 1 { 92 } else { 47 }, 484 + row * 44)
						}
						Kind::Permanent => (250 + (i % 8) * 66, 671 + (i / 8) * 70),
						Kind::Spell => (190 + i * 69, 832),
						_ => return 0,
					}
				}
			};
			x | if owner != p1id { 894 - y } else { y } << 12
		}
	}
}

impl Game {
	pub fn shuffle<T>(&mut self, slice: &mut [T]) {
		self.rng.shuffle(slice)
	}

	pub fn players_len(&self) -> i16 {
		self.plprops.len() as i16
	}

	pub fn props_len(&self) -> usize {
		self.props.len()
	}

	pub fn players(&self) -> &[Rc<PlayerData>] {
		&self.plprops
	}

	pub fn cardset(&self) -> CardSet {
		self.cards.set
	}

	pub fn get<T: ThingGetter>(&self, id: i16, k: T) -> T::Value {
		k.get(self, id)
	}

	pub fn set<T: ThingGetter>(&mut self, id: i16, k: T, val: T::Value) {
		k.set(self, id, val);
	}

	pub fn set_kind(&mut self, id: i16, val: Kind) {
		if id > self.players_len() {
			let idx = self.props_idx(id);
			Rc::make_mut(&mut self.props[idx]).kind = val;
		}
	}

	pub fn set_owner(&mut self, id: i16, val: i16) {
		if id > self.players_len() {
			let idx = self.props_idx(id);
			Rc::make_mut(&mut self.props[idx]).owner = val;
		}
	}

	pub fn choose<'a, 'b, T>(&'a mut self, slice: &'b [T]) -> Option<&'b T> {
		self.rng.choose(slice)
	}

	pub fn choose_iter<'a, 'b, T>(&'a self, a: impl IntoIterator<Item = &'b T>) -> Option<&'b T> {
		self.rng.choose_iter(a)
	}

	pub fn upto(&mut self, n: u32) -> u32 {
		self.rng.upto(n)
	}

	pub fn next32(&mut self) -> u32 {
		self.rng.next32()
	}

	pub fn cloneinst(&mut self, id: i16) -> i16 {
		self.new_id(self.props[self.props_idx(id)].clone())
	}

	pub fn get_player(&self, id: i16) -> &PlayerData {
		self.plprops[self.props_idx(id)].as_ref()
	}

	pub fn get_player_mut(&mut self, id: i16) -> &mut PlayerData {
		let idx = self.props_idx(id);
		Rc::make_mut(&mut self.plprops[idx])
	}

	pub fn get_thing(&self, id: i16) -> &ThingData {
		self.props[self.props_idx(id)].as_ref()
	}

	pub fn get_thing_mut(&mut self, id: i16) -> &mut ThingData {
		let idx = self.props_idx(id);
		Rc::make_mut(&mut self.props[idx])
	}

	pub fn get_mut(&mut self, id: i16, k: Stat) -> &mut i16 {
		self.get_thing_mut(id).status.entry(k).or_insert(0)
	}

	// Install the sealed development pool before deck initialization; Original is still the rules family.
    pub fn is_iconic_s25(&self)->bool {core::ptr::eq(self.cards,&crate::iconic_s25::DEVELOPMENT_SET) || core::ptr::eq(self.cards,&crate::iconic_s25::SEALED_SET)}
	pub fn use_iconic_s25_development(&mut self) {
		assert!(cfg!(feature="iconic-s25-development"), "S25 development support is not compiled");
		assert!(self.props.len()==self.plprops.len() && self.card_overrides.is_empty(), "Install the catalogue before creating cards");
		self.cards=&crate::iconic_s25::DEVELOPMENT_SET;
	}

 pub fn use_iconic_s25_runtime(&mut self){
 assert!(cfg!(feature="iconic-s25-runtime"),"S25 runtime support is not compiled");
 assert!(self.props.len()==self.plprops.len() && self.card_overrides.is_empty(),"Install the catalogue before creating cards");
 assert!(crate::iconic_s25::DEFINITIONS.len()==crate::iconic_s25::SOURCE_COUNT,"S25 requires complete programs");
 self.cards=&crate::iconic_s25::SEALED_SET;
 }

	pub fn get_cards(&self) -> Cards {
		*self.cards
	}

	pub fn get_card(&self, code: i16) -> Card {
		let base = card::AsShiny(code, false);
		self.card_overrides.iter().find(|c| c.code == base).copied().unwrap_or_else(|| *self.cards.get(code))
	}

	// Installed before init_player; clones share immutable match-local definitions.
	pub fn set_card_overrides(&mut self, cards: Vec<Card>) {
		self.card_overrides = Rc::new(cards);
	}

	pub fn random_card<Ffilt>(&mut self, upped: bool, ffilt: Ffilt) -> Option<Card>
	where
		Ffilt: Fn(&Game, Card) -> bool,
	{
		self.cards.random_card(&self.rng, upped, |c| ffilt(self, self.get_card(c.code))).map(|c| self.get_card(c.code))
	}

	pub fn skill_text<'a>(&'a self, id: i16, ev: Event) -> Option<SkillsName<'a>> {
		if let Some(sk) = self.get_thing(id).skill.get(ev) {
			if !sk.is_empty() {
				return Some(SkillsName { ctx: self, sk, id });
			}
		}
		None
	}

	pub fn active_text(&self, id: i16) -> String {
		if let Some(acast) = self.skill_text(id, Event::Cast) {
			return format!("{}:{}{}", self.get(id, Stat::cast), self.get(id, Stat::castele), acast);
		}

		for ev in [
			Event::Hit,
			Event::Death,
			Event::OwnDeath,
			Event::Buff,
			Event::Destroy,
			Event::Draw,
			Event::Play,
			Event::Spell,
			Event::Dmg,
			Event::Shield,
			Event::Postauto,
		] {
			if let Some(a) = self.skill_text(id, ev) {
				return format!(
					"{}{}",
					match ev {
						Event::Hit => "hit ",
						Event::Death => "death ",
						Event::OwnDeath => "owndeath ",
						Event::Buff => "buff ",
						Event::Destroy => "destroy ",
						Event::Draw => "draw ",
						Event::Play => "play ",
						Event::Spell => "spell ",
						Event::Dmg => "dmg ",
						Event::Shield => "shield ",
						Event::Postauto => "postauto ",
						_ => "",
					},
					a
				);
			}
		}

		if let Some(auto) = self.skill_text(id, Event::OwnAttack) {
			return auto.to_string();
		}

		String::new()
	}

	fn mutantactive(&mut self, id: i16, actives: &'static [Skill]) -> bool {
		self.lobo(id);
		let idx = self.rng.upto(actives.len() as u32 + 3) as i32 - 3;
		if idx == -3 {
			self.addskills(id, Event::Death, &[Skill::growth(1, 1)]);
			false
		} else if idx < 0 {
			let flag = if idx == -1 { Flag::momentum } else { Flag::immaterial };
			self.set(id, flag, true);
			false
		} else {
			let cast = 1 + (self.rng.next32() & 1) as i16;
			let castele = self.get_card(self.get(id, Stat::card)).element as i16;
			self.set(id, Stat::cast, cast);
			self.set(id, Stat::castele, castele);
			self.setSkill(id, Event::Cast, &actives[idx as usize..=idx as usize]);
			true
		}
	}

	pub fn o_mutantactive(&mut self, id: i16) -> bool {
		self.mutantactive(
			id,
			&[
				Skill::hatch,
				Skill::freeze(4),
				Skill::burrow,
				Skill::destroy,
				Skill::steal,
				Skill::dive,
				Skill::mend,
				Skill::paradox,
				Skill::lycanthropy,
				Skill::poison(1),
				Skill::gpull,
				Skill::devour,
				Skill::mutation,
				Skill::growth(2, 2),
				Skill::growth(2, 0),
				Skill::poisonfoe(1),
				Skill::deja,
				Skill::endow,
				Skill::guard,
				Skill::mitosis,
			],
		)
	}

	pub fn v_mutantactive(&mut self, id: i16) -> bool {
		self.mutantactive(
			id,
			&[
				Skill::v_hatch,
				Skill::freeze(3),
				Skill::burrow,
				Skill::destroy,
				Skill::v_steal,
				Skill::dive,
				Skill::mend,
				Skill::paradox,
				Skill::lycanthropy,
				Skill::poison(1),
				Skill::gpull,
				Skill::devour,
				Skill::v_mutation,
				Skill::growth(2, 2),
				Skill::growth(2, 0),
				Skill::poisonfoe(1),
				Skill::deja,
				Skill::v_endow,
				Skill::guard,
				Skill::mitosis,
			],
		)
	}

	pub fn is_flooding(&self, id: i16) -> bool {
		self.hasskill(id, Event::Attack, Skill::flooddeath) || self.get(id, Stat::flooding) != 0
	}

	pub fn truedr(&self, id: i16, t: i16) -> i16 {
		if self.cardset() == CardSet::Original && self.hasskill(id, Event::OwnAttack, Skill::v_hope) {
			return Skill::hope.proc_pure(self, id, id, &mut ProcData::default()) + card::Upped(self.get(id, Stat::card)) as i16;
		}
		self.get(id, Stat::hp) + self.proc_pure(Event::Dr, id, t)
	}

	pub fn truehp(&self, id: i16) -> i16 {
		self.get(id, Stat::hp) + self.proc_pure(Event::Hp, id, 0)
	}

	pub fn trueatk(&self, id: i16) -> i16 {
		self.trueatk_adrenaline(id, self.get(id, Stat::adrenaline))
	}

	pub fn trueatk_adrenaline(&self, id: i16, adrenaline: i16) -> i16 {
		let dmg = self
			.get(id, Stat::atk)
			.saturating_add(self.get(id, Stat::dive))
			.saturating_add(self.proc_pure(Event::Buff, id, 0))
            .saturating_add(if self.is_iconic_s25() {crate::iconic_s25::attack_adjustment(self,id)}else{0});
		etg::calcAdrenaline(
			adrenaline,
			if self.get(id, Flag::burrowed) {
				(if dmg > 0 { dmg.saturating_add(1) } else { dmg }) / 2
			} else {
				dmg
			},
		)
	}

	pub fn incrAtk(&mut self, c: i16, amt: i16) {
		self.fx(c, Fx::Atk(amt));
		self.incrStatus(c, Stat::atk, amt);
	}

	pub fn attackCreature(&mut self, c: i16, t: i16) {
		self.attackCreatureDmg(c, t, self.trueatk(c))
	}

	pub fn attackCreatureDmg(&mut self, c: i16, t: i16, trueatk: i16) {
		let previous = self.presentation_context(c, 1);
		if trueatk != 0 {
			let dmg = self.dmg(t, trueatk);
			if dmg != 0 {
				let mut data = ProcData::default();
				data.dmg = dmg;
				self.trigger_data(Event::Shield, t, c, &mut data);
				self.trigger_data(Event::Hit, c, t, &mut data);
			}
		}
		self.presentation_context(previous.0, previous.1);
	}

	pub fn attack(&mut self, id: i16, data: &ProcData) {
		let previous = self.presentation_context(id, 1);
		self.attack_observed(id, data);
		self.presentation_context(previous.0, previous.1);
	}

	fn attack_observed(&mut self, id: i16, data: &ProcData) {
		loop {
			let mut data = data.clone();
			let kind = self.get_kind(id);
			if kind == Kind::Creature {
				let previous = self.presentation_context(0, 2);
				self.dmg_die(id, self.get(id, Stat::poison), true);
				self.presentation_context(previous.0, previous.1);
			}
			self.set(id, Stat::casts, 1);
			let frozen = self.get(id, Stat::frozen);
			if frozen == 0 {
				self.proc_data(Event::Attack, id, &mut data);
				if kind != Kind::Shield && !data.get(ProcData::stasis) && self.get(id, Stat::delayed) == 0 {
					let mut trueatk = self.trueatk(id);
					if trueatk != 0 {
						let psionic = self.get(id, Flag::psionic);
						let mut bypass = psionic
							|| self.get(id, Flag::momentum)
							|| (self.get(id, Flag::burrowed)
								&& self
									.get_player(self.get_owner(id))
									.permanents
									.into_iter()
									.any(|pr| pr != 0 && self.get(pr, Flag::tunnel)));
						let gpull = self.get(data.tgt, Stat::gpull);
						let shield = self.get_shield(data.tgt);
						if data.get(ProcData::freedom) {
							if bypass || (shield == 0 && gpull == 0) {
								trueatk = (trueatk * 3 + 1) / 2;
							} else {
								bypass = true;
							}
						}
						if psionic {
							self.spelldmg(data.tgt, trueatk);
						} else if bypass || trueatk < 0 {
							let mut hitdata = data.clone();
							hitdata.dmg = self.dmg(data.tgt, trueatk);
							self.trigger_data(Event::Hit, id, data.tgt, &mut hitdata);
						} else if gpull != 0 {
							self.attackCreatureDmg(id, gpull, trueatk);
						} else {
							let truedr = if shield != 0 { self.truedr(shield, id).min(trueatk) } else { 0 };
							let mut hitdata = data.clone();
							hitdata.dmg = trueatk - truedr;
							hitdata.blocked = truedr;
							if shield != 0 {
								self.trigger_data(Event::Shield, shield, id, &mut hitdata);
							}
							let finaldmg = hitdata.dmg;
							hitdata.blocked = trueatk - finaldmg;
							hitdata.dmg = self.dmg(data.tgt, finaldmg);
							if hitdata.dmg != 0 {
								self.trigger_data(Event::Hit, id, data.tgt, &mut hitdata);
							}
							if hitdata.blocked != 0 {
								self.trigger_data(Event::Blocked, id, shield, &mut hitdata);
							}
						}
					}
				}
			}
			self.maybeDecrStatus(id, Stat::frozen);
			self.maybeDecrStatus(id, Stat::delayed);
			self.set(id, Stat::dive, 0);
			if self.getIndex(id) != -1 {
				if self.get_kind(id) == Kind::Creature && self.truehp(id) <= 0 {
					self.die(id);
					if self.getIndex(id) == -1 {
						return;
					}
				}
				if frozen == 0 {
					self.trigger_data(Event::Postauto, id, 0, &mut data);
				}
				let adrenaline = self.get(id, Stat::adrenaline);
				if adrenaline != 0 {
					if adrenaline < etg::countAdrenaline(self.trueatk_adrenaline(id, 0)) {
						self.incrStatus(id, Stat::adrenaline, 1);
						continue;
					} else {
						self.set(id, Stat::adrenaline, 1);
					}
				}
			}
			return;
		}
	}

	pub fn v_attack(&mut self, id: i16, data: &ProcData) {
		let previous = self.presentation_context(id, 1);
		self.v_attack_observed(id, data);
		self.presentation_context(previous.0, previous.1);
	}

	fn v_attack_observed(&mut self, id: i16, data: &ProcData) {
		loop {
			let mut data = data.clone();
			let kind = self.get_kind(id);
			if kind == Kind::Creature {
				let poison = self.get(id, Stat::poison);
				let previous = self.presentation_context(0, 2);
				// Original poison reduces HP before the attack but resolves the casualty afterward.
				self.dmg_die(id, poison, true);
				self.presentation_context(previous.0, previous.1);
			}
			let frozen = self.get(id, Stat::frozen);
			self.set(id, Stat::casts, 1);
			self.set(id, Flag::ready, false);
			if frozen == 0
				|| self
					.getSkill(id, Event::OwnAttack)
					.iter()
					.any(|&s| matches!(s, Skill::growth(_, _) | Skill::siphon))
			{
				let previous_deferred = self.defer_attack_quanta;
				self.defer_attack_quanta = id;
				self.proc_data(Event::Attack, id, &mut data);
				self.defer_attack_quanta = previous_deferred;
				if !data.get(ProcData::stasis) && frozen == 0 && self.get(id, Stat::delayed) == 0 {
					let mut trueatk = self.trueatk(id);
					if trueatk != 0 {
						// Bound one attack, including shield reactions and on-hit effects.
						self.observe(5, id, id, 1, 0);
						let owner = self.get_owner(id);
						let target = self.get_foe(owner);
						let mut bypass = self.get(id, Flag::momentum);
						if data.get(ProcData::freedom) {
							bypass = true;
							trueatk = (trueatk * 3 + 1) / 2
						}
						if self.get(id, Flag::psionic) {
							// A present shield remains the visible interception point even when it does
							// not reduce spell damage. Momentum is the explicit face-targeting exception.
							let visible_target = if !self.get(id, Flag::momentum) {
								let shield = self.get_shield(target);
								if shield != 0 { shield } else { target }
							} else { target };
							self.observe_attack(id, visible_target, trueatk);
							self.spelldmg(target, trueatk);
						} else if bypass || trueatk < 0 {
							let shield = self.get_shield(target);
							let visible_target = if trueatk > 0 && !self.get(id, Flag::momentum) && shield != 0 {
								shield
							} else { target };
							self.observe_attack(id, visible_target, trueatk);
							self.dmg(target, trueatk);
							let mut hitdata = data.clone();
							hitdata.dmg = trueatk;
							self.trigger_data(Event::Hit, id, target, &mut hitdata);
						} else if self.get(target, Stat::gpull) != 0 {
							let pull = self.get(target, Stat::gpull);
							let shield = self.get_shield(target);
							self.observe_attack(id, if shield != 0 { shield } else { pull }, trueatk);
							let dmg = self.dmg(pull, trueatk);
							if self.getSkill(id, Event::Hit).iter().any(|&s| s == Skill::vampire) {
								self.dmg(owner, -dmg);
							}
						} else {
							let shield = self.get_shield(target);
							let truedr = if shield != 0 { self.truedr(shield, id).min(trueatk) } else { 0 };
							let mut hitdata = data.clone();
							let reducedmg = trueatk - truedr;
							hitdata.dmg = reducedmg;
							hitdata.blocked = truedr;
							if shield != 0 {
								self.trigger_data(Event::Shield, shield, id, &mut hitdata);
							}
							let dodged = hitdata.get(ProcData::dodged);
							let reacted = shield != 0 && (truedr > 0 || hitdata.dmg != reducedmg);
							// Shield presence owns the visual endpoint. Its reduction/reaction still
							// determines the outcome label, while Momentum took the bypass branch above.
							self.observe(4, if shield != 0 { shield } else { target }, id,
								if dodged { 4 } else if reacted { 5 } else { 1 }, hitdata.dmg);
							self.dmg(target, hitdata.dmg);
							if hitdata.dmg != 0 {
								self.trigger_data(Event::Hit, id, target, &mut hitdata);
							}
						}
						self.observe(6, id, id, 1, 0);
					}
				}
			}
			self.maybeDecrStatus(id, Stat::frozen);
			self.maybeDecrStatus(id, Stat::delayed);
			// A6268825: late generator after thaw, including zero/delayed attacks.
			if self.get(id, Stat::frozen) == 0 {
				let generators: Vec<Skill> = self.getSkill(id, Event::OwnAttack).iter().copied().filter(|s| matches!(s, Skill::quanta(_))).collect();
				for skill in generators { skill.proc(self, id, 0, &mut data); }
			}
			self.set(id, Stat::dive, 0);
			if self.getIndex(id) != -1 {
				if self.get_kind(id) == Kind::Creature && self.truehp(id) <= 0 {
					self.die(id);
					return;
				}
				self.trigger_data(Event::Postauto, id, 0, &mut data);
				let adrenaline = self.get(id, Stat::adrenaline);
				if adrenaline != 0 {
					if adrenaline < etg::countAdrenaline(self.trueatk_adrenaline(id, 0)) {
						self.incrStatus(id, Stat::adrenaline, 1);
						continue;
					} else {
						self.set(id, Stat::adrenaline, 1);
					}
				}
			}
			return;
		}
	}

	pub fn dmg(&mut self, id: i16, dmg: i16) -> i16 {
		self.dmg_die(id, dmg, false)
	}

	pub fn spelldmg(&mut self, mut id: i16, dmg: i16) -> i16 {
		if let Some(pl) = self.plprops.get(self.props_idx(id)) {
			if pl.shield != 0 && self.get(pl.shield, Flag::reflective) {
				id = pl.foe;
			}
		}
		let mut dmgdata = ProcData::default();
		dmgdata.dmg = dmg;
		self.trigger_data(Event::Spelldmg, id, 0, &mut dmgdata);
		if dmgdata.get(ProcData::evade) { 0 } else { self.dmg(id, dmgdata.dmg) }
	}

    pub fn dmg_die(&mut self,id:i16,dmg:i16,dontdie:bool)->i16 {self.s25_dmg_impl(id,dmg,dontdie,false,false)}
    pub fn s25_direct_damage(&mut self,id:i16,dmg:i16)->i16 {self.s25_dmg_impl(id,dmg,false,true,false)}
 pub fn s25_pending_damage(&mut self,id:i16,dmg:i16)->i16 {self.s25_dmg_impl(id,dmg,true,true,false)}
    pub fn s25_resolved_damage(&mut self,id:i16,dmg:i16,pending:bool)->i16 {self.s25_dmg_impl(id,dmg,pending,true,true)}
    fn s25_dmg_impl(&mut self,mut id:i16,dmg:i16,dontdie:bool,direct:bool,resolved:bool)->i16 {
        if self.is_iconic_s25() && !direct && dmg>0 && self.presentation_context.1==1 && crate::iconic_s25::roll_dodge(self,id) {return 0;}
        let dmg=if self.is_iconic_s25() && !direct {crate::iconic_s25::lifecycle::normal_damage(self,id,dmg,self.presentation_context.1==2)}else if self.is_iconic_s25() && !resolved && dmg>0 {crate::iconic_s25::lifecycle::ward(self,id,dmg)}else{dmg};
		if dmg == 0 {
			return 0;
		}
		let thing = self.get_thing(id);
		let mut kind = thing.kind;
		if kind == Kind::Weapon && dmg > 0 {
			id = thing.owner;
			kind = Kind::Player;
		}
		let sosa = thing.status.get(Stat::sosa) != 0;
		let realdmg = if sosa { -dmg } else { dmg };
		let (realdmg, capdmg) = if realdmg < 0 {
			let dmg = thing.status.get(Stat::hp).saturating_sub(thing.status.get(Stat::maxhp)).max(realdmg);
			(dmg, dmg)
		} else {
			let dmg = if kind == Kind::Player { realdmg } else { self.truehp(id).min(realdmg) };
			(if dontdie { realdmg } else { dmg }, dmg)
		};
		let hp = self.get_mut(id, Stat::hp);
		*hp = hp.saturating_sub(realdmg);
        if self.is_iconic_s25() && realdmg>0 {crate::iconic_s25::erode_overheal(self,id,realdmg);}
		if realdmg > 0 && self.observations.is_some() {
			let (source, cause) = self.presentation_context;
			self.last_damage_context.push((id, source, cause));
			self.observe(1, id, source, cause, realdmg);
		} else if realdmg < 0 && self.observations.is_some() {
			let (source, cause) = self.presentation_context;
			self.observe(3, id, source, cause, -realdmg);
		}
		if kind != Kind::Player {
			self.fx(id, Fx::Dmg(realdmg));
		}
		let mut dmgdata = ProcData::default();
		dmgdata.dmg = dmg;
		dmgdata.amt = capdmg;
		self.proc_data(Event::Dmg, id, &mut dmgdata);
		if realdmg < 0 {
			return dmg;
		} else {
			if (!dontdie || kind == Kind::Player) && self.truehp(id) <= 0 {
				self.die(id);
			} else if self.get(id, Flag::voodoo) {
				let foe = self.get_foe(self.get_owner(id));
				self.dmg(foe, capdmg);
			}
			if sosa { -capdmg } else { capdmg }
		}
	}

	pub fn buffhp(&mut self, id: i16, amt: i16) -> i16 {
		if amt > 0 {
			let mut maxhp = self.get(id, Stat::maxhp) + amt;
			if maxhp > 500 {
				let kind = self.get_kind(id);
				if kind == Kind::Player {
					maxhp = 500;
				}
			}
			self.set(id, Stat::maxhp, maxhp);
		}
		self.dmg_die(id, -amt, true)
	}

	pub fn getSkill(&self, id: i16, k: Event) -> &[Skill] {
		self.get_thing(id).skill.get(k).map(|v| &v[..]).unwrap_or(&[])
	}

	pub fn set_owned_skill(&mut self, id:i16, k:Event, skills:alloc::vec::Vec<Skill>) {
		self.get_thing_mut(id).skill.insert(k, Cow::Owned(skills));
	}

	pub fn setSkill(&mut self, id: i16, k: Event, val: &'static [Skill]) {
		self.get_thing_mut(id).skill.insert(k, Cow::Borrowed(val));
	}

	pub fn hasskill(&self, id: i16, k: Event, skill: Skill) -> bool {
		self.get_thing(id).skill.get(k).map(|ss| ss.iter().any(|&s| s == skill)).unwrap_or(false)
	}

	pub fn addskills(&mut self, id: i16, k: Event, skills: &'static [Skill]) {
		let thing = self.get_thing_mut(id);
		if let Some(smap) = thing.skill.get_mut(k) {
			smap.extend(skills);
		} else {
			thing.skill.insert(k, Cow::from(skills));
		}
	}

	pub fn rmskill(&mut self, id: i16, k: Event, skill: Skill) {
		let thing = self.get_thing_mut(id);
		if let Some(smap) = thing.skill.get_mut(k) {
			smap.retain(|&smaps| smaps != skill);
		}
	}

	pub fn iter_skills(&self, id: i16) -> impl Iterator<Item = (Event, &[Skill])> {
		self.get_thing(id).skill.iter()
	}

    pub fn new_thing(&mut self,code:i16,owner:i16)->i16 {let thing=self.printed_thing(code,owner);self.new_id(Rc::new(thing))}
    pub fn reset_card(&mut self,id:i16) {let fresh=self.printed_thing(self.get(id,Stat::card),self.get_owner(id));*self.get_thing_mut(id)=fresh;}
    fn printed_thing(&self,code:i16,owner:i16)->ThingData {
		let mut thing = ThingData::default();
		thing.owner = owner;
		thing.status.insert(Stat::card, code);
		let card = self.get_card(code);
		thing.status.insert(Stat::cast, card.cast as i16);
		thing.status.insert(Stat::castele, card.castele as i16);
		thing.status.insert(Stat::cost, card.cost as i16);
		thing.status.insert(Stat::costele, card.costele as i16);
		thing.status.insert(Stat::hp, card.health as i16);
		thing.status.insert(Stat::maxhp, card.health as i16);
		thing.status.insert(Stat::atk, card.attack as i16);
		thing.flag.0 |= card.flag();
        if crate::iconic_s25::refinement::enabled(self) && crate::iconic_s25::definition(code).is_some_and(|d|d.source_id.starts_with("mg_novice_")) {thing.flag.0 |= Flag::psionic;}
		for &(k, v) in card.status().iter() {
			thing.status.insert(k, v);
		}
		thing.skill =
			Skills::from(card.skill().iter().map(|&(k, v)| (k, Cow::Borrowed(v))).collect::<Vec<_>>());
		thing
	}

	pub fn transform(&mut self, c: i16, code: i16) {
        let refined=crate::iconic_s25::refinement::enabled(self);
		let card = self.get_card(code);
		let thing = self.get_thing_mut(c);
		thing.status.insert(Stat::card, code);
		thing.status.insert(Stat::hp, card.health as i16);
		thing.status.insert(Stat::maxhp, card.health as i16);
		thing.status.insert(Stat::atk, card.attack as i16);
		thing.status.insert(Stat::cost, card.cost as i16);
		thing.status.insert(Stat::costele, card.costele as i16);
		thing.flag.0 &= !(Flag::additive
			| Flag::airborne
			| Flag::aquatic
			| Flag::golem
			| Flag::nocturnal
			| Flag::pillar
			| Flag::poisonous
			| Flag::ranged
			| Flag::stackable
			| Flag::token
			| Flag::tunnel
			| Flag::voodoo);
		thing.flag.0 |= card.flag();
        if refined && crate::iconic_s25::definition(code).is_some_and(|d|d.source_id.starts_with("mg_novice_")) {thing.flag.0 |= Flag::psionic;}
		for &(k, v) in card.status() {
			thing.status.insert(k, v);
		}
		thing.skill =
			Skills::from(card.skill().iter().map(|&(k, v)| (k, Cow::Borrowed(v))).collect::<Vec<_>>());
		if thing.flag.get(Flag::mutant) {
			let buff = self.rng.upto(25) as i16;
			if card.code < 5000 {
				self.buffhp(c, buff / 5);
				self.incrAtk(c, buff % 5);
				self.v_mutantactive(c);
			} else {
				self.buffhp(c, 1 + buff / 5);
				self.incrAtk(c, 1 + buff % 5);
				self.o_mutantactive(c);
			}
		} else {
			thing.status.insert(Stat::cast, card.cast as i16);
			thing.status.insert(Stat::castele, card.castele as i16);
		}
	}

	pub fn new_id(&mut self, ent: Rc<ThingData>) -> i16 {
		if self.props.len() < 32000 {
			self.props.push(ent);
			self.props.len() as i16
		} else {
			self.die(self.turn);
			31999
		}
	}

	fn place(&mut self, kind: Kind, id: i16, thingid: i16, fromhand: bool) {
		self.set_owner(thingid, id);
		self.set_kind(thingid, kind);
		self.proc_data(
			Event::Play,
			thingid,
			&mut ProcData { flags: if fromhand { ProcData::fromhand } else { 0 }, ..Default::default() },
		);
	}

	pub fn setWeapon(&mut self, id: i16, weapon: i16) {
		self.setWeaponCore(id, weapon, false)
	}

	fn setWeaponCore(&mut self, id: i16, weapon: i16, fromhand: bool) {
		self.get_player_mut(id).weapon = weapon;
		self.place(Kind::Weapon, id, weapon, fromhand);
	}

	pub fn setShield(&mut self, id: i16, shield: i16) {
		self.setShieldCore(id, shield, false)
	}

	fn setShieldCore(&mut self, id: i16, shield: i16, fromhand: bool) {
		if !self.get(shield, Flag::additive)
			|| ({
				let curshield = self.get_shield(id);
				if curshield != 0
					&& card::IsOf(
						self.get(curshield, Stat::card),
						card::AsShiny(card::AsUpped(self.get(shield, Stat::card), false), false),
					) {
					let charges = self.get(shield, Stat::charges);
					self.incrStatus(curshield, Stat::charges, charges);
					self.fx(shield, Fx::EndPos(curshield));
					false
				} else {
					true
				}
			}) {
			self.get_player_mut(id).shield = shield;
		}
		self.place(Kind::Shield, id, shield, fromhand);
	}

	pub fn addCrea(&mut self, id: i16, crea: i16) {
		self.addCreaCore(id, crea, false)
	}

	pub fn addCreaCore(&mut self, id: i16, crea: i16, fromhand: bool) {
		let slot = self.get_player(id).creatures.iter().enumerate()
			.find(|(slot, cr)| **cr == 0 && !self.aura_pending_slots.contains(&(id, *slot)))
			.map(|(slot, _)| slot);
		if let Some(slot) = slot {
			self.get_player_mut(id).creatures[slot] = crea;
			self.place(Kind::Creature, id, crea, fromhand);
		}
	}

	pub fn addPerm(&mut self, id: i16, perm: i16) {
		self.addPermCore(id, perm, false)
	}

	fn addPermCore(&mut self, id: i16, perm: i16, fromhand: bool) {
		let aura_before = self.aura_values(perm);
		if self.get(perm, Flag::additive) {
			let code = card::AsShiny(self.get(perm, Stat::card), false);
			for pr in self.get_player(id).permanents {
				if pr != 0 && code == card::AsShiny(self.get(pr, Stat::card), false) {
					let charges = self.get(perm, Stat::charges);
					self.incrStatus(pr, Stat::charges, charges);
					self.place(Kind::Permanent, id, pr, fromhand);
					self.fx(perm, Fx::EndPos(pr));
					return;
				}
			}
		}
		let pl = self.get_player_mut(id);
		for pr in pl.permanents.iter_mut() {
			if *pr == 0 {
				*pr = perm;
				self.place(Kind::Permanent, id, perm, fromhand);
				if card::IsOf(self.get(perm, Stat::card), card::v_Nightfall) {
					self.observe(17, perm, perm, 3, 1);
					self.observe_aura_recipients(perm, &aura_before);
				}
				return;
			}
		}
	}

	pub fn setCrea(&mut self, id: i16, index: usize, crea: i16) {
		let pl = self.get_player_mut(id);
		pl.creatures[index] = crea;
		self.place(Kind::Creature, id, crea, false);
	}

	pub fn addCard(&mut self, id: i16, cardid: i16) -> i32 {
		if !self.get_player(id).hand_full() {
			self.set_owner(cardid, id);
			self.set_kind(cardid, Kind::Spell);
			self.get_player_mut(id).hand_push(cardid)
		} else {
			-1
		}
	}

	pub fn delay(&mut self, mut id: i16, amt: i16) {
		if self.get_kind(id) == Kind::Player {
			id = self.get_weapon(id);
			if id == 0 {
				return;
			}
		}
		if matches!(self.get_kind(id), Kind::Weapon | Kind::Shield) {
			return;
		}
		if amt > 0 {
			self.fx(id, Fx::Sfx(Sfx::stasis));
		}
		self.incrStatus(id, Stat::delayed, amt);
		self.observe(15, id, self.presentation_context.0, 2, amt);
		if self.get(id, Flag::voodoo) {
			self.delay(self.get_foe(self.get_owner(id)), amt);
		}
	}

	pub fn freeze(&mut self, mut id: i16, amt: i16) {
		if self.get_kind(id) == Kind::Player {
			id = self.get_weapon(id);
			if id == 0 {
				return;
			}
		}
		if matches!(self.get_kind(id), Kind::Weapon | Kind::Shield) {
			return;
		}
		let ownpoison = self.getSkill(id, Event::OwnPoison);
		let mut data = ProcData::default();
		data.amt = amt;
		self.trigger_data(Event::OwnFreeze, id, 0, &mut data);
		let amt = data.amt;
		if amt != 0 {
			if amt > 0 {
				self.fx(id, Fx::Sfx(Sfx::freeze));
			}
			self.set(id, Stat::frozen, amt);
			self.observe(15, id, self.presentation_context.0, 1, amt);
			if self.get(id, Flag::voodoo) {
				self.freeze(self.get_foe(self.get_owner(id)), amt);
			}
		}
	}

	pub fn poison(&mut self, mut id: i16, amt: i16) {
		if amt != 0 {
			if self.get_kind(id) == Kind::Weapon {
				id = self.get_owner(id);
			}
			let ownpoison = self.getSkill(id, Event::OwnPoison);
			let mut data = ProcData::default();
			data.amt = amt;
			self.trigger_data(Event::OwnPoison, id, 0, &mut data);
			if data.amt > 0 {
				self.incrStatus(id, Stat::poison, data.amt);
				self.observe(10, id, self.presentation_context.0, 2, data.amt);
				self.fx(id, Fx::Sfx(Sfx::poison));
				if self.get(id, Flag::voodoo) {
					self.poison(self.get_foe(self.get_owner(id)), data.amt);
				}
			}
		}
	}

	pub fn lobo(&mut self, id: i16) {
		let mut thing = self.get_thing_mut(id);
		for (k, v) in thing.skill.iter_mut() {
			v.to_mut().retain(|s| s.passive());
		}
	}

	pub fn trigger(&mut self, k: Event, c: i16, t: i16) {
		self.trigger_data(k, c, t, &mut ProcData::default())
	}

	pub fn trigger_data(&mut self, k: Event, c: i16, t: i16, data: &mut ProcData) {
		if let Some(ss) = self.get_thing(c).skill.get(k) {
			for s in ss.clone().into_iter() {
				let explain = self.observations.is_some() && k == Event::Death && c != t;
				let before = if explain { (self.truehp(c), self.trueatk(c), self.get(c, Stat::charges)) } else { (0,0,0) };
				s.proc(self, c, t, data);
				if explain && before != (self.truehp(c), self.trueatk(c), self.get(c, Stat::charges)) { self.observe_contributors(c, &[t]); }
			}
		}
	}

	pub fn trigger_pure(&self, k: Event, c: i16, t: i16, data: &mut ProcData) -> i16 {
		let mut n = 0;
		if let Some(ss) = self.get_thing(c).skill.get(k) {
			for &s in ss.iter() {
				n += s.proc_pure(self, c, t, data);
			}
		}
		n
	}

	pub fn proc(&mut self, k: Event, c: i16) {
		let mut nodata = ProcData::default();
		self.proc_data(k, c, &mut nodata)
	}

	pub fn proc_data(&mut self, k: Event, c: i16, data: &mut ProcData) {
		let owner = self.get_owner(c);
		let foe = self.get_foe(owner);
		self.trigger_data(Event::own(k), c, c, data);
		let original_death = self.cardset() == CardSet::Original && k == Event::Death;
		if original_death {
			// A(96403):16253..16790: observers interleave seats within each slot.
			for slot in 0..23 {
				for seat in 1..=self.players_len() {
					let cr = self.get_player(seat).creatures[slot];
					if cr != 0 { self.trigger_data(k, cr, c, data); }
				}
			}
		}
		for pl in [owner, foe] {
			self.trigger_data(k, pl, c, data);
			for cr in if original_death { [0; 23] } else { self.get_player(pl).creatures } {
				if cr != 0 {
					self.trigger_data(k, cr, c, data);
				}
			}
			for pr in self.get_player(pl).permanents {
				if pr != 0 {
					self.trigger_data(k, pr, c, data);
				}
			}
			let shield = self.get_shield(pl);
			if shield != 0 {
				self.trigger_data(k, shield, c, data);
			}
			let weapon = self.get_weapon(pl);
			if weapon != 0 {
				self.trigger_data(k, weapon, c, data);
			}
		}
	}

	pub fn proc_pure(&self, k: Event, c: i16, tgt: i16) -> i16 {
		let owner = self.get_owner(c);
		let foe = self.get_foe(owner);
		let mut data = ProcData::default();
		data.tgt = tgt;
		let mut r = 0;
		r += self.trigger_pure(Event::own(k), c, c, &mut data);
		for pl in [owner, foe] {
			r += self.trigger_pure(k, pl, c, &mut data);
			for cr in self.get_player(pl).creatures {
				if cr != 0 {
					r += self.trigger_pure(k, cr, c, &mut data);
				}
			}
			for pr in self.get_player(pl).permanents {
				if pr != 0 {
					r += self.trigger_pure(k, pr, c, &mut data);
				}
			}
			let shield = self.get_shield(pl);
			if shield != 0 {
				r += self.trigger_pure(k, shield, c, &mut data);
			}
			let weapon = self.get_weapon(pl);
			if weapon != 0 {
				r += self.trigger_pure(k, weapon, c, &mut data);
			}
		}
		r
	}

	pub fn masscc<F>(&mut self, owner: i16, foe: i16, func: F)
	where
		F: Fn(&mut Game, i16),
	{
		for pr in self.get_player(owner).permanents {
			if pr != 0 && self.get(pr, Flag::cloak) {
				self.die(pr);
			}
		}
		if foe != 0 {
			for pr in self.get_player(foe).permanents {
				if pr != 0 && self.get(pr, Flag::cloak) {
					self.die(pr);
				}
			}
		}
		let crs = self.get_player(owner).creatures;
		let foecrs = if foe != 0 { Some(self.get_player(foe).creatures) } else { None };
		for i in 0..23 {
			let cr = crs[i];
			if cr != 0 && self.material(cr, None) {
				func(self, cr);
			}
			if let Some(ref foecrs) = foecrs {
				let cr = foecrs[i];
				if cr != 0 && self.material(cr, None) {
					func(self, cr);
				}
			}
		}
	}

	pub fn remove(&mut self, id: i16) -> i32 {
		let aura_before = self.aura_values(id);
		let index = self.getIndex(id);
		if index != -1 {
			if self.observations.is_some() { self.observation_last_slots.push((id, index as i16)); }
			let owner = self.get_owner(id);
			// Original Nightfall withdrawal is real Voodoo damage, not merely a
			// snapshot stat change. Capture slot-interleaved seats before unlinking.
			// Final Eclipse withdrawal uses the same health-loss path.
			let mut aura_creatures = Vec::new();
			if card::IsOf(self.get(id, Stat::card), card::v_Nightfall) && self.get_kind(id) == Kind::Permanent { self.observe(17, id, id, 3, -1); }
			if self.cardset() == CardSet::Original && self.get_kind(id) == Kind::Permanent
				&& card::IsOf(self.get(id, Stat::card), card::v_Nightfall)
				&& self.hasskill(id, Event::Hp, Skill::nightfall(1)) {
				for slot in 0..23 {
					for seat in 1..=self.players_len() {
						let doll = self.get_player(seat).creatures[slot];
						if doll != 0 {
							aura_creatures.push((doll, self.truehp(doll)));
						}
					}
				}
			}
			match self.get_kind(id) {
				Kind::Weapon => self.get_player_mut(owner).weapon = 0,
				Kind::Shield => self.get_player_mut(owner).shield = 0,
				Kind::Creature => {
					if let StatusEntry::Occupied(o) = self.get_thing_mut(owner).status.entry(Stat::gpull) {
						if o.get() == id {
							o.remove();
						}
					}
					let mut pl = self.get_player_mut(owner);
					pl.creatures[index as usize] = 0;
				}
				Kind::Permanent => {
					self.get_player_mut(owner).permanents[index as usize] = 0;
				}
				Kind::Spell => {
					self.get_player_mut(owner).hand_remove(index as usize);
				}
				Kind::Player => (),
			}
			self.observe_aura_recipients(id, &aura_before);
			let mut casualties = Vec::new();
			for (creature, hp_before) in aura_creatures {
				let lost = hp_before - self.truehp(creature);
				if lost > 0 && self.getIndex(creature) >= 0 {
					if self.get(creature, Flag::voodoo) {
						let previous = self.presentation_context(creature, 3);
						self.dmg(self.get_foe(self.get_owner(creature)), lost);
						self.presentation_context(previous.0, previous.1);
					}
					if self.truehp(creature) <= 0 && self.getIndex(creature) >= 0 {
						let slot = self.remove(creature);
						self.aura_pending_slots.push((self.get_owner(creature), slot as usize));
						if self.observations.is_some() { self.last_damage_context.push((creature, id, 3)); }
						casualties.push((creature, slot));
					}
				}
			}
			// Ruffle callbacks follow authored parent depth in the recorded cases.
			// The nonmonotonic table is a scoped remaster inference for unprobed slots,
			// NOT a general reverse-slot or universal Flash scheduling rule.
			const DEPTH: [[u16; 23]; 2] = [
				[6144,6444,5844,5994,6294,6594,5694,4644,4944,5244,5544,7957,8257,8557,8857,4494,4794,5094,5394,8107,8407,8707,9007],
				[10862,11172,10552,10707,11017,11327,10397,9312,9622,9932,10242,11482,11792,12102,12412,9157,9467,9777,10087,11637,11947,12257,12567],
			];
			casualties.sort_by_key(|&(creature, slot)| core::cmp::Reverse(
				DEPTH.get((self.get_owner(creature) - 1) as usize).map_or(0, |depths| depths[slot as usize])));
			for (creature, slot) in casualties {
				let reservation = (self.get_owner(creature), slot as usize);
				if let Some(index) = self.aura_pending_slots.iter().position(|x| *x == reservation) {
					self.aura_pending_slots.remove(index);
				}
				self.finish_creature_death(creature, slot);
			}
		}
		index
	}

	pub fn unsummon(&mut self, id: i16) {
		self.remove(id);
		let owner = self.get_owner(id);
		let handfull = self.get_player(owner).hand_full();
		if handfull {
			self.get_player_mut(owner).deck_mut().push(id);
		} else {
			self.addCard(owner, id);
		}
	}

	pub(crate) fn remove_observed(&mut self, id: i16) {
		if self.remove(id) != -1 {
			let (source, cause) = self.presentation_context;
			self.observe(7, id, source, cause, 0);
		}
	}

	pub fn destroy(&mut self, id: i16) {
		if !self.get(id, Flag::stackable) || self.maybeDecrStatus(id, Stat::charges) < 2 {
			if self.remove(id) != -1 {
				let (source, cause) = self.presentation_context;
				self.observe(7, id, source, cause, 0);
			}
		}
	}

	pub fn shatter(&mut self, id: i16) {
		self.fx(id, Fx::Shatter);
		self.die(id);
	}

	pub fn die(&mut self, id: i16) {
		let idx = self.remove(id);
		if idx == -1 {
			return;
		}
		let kind = self.get_kind(id);
		if kind <= Kind::Permanent {
			let (source, cause) = self.presentation_context;
			self.observe(7, id, source, cause, 0);
			self.proc(Event::Destroy, id);
            if self.is_iconic_s25() {crate::iconic_s25::grave::record(self,id);}
		} else if kind == Kind::Spell {
			self.proc(Event::Discard, id);
            if self.is_iconic_s25() {crate::iconic_s25::grave::record(self,id);}
		} else if kind == Kind::Creature {
			self.finish_creature_death(id, idx);
		} else if kind == Kind::Player {
			if self.get(id, Flag::out) {
				return;
			}
			self.set(id, Flag::out, true);
			if self.winner == 0 {
				let mut winners = 0;
				for (pl, thing) in self.plprops.iter().zip(self.props.iter()) {
					if !thing.flag.get(Flag::out) {
						if winners == 0 {
							winners = pl.leader;
						} else {
							winners = 0;
							break;
						}
					}
				}
				if winners != 0 {
					self.winner = winners;
					self.phase = Phase::End;
				}
			}
		}
	}

	fn finish_creature_death(&mut self, id: i16, idx: i32) {
		let mut data = ProcData::default();
		self.trigger_data(Event::Predeath, id, 0, &mut data);
		if !data.get(ProcData::evade) {
            if self.is_iconic_s25() {crate::iconic_s25::lifecycle::on_death(self,id);crate::iconic_s25::equipment::discard_all(self,id,false);crate::iconic_s25::grave::record(self,id);}
			let (source, cause) = if self.truehp(id) <= 0 {
				self.last_damage_context.iter().rev().find(|entry| entry.0 == id)
					.map(|entry| (entry.1, entry.2)).unwrap_or(self.presentation_context)
			} else { self.presentation_context };
			self.observe(2, id, source, cause, 0);
			if self.get(id, Flag::aflatoxin) {
				let card = self.get(id, Stat::card);
				let cellcode = if self.cards.set == CardSet::Open {
					card::As(card, card::MalignantCell)
				} else {
					card::v_MalignantCell
				};
				if card != cellcode {
					let owner = self.get_owner(id);
					let cell = self.new_thing(cellcode, owner);
					self.set_kind(cell, Kind::Creature);
					self.get_player_mut(owner).creatures[idx as usize] = cell;
				}
			}
			self.deatheffect(id, idx);
            if self.is_iconic_s25() {crate::iconic_s25::grave::forget_live(self,id);}
			let replacement = self.get_player(self.get_owner(id)).creatures[idx as usize];
			if replacement != 0 {
				// Death replacements are distinct instances. Report the replacement at the
				// same causal boundary so presentation can swap it into the vacated slot.
				self.observe(8, replacement, id, 3, 0);
			}
		}
	}

	pub fn deatheffect(&mut self, id: i16, index: i32) {
		self.proc_data(Event::Death, id, &mut ProcData { index: index as i8, ..Default::default() });
	}

	pub fn draw(&mut self, id: i16) -> i16 {
		let pl = self.get_player_mut(id);
		if let Some(cardid) = pl.deck_mut().pop() {
			if pl.deck.is_empty() {
				self.fx(id, Fx::LastCard);
			}
			cardid
		} else {
			self.die(id);
			0
		}
	}

	pub fn drawcard(&mut self, id: i16) {
		self.drawcore(id, false)
	}

	pub fn drawstep(&mut self, id: i16) {
		self.drawcore(id, true)
	}

	fn drawcore(&mut self, id: i16, isstep: bool) {
		// 1.327 checks exhaustion before looking for an empty hand slot.
		if self.cardset() == CardSet::Original && self.get_player(id).deck.is_empty() {
			self.die(id);
			return;
		}
		if !self.get_player(id).hand_full() {
			let cardid = if self.get(id, Flag::drawlock) {
				self.new_thing(card::Singularity, id)
			} else {
				self.draw(id)
			};
			if cardid != 0 && self.addCard(id, cardid) != -1 {
				self.fx(cardid, Fx::StartPos(-id));
				self.proc_data(
					Event::Draw,
					cardid,
					&mut ProcData {
						flags: if isstep { ProcData::drawstep } else { 0 },
						..Default::default()
					},
				);
			}
		}
	}

	pub fn mill(&mut self, id: i16, amt: i16) {
		if !self.get(id, Flag::protectdeck) {
			for _ in 0..amt {
				self.draw(id);
			}
		}
	}

	pub fn drawhand(&mut self, id: i16, size: usize) {
		let pl = self.get_player_mut(id);
		let mut deck = (*pl.deck).clone();
		deck.extend(pl.hand_iter());
		pl.hand = [0; 8];
		self.rng.shuffle(&mut deck);
		for _ in 0..size {
			if let Some(cardid) = deck.pop() {
				self.fx(cardid, Fx::StartPos(-id));
				self.addCard(id, cardid);
			}
		}
		*self.get_player_mut(id).deck_mut() = deck;
	}

	pub fn sanctified(&self, id: i16) -> bool {
		self.turn != id && self.get(id, Flag::sanctuary)
	}

	pub fn incrStatus(&mut self, id: i16, k: Stat, amt: i16) {
		let stat = self.get_mut(id, k);
		*stat = stat.saturating_add(amt);
	}

	pub fn maybeDecrStatus(&mut self, id: i16, k: Stat) -> i16 {
		let valref = self.get_mut(id, k);
		let val = *valref;
		if val > 0 {
			*valref -= 1;
			if matches!(k, Stat::frozen | Stat::delayed) { self.observe(15, id, id, if k == Stat::frozen {1} else {2}, -1); }
		}
		val
	}

	pub fn clearStatus(&mut self, id: i16) {
		let thing = self.get_thing_mut(id);
		thing.flag.0 &= !(Flag::additive | Flag::cloak | Flag::stackable | Flag::tunnel);
		for (st, val) in thing.status.iter_mut() {
			if matches!(st, Stat::charges | Stat::flooding) {
				*val = 0;
			}
		}
	}

	fn next_foe(&self, id: i16) -> i16 {
		let plen = self.players_len();
		let leader = self.get_leader(id);
		for i in 1..plen {
			let pid = (id - 1 + i) % plen + 1;
			if leader != self.get_leader(pid) && !self.get(pid, Flag::out) {
				return pid;
			}
		}
		0
	}

	fn retarget_foes(&mut self) {
		for id in 1..=self.players_len() {
			if self.get(id, Flag::out) {
				continue;
			}
			let foe = self.get_foe(id);
			if foe == 0 || self.get(foe, Flag::out) {
				let newfoe = self.next_foe(id);
				if newfoe != 0 {
					self.get_player_mut(id).foe = newfoe;
				}
			}
		}
	}

	pub fn nextTurn(&mut self) -> i16 {
		loop {
			let turn = self.turn;
			if self.winner != 0 {
				return turn;
			}
			self.retarget_foes();
			let next = self.nextPlayer(turn);
			if next == turn {
				return next;
			}
			if self.cards.set != CardSet::Original {
				self.dmg(next, self.get(next, Stat::poison));
				if self.get(next, Flag::out) {
					continue;
				}
			}
			let pl = self.get_thing_mut(next);
			if let Some(sosa) = pl.status.get_mut(Stat::sosa) {
				if *sosa > 0 {
					*sosa -= 1;
				}
			}
			pl.flag.0 &= !(Flag::sanctuary | Flag::precognition | Flag::protectdeck);
			for status in [Stat::nova, Stat::nova2] {
				if let Some(val) = pl.status.get_mut(status) {
					*val = 0;
				}
			}
			let player = self.get_player(next);
			let draws = if player.low_hand_draw && player.hand_len() > 2 { 1 } else { player.drawpower };
			for _ in 0..draws {
				self.drawstep(next);
			}
			if self.get(next, Flag::out) {
				continue;
			}
			self.turn = next;
            if self.is_iconic_s25() {crate::iconic_s25::owner_start(self,next);}
			self.proc(Event::Turnstart, next);
			if self.get(next, Flag::resigned) {
				self.die(next);
			}
			if self.get(next, Flag::out) {
				continue;
			}
			return next;
		}
	}

	fn proc_mark(&mut self, id: i16) {
		let (mark, markpower) = {
			let pl = self.get_player(id);
			(pl.mark as i16, pl.markpower as i16)
		};
		let income=markpower * if mark>0{1}else{3};
 let income=if self.is_iconic_s25(){crate::iconic_s25::special_actions::fresh_income(self,id,income)}else{income};
 self.spend(id,mark,-income);
	}

	pub fn nextPlayer(&self, id: i16) -> i16 {
		let mut next = id;
		loop {
			next = next % self.players_len() + 1;
			if next == id || !self.get(next, Flag::out) {
				return next;
			}
		}
	}

	pub fn o_endturn(&mut self, id: i16) {
		self.proc_mark(id);
		let mut data =
			ProcData { tgt: self.get_foe(id), flags: ProcData::attackphase, ..Default::default() };
		self.proc_data(Event::Beginattack, id, &mut data);
		for pr in self.get_player(id).permanents {
			if pr != 0 {
				self.trigger_data(Event::OwnAttack, pr, 0, &mut data);
				self.set(pr, Stat::casts, 1);
				self.maybeDecrStatus(pr, Stat::frozen);
			}
		}
		for cr in self.get_player(id).creatures {
			if cr != 0 {
				self.attack(cr, &data);
			}
		}
		let shield = self.get_shield(id);
		if shield != 0 {
			self.attack(shield, &data);
		}
		let weapon = self.get_weapon(id);
		if weapon != 0 {
			self.attack(weapon, &data);
		}
		let thing = self.get_thing_mut(id);
		thing.status.insert(Stat::casts, 1);
		thing.flag.0 &= !(Flag::sabbath | Flag::drawlock);
	}

	pub fn v_endturn(&mut self, id: i16) {
		self.proc_mark(id);
		let foe = self.get_foe(id);
		let previous = self.presentation_context(0, 2);
		self.dmg(foe, self.get(foe, Stat::poison));
		self.presentation_context(previous.0, previous.1);
		let mut data = ProcData { flags: ProcData::attackphase, ..ProcData::default() };
		let mut patienceFlag = false;
		let mut patience_source = 0;
		let mut flooding_source = 0;
		let mut floodingIndex = 23;
		let mut flooding_upkeep = Vec::new();
		self.proc_data(Event::Beginattack, id, &mut data);
		for i in 0..16 {
			let pr = self.get_player(id).permanents[i];
			if pr != 0 {
				let flooding = self.get(pr, Stat::flooding) as usize;
				// Established 1.327 Flooding preserves five one-based positions.
				// Original catalogue starts at five after completed placement.
				let flooding = if flooding == 5 { 4 } else { flooding };
				if flooding != 0 {
					if flooding < floodingIndex {
						floodingIndex = flooding;
						flooding_source = pr;
					}
				} else if self.get(pr, Flag::patience) {
					patienceFlag = true;
					if patience_source == 0 { patience_source = pr; }
				}
				if flooding != 0 || self.hasskill(pr, Event::OwnAttack, Skill::empathy) {
					// Original creature traversal sees the source before failed upkeep.
					flooding_upkeep.push(pr);
				} else {
					self.trigger_data(Event::OwnAttack, pr, 0, &mut data);
				}
				self.set(pr, Stat::casts, 1);
			}
			let pr = self.get_player(foe).permanents[i];
			if pr != 0 {
				let flooding = self.get(pr, Stat::flooding) as usize;
				// Established 1.327 Flooding preserves five one-based positions.
				// Original catalogue starts at five after completed placement.
				let flooding = if flooding == 5 { 4 } else { flooding };
				if flooding != 0 {
					if flooding < floodingIndex {
						floodingIndex = flooding;
						flooding_source = pr;
					}
					self.set(pr, Stat::flooding, 5);
				}
			}
		}
		for (i, cr) in self.get_player(id).creatures.into_iter().enumerate() {
			if cr != 0 {
				let crcard = self.get_card(self.get(cr, Stat::card));
				if patienceFlag {
					self.observe_recipient(patience_source, cr);
					let water = crcard.element == etg::Water as i8;
					// 1.327 patience helpers: +2/+2 normally, +5/+5 for Water past slot five.
					let bonus = if water && i >= 5 && floodingIndex < 23 { 5 } else { 2 };
					self.incrAtk(cr, bonus);
					self.buffhp(cr, bonus);
					if self.get(cr, Stat::delayed) == 0 {
						self.delay(cr, 1)
					}
				}
                if self.is_iconic_s25() {
                    crate::iconic_s25::attack_unit(self,cr,&data);
                } else {self.v_attack(cr,&data);}
				if i > floodingIndex
					&& crcard.element != etg::Water as i8
					&& crcard.element != etg::Chroma as i8
					&& !self.get(cr, Flag::immaterial)
					&& !self.get(cr, Flag::burrowed)
					&& self.getIndex(cr) != -1
				{
					self.observe_recipient(flooding_source, cr);
					self.die(cr);
				}
			}
		}
		for pr in flooding_upkeep {
			if self.getIndex(pr) >= 0 {
				self.trigger_data(Event::OwnAttack, pr, 0, &mut data);
			}
		}
		let shield = self.get_shield(id);
		if shield != 0 {
			self.trigger_data(Event::OwnAttack, shield, 0, &mut data);
		}
		let weapon = self.get_weapon(id);
		if weapon != 0 {
			self.v_attack(weapon, &data);
		}
		self.set(id, Stat::casts, 1);
	}

	fn observe_quanta(&mut self, id: i16, element: i16, before: u8, after: u8) {
		let source = if self.presentation_context.0 != 0 { self.presentation_context.0 } else if self.quanta_source != 0 { self.quanta_source } else { id };
		self.observe(13, id, source, element, after as i16 - before as i16);
		if let Some(events) = self.observations.as_mut() {
			let n = events.len(); events[n - 6] = after as i16;
		}
	}

	pub fn spend(&mut self, id: i16, qtype: i16, amt: i16) -> bool {
		if amt < 0 && self.get(id, Flag::sabbath) {
			self.quanta_source = 0;
			return false;
		}
		self.spendscramble(id, qtype, amt)
	}

	pub fn spendscramble(&mut self, id: i16, qtype: i16, amt: i16) -> bool {
		if amt == 0 {
			self.quanta_source = 0;
			true
		} else if !self.canspend(id, qtype, amt) {
			self.quanta_source = 0;
			false
		} else {
			let before = self.get_player(id).quanta;
			let mut quanta = before;
			let cap = if self.cards.set == CardSet::Original { 75 } else { 99 };
			if qtype == 0 {
				if amt < 0 {
					for _ in 0..(-amt).min(1188) {
						let q = &mut quanta[self.rng.upto(12) as usize];
						*q += ((*q as i16) < cap) as u8;
					}
				} else if self.cardset() == CardSet::Original {
					// 1.327 samples elements, rejecting empty pools, rather than
					// weighting by individual quanta. Keep guaranteed full payment:
					// the historical 200-attempt underpayment bug is not reproduced.
					for _ in 0..amt {
						loop {
							let element = self.rng.upto(12) as usize;
							if quanta[element] > 0 {
								quanta[element] -= 1;
								break;
							}
						}
					}
				} else {
					let total: u32 = quanta.iter().map(|&q| q as u32).sum();
					for n in 0..(amt as u32).min(1188) {
						let mut pick = self.rng.upto(total - n);
						for q in quanta.iter_mut() {
							if pick < *q as u32 {
								*q -= 1;
								break;
							}
							pick -= *q as u32;
						}
					}
				}
			} else {
				let q = &mut quanta[(qtype - 1) as usize];
				if amt < 0 {
					*q = (*q as i16).saturating_sub(amt).min(cap) as u8;
				} else {
					*q -= amt as u8;
				}
			}
			self.get_player_mut(id).quanta = quanta;
			// Payment is presentation data only. Report the actual elemental pools
			// consumed, including Chroma's randomized distribution, without adding RNG.
			for element in 0..12 {
				let delta = quanta[element] as i16 - before[element] as i16;
				if delta != 0 || (amt < 0 && qtype == element as i16 + 1) {
					self.observe_quanta(id, element as i16 + 1, before[element], quanta[element]);
				}
				if delta < 0 {
                    if self.is_iconic_s25() {crate::iconic_s25::consume_temporary(self,id,element as i8+1,-delta);}
					self.fx(id, Fx::Quanta(delta, element as i8 + 1));
				}
			}
			self.quanta_source = 0;
			true
		}
	}

	pub fn set_quanta(&mut self, id: i16, qtype: i16, val: u8) {
		let before = self.get_player(id).quanta[(qtype - 1) as usize];
		self.get_player_mut(id).quanta[(qtype - 1) as usize] = val;
		if before != val { self.observe_quanta(id, qtype, before, val); }
	}

	pub fn castSpell(&mut self, c: i16, t: i16, skill: Skill) {
		self.castSpellCore(c, t, skill, true)
	}

	pub fn castSpellNoSpell(&mut self, c: i16, t: i16, skill: Skill) {
		self.castSpellCore(c, t, skill, false)
	}

	pub fn castSpellCore(&mut self, c: i16, t: i16, skill: Skill, procspell: bool) {
		let mut data = ProcData { tgt: t, active: Some(skill), ..Default::default() };
		self.proc_data(Event::Prespell, c, &mut data);
		let t = data.tgt;
		let evade = data.get(ProcData::evade);
		if evade {
			if t != 0 {
				self.fx(t, Fx::Evade);
			}
		} else {
			skill.proc(self, c, t, &mut data);
			if procspell {
				self.proc_data(Event::Spell, c, &mut data);
			}
		}
	}

	pub fn play(&mut self, c: i16, t: i16, fromhand: bool) {
		let kind = self.get_card(self.get(c, Stat::card)).kind;
		self.remove(c);
		if kind == Kind::Spell {
			if let Some(spell) = self.getSkill(c, Event::Cast).first().cloned() {
				self.castSpell(c, t, spell)
			}
            if self.is_iconic_s25() {crate::iconic_s25::grave::record(self,c);}
		} else {
			let owner = self.get_owner(c);
			self.set(c, Stat::casts, 0);
			if kind == Kind::Creature {
				self.fx(c, Fx::Sfx(Sfx::creaPlay));
			} else if kind <= Kind::Permanent {
				self.fx(c, Fx::Sfx(Sfx::permPlay));
			}
			match kind {
				Kind::Weapon => self.setWeaponCore(owner, c, fromhand),
				Kind::Shield => self.setShieldCore(owner, c, fromhand),
				Kind::Permanent => self.addPermCore(owner, c, fromhand),
				Kind::Creature => {if self.is_iconic_s25() && crate::iconic_s25::creatures::profile(self,c).is_some(){crate::iconic_s25::creatures::spawn(self,c,owner);}else{self.addCreaCore(owner,c,fromhand);}},
				_ => unsafe { core::hint::unreachable_unchecked() },
			}
			// Equipment is ready when equipped; only creatures have summoning sickness.
			if matches!(kind, Kind::Weapon | Kind::Shield) {
				self.set(c, Stat::casts, 1);
			}
		}
	}

	pub fn useactive(&mut self, c: i16, t: i16) {
		let cowner = self.get_owner(c);
		let kind = self.get_kind(c);
		if kind == Kind::Spell {
			if self.spend(cowner, self.get(c, Stat::costele), if self.is_iconic_s25(){crate::iconic_s25::creatures::cost(self,c)}else{self.get(c,Stat::cost)}) {
				// Human 1.327 targeted self-Purify pays its Neurotoxin consequence
				// before cure. Use that same completed-action rule for both seats.
				if self.cardset() == CardSet::Original && t == cowner
					&& self.getSkill(c, Event::Cast).iter().any(|s| matches!(s, Skill::purify(_))) {
					let neuro = self.neuro_stacks(cowner);
					if neuro > 0 { self.poison(cowner, neuro); }
				}
				self.play(c, t, true);
				self.proc(Event::Cardplay, c);
				let neuro = self.neuro_stacks(cowner);
				if neuro > 0 {
					self.poison(cowner, neuro);
				}
			}
		} else if self.spend(cowner, self.get(c, Stat::castele), self.get(c, Stat::cast)) {
			let casts = self.get(c, Stat::casts) - 1;
			self.set(c, Stat::casts, casts);
			let neuro = self.neuro_stacks(c);
			if neuro > 0 {
				self.poison(c, neuro);
			}
			if let Some(skill) = self.getSkill(c, Event::Cast).first().cloned() {
				self.castSpell(c, t, skill);
			}
		}
	}

	pub fn queue_attack(&mut self, c: i16, t: i16) {
		self.attacks.push((c, t));
	}

	pub fn flush_attacks(&mut self) {
		if !self.attacks.is_empty() {
			let mut n = 0;
			let mut data = ProcData::default();
			while n < self.attacks.len() {
				let (c, t) = self.attacks[n];
				data.tgt = if t == 0 { self.get_foe(self.get_owner(c)) } else { t };
				self.attack(c, &data);
				n += 1;
			}
			self.attacks.clear();
		}
	}

	pub fn r#move(&mut self, cmd: GameMove) {
		match cmd {
			GameMove::End(c) => {
				if c != 0 {
					self.die(c);
				}
				if self.cards.set == CardSet::Open {
					self.o_endturn(self.turn)
				} else {
					self.v_endturn(self.turn)
				}
				self.flush_attacks();
                if self.is_iconic_s25() {crate::iconic_s25::begin_handoff(self);}
				self.nextTurn();
			}
            GameMove::S25Restless(c)=>{crate::iconic_s25::grave_actions::restless(self,c);},
 GameMove::S25Recycle(c,t)=>{crate::iconic_s25::grave_actions::recycle(self,c,t);},
 GameMove::S25Raise(c,t)=>{crate::iconic_s25::special_actions::raise(self,c,t);},
 GameMove::S25ChooseLaunch(c,t)=>{crate::iconic_s25::special_actions::choose_launch(self,c,t);},
 GameMove::S25Launch(c,t)=>{crate::iconic_s25::special_actions::launch(self,c,t);},
 GameMove::S25ChooseDisable(c,t)=>{crate::iconic_s25::special_actions::choose_disable(self,c,t);},
 GameMove::S25Attack(c,t)=>{crate::iconic_s25::actions::attack(self,c,t);},
 GameMove::S25SweepLeft(c,t)=>{crate::iconic_s25::actions::attack_direction(self,c,t,-1);},
 GameMove::S25Stance(c,defense)=>{if self.is_iconic_s25() && crate::iconic_s25::actions::can_change(self,c,defense) {crate::iconic_s25::actions::set_stance(self,c,defense);}},
			GameMove::Cast(c, t) => {
				self.useactive(c, t);
				self.flush_attacks();
			}
			GameMove::Accept => {
				self.turn = self.nextPlayer(self.turn);
				if self.turn == 1 {
					self.phase = Phase::Play;
				}
			}
			GameMove::Mulligan => {
				let player = self.get_player(self.turn);
				for c in player.hand_iter() {
					self.trigger(Event::Mulligan, c, self.turn);
				}
				self.fx(self.turn, Fx::Sfx(Sfx::mulligan));
				self.drawhand(self.turn, 7);
				let player = self.get_player_mut(self.turn);
				if player.tax < 6 {
					player.tax += 1;
				} else {
					player.tax = 7;
					self.drawhand(self.turn, 0);
					self.r#move(GameMove::Accept);
				}
			}
			GameMove::Shuffle(t) => {
				self.remove(t);
				let decklen = self.get_player(self.turn).deck.len() as u32;
				let idx = self.upto(decklen + 1) as usize;
				let mut player = self.get_player_mut(self.turn);
				player.deck_mut().insert(idx, t);
				if player.hand_len() + player.tax as usize == 7 {
					self.r#move(GameMove::Accept);
				}
			}
			GameMove::Foe(t) => {
				self.get_player_mut(self.turn).foe = t;
			}
			GameMove::Resign(c) => {
				if self.turn == c {
					self.die(c);
				} else {
					self.set(c, Flag::resigned, true);
				}
			}
		}
		if self.phase == Phase::Play && self.winner == 0 && self.get(self.turn, Flag::out) {
			self.nextTurn();
		}
	}

	pub fn fx(&mut self, id: i16, fx: Fx) {
		if self.presentation_context.0 == 0 && matches!(fx, Fx::Quanta(n, _) if n > 0) { self.quanta_source = id; }
		// Keep visual-only skill triggers in the same causal stream. Mutations with
		// dedicated observations must not emit a second generic impact.
		if self.has_id(id) && !matches!(fx, Fx::Quanta(_, _) | Fx::Dmg(_) | Fx::Heal(_) | Fx::Death | Fx::Poison(_) | Fx::Freeze(_) | Fx::Delay(_) | Fx::Sfx(_) | Fx::StartPos(_) | Fx::EndPos(_)) {
			self.observe(16, id, self.presentation_context.0, generated::id_fx(fx), 0);
		}
		if let Some(ref mut fxs) = self.fx {
			fxs.push(id, fx);
		}
	}
}

impl Game {
    pub(crate) fn s25_slot_available(&self,owner:i16,slot:usize)->bool {slot<23 && self.get_player(owner).creatures[slot]==0 && !self.aura_pending_slots.contains(&(owner,slot))}
    pub(crate) fn s25_place_raised(&mut self,owner:i16,id:i16,slot:usize) {assert!(self.s25_slot_available(owner,slot));self.set_owner(id,owner);self.set_kind(id,Kind::Creature);self.set(id,Stat::casts,0);self.get_player_mut(owner).creatures[slot]=id;self.observe(8,id,0,3,0);}
}

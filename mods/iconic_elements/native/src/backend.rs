//! JSON and Godot-independent adapter. All simulation, skills, targeting, text and AI are upstream.
use etg::{
    card::{self, CardSet},
    game::{Flag, Game, GameMove, Kind, Phase, Stat},
    skill::Event,
};
use serde_json::{Map, Value, json};
include!(concat!(env!("OUT_DIR"), "/metadata.rs"));

#[derive(Clone)]
struct PlayerSetup {
    deck: Vec<i16>,
    mark: i8,
    hp: i16,
    draw: u8,
    power: u8,
    income: i8,
    low_hand_draw: bool,
}
#[derive(Clone)]
struct Setup {
    seed: u32,
    starting_side: Option<i16>,
    players: [PlayerSetup; 2],
    overrides: Vec<card::Card>,
}
#[derive(Default, Clone)]
pub struct NativeEngine {
    game: Option<Game>,
    setup: Option<Setup>,
    revision: u64,
    turn_number: u64,
    last_move: Value,
    fx: Vec<i16>,
    observations: Vec<Value>,
}
impl NativeEngine {
    pub fn request(&mut self, value: Value) -> Value {
        // Restore the last valid engine if an upstream assertion fails. Never substitute a skill.
        // These commands operate only on immutable state or independent local games.
        let read_only = matches!(value.get("cmd").or_else(|| value.get("op")).and_then(Value::as_str),
            Some("state" | "metadata" | "catalog" | "generate_deck"));
        let previous = if read_only { None } else { Some(self.clone()) };
        match std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| self.dispatch(&value))) {
            Ok(Ok(reply)) => reply,
            Ok(Err(message)) => {
                if let Some(previous) = previous { *self = previous; }
                json!({"ok":false,"error":message})
            }
            Err(_) => {
                if let Some(previous) = previous { *self = previous; }
                json!({"ok":false,"error":"The original engine rejected this operation; state was restored."})
            }
        }
    }
    fn dispatch(&mut self, v: &Value) -> Result<Value, String> {
        let cmd = v
            .get("cmd")
            .or_else(|| v.get("op"))
            .and_then(Value::as_str)
            .ok_or("Missing command")?;
        match cmd {
            "catalog" => Ok(catalog(&parse_overrides(v)?)),
            "metadata" => Ok(
                json!({"ok":true,"fx_names":FX_NAMES,"rules_revision":"0.6.1","upstream_revision":"1a86d6f81e020d781ad7c203cede320cced1ca64","set":"Original"}),
            ),
            "generate_deck" => {
                let e1 = integer(v, "e1", 0, 12, None)? as i8;
                let e2 = integer(v, "e2", 0, 12, None)? as i8;
                let seed = integer(v, "seed", 0, u32::MAX as i64, Some(2027))? as u32;
                let raw = etg::deckgen::deckgen_ai4(e1, e2, seed);
                let mut codes = raw.clone();
                let mark = codes.pop().ok_or("Upstream returned no mark")? - 9010;
                for &code in &codes {
                    original_card(code)?;
                }
                Ok(json!({"ok":true,"codes":codes,"deck":codes,"mark":mark,"raw_codes":raw}))
            }
            "start" => {
                self.start(v)?;
                self.reply(v)
            }
            "configure" => {
                self.configure(v)?;
                self.reply(v)
            }
            "state" => self.reply(v),
            "action" => {
                let action = v.get("action").unwrap_or(v);
                let game = self.game.as_ref().ok_or("Match has not started")?;
                let side = integer(action, "side", 0, 1, v.get("side").and_then(Value::as_i64))?
                    as i16
                    + 1;
                let kind = action
                    .get("type")
                    .and_then(Value::as_str)
                    .ok_or("Missing action type")?;
                let movement = match kind {
                    "cast" | "play" | "activate" => GameMove::Cast(
                        integer(action, "source_uid", 1, i16::MAX as i64, None)? as i16,
                        integer(action, "target_uid", 0, i16::MAX as i64, Some(0))? as i16,
                    ),
                    "end_turn" => {
                        GameMove::End(
                            integer(action, "discard_uid", 0, i16::MAX as i64, Some(0))? as i16
                        )
                    }
                    "concede" => GameMove::Resign(side),
                    _ => return Err("Unknown original-engine action".into()),
                };
                validate_move(game, side, movement)?;
                self.commit(movement);
                self.reply(v)
            }
            "ai" => {
                let game = self.game.as_ref().ok_or("Match has not started")?;
                if game.winner != 0 {
                    return Err("Match is finished".into());
                }
                let side = integer(v, "side", 0, 1, Some((game.turn - 1) as i64))? as i16 + 1;
                if game.turn != side {
                    return Err("AI seat is not active".into());
                }
                let action = game.aisearch();
                let movement: GameMove = [action[0], action[1], action[2]].into();
                validate_move(game, side, movement)?;
                self.commit(movement);
                self.reply(v)
            }
            // Administrative disconnect uses upstream death processing; normal concession retains
            // upstream's delayed resignation semantics for a player whose turn is not active.
            "disconnect" => {
                let side = integer(v, "side", 0, 1, None)? as i16 + 1;
                let game = self.game.as_mut().ok_or("Match has not started")?;
                if game.winner != 0 {
                    return Err("Match is finished".into());
                }
                game.die(side);
                self.revision += 1;
                self.fx.clear();
                self.observations.clear();
                self.last_move = json!({"type":"disconnect","side":side-1});
                self.reply(v)
            }
            _ => Err(format!("Unknown command: {cmd}")),
        }
    }
    fn start(&mut self, v: &Value) -> Result<(), String> {
        let decks = v
            .get("decks")
            .and_then(Value::as_array)
            .ok_or("Expected two decks")?;
        let marks = v
            .get("marks")
            .and_then(Value::as_array)
            .ok_or("Expected two marks")?;
        if decks.len() != 2 || marks.len() != 2 {
            return Err("Exactly two players are required".into());
        }
        let mut setups = Vec::new();
        for i in 0..2 {
            let cards = decks[i]
                .as_array()
                .ok_or("Deck must be an array of numeric original card codes")?;
            if !(7..=500).contains(&cards.len()) {
                return Err("Deck must contain 7–500 cards".into());
            }
            let mut deck = Vec::new();
            for code in cards {
                let code = code
                    .as_i64()
                    .filter(|n| (1..=i16::MAX as i64).contains(n))
                    .ok_or("Invalid numeric card code")? as i16;
                original_card(code)?;
                deck.push(code);
            }
            let mark = marks[i]
                .as_i64()
                .filter(|n| (0..=12).contains(n))
                .ok_or("Mark must be 0–12")? as i8;
            setups.push(PlayerSetup {
                deck,
                mark,
                hp: 100,
                draw: 1,
                power: 1,
                income: 1,
                low_hand_draw: false,
            });
        }
        let seed = integer(v, "seed", 0, u32::MAX as i64, Some(2027))? as u32;
        let starting_side = if v.get("starting_side").is_some() { Some(integer(v, "starting_side", 0, 1, None)? as i16) } else { None };
        self.setup = Some(Setup {
            seed,
            starting_side,
            players: [setups.remove(0), setups.remove(0)],
            overrides: parse_overrides(v)?,
        });
        self.rebuild();
        Ok(())
    }
    fn configure(&mut self, v: &Value) -> Result<(), String> {
        if self.revision != 0 {
            return Err("Difficulty can only be configured before any move".into());
        }
        let setup = self.setup.as_mut().ok_or("Match has not started")?;
        let side = integer(v, "side", 0, 1, Some(1))? as usize;
        let p = &mut setup.players[side];
        p.hp = integer(v, "hp", 1, 2000, Some(p.hp as i64))? as i16;
        p.draw = integer(v, "draw_power", 1, 8, Some(p.draw as i64))? as u8;
        p.power = integer(v, "deck_power", 1, 10, Some(p.power as i64))? as u8;
        p.income = integer(v, "mark_power", 1, 99, Some(p.income as i64))? as i8;
        if let Some(value) = v.get("low_hand_draw") {
            p.low_hand_draw = value.as_bool().ok_or("low_hand_draw must be boolean")?;
        }
        self.rebuild();
        Ok(())
    }
    fn rebuild(&mut self) {
        let setup = self.setup.as_ref().unwrap();
        let mut g = Game::new(setup.seed, CardSet::Original, 2, 0);
        g.set_card_overrides(setup.overrides.clone());
        // Draw once from the match RNG before shuffling; rebuilding difficulty preserves the toss.
        let opening = g.upto(2) as i16;
        g.turn = setup.starting_side.unwrap_or(opening) + 1;
        g.set_leader(1, 1);
        g.set_leader(2, 2);
        for (index, p) in setup.players.iter().enumerate() {
            g.init_player(
                index as i16 + 1,
                p.hp,
                p.hp,
                p.mark,
                p.draw,
                p.power,
                p.income,
                p.deck.clone(),
            );
            g.get_player_mut(index as i16 + 1).low_hand_draw = p.low_hand_draw;
        }
        self.game = Some(g);
        self.revision = 0;
        self.turn_number = 1;
        self.fx.clear();
        self.observations.clear();
        self.last_move = Value::Null;
    }
    fn commit(&mut self, movement: GameMove) {
        let g = self.game.as_mut().unwrap();
        let side = g.turn - 1;
        let raw: [i16; 3] = movement.into();
        self.last_move = match movement {
            GameMove::Cast(c, t) => {
                json!({"type":"cast","side":side,"source_uid":c,"target_uid":t,"code":g.get(c,Stat::card),"from_hand":g.get_player(side+1).hand_iter().any(|id|id==c)})
            }
            GameMove::End(c) => json!({"type":"end_turn","side":side,"discard_uid":c}),
            GameMove::Resign(c) => json!({"type":"concede","side":c-1}),
            _ => json!({"type":"upstream","raw":raw}),
        };
        let targeted_ability = if let GameMove::Cast(c, t) = movement {
            if g.has_id(t) && requires_target(g, c) {
                Some(json!({"type":"ability_target","source_uid":c,"target_uid":t,
                    "source_side":g.get_owner(c)-1,"target_side":g.get_owner(t)-1,
                    "source_kind":kind(g.get_kind(c),g.get(c,Flag::pillar)),
                    "target_kind":kind(g.get_kind(t),g.get(t,Flag::pillar)),
                    "source_element":g.get_card(g.get(c,Stat::card)).element,
                    "cast_cost":g.get(c,Stat::cast),"cast_element":g.get(c,Stat::castele)}))
            } else { None }
        } else { None };
        self.fx = g.next(raw[0], raw[1], raw[2], true).unwrap_or_default();
        self.observations = g.take_observations().chunks_exact(9).map(|event| {
            json!({"type":match event[0]{2=>"death",3=>"heal",_=>"damage"},"uid":event[1],"source_uid":event[2],
                "cause":match event[3]{1=>"attack",2=>"poison",3=>"ability",_=>"effect"},
                "amount":event[4],"side":event[5]-1,"code":event[6],"source_side":event[7]-1,"source_code":event[8]})
        }).collect();
        if let Some(mut ability) = targeted_ability {
            let damage: i64 = self.observations.iter().filter(|event| event["type"]=="damage"
                && event["source_uid"]==ability["source_uid"] && event["uid"]==ability["target_uid"])
                .map(|event|event["amount"].as_i64().unwrap_or(0)).sum();
            ability["damage"] = json!(damage);
            ability["element"] = if ability["cast_cost"].as_i64().unwrap_or(0)>0 { ability["cast_element"].clone() } else { ability["source_element"].clone() };
            self.observations.push(ability);
        }
        self.revision += 1;
        if g.turn - 1 != side {
            self.turn_number += 1;
        }
    }
    fn reply(&self, request: &Value) -> Result<Value, String> {
        let g = self.game.as_ref().ok_or("Match has not started")?;
        let compact = request.get("compact").and_then(Value::as_bool).unwrap_or(false);
        // Preserve historical UID order while checking live zones only once per snapshot.
        let mut live_targets = vec![1, 2];
        for side in 1..=2 {
            let player = g.get_player(side);
            live_targets.extend(player.hand_iter());
            live_targets.extend(player.creatures.iter().copied().filter(|&id| id != 0));
            live_targets.extend(player.permanents.iter().copied().filter(|&id| id != 0));
            live_targets.extend([player.weapon, player.shield].into_iter().filter(|&id| id != 0));
        }
        live_targets.sort_unstable();
        live_targets.dedup();
        let mut players = Vec::new();
        for id in 1..=2 {
            let p = g.get_player(id);
            let hand: Vec<_> = p
                .hand_iter()
                .enumerate()
                .map(|(i, c)| unit(g, c, i as i32, &live_targets))
                .collect();
            let deck: Vec<_> = p
                .deck
                .iter()
                .enumerate()
                .map(|(i, &c)| if compact { json!({"uid":c,"code":g.get(c,Stat::card)}) } else { unit(g, c, i as i32, &live_targets) })
                .collect();
            let creatures: Vec<_> = p
                .creatures
                .iter()
                .enumerate()
                .filter(|(_, c)| **c != 0)
                .map(|(i, &c)| unit(g, c, i as i32, &live_targets))
                .collect();
            let permanents: Vec<_> = p
                .permanents
                .iter()
                .enumerate()
                .filter(|(_, c)| **c != 0)
                .map(|(i, &c)| unit(g, c, i as i32, &live_targets))
                .collect();
            let q: Map<String, Value> = p
                .quanta
                .iter()
                .enumerate()
                .map(|(i, &n)| ((i + 1).to_string(), json!(n)))
                .collect();
            players.push(json!({"uid":id,"hp":g.get(id,Stat::hp),"max_hp":g.get(id,Stat::maxhp),"mark":p.mark,"mark_power":p.markpower,"draw_power":p.drawpower,"low_hand_draw":p.low_hand_draw,"flooding_safe_slots":flooding_safe_slots(g),"deck_power":p.deckpower,"poison":g.get(id,Stat::poison),"quanta":q,"hand":hand,"hand_uids":p.hand_iter().collect::<Vec<_>>(),"hand_codes":p.hand_iter().map(|c|g.get(c,Stat::card)).collect::<Vec<_>>(),"deck":deck,"deck_codes":p.deck.iter().map(|&c|g.get(c,Stat::card)).collect::<Vec<_>>(),"creatures":creatures,"permanents":permanents,"weapon":if p.weapon==0{json!({})}else{unit(g,p.weapon,0,&live_targets)},"shield":if p.shield==0{json!({})}else{unit(g,p.shield,0,&live_targets)},"flags":flags(g.get_thing(id).flag.0),"status":status(g,id),"cloaked":g.is_cloaked(id),"precognition":g.get(id,Flag::precognition),"resigned":g.get(id,Flag::resigned)}));
        }
        let fx:Vec<_>=self.fx.chunks_exact(4).map(|q|json!({"type":FX_NAMES.get(q[0] as usize).unwrap_or(&"Unknown").to_ascii_lowercase(),"uid":q[1],"amount":q[2],"element":q[3],"raw":q})).collect();
        Ok(
            json!({"ok":true,"state":{"turn":g.turn-1,"winner":if g.winner==0{-1}else{g.winner-1},"phase":phase(g.phase),"players":players,"revision":self.revision,"turn_number":self.turn_number,"last_move":self.last_move,"observations":self.observations,"fx":fx,"fx_raw":self.fx,"raw_fx":self.fx,"hash":g.hash()},"action":self.last_move}),
        )
    }
}
fn integer(v: &Value, key: &str, min: i64, max: i64, default: Option<i64>) -> Result<i64, String> {
    let n = match v.get(key) {
        Some(value) => value
            .as_i64()
            .ok_or_else(|| format!("{key} must be an integer"))?,
        None => default.ok_or_else(|| format!("Missing {key}"))?,
    };
    if !(min..=max).contains(&n) {
        Err(format!("{key} must be between {min} and {max}"))
    } else {
        Ok(n)
    }
}
fn original_card(code: i16) -> Result<&'static card::Card, String> {
    // Accept exactly the authored Original rows; shiny bit variants are not another card set.
    card::OrigSet
        .data
        .iter()
        .find(|c| c.code == code)
        .ok_or_else(|| format!("Unknown Original card code {code}; no substitute is available"))
}
fn validate_move(g: &Game, side: i16, m: GameMove) -> Result<(), String> {
    if g.winner != 0 || g.phase != Phase::Play {
        return Err("Match is not in active play".into());
    }
    if let GameMove::Resign(id) = m {
        return if id == side && !g.get(side, Flag::resigned) {
            Ok(())
        } else {
            Err("Invalid resignation".into())
        };
    }
    if g.turn != side {
        return Err("This player is not active".into());
    }
    match m {
        GameMove::End(c) => {
            let full = g.full_hand(side);
            if (full && (c == 0 || !g.get_player(side).hand_iter().any(|id| id == c)))
                || (!full && c != 0)
            {
                return Err("A full hand requires exactly one owned hand card to discard".into());
            }
        }
        GameMove::Cast(c, t) => {
            if !g.has_id(c) || g.get_owner(c) != side || g.getIndex(c) < 0 || !g.canactive(c) {
                return Err("Source is not an available owned card or ability".into());
            }
            if requires_target(g, c) {
                if !g.has_id(t) || g.getIndex(t) < 0 || !g.can_target(c, t) {
                    return Err("Target is not legal for this original ability".into());
                }
            } else if t != 0 {
                return Err("This ability does not take a target".into());
            }
        }
        _ => return Err("Unsupported player move".into()),
    }
    Ok(())
}
fn kind(k: Kind, pillar: bool) -> &'static str {
    match k {
        Kind::Weapon => "weapon",
        Kind::Shield => "shield",
        Kind::Permanent => {
            if pillar {
                "pillar"
            } else {
                "permanent"
            }
        }
        Kind::Spell => "spell",
        Kind::Creature => "creature",
        Kind::Player => "player",
    }
}
fn phase(p: Phase) -> &'static str {
    match p {
        Phase::Mulligan => "mulligan",
        Phase::Play => "play",
        Phase::End => "end",
    }
}
fn flags(bits: u64) -> Vec<&'static str> {
    FLAG_NAMES
        .iter()
        .filter(|(f, _)| bits & f != 0)
        .map(|(_, s)| *s)
        .collect()
}
fn status(g: &Game, id: i16) -> Map<String, Value> {
    STAT_NAMES
        .iter()
        .filter_map(|&(s, name)| {
            let n = g.get(id, s);
            if n != 0 {
                Some((name.to_string(), json!(n)))
            } else {
                None
            }
        })
        .collect()
}
fn event_name(e: Event) -> &'static str {
    EVENT_NAMES
        .iter()
        .find(|(ev, _)| *ev == e)
        .map(|(_, s)| *s)
        .unwrap_or("Unknown")
}
fn requires_target(g: &Game, id: i16) -> bool {
    // Match the upstream client: playing a field card never targets its future Cast ability.
    !(g.get_kind(id) == Kind::Spell && g.get_card(g.get(id, Stat::card)).kind != Kind::Spell)
        && g.requires_target(id)
}

#[cfg(test)]
mod observation_tests {
    use super::*;
    use etg::skill::Skill;

    #[test]
    fn flooding_snapshot_marks_boundary_and_actual_vulnerability() {
        let mut game = Game::new(1,CardSet::Original,2,0);
        for side in 1..=2 { game.set_leader(side,side); }
        for side in 1..=2 { game.init_player(side,100,100,1,1,1,1,vec![1100;30]); }
        assert_eq!(flooding_safe_slots(&game),23);
        let flood=game.new_thing(1713,1);
        game.addPerm(1,flood);
        assert_eq!(flooding_safe_slots(&game),8);
        game.set(flood,Stat::flooding,5);
        assert_eq!(flooding_safe_slots(&game),6);
        let mut creatures=Vec::new();
        for _ in 0..9 { let uid=game.new_thing(1502,1); game.addCrea(1,uid); creatures.push(uid); }
        assert_eq!(unit(&game,creatures[5],5,&[])["flooded"],false);
        assert_eq!(unit(&game,creatures[6],6,&[])["flooding_danger"],true);
        game.set(creatures[7],Flag::immaterial,true);
        assert_eq!(unit(&game,creatures[7],7,&[])["flooded"],true);
        assert_eq!(unit(&game,creatures[7],7,&[])["flooding_danger"],false);
        game.transform(creatures[8],1701);
        assert_eq!(unit(&game,creatures[8],8,&[])["flooding_danger"],false);
    }

    #[test]
    fn native_targeted_damage_and_cached_targets_match_rules() {
        let mut engine = NativeEngine::default();
        assert_eq!(engine.request(json!({"cmd":"start","starting_side":0,"seed":5,"decks":[vec![1100;30],vec![1600;30]],"marks":[1,6]}))["ok"],true);
        let g = engine.game.as_mut().unwrap();
        let source = g.new_thing(1101,1);
        g.addCrea(1,source);
        g.setSkill(source,Event::Cast,&[Skill::lightning]);
        g.set(source,Stat::cast,0);
        g.set(source,Stat::casts,1);
        let target = g.new_thing(1603,2);
        g.addCrea(2,target);
        g.set(target,Stat::hp,1);
        // Historical detached objects must not appear in the candidate cache.
        for _ in 0..50 { g.new_thing(1603,2); }
        let expected: Vec<i16> = (1..=g.props_len() as i16).filter(|&uid|g.getIndex(uid)>=0 && g.can_target(source,uid)).collect();
        let before = engine.request(json!({"cmd":"state"}));
        assert_eq!(before["state"]["players"][0]["creatures"][0]["targets"],json!(expected));
        let result = engine.request(json!({"cmd":"action","type":"cast","side":0,"source_uid":source,"target_uid":target}));
        assert_eq!(result["ok"],true);
        let events=result["state"]["observations"].as_array().unwrap();
        assert!(events.iter().any(|event|event["type"]=="death" && event["uid"]==target && event["source_uid"]==source));
        assert!(events.iter().any(|event|event["type"]=="ability_target" && event["source_uid"]==source && event["target_uid"]==target && event["damage"].as_i64().unwrap()>0 && event["element"]==1));
    }

    #[test]
    fn original_negative_poison_heals_and_is_observed() {
        let mut engine = NativeEngine::default();
        assert_eq!(engine.request(json!({"cmd":"start","starting_side":0,"seed":7,"decks":[vec![1600;30],vec![1700;30]],"marks":[6,7]}))["ok"],true);
        let game = engine.game.as_mut().unwrap();
        game.set(2,Stat::hp,90);
        game.set(2,Stat::poison,-2);
        let result = engine.request(json!({"cmd":"action","type":"end_turn","side":0}));
        assert_eq!(result["ok"],true);
        assert_eq!(result["state"]["players"][1]["hp"],92);
        let events=result["state"]["observations"].as_array().unwrap();
        assert!(events.iter().any(|event|event["type"]=="heal" && event["uid"]==2 && event["amount"]==2 && event["cause"]=="poison"));
    }
}

// Expose the existing strict zero-based boundary, without resolving its historical off-by-one.
fn flooding_safe_slots(g: &Game) -> i32 {
    (1..=2).flat_map(|side|g.get_player(side).permanents)
        .filter(|&uid|uid != 0).map(|uid|g.get(uid,Stat::flooding))
        .filter(|&value|value > 0).min().map(|value|value as i32 + 1).unwrap_or(23)
}

fn unit(g: &Game, id: i16, slot: i32, live_targets: &[i16]) -> Value {
    let thing = g.get_thing(id);
    let code = g.get(id, Stat::card);
    let card = g.get_card(code);
    let available = g.getIndex(id) >= 0 && g.canactive(id);
    let requires = requires_target(g, id);
    let targets: Vec<i16> = if available && requires {
        live_targets.iter().copied()
            .filter(|&t| g.can_target(id, t))
            .collect()
    } else {
        Vec::new()
    };
    let skills: Map<String, Value> = g
        .iter_skills(id)
        .map(|(ev, _)| {
            (
                event_name(ev).to_string(),
                json!(
                    g.skill_text(id, ev)
                        .map(|s| s.to_string())
                        .unwrap_or_default()
                ),
            )
        })
        .collect();
    let flooded = thing.kind == Kind::Creature && slot >= flooding_safe_slots(g);
    let flooding_danger = flooded && card.element != 7 && card.element != 0
        && !g.get(id, Flag::immaterial) && !g.get(id, Flag::burrowed);
    let text = g.thingText(id);
    json!({"uid":id,"code":code,"owner":thing.owner-1,"slot":slot,"flooded":flooded,"flooding_danger":flooding_danger,"kind":kind(card.kind,card.flag()&Flag::pillar!=0),"runtime_kind":kind(thing.kind,thing.flag.get(Flag::pillar)),"name":card.name(),"element":card.element,"cost":g.get(id,Stat::cost),"cost_element":g.get(id,Stat::costele),"attack":g.trueatk(id),"hp":g.truehp(id),"max_hp":g.get(id,Stat::maxhp),"block":if card.kind==Kind::Shield{g.truedr(id,0)}else{0},"charges":g.get(id,Stat::charges),"poison":g.get(id,Stat::poison),"frozen":g.get(id,Stat::frozen),"delayed":g.get(id,Stat::delayed),"cast_cost":g.get(id,Stat::cast),"cast_element":g.get(id,Stat::castele),"can_activate":available,"used":!available,"requires_target":requires,"targets":targets,"legal_targets":targets,"flags":flags(thing.flag.0),"status":status(g,id),"skills":skills,"text":text,"description":text,"instance_text":g.instance_text(id)})
}
fn parse_overrides(v: &Value) -> Result<Vec<card::Card>, String> {
    let Some(value) = v.get("overrides") else { return Ok(Vec::new()); };
    let entries = value.as_array().ok_or("Card overrides must be an array")?;
    if entries.len() > card::OrigSet.data.len() { return Err("Too many card overrides".into()); }
    let mut cards = Vec::new();
    for entry in entries {
        let object = entry.as_object().ok_or("Invalid card override")?;
        for key in object.keys() {
            if !["code", "element", "attack", "hp", "cost", "cost_element", "cast_cost", "cast_element"].contains(&key.as_str()) {
                return Err(format!("Unsupported card field: {key}"));
            }
        }
        let code = integer(entry, "code", 1, 4999, None)? as i16;
        let mut c = *original_card(code)?;
        if cards.iter().any(|other: &card::Card| other.code == code) { return Err("Duplicate card override".into()); }
        c.element = integer(entry, "element", 0, 12, Some(c.element as i64))? as i8;
        c.attack = integer(entry, "attack", -99, 99, Some(c.attack as i64))? as i8;
        c.health = integer(entry, "hp", -99, 99, Some(c.health as i64))? as i8;
        c.cost = integer(entry, "cost", 0, 75, Some(c.cost as i64))? as i8;
        c.costele = integer(entry, "cost_element", 0, 12, Some(c.costele as i64))? as i8;
        c.cast = integer(entry, "cast_cost", 0, 75, Some(c.cast as i64))? as i8;
        c.castele = integer(entry, "cast_element", 0, 12, Some(c.castele as i64))? as i8;
        cards.push(c);
    }
    cards.sort_by_key(|c| c.code);
    Ok(cards)
}

fn catalog(overrides: &[card::Card]) -> Value {
    let mut g = Game::new(0, CardSet::Original, 2, 0);
    g.set_card_overrides(overrides.to_vec());
    let cards:Vec<_>=card::OrigSet.data.iter().map(|c|{
        let c = g.get_card(c.code);
        let id=g.new_thing(c.code,1);
        let skills:Map<String,Value>=g.iter_skills(id).map(|(e,_)|(event_name(e).to_string(),json!(g.skill_text(id,e).map(|x|x.to_string()).unwrap_or_default()))).collect();
        let text=etg::text::rawCardText(card::OrigSet,&c);
        json!({"code":c.code,"name":c.name(),"kind":kind(c.kind,c.flag()&Flag::pillar!=0),"element":c.element,"rarity":c.rarity,"attack":c.attack,"hp":c.health,"cost":c.cost,"cost_element":c.costele,"cast_cost":c.cast,"cast_element":c.castele,"upgraded":c.upped(),"token":c.flag()&Flag::token!=0,"flags":flags(c.flag()),"status":status(&g,id),"skills":skills,"description":text,"text":text})
    }).collect();
    json!({"ok":true,"count":cards.len(),"set":"Original","cards":cards})
}

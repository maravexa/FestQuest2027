//! JSON and Godot-independent adapter. Original uses the pinned upstream engine.
//! Explicit development catalogues add source-owned native programs without changing the default.
use etg::{
    card::{self, CardSet},
    game::{Flag, Game, GameMove, Kind, Phase, Stat},
    skill::{Event, Skill},
};
use serde_json::{Map, Value, json};
include!(concat!(env!("OUT_DIR"), "/metadata.rs"));

#[derive(Clone, Copy, PartialEq, Eq)]
enum DeckCatalog { Original, S25Development, S25Runtime }
impl DeckCatalog {
    fn request(value:&Value)->Result<Self,String> {
        if cfg!(feature="iconic-s25-runtime") {
            return match value.get("catalog_id") {None=>Ok(Self::S25Runtime),Some(Value::String(id)) if id=="iconic_s25_v1"=>Ok(Self::S25Runtime),_=>Err("This runtime admits only iconic_s25_v1; no cross-season fallback".into())};
        }
        match value.get("catalog_id") {
            None=>Ok(Self::Original),
            Some(Value::String(id)) if id=="original"=>Ok(Self::Original),
            Some(Value::String(id)) if cfg!(feature="iconic-s25-development") && id==etg::iconic_s25::CATALOG_ID=>Ok(Self::S25Development),
            _=>Err("Unsupported catalogue identity; no fallback is available".into()),
        }
    }
    fn cards(self)->&'static card::Cards { match self {Self::Original=>&card::OrigSet,Self::S25Development=>&etg::iconic_s25::DEVELOPMENT_SET,Self::S25Runtime=>&etg::iconic_s25::SEALED_SET} }
    fn card(self,code:i16)->Result<&'static card::Card,String> {
        if self==Self::Original {return original_card(code);}
        self.cards().data.iter().find(|card|card.code==code).ok_or_else(||format!("Unknown card code {code} in the selected catalogue; no substitute is available"))
    }
    fn install(self,game:&mut Game) { match self{Self::Original=>{},Self::S25Development=>game.use_iconic_s25_development(),Self::S25Runtime=>game.use_iconic_s25_runtime()} }
}

#[derive(Clone)]
struct PlayerSetup {
    deck: Vec<i16>,
    mark: i8,
    pet: Option<i16>,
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
    catalog: DeckCatalog,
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
            Some("state" | "forecast" | "metadata" | "catalog" | "generate_deck" | "s25_status" | "s25_preview_damage" | "s25_grave_actions" | "s25_choices"));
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
        if cfg!(feature="iconic-s25-runtime") && v.get("catalog_id").is_some_and(|value|value.as_str()!=Some("iconic_s25_v1")){return Err("Cross-season command identity is not admitted by this runtime".into());}

        let cmd = v
            .get("cmd")
            .or_else(|| v.get("op"))
            .and_then(Value::as_str)
            .ok_or("Missing command")?;
        match cmd {
            "catalog" => { let selected=DeckCatalog::request(v)?; Ok(catalog_for(selected,&parse_overrides(v)?)) },
            "s25_status" => {
                if !cfg!(feature="iconic-s25-development") {return Err("S25 development support is not compiled; rebuild with --s25-development".into());}
                Ok(json!({"ok":true,"catalog_id":if cfg!(feature="iconic-s25-runtime"){"iconic_s25_v1"}else{etg::iconic_s25::CATALOG_ID},"source_count":etg::iconic_s25::SOURCE_COUNT,"mapped_count":etg::iconic_s25::DEFINITIONS.len(),"source_digest":etg::iconic_s25::SOURCE_DIGEST,"content_digest":etg::iconic_s25::CONTENT_DIGEST,"ready_for_play":cfg!(feature="iconic-s25-runtime") && etg::iconic_s25::DEFINITIONS.len()==197})) },
            "metadata" => {
                let mut meta=json!({"ok":true,"fx_names":FX_NAMES,"presentation_version":12,"rules_revision":env!("ICONIC_ELEMENTS_RULES_REVISION"),"upstream_revision":"1a86d6f81e020d781ad7c203cede320cced1ca64","set":"Original"});
                if cfg!(feature="iconic-s25-runtime"){meta["runtime_class"]=json!("IconicElementsS25Native");meta["native_catalogs"]=json!({"iconic_s25_v1":{"version":1,"family":"original","source_count":197,"source_digest":etg::iconic_s25::SOURCE_DIGEST,"content_digest":etg::iconic_s25::CONTENT_DIGEST,"ready_for_play":etg::iconic_s25::DEFINITIONS.len()==197,"base_only":true,"protocol_version":1,"card_count":etg::iconic_s25::SEALED_SET.data.len()}});}
                Ok(meta)
            },
            "generate_deck" => {
                if DeckCatalog::request(v)?!=DeckCatalog::Original { return Err("Development S25 has no production deck generator".into()); }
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
            "s25_grave_actions"=>{
                use etg::iconic_s25::grave_actions as ga;
                let g=self.game.as_ref().ok_or("No game")?;
                if !g.is_iconic_s25(){return Err("Grave actions require S25 content".into());}
                let restless:Vec<Value>=g.s25.graves.iter().copied().filter(|id|ga::can_restless(g,*id)).map(|id|json!({"source_uid":id,"cost":ga::restless_cost(g,id),"cost_element":g.get(id,Stat::costele)})).collect();
                let mut recycle=Vec::new();
                for actor in g.get_player(g.turn).creatures.into_iter().filter(|id|*id!=0){for target in g.s25.graves.iter().copied(){if ga::can_recycle(g,actor,target){recycle.push(json!({"source_uid":actor,"target_uid":target}));}}}
                let mut raise=Vec::new();for actor in g.get_player(g.turn).creatures.into_iter().filter(|id|*id!=0){for target in g.s25.graves.iter().copied(){if etg::iconic_s25::special_actions::can_raise(g,actor,target){raise.push(json!({"source_uid":actor,"target_uid":target,"cost":etg::iconic_s25::special_actions::raise_cost(g,target),"cost_element":g.get(actor,Stat::costele)}));}}}
                Ok(json!({"ok":true,"version":1,"side":g.turn-1,"hash":g.hash(),"revision":self.revision,"restless":restless,"recycle":recycle,"raise":raise}))
            }
            "s25_choices"=>{
                use etg::iconic_s25::special_actions as sa;
                let g=self.game.as_ref().ok_or("No game")?;if !g.is_iconic_s25(){return Err("Choices require S25 content".into());}
                let mut launch=Vec::new();let mut disable=Vec::new();let mut pickpocket=Vec::new();
                for actor in g.get_player(g.turn).creatures.into_iter().filter(|id|*id!=0){
                    if etg::iconic_s25::refinement::can_choose_pickpocket(g,actor,0){pickpocket.push(json!({"source_uid":actor}));}
                    for payload in g.get_player(g.turn).creatures.into_iter().filter(|id|*id!=0){if sa::can_choose_launch(g,actor,payload){launch.push(json!({"source_uid":actor,"payload_uid":payload}));}}
                    for item in g.s25.attachments.iter().map(|a|a.uid){if sa::can_choose_disable(g,actor,item){disable.push(json!({"source_uid":actor,"gear_uid":item}));}}
                }
                let mut result=json!({"ok":true,"version":1,"side":g.turn-1,"hash":g.hash(),"revision":self.revision,"launch":launch,"disable":disable,"selected_launch":g.s25.launch_choices.iter().map(|r|json!({"source_uid":r.0,"payload_uid":r.1})).collect::<Vec<_>>(),"selected_disable":g.s25.disable_choices.iter().map(|r|json!({"source_uid":r.0,"gear_uid":r.1})).collect::<Vec<_>>() });
                if etg::iconic_s25::refinement::enabled(g){result["pickpocket"]=json!(pickpocket);result["selected_pickpocket"]=json!(g.s25.pickpocket_choices.iter().filter(|r|g.get_owner(r.0)==g.turn).map(|r|json!({"source_uid":r.0,"target_uid":r.1})).collect::<Vec<_>>());}
                Ok(result)
            }
            "s25_preview_damage"=>{
                use etg::iconic_s25::{self,equipment::{DamageElement as E,AttackType as A}};
                let g=self.game.as_ref().ok_or("No game")?;
                if !g.is_iconic_s25(){return Err("Typed preview requires S25 development".into());}
                let id=integer(v,"target_uid",3,i16::MAX as i64,None)? as i16;
                if !g.has_id(id) || g.get_kind(id)!=Kind::Creature || g.getIndex(id)<0{return Err("Preview needs a live creature".into());}
                let amount=integer(v,"amount",0,999,None)? as i16;
                let element=match v.get("element").and_then(Value::as_str){Some("PHYSICAL")=>E::Physical,Some("MAGIC")=>E::Magic,Some("FIRE")=>E::Fire,Some("FROST")=>E::Frost,Some("STORM")=>E::Storm,Some("POISON")=>E::Poison,Some("SHRED")=>E::Shred,Some("HEX")=>E::Hex,Some("SANGUINE")=>E::Sanguine,Some("HEAL")=>E::Heal,_=>return Err("Unsupported preview element".into())};
                let attack=match v.get("attack_type").and_then(Value::as_str){Some("MELEE")=>A::Melee,Some("RANGED")=>A::Ranged,Some("SPELL")=>A::Spell,_=>return Err("Unsupported preview attack type".into())};
                let effective=iconic_s25::equipment::pre_armor_damage(g,id,amount,element,attack);
                let mut preview=g.clonegame();iconic_s25::equipment::attack_damage(&mut preview,id,amount,element,attack);
                Ok(json!({"ok":true,"effective_damage":effective,"hp_damage":(g.truehp(id)-preview.truehp(id)).max(0),"hp_after":preview.truehp(id),"overheal_after":iconic_s25::overheal_value(&preview,id),"overshield_after":iconic_s25::lifecycle::overshield(&preview,id),"armor":iconic_s25::armor_value(g,id)}))
            },
            "state" => self.reply(v),
            "forecast" => self.damage_forecast(v),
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
                if kind=="choose_pickpocket" {
                    for key in action.as_object().ok_or("Expected action object")?.keys(){if !["cmd","catalog_id","compact","type","side","source_uid","target_uid"].contains(&key.as_str()){return Err("Unsupported Pickpocket choice field".into());}}
                    let actor=integer(action,"source_uid",3,i16::MAX as i64,None)? as i16;
                    let target=integer(action,"target_uid",0,i16::MAX as i64,None)? as i16;
                    if action.get("compact").is_some_and(|value|!value.is_boolean()){return Err("Invalid compact snapshot flag".into());}
                    if side!=game.turn || !etg::iconic_s25::refinement::can_choose_pickpocket(game,actor,target){return Err("Stale or unavailable Pickpocket choice".into());}
                    etg::iconic_s25::refinement::choose_pickpocket(self.game.as_mut().unwrap(),actor,target);
                    self.revision+=1;self.fx.clear();self.observations.clear();
                    self.last_move=json!({"type":"choose_pickpocket","side":side-1,"source_uid":actor,"target_uid":target});
                    return self.reply(v);
                }
                let movement = match kind {
                    "cast" | "play" | "activate" => GameMove::Cast(
                        integer(action, "source_uid", 1, i16::MAX as i64, None)? as i16,
                        integer(action, "target_uid", 0, i16::MAX as i64, Some(0))? as i16,
                    ),
                    "attack"=>{let c=integer(action,"source_uid",3,i16::MAX as i64,None)? as i16;let t=integer(action,"target_uid",1,i16::MAX as i64,None)? as i16;let direction=integer(action,"direction",-1,1,Some(1))?;match direction{-1=>GameMove::S25SweepLeft(c,t),1=>GameMove::S25Attack(c,t),_=>return Err("Attack direction must be -1 or 1".into())}},
 "stance"=>GameMove::S25Stance(integer(action,"source_uid",3,i16::MAX as i64,None)? as i16,integer(action,"stance",0,1,None)?==1),
                    "restless"=>GameMove::S25Restless(integer(action,"source_uid",3,i16::MAX as i64,None)? as i16),
                    "recycle"=>GameMove::S25Recycle(integer(action,"source_uid",3,i16::MAX as i64,None)? as i16,integer(action,"target_uid",3,i16::MAX as i64,None)? as i16),
"raise"=>GameMove::S25Raise(integer(action,"source_uid",3,i16::MAX as i64,None)? as i16,integer(action,"target_uid",3,i16::MAX as i64,None)? as i16),
"choose_launch"=>GameMove::S25ChooseLaunch(integer(action,"source_uid",3,i16::MAX as i64,None)? as i16,integer(action,"payload_uid",3,i16::MAX as i64,None)? as i16),
"launch"=>GameMove::S25Launch(integer(action,"source_uid",3,i16::MAX as i64,None)? as i16,integer(action,"target_uid",1,i16::MAX as i64,None)? as i16),
"choose_disable"=>GameMove::S25ChooseDisable(integer(action,"source_uid",3,i16::MAX as i64,None)? as i16,integer(action,"gear_uid",0,i16::MAX as i64,None)? as i16),

                    "end_turn" => {
                        GameMove::End(
                            integer(action, "discard_uid", 0, i16::MAX as i64, Some(0))? as i16
                        )
                    }
                    "concede" => GameMove::Resign(side),
                    _ => return Err("Unknown original-engine action".into()),
                };
                validate_move(game, side, movement)?;
                let choices=if let Some(value)=action.get("grave_choices") {
                    if !game.is_iconic_s25() {return Err("Grave choices require S25 content".into());}
                    let GameMove::Cast(source,_)=movement else {return Err("Grave choices require a resurrection cast".into());};
                    let values=value.as_array().filter(|values|values.len()<=8).ok_or("Expected at most eight exact grave UIDs")?;
                    let selected=values.iter().map(|value|value.as_i64().filter(|uid|(3..=i16::MAX as i64).contains(uid)).map(|uid|uid as i16).ok_or("Invalid grave UID")).collect::<Result<Vec<_>,_>>()?;
                    if !etg::iconic_s25::grave::valid_choices(game,source,&selected) {return Err("Stale, duplicate, ineligible or blocked grave choices".into());}
                    Some(selected)
                }else{None};
                if let Some(selected)=&choices {std::rc::Rc::make_mut(&mut self.game.as_mut().unwrap().s25).pending_grave_choices=Some(selected.clone());}
                self.commit(movement);
                if let Some(selected)=choices {self.last_move["grave_choices"]=json!(selected);}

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
            "sandbox" => {
                if cfg!(feature="iconic-s25-runtime"){return Err("The sealed season has no sandbox mutation API".into());}
                self.sandbox(v)?;
                self.revision += 1;
                self.fx.clear();
                self.observations.clear();
                self.last_move = json!({"type":"sandbox","operation":v.get("operation").cloned().unwrap_or(Value::Null)});
                self.reply(v)
            }
            _ => Err(format!("Unknown command: {cmd}")),
        }
    }

    /// Developer-only match mutation used by the Godot sandbox UI. The adapter deliberately
    /// keeps this separate from legal player actions: sandbox state still lives in `Game`, so the
    /// next AI search, target query and snapshot all observe the edited state.
    fn sandbox(&mut self, v: &Value) -> Result<(), String> {
        let operation = v.get("operation").and_then(Value::as_str).ok_or("Missing sandbox operation")?;
        let selected=self.setup.as_ref().ok_or("Match has not started")?.catalog;
        let g = self.game.as_mut().ok_or("Match has not started")?;
        match operation {
            "quanta" => {
                let side = integer(v, "side", 0, 1, None)? as i16 + 1;
                let element = integer(v, "element", 1, 12, None)? as usize - 1;
                let value = integer(v, "value", 0, 75, None)? as u8;
                g.get_player_mut(side).quanta[element] = value;
            }
            "player" => {
                let side = integer(v, "side", 0, 1, None)? as i16 + 1;
                let max_hp = integer(v, "max_hp", 1, i16::MAX as i64, Some(g.get(side, Stat::maxhp) as i64))? as i16;
                let hp = integer(v, "hp", -32767, i16::MAX as i64, Some(g.get(side, Stat::hp) as i64))? as i16;
                let poison = integer(v, "poison", -999, 999, Some(g.get(side, Stat::poison) as i64))? as i16;
                let mark = integer(v, "mark", 0, 12, Some(g.get_player(side).mark as i64))? as i8;
                let mark_power = integer(v, "mark_power", 0, 99, Some(g.get_player(side).markpower as i64))? as i8;
                let draw_power = integer(v, "draw_power", 1, 8, Some(g.get_player(side).drawpower as i64))? as u8;
                g.set(side, Stat::maxhp, max_hp);
                g.set(side, Stat::hp, hp.min(max_hp));
                g.set(side, Stat::poison, poison);
                let player = g.get_player_mut(side);
                player.mark = mark;
                player.markpower = mark_power;
                player.drawpower = draw_power;
                if let Some(turn) = v.get("turn") {
                    g.turn = turn.as_i64().filter(|n| (0..=1).contains(n)).ok_or("turn must be 0 or 1")? as i16 + 1;
                }
                if v.get("resume").and_then(Value::as_bool).unwrap_or(false) {
                    g.winner = 0;
                    g.phase = Phase::Play;
                }
            }
            "spawn" => {
                let side = integer(v, "side", 0, 1, None)? as i16 + 1;
                let code = integer(v, "code", 1, i16::MAX as i64, None)? as i16;
                let card = *selected.card(code)?;
                let zone = v.get("zone").and_then(Value::as_str).ok_or("Missing sandbox zone")?;
                let id = g.new_thing(code, side);
                match zone {
                    "hand" => {
                        if g.addCard(side, id) < 0 { return Err("That hand is full".into()); }
                    }
                    "creature" => {
                        if card.kind != Kind::Creature { return Err("Choose a creature card".into()); }
                        let slot = integer(v, "slot", 0, 22, None)? as usize;
                        if g.get_player(side).creatures[slot] != 0 { return Err("That creature cell is occupied".into()); }
                        g.get_player_mut(side).creatures[slot] = id;
                        g.set_kind(id, Kind::Creature);
                    }
                    "permanent" => {
                        if card.kind != Kind::Permanent { return Err("Choose a permanent or pillar card".into()); }
                        let slot = integer(v, "slot", 0, 15, Some(g.get_player(side).permanents.iter().position(|&x| x == 0).unwrap_or(16) as i64))? as usize;
                        if slot >= 16 || g.get_player(side).permanents[slot] != 0 { return Err("That permanent cell is occupied".into()); }
                        g.get_player_mut(side).permanents[slot] = id;
                        g.set_kind(id, Kind::Permanent);
                    }
                    "weapon" => {
                        if card.kind != Kind::Weapon { return Err("Choose a weapon card".into()); }
                        g.get_player_mut(side).weapon = id;
                        g.set_kind(id, Kind::Weapon);
                    }
                    "shield" => {
                        if card.kind != Kind::Shield { return Err("Choose a shield card".into()); }
                        g.get_player_mut(side).shield = id;
                        g.set_kind(id, Kind::Shield);
                    }
                    _ => return Err("Unknown sandbox zone".into()),
                }
            }
            "s25_destroy" => {
                if selected!=DeckCatalog::S25Development {return Err("Grave mutation requires S25 development".into());}
                let uid=integer(v,"uid",3,i16::MAX as i64,None)? as i16;
                if !g.has_id(uid) || g.getIndex(uid)<0 {return Err("That card is no longer live".into());}
                g.die(uid);
            }
            "remove" => {
                let uid = integer(v, "uid", 3, i16::MAX as i64, None)? as i16;
                sandbox_unlink(g, uid)?;
            }
            "edit_card" => {
                let uid = integer(v, "uid", 3, i16::MAX as i64, None)? as i16;
                if !g.has_id(uid) || g.getIndex(uid) < 0 { return Err("That card is no longer in play".into()); }
                if v.get("s25_life").is_some() {
                    if selected!=DeckCatalog::S25Development {return Err("Life-state editing requires S25 development".into());}
                    let state=integer(v,"s25_life",0,2,None)?;
                    etg::iconic_s25::set_life(g,uid,match state {0=>etg::iconic_s25::Life::Living,1=>etg::iconic_s25::Life::Undead,_=>etg::iconic_s25::Life::Mech});
                }
                for (key, stat, min, max) in [
                    ("attack", Stat::atk, -999, 999), ("hp", Stat::hp, -999, 999),
                    ("max_hp", Stat::maxhp, -999, 999), ("cost", Stat::cost, 0, 255),
                    ("cost_element", Stat::costele, 0, 12), ("cast_cost", Stat::cast, 0, 255),
                    ("cast_element", Stat::castele, 0, 12), ("charges", Stat::charges, 0, 999),
                    ("poison", Stat::poison, -999, 999), ("frozen", Stat::frozen, 0, 999),
                    ("delayed", Stat::delayed, 0, 999), ("casts", Stat::casts, 0, 99),
                ] {
                    if v.get(key).is_some() {
                        g.set(uid, stat, integer(v, key, min, max, None)? as i16);
                    }
                }
                if let Some(value) = v.get("abilities_code") {
                    let code = value.as_i64().filter(|n| *n == 0 || (1..=i16::MAX as i64).contains(n))
                        .ok_or("abilities_code must be a valid Original card code or zero")? as i16;
                    if code == 0 {
                        g.get_thing_mut(uid).skill.clear();
                    } else {
                        selected.card(code)?;
                        let template = g.new_thing(code, g.get_owner(uid));
                        let skills = g.get_thing(template).skill.clone();
                        g.get_thing_mut(uid).skill = skills;
                    }
                }
            }
            _ => return Err("Unknown sandbox operation".into()),
        }
        Ok(())
    }
    fn start(&mut self, v: &Value) -> Result<(), String> {
        let selected=DeckCatalog::request(v)?;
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
        let pets = v.get("pets").and_then(Value::as_array);
        if pets.is_some_and(|values| values.len() != 2) {
            return Err("Pets must contain exactly two card codes".into());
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
                selected.card(code)?;
                deck.push(code);
            }
            let mark = marks[i]
                .as_i64()
                .filter(|n| (0..=12).contains(n))
                .ok_or("Mark must be 0–12")? as i8;
            let pet = if let Some(values) = pets {
                let code = values[i].as_i64().ok_or("Oracle pet codes must be integers")?;
                if code == 0 {
                    None
                } else {
                    if !(1..=i16::MAX as i64).contains(&code) {
                        return Err("Invalid Oracle pet code".into());
                    }
                    let code = code as i16;
                    if selected.card(code)?.kind != Kind::Creature {
                        return Err("Oracle pets must be creatures".into());
                    }
                    Some(code)
                }
            } else { None };
            setups.push(PlayerSetup {
                deck,
                mark,
                pet,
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
            catalog:selected,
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
        setup.catalog.install(&mut g);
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
            if let Some(code) = p.pet {
                let side = index as i16 + 1;
                let id = g.new_thing(code, side);
                g.get_player_mut(side).creatures[22] = id;
                g.set_kind(id, Kind::Creature);
            }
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
            GameMove::S25SweepLeft(c,t)=>json!({"type":"attack","side":side,"source_uid":c,"target_uid":t,"direction":-1}),
 GameMove::S25Attack(c,t)=>json!({"type":"attack","side":side,"source_uid":c,"target_uid":t}),
 GameMove::S25Restless(c)=>json!({"type":"restless","side":side,"source_uid":c}),
 GameMove::S25Recycle(c,t)=>json!({"type":"recycle","side":side,"source_uid":c,"target_uid":t}),
 GameMove::S25Raise(c,t)=>json!({"type":"raise","side":side,"source_uid":c,"target_uid":t}),
 GameMove::S25ChooseLaunch(c,t)=>json!({"type":"choose_launch","side":side,"source_uid":c,"payload_uid":t}),
 GameMove::S25Launch(c,t)=>json!({"type":"launch","side":side,"source_uid":c,"target_uid":t}),
 GameMove::S25ChooseDisable(c,t)=>json!({"type":"choose_disable","side":side,"source_uid":c,"gear_uid":t}),

 GameMove::S25Stance(c,defense)=>json!({"type":"stance","side":side,"source_uid":c,"stance":i16::from(defense)}),
            _ => json!({"type":"upstream","raw":raw}),
        };
        let targeted_ability = if let GameMove::Cast(c, t) = movement {
            if g.has_id(t) && requires_target(g, c) {
                let ability_name = g.getSkill(c, Event::Cast).first().map(skill_name).unwrap_or_default();
                Some(json!({"type":"ability_target","source_uid":c,"target_uid":t,
                    "source_side":g.get_owner(c)-1,"target_side":g.get_owner(t)-1,
                    "source_kind":kind(g.get_kind(c),g.get(c,Flag::pillar)),
                    "target_kind":kind(g.get_kind(t),g.get(t,Flag::pillar)),
                    "source_element":g.get_card(g.get(c,Stat::card)).element,
                    "cast_cost":g.get(c,Stat::cast),"cast_element":g.get(c,Stat::castele),
                    "ability_name":ability_name}))
            } else { None }
        } else { None };
        self.fx = g.next(raw[0], raw[1], raw[2], true).unwrap_or_default();
        let raw_observations = g.take_observations();
        let raw_abilities = g.take_observation_abilities();
        let raw_states = g.take_observation_states();
        let raw_flags = g.take_observation_flags();
        let raw_units = g.take_observation_units();
        let mut snapshot_game = g.clonegame();
        let mut sequence = 0;
        let mut groups: Vec<(i32, i32)> = Vec::new();
        self.observations = raw_observations.chunks_exact(15).enumerate().filter_map(|(index, event)| {
            if event[0] == 5 {
                let parent = groups.last().map(|entry| entry.0).unwrap_or(0);
                sequence += 1;
                groups.push((sequence, parent));
                return None;
            }
            if event[0] == 6 { groups.pop(); return None; }
            let (group, parent) = if let Some(&(group, parent)) = groups.last() { (group, parent) } else if targeted_ability.is_some() {
                (0, 0)
            } else { sequence += 1; (sequence, 0) };
            let unit_after = if let Some(Some(thing)) = raw_units.get(index) {
                *snapshot_game.get_thing_mut(event[1]) = thing.clone();
                let mut value = unit(&snapshot_game, event[1], raw_states[index][5] as i32, &[]);
                value["hp"] = json!(event[9]);
                value["max_hp"] = json!(event[10]);
                value["attack"] = json!(event[11]);
                value["block"] = json!(raw_states[index][7]);
                value
            } else { Value::Null };
            let mut observation = json!({"type":match event[0]{2=>"death",3=>"heal",4=>"attack",7=>"remove",8=>"replace",9=>"ability_effect",10=>"poison_applied",11=>"neuro_applied",12=>"cure",13=>"quanta",14=>"contributor",15=>"status_changed",16=>"effect_trigger",17=>"aura_changed",18=>"copy_appeared",19=>"state_changed",20=>"ability_resolved",_=>"damage"},"uid":event[1],"source_uid":event[2],
                "presentation_id":format!("{}:{}", self.revision + 1, group),
                "presentation_parent_id":if parent>0 {format!("{}:{}",self.revision+1,parent)} else {String::new()},
                "presentation_depth":groups.len(),
                "contribution_direction":if event[0]==14 && event[3]==4 {"source_to_recipient"} else {"contributor_to_source"},
                "outcome":match event[3]{4=>"dodge",5=>"block",_=>"hit"},
                "cause":match event[3]{1=>"attack",2=>"poison",3=>"ability",_=>"effect"},
                "ability_name":raw_abilities.get(index).map(|name| display_skill_name(name)).unwrap_or_default(),
                "amount":event[4],"side":event[5]-1,"code":event[6],"source_side":event[7]-1,"source_code":event[8],
                "hp_after":event[9],"max_hp":event[10],"attack_after":event[11],
                "source_frozen_after":event[12],"source_delayed_after":event[13],
                "target_charges_after":event[14],
                "semantic":if event[0]==16 {FX_NAMES.get(event[3] as usize).unwrap_or(&"Unknown").to_ascii_lowercase()} else if event[0]==15 { if event[4]>=0 {if event[3]==1 {"freeze"} else {"delay"}} else if raw_states.get(index).map(|s|s[if event[3]==1 {1} else {2}]==0).unwrap_or(false) {if event[3]==1 {"unfrozen"} else {"undelay"}} else {"status_changed"}.to_string() } else {String::new()},
                "target_slot":raw_states.get(index).map(|s|s[5]).unwrap_or(-1),"source_slot":raw_states.get(index).map(|s|s[6]).unwrap_or(-1),
                "sequence":index,"element":if event[0]==13 {event[3]} else {0},
                "quanta_after":if event[0]==13 {event[9]} else {0},
                "unit_after":unit_after,"state_after":raw_states.get(index).map(|s| json!({"flags":flags(*raw_flags.get(index).unwrap_or(&0)),"poison":s[0],"frozen":s[1],"delayed":s[2],"charges":s[3],"neuro":s[4],"hp":event[9],"max_hp":event[10],"attack":event[11]})).unwrap_or(Value::Null)});
            observation["skill_id"] = json!(raw_abilities.get(index).map(|name| name.split('(').next().unwrap_or(name)).unwrap_or(""));
            if event[0] == 20 {
                observation["audio_span_start"] = json!(event[4]);
                observation["audio_changed"] = json!(event[3] == 1);
            }
            Some(observation)
        }).collect();
        // Shield callbacks are nested native groups, but their removal lands with
        // the owning attack rather than in an earlier or separately paced beat.
        let attacks: Vec<Value> = self.observations.iter().filter(|event| event["type"] == "attack").cloned().collect();
        for event in &mut self.observations {
            if event["type"] == "remove" {
                if let Some(attack) = attacks.iter().find(|attack| attack["uid"] == event["uid"]
                    && attack["presentation_id"] == event["presentation_parent_id"]) {
                    event["presentation_id"] = attack["presentation_id"].clone();
                    event["presentation_parent_id"] = attack["presentation_parent_id"].clone();
                    event["presentation_depth"] = attack["presentation_depth"].clone();
                }
            }
        }
        if let Some(mut ability) = targeted_ability {
            let target = ability["target_uid"].as_i64().unwrap_or(0) as i16;
            if g.has_id(target) {
                ability["state_after"] = json!({"hp":g.truehp(target),"max_hp":g.get(target,Stat::maxhp),"attack":g.trueatk(target),"charges":g.get(target,Stat::charges),"poison":g.get(target,Stat::poison),"frozen":g.get(target,Stat::frozen),"delayed":g.get(target,Stat::delayed),"flags":flags(g.get_thing(target).flag.0),"status":status(g,target)});
            }
            let damage: i64 = self.observations.iter().filter(|event| event["type"]=="damage"
                && event["source_uid"]==ability["source_uid"] && event["uid"]==ability["target_uid"])
                .map(|event|event["amount"].as_i64().unwrap_or(0)).sum();
            ability["damage"] = json!(damage);
            ability["element"] = if ability["cast_cost"].as_i64().unwrap_or(0)>0 { ability["cast_element"].clone() } else { ability["source_element"].clone() };
            ability["presentation_id"] = json!(format!("{}:0", self.revision + 1));
            self.observations.insert(0, ability);
        }
        self.revision += 1;
        if g.turn - 1 != side {
            self.turn_number += 1;
        }
    }

    /// Preview the active side's automatic attacks without consuming authoritative RNG or state.
    /// `raw` is the visible, pre-defence sum (creatures plus weapon); `actual` comes from resolving
    /// the same end-turn on a clone and therefore includes deterministic shields, gravity pull and other
    /// Original rules which can redirect or prevent player HP loss.
    fn damage_forecast(&self, request: &Value) -> Result<Value, String> {
        let g = self.game.as_ref().ok_or("Match has not started")?;
        let attacker = integer(request, "side", 0, 1, Some((g.turn - 1) as i64))? as i16 + 1;
        let target = g.get_foe(attacker);
        if g.winner != 0 || g.phase != Phase::Play {
            return Ok(json!({"ok":true,"attacker":attacker-1,"target":target-1,
                "raw":0,"actual":0,"revision":self.revision}));
        }
        let player = g.get_player(attacker);
        let mut attackers: Vec<i16> = player.creatures.iter().copied().filter(|&id| id != 0).collect();
        if player.weapon != 0 { attackers.push(player.weapon); }
        let raw: i64 = attackers.into_iter()
            .filter(|&id| g.get(id, Stat::frozen) == 0 && g.get(id, Stat::delayed) == 0)
            .map(|id| i64::from(g.trueatk(id).max(0)))
            .sum();

        let discard = if g.full_hand(attacker) {
            g.get_player(attacker).hand_iter().next().unwrap_or(0)
        } else { 0 };
        let mut preview = self.clone();
        // Forecast either board from the state visible now. Only the clone's turn pointer changes;
        // the authoritative current player and RNG remain untouched.
        let forecast_game = preview.game.as_mut().unwrap();
        forecast_game.turn = attacker;
        // A preview must not disclose the next random shield roll. Remove only probabilistic
        // attack evasion on the clone; deterministic block and authoritative RNG are untouched.
        let shield = forecast_game.get_player(target).shield;
        if shield != 0 {
            let stochastic: Vec<_> = forecast_game.iter_skills(shield)
                .flat_map(|(event, skills)| skills.iter().copied().map(move |skill| (event, skill)))
                .filter(|(_, skill)| matches!(skill, Skill::evade(chance) if *chance < 100))
                .collect();
            for (event, skill) in stochastic { forecast_game.rmskill(shield, event, skill); }
        }
        preview.commit(GameMove::End(discard));
        let actual: i64 = preview.observations.iter()
            .filter(|event| event["type"] == "damage" && event["cause"] == "attack"
                && event["uid"].as_i64() == Some(i64::from(target)))
            .map(|event| event["amount"].as_i64().unwrap_or(0).max(0))
            .sum();
        Ok(json!({"ok":true,"attacker":attacker-1,"target":target-1,
            "raw":raw,"actual":actual,"revision":self.revision}))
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
        if g.is_iconic_s25() {live_targets.extend(g.s25.graves.iter().copied());}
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
            let mut entry=json!({"uid":id,"hp":g.get(id,Stat::hp),"max_hp":g.get(id,Stat::maxhp),"mark":p.mark,"mark_power":p.markpower,"draw_power":p.drawpower,"low_hand_draw":p.low_hand_draw,"flooding_safe_slots":flooding_safe_slots(g),"deck_power":p.deckpower,"poison":g.get(id,Stat::poison),"quanta":q,"hand":hand,"hand_uids":p.hand_iter().collect::<Vec<_>>(),"hand_codes":p.hand_iter().map(|c|g.get(c,Stat::card)).collect::<Vec<_>>(),"deck":deck,"deck_codes":p.deck.iter().map(|&c|g.get(c,Stat::card)).collect::<Vec<_>>(),"creatures":creatures,"permanents":permanents,"weapon":if p.weapon==0{json!({})}else{unit(g,p.weapon,0,&live_targets)},"shield":if p.shield==0{json!({})}else{unit(g,p.shield,0,&live_targets)},"flags":flags(g.get_thing(id).flag.0),"status":status(g,id),"cloaked":g.is_cloaked(id),"precognition":g.get(id,Flag::precognition),"resigned":g.get(id,Flag::resigned)});
            if g.is_iconic_s25() {
                if etg::iconic_s25::refinement::enabled(g){entry["burn"]=json!(etg::iconic_s25::stacks(g,id,etg::iconic_s25::Element::Fire));}
                entry["graveyard"]=json!(g.s25.graves.iter().copied().filter(|uid|g.get_owner(*uid)==id && etg::iconic_s25::grave::contains(g,*uid)).enumerate().map(|(index,uid)|unit(g,uid,index as i32,&live_targets)).collect::<Vec<_>>());
            }
            players.push(entry);
        }
        let fx:Vec<_>=self.fx.chunks_exact(4).map(|q|json!({"type":FX_NAMES.get(q[0] as usize).unwrap_or(&"Unknown").to_ascii_lowercase(),"uid":q[1],"amount":q[2],"element":q[3],"raw":q})).collect();
        let mut response=json!({"ok":true,"state":{"turn":g.turn-1,"winner":if g.winner==0{-1}else{g.winner-1},"phase":phase(g.phase),"players":players,"revision":self.revision,"turn_number":self.turn_number,"last_move":self.last_move,"observations":self.observations,"fx":fx,"fx_raw":self.fx,"raw_fx":self.fx,"hash":g.hash()},"action":self.last_move});
        if g.is_iconic_s25(){response["state"]["hash_hex"]=json!(format!("{:016x}",g.hash()));}
        Ok(response)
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
fn sandbox_unlink(g: &mut Game, uid: i16) -> Result<(), String> {
    if !g.has_id(uid) || g.getIndex(uid) < 0 {
        return Err("That card is no longer in play".into());
    }
    let owner = g.get_owner(uid);
    if !(1..=2).contains(&owner) {
        return Err("That card has no editable owner".into());
    }
    let player = g.get_player_mut(owner);
    if player.weapon == uid { player.weapon = 0; return Ok(()); }
    if player.shield == uid { player.shield = 0; return Ok(()); }
    if let Some(index) = player.hand.iter().position(|&id| id == uid) {
        player.hand_remove(index);
        return Ok(());
    }
    if let Some(cell) = player.creatures.iter_mut().find(|id| **id == uid) {
        *cell = 0;
        return Ok(());
    }
    if let Some(cell) = player.permanents.iter_mut().find(|id| **id == uid) {
        *cell = 0;
        return Ok(());
    }
    Err("That card is not in an editable zone".into())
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
        GameMove::S25Restless(c)=>{if !etg::iconic_s25::grave_actions::can_restless(g,c){return Err("Restless Bones is not available".into());}},
GameMove::S25Raise(c,t)=>{if !etg::iconic_s25::special_actions::can_raise(g,c,t){return Err("S25Raise is not available".into());}},
GameMove::S25ChooseLaunch(c,t)=>{if !etg::iconic_s25::special_actions::can_choose_launch(g,c,t){return Err("S25ChooseLaunch is not available".into());}},
GameMove::S25Launch(c,t)=>{if !etg::iconic_s25::special_actions::can_launch(g,c,t){return Err("S25Launch is not available".into());}},
GameMove::S25ChooseDisable(c,t)=>{if !etg::iconic_s25::special_actions::can_choose_disable(g,c,t){return Err("S25ChooseDisable is not available".into());}},

        GameMove::S25Recycle(c,t)=>{if !etg::iconic_s25::grave_actions::can_recycle(g,c,t){return Err("Recycle is not available".into());}},
        GameMove::S25Attack(c,t)|GameMove::S25SweepLeft(c,t)=>{if !etg::iconic_s25::actions::can_attack(g,c,t){return Err("Attack is not available".into());}},
 GameMove::S25Stance(c,defense)=>{if !g.is_iconic_s25() || !etg::iconic_s25::actions::can_change(g,c,defense) {return Err("Stance change is not available".into());}},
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
                if !g.has_id(t) || (!g.is_iconic_s25() && g.getIndex(t)<0) || !g.can_target(c, t) {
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

fn skill_name(skill: &Skill) -> String {
    if let Skill::iconic_s25(index)=skill { let d=&etg::iconic_s25::DEFINITIONS[*index as usize];return match d.source_id {"il_blademaster_rio"=>"Bladestorm","il_beast_tamer_jason"=>"Whip",_=>d.name}.into(); }
    display_skill_name(&format!("{skill:?}"))
}

fn display_skill_name(raw: &str) -> String {
    if let Some(index)=raw.strip_prefix("iconic_s25(").and_then(|s|s.strip_suffix(')')).and_then(|s|s.parse::<usize>().ok()) {
        if let Some(definition)=etg::iconic_s25::DEFINITIONS.get(index) {return definition.name.into();}
    }
    let id = raw.split('(').next().unwrap_or(raw).trim_start_matches("v_");
    match id {
        "bblood" => "Basilisk Blood".into(),
        "cseed" => "Chaos Seed".into(),
        "drainlife" => "Drain Life".into(),
        "firebolt" => "Fire Bolt".into(),
        "gpullspell" => "Gravity Pull".into(),
        "icebolt" => "Ice Bolt".into(),
        "pandemonium" => "Pandemonium".into(),
        "parallel" => "Parallel Universe".into(),
        "swave" => "Shockwave".into(),
        "rewind" => "Reverse Time".into(),
        _ => id.replace('_', " ").split_whitespace()
            .map(|word| {
                let mut chars = word.chars();
                chars.next().map(|first| first.to_uppercase().collect::<String>() + chars.as_str())
                    .unwrap_or_default()
            }).collect::<Vec<_>>().join(" "),
    }
}

fn abilities(g: &Game, id: i16) -> Vec<Value> {
    g.iter_skills(id).filter(|(_, skills)| !skills.is_empty()).map(|(event, skills)| json!({
        "event": event_name(event),
        "classification": if event == Event::Cast { "active" } else if skills.iter().all(|skill| skill.passive()) { "passive" } else { "triggered" },
        "passive_names": skills.iter().filter(|skill| skill.passive()).map(skill_name).collect::<Vec<_>>(),
        "names": skills.iter().map(skill_name).filter(|name| !name.is_empty()).collect::<Vec<_>>(),
        "text": g.skill_text(id, event).map(|text| text.to_string()).unwrap_or_default(),
    })).collect()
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
    fn inspection_classifies_native_passives_and_preserves_full_attack() {
        let mut g = Game::new(1,CardSet::Original,2,0);
        for side in 1..=2 { g.set_leader(side,side); g.init_player(side,100,100,1,1,1,1,vec![1100;30]); }
        let id = g.new_thing(2102,1);
        g.addCrea(1,id);
        let groups = abilities(&g,id);
        assert!(groups.iter().any(|a| a["classification"] == "active" && a["names"].to_string().to_lowercase().contains("burrow")));
        assert!(groups.iter().any(|a| a["classification"] == "passive" && a["names"].to_string().to_lowercase().contains("siphon")));
        g.lobo(id);
        assert!(abilities(&g,id).iter().all(|a| a["classification"] == "passive"));
        g.set(id,Stat::atk,10); g.set(id,Stat::adrenaline,2);
        let data = unit(&g,id,0,&[]);
        assert_eq!(data["full_attack"],g.trueatk_adrenaline(id,0));
        assert_eq!(data["attack"],g.trueatk(id));
        assert_eq!(data["base_attack"],10);
    }

    #[test]
    fn oracle_pet_occupies_last_creature_slot_and_survives_configuration() {
        let mut engine = NativeEngine::default();
        let started = engine.request(json!({"cmd":"start","starting_side":0,"seed":17,
            "decks":[vec![1600;30],vec![1700;30]],"marks":[6,7],"pets":[1502,0]}));
        assert_eq!(started["ok"], true);
        let creatures = started["state"]["players"][0]["creatures"].as_array().unwrap();
        assert!(creatures.iter().any(|unit| unit["code"] == 1502 && unit["slot"] == 22));

        let configured = engine.request(json!({"cmd":"configure","side":1,"hp":140}));
        let creatures = configured["state"]["players"][0]["creatures"].as_array().unwrap();
        assert!(creatures.iter().any(|unit| unit["code"] == 1502 && unit["slot"] == 22));

        let rejected = NativeEngine::default().request(json!({"cmd":"start","seed":17,
            "decks":[vec![1600;30],vec![1700;30]],"marks":[6,7],"pets":[1100,0]}));
        assert_eq!(rejected["ok"], false, "non-creature Oracle pets are rejected");
    }

    #[test]
    fn forecast_hides_random_dodge_without_changing_real_rng() {
        for side in 0..2 { for seed in 1..25 {
            let mut engine = NativeEngine::default();
            engine.request(json!({"cmd":"start","starting_side":side,"seed":seed,
                "decks":[vec![1600;30],vec![1700;30]],"marks":[6,7]}));
            let g = engine.game.as_mut().unwrap();
            let owner = side as i16 + 1; let foe = g.get_foe(owner);
            let attacker = g.new_thing(1100,owner);
            g.set_kind(attacker,Kind::Creature); g.set(attacker,Stat::atk,7); g.addCrea(owner,attacker);
            let shield = g.new_thing(1904,foe); g.setShield(foe,shield);
            g.set(shield,Stat::hp,2); g.setSkill(shield,Event::Shield,&[Skill::evade(50)]);
            let before = g.hash(); let next = g.clone().next32();
            let forecast = engine.request(json!({"cmd":"forecast","side":side}));
            assert_eq!(forecast["actual"],5,"random dodge cannot affect displayed damage");
            let g = engine.game.as_mut().unwrap();
            assert_eq!(g.hash(),before); assert_eq!(g.clone().next32(),next);
            g.setSkill(shield,Event::Shield,&[Skill::evade100]);
            assert_eq!(engine.request(json!({"cmd":"forecast","side":side}))["actual"],0);
        }}
    }

    #[test]
    fn consecutive_generators_attribute_actual_gains_to_current_source() {
        for side in 0..2 {
            let mut engine = NativeEngine::default();
            engine.request(json!({"cmd":"start","starting_side":side,"seed":19,
                "decks":[vec![1600;30],vec![1700;30]],"marks":[6,7]}));
            let mut sources = Vec::new();
            for code in [1002,1150,1250,1350,1450,1550,1650,1750,1850,1950,2050,2150,2250] {
                let result=engine.request(json!({"cmd":"sandbox","operation":"spawn","side":side,"zone":"permanent","code":code}));
                assert_eq!(result["ok"],true,"spawn {code}: {result}");
                let units=result["state"]["players"][side]["permanents"].as_array().unwrap();
                sources.push(units.last().unwrap()["uid"].as_i64().unwrap());
            }
            for phase in 0..2 {
                engine.game.as_mut().unwrap().turn = side as i16 + 1;
                let result=engine.request(json!({"cmd":"action","type":"end_turn","side":side}));
                assert_eq!(result["ok"],true);
                let gains: Vec<_>=result["state"]["observations"].as_array().unwrap().iter()
                    .filter(|e| e["type"]=="quanta" && e["amount"].as_i64().unwrap_or(0)>0).collect();
                for source in &sources {
                    assert!(gains.iter().any(|e| e["source_uid"].as_i64()==Some(*source)),"missing source {source}, phase {phase}: {gains:?}");
                }
            }
        }
    }

    #[test]
    fn damage_forecast_includes_weapons_resolves_defence_and_preserves_state() {
        let mut engine = NativeEngine::default();
        assert_eq!(engine.request(json!({"cmd":"start","starting_side":0,"seed":29,
            "decks":[vec![1600;30],vec![1700;30]],"marks":[6,7]}))["ok"],true);
        let g = engine.game.as_mut().unwrap();
        let creature = g.new_thing(1100,1);
        g.set_kind(creature,Kind::Creature);
        g.set(creature,Stat::atk,7);
        g.addCrea(1,creature);
        let weapon = g.new_thing(1100,1);
        g.set_kind(weapon,Kind::Weapon);
        g.set(weapon,Stat::atk,3);
        g.get_player_mut(1).weapon = weapon;
        let shield = g.new_thing(1100,2);
        g.set_kind(shield,Kind::Shield);
        g.set(shield,Stat::hp,3);
        g.get_player_mut(2).shield = shield;
        let return_creature = g.new_thing(1100,2);
        g.set_kind(return_creature,Kind::Creature);
        g.set(return_creature,Stat::atk,5);
        g.addCrea(2,return_creature);
        let hash = g.hash();
        let mut rng_probe = g.clone();
        let next = rng_probe.next32();

        let forecast = engine.request(json!({"cmd":"forecast","side":0}));
        assert_eq!(forecast["raw"],10,"creature and weapon attack both contribute to raw damage");
        assert_eq!(forecast["actual"],4,"the cloned resolution applies shield DR to each attack");
        let return_forecast = engine.request(json!({"cmd":"forecast","side":1}));
        assert_eq!(return_forecast["raw"],5,"the inactive side also has a live raw forecast");
        assert_eq!(return_forecast["actual"],5,"the inactive side resolves against current defence");
        let g = engine.game.as_mut().unwrap();
        assert_eq!(g.hash(),hash,"forecasting is read-only");
        assert_eq!(g.next32(),next,"forecasting does not consume authoritative RNG");
    }

    #[test]
    fn sandbox_mutations_remain_authoritative_for_subsequent_rules() {
        let mut engine = NativeEngine::default();
        assert_eq!(engine.request(json!({"cmd":"start","starting_side":0,"seed":21,
            "decks":[vec![1100;30],vec![1600;30]],"marks":[1,6]}))["ok"], true);
        let quanta = engine.request(json!({"cmd":"sandbox","operation":"quanta","side":0,"element":6,"value":44}));
        assert_eq!(quanta["state"]["players"][0]["quanta"]["6"], 44);
        let player = engine.request(json!({"cmd":"sandbox","operation":"player","side":1,
            "hp":321,"max_hp":400,"poison":-3,"mark":8,"mark_power":7,"draw_power":2,"turn":1}));
        assert_eq!(player["state"]["players"][1]["hp"], 321);
        assert_eq!(player["state"]["players"][1]["mark"], 8);
        assert_eq!(player["state"]["turn"], 1);
        let spawned = engine.request(json!({"cmd":"sandbox","operation":"spawn","side":0,
            "zone":"creature","slot":9,"code":1502}));
        assert_eq!(spawned["ok"], true);
        let uid = spawned["state"]["players"][0]["creatures"].as_array().unwrap().iter()
            .find(|unit| unit["slot"] == 9).unwrap()["uid"].as_i64().unwrap();
        let edited = engine.request(json!({"cmd":"sandbox","operation":"edit_card","uid":uid,
            "attack":77,"hp":66,"max_hp":88,"cast_cost":0,"casts":1,"abilities_code":0}));
        let creature = edited["state"]["players"][0]["creatures"].as_array().unwrap().iter()
            .find(|unit| unit["uid"] == uid).unwrap();
        assert_eq!((creature["attack"].as_i64().unwrap(), creature["hp"].as_i64().unwrap()), (77, 66));
        assert_eq!(creature["skills"], json!({}));
        let removed = engine.request(json!({"cmd":"sandbox","operation":"remove","uid":uid}));
        assert!(!removed["state"]["players"][0]["creatures"].as_array().unwrap().iter().any(|unit| unit["uid"] == uid));
        assert!(engine.request(json!({"cmd":"sandbox","operation":"spawn","side":1,"zone":"hand","code":1100}))["ok"] == true);
    }

    #[test]
    fn attack_groups_follow_resolved_dodges_and_preserve_rng() {
        let mut outcomes = [false; 2];
        for seed in 1..40 {
            let mut engine = NativeEngine::default();
            assert_eq!(engine.request(json!({"cmd":"start","starting_side":0,"seed":seed,
                "decks":[vec![1600;30],vec![1700;30]],"marks":[6,7]}))["ok"],true);
            let g = engine.game.as_mut().unwrap();
            let attacker = g.new_thing(1502,1);
            g.addCrea(1,attacker);
            g.set(attacker,Stat::adrenaline,1);
            let shield = g.new_thing(1904,2);
            g.setShield(2,shield);
            let mut unobserved = g.clone();
            unobserved.r#move(GameMove::End(0));
            let response = engine.request(json!({"cmd":"action","type":"end_turn","side":0}));
            assert_eq!(response["ok"],true);
            let events = response["state"]["observations"].as_array().unwrap();
            let attacks: Vec<_> = events.iter().filter(|e| e["type"] == "attack").collect();
            assert!(attacks.len() > 1);
            let mut ids = std::collections::HashSet::new();
            for attack in attacks {
                assert!(ids.insert(attack["presentation_id"].as_str().unwrap()));
                assert!(attack["presentation_depth"].as_u64().unwrap() >= 1);
                assert!(attack["presentation_parent_id"].is_string());
                let dodge = attack["outcome"] == "dodge";
                outcomes[dodge as usize] = true;
                assert_eq!(attack["uid"], shield);
                let health: Vec<_> = events.iter().filter(|e| e["type"] == "damage"
                    && e["presentation_id"] == attack["presentation_id"]).collect();
                assert_eq!(health.is_empty(), dodge);
                if !dodge { assert_eq!(health[0]["source_uid"], attacker); }
            }
            let observed = engine.game.as_mut().unwrap();
            assert_eq!(observed.hash(), unobserved.hash());
            assert_eq!(observed.next32(), unobserved.next32());
        }
        assert_eq!(outcomes,[true,true],"exercise both outcomes of the probabilistic shield");
    }

    #[test]
    fn exhausted_dissipation_shields_remove_in_the_attack_group_without_changing_rules() {
        for code in [1104, 3104] {
            let mut engine = NativeEngine::default();
            assert_eq!(engine.request(json!({"cmd":"start","starting_side":0,"seed":23,
                "decks":[vec![1600;30],vec![1700;30]],"marks":[6,7]}))["ok"],true);
            let g = engine.game.as_mut().unwrap();
            let attacker = g.new_thing(1602,1);
            g.addCrea(1,attacker);
            let shield = g.new_thing(code,2);
            g.setShield(2,shield);
            let mut unobserved = g.clone();
            unobserved.next(0,0,0,false);
            let response = engine.request(json!({"cmd":"action","type":"end_turn","side":0}));
            assert_eq!(response["ok"],true);
            assert!(response["state"]["players"][1]["shield"].as_object().unwrap().is_empty());
            let events = response["state"]["observations"].as_array().unwrap();
            let removal = events.iter().find(|e|e["type"]=="remove" && e["uid"]==shield).unwrap();
            let attack = events.iter().find(|e|e["type"]=="attack" && e["uid"]==shield).unwrap();
            assert_eq!(removal["presentation_id"],attack["presentation_id"]);
            let observed = engine.game.as_mut().unwrap();
            assert_eq!(observed.hash(),unobserved.hash());
            assert_eq!(observed.next32(),unobserved.next32());
        }
    }

    #[test]
    fn unchanged_shield_damage_keeps_the_shield_endpoint_and_reports_return_status() {
        let mut engine = NativeEngine::default();
        assert_eq!(engine.request(json!({"cmd":"start","starting_side":0,"seed":23,
            "decks":[vec![1600;30],vec![1700;30]],"marks":[6,7]}))["ok"],true);
        let g = engine.game.as_mut().unwrap();
        let attacker = g.new_thing(1502,1);
        g.addCrea(1,attacker);
        g.set(attacker,Stat::atk,4);
        let shield = g.new_thing(2003,2);
        g.setShield(2,shield);
        let response = engine.request(json!({"cmd":"action","type":"end_turn","side":0}));
        assert_eq!(response["ok"],true);
        let events = response["state"]["observations"].as_array().unwrap();
        let attack = events.iter().find(|event| event["type"]=="attack" && event["source_uid"]==attacker).unwrap();
        assert_eq!(attack["uid"],shield,"a zero-DR shield remains the visible endpoint");
        assert_eq!(attack["amount"],4,"the observation reports post-shield damage");
        assert!(attack["source_delayed_after"].as_i64().unwrap()>0,"the shield-attributed delay is carried by the attack observation: {attack}");

        let mut pulled = NativeEngine::default();
        assert_eq!(pulled.request(json!({"cmd":"start","starting_side":0,"seed":23,
            "decks":[vec![1600;30],vec![1700;30]],"marks":[6,7]}))["ok"],true);
        let g = pulled.game.as_mut().unwrap();
        let attacker = g.new_thing(1502,1);
        g.addCrea(1,attacker);
        let guard = g.new_thing(1701,2);
        g.addCrea(2,guard);
        g.set(2,Stat::gpull,guard);
        let shield = g.new_thing(2205,2);
        g.setShield(2,shield);
        let response = pulled.request(json!({"cmd":"action","type":"end_turn","side":0}));
        let events = response["state"]["observations"].as_array().unwrap();
        let attack = events.iter().find(|event| event["type"]=="attack" && event["source_uid"]==attacker).unwrap();
        assert_eq!(attack["uid"],shield,"shield presence owns the tracer even when gravity pull receives the damage");
        assert!(events.iter().any(|event| event["type"]=="damage" && event["uid"]==guard));
    }

    #[test]
    fn weapon_attacks_report_the_gravity_pull_guard_as_their_endpoint() {
        let mut engine = NativeEngine::default();
        assert_eq!(engine.request(json!({"cmd":"start","starting_side":0,"seed":24,
            "decks":[vec![1600;30],vec![1700;30]],"marks":[6,7]}))["ok"],true);
        let g = engine.game.as_mut().unwrap();
        let sword = g.new_thing(1028,1);
        g.setWeapon(1,sword);
        let guard = g.new_thing(1302,2);
        g.addCrea(2,guard);
        g.set(2,Stat::gpull,guard);
        let response = engine.request(json!({"cmd":"action","type":"end_turn","side":0}));
        assert_eq!(response["ok"],true);
        let events = response["state"]["observations"].as_array().unwrap();
        let attack = events.iter().find(|event| event["type"]=="attack"
            && event["source_uid"]==sword).unwrap();
        assert_eq!(attack["uid"],guard,"the sword tracer terminates at the gravity-pull creature");
        assert!(events.iter().any(|event| event["type"]=="damage" && event["uid"]==guard
            && event["source_uid"]==sword));
    }

    #[test]
    fn charge_shield_observes_each_intermediate_count() {
        let mut engine = NativeEngine::default();
        assert_eq!(engine.request(json!({"cmd":"start","starting_side":0,"seed":31,
            "decks":[vec![1600;30],vec![1700;30]],"marks":[6,7]}))["ok"],true);
        let g = engine.game.as_mut().unwrap();
        for _ in 0..3 {
            let attacker = g.new_thing(1100,1);
            g.addCrea(1,attacker);
            g.set(attacker,Stat::atk,1);
        }
        let wall = g.new_thing(1100,2);
        g.setShield(2,wall);
        g.set(wall,Stat::charges,3);
        g.setSkill(wall,Event::Shield,&[Skill::blockwithcharge]);
        let response = engine.request(json!({"cmd":"action","type":"end_turn","side":0}));
        let counts: Vec<_> = response["state"]["observations"].as_array().unwrap().iter()
            .filter(|event|event["type"]=="attack" && event["uid"]==wall)
            .map(|event|event["target_charges_after"].as_i64().unwrap()).collect();
        assert_eq!(counts,vec![2,1,0],"each blocked attack carries Bone Wall's count at that impact");
    }

    #[test]
    fn acceleration_observes_matching_intermediate_attack_and_hp() {
        let mut engine = NativeEngine::default();
        assert_eq!(engine.request(json!({"cmd":"start","starting_side":0,"seed":23,
            "decks":[vec![1600;30],vec![1700;30]],"marks":[6,7]}))["ok"],true);
        let g = engine.game.as_mut().unwrap();
        let attacker = g.new_thing(1502,1);
        g.addCrea(1,attacker);
        g.set(attacker,Stat::atk,3);
        g.set(attacker,Stat::hp,10);
        g.set(attacker,Stat::maxhp,10);
        g.setSkill(attacker,Event::OwnAttack,&[Skill::growth(2,-1)]);
        let response = engine.request(json!({"cmd":"action","type":"end_turn","side":0}));
        let acceleration = response["state"]["observations"].as_array().unwrap().iter()
            .find(|event| event["type"]=="damage" && event["uid"]==attacker).unwrap();
        assert_eq!((acceleration["hp_after"].as_i64().unwrap(),
            acceleration["attack_after"].as_i64().unwrap()),(9,5));
    }

    #[test]
    fn fire_shield_observes_surviving_scarabs_effective_hp() {
        let mut engine = NativeEngine::default();
        assert_eq!(engine.request(json!({"cmd":"start","starting_side":0,"seed":37,
            "decks":[vec![1600;30],vec![1700;30]],"marks":[6,7]}))["ok"],true);
        let g = engine.game.as_mut().unwrap();
        let scarab = g.new_thing(2010,1);
        g.addCrea(1,scarab);
        let other_scarab = g.new_thing(2010,1);
        g.addCrea(1,other_scarab);
        let shield = g.new_thing(1605,2);
        g.setShield(2,shield);

        let response = engine.request(json!({"cmd":"action","type":"end_turn","side":0}));
        let events = response["state"]["observations"].as_array().unwrap();
        let retaliation = events.iter().find(|event| event["type"]=="damage"
            && event["uid"]==scarab && event["source_uid"]==shield).unwrap();
        let shown_hp = retaliation["hp_after"].as_i64().unwrap();
        let live_hp = response["state"]["players"][0]["creatures"].as_array().unwrap().iter()
            .find(|unit| unit["uid"]==scarab).unwrap()["hp"].as_i64().unwrap();
        assert_eq!(shown_hp, live_hp);
        assert!(shown_hp > 0, "surviving swarm HP must not be presented as a death");
        assert!(!events.iter().any(|event| event["type"]=="death" && event["uid"]==scarab));
    }

    #[test]
    fn successful_payment_reports_actual_negative_quanta_pool() {
        let mut engine = NativeEngine::default();
        assert_eq!(engine.request(json!({"cmd":"start","starting_side":0,"seed":13,
            "decks":[vec![1600;30],vec![1700;30]],"marks":[6,7]}))["ok"],true);
        engine.request(json!({"cmd":"sandbox","operation":"quanta","side":0,"element":6,"value":1}));
        engine.request(json!({"cmd":"sandbox","operation":"quanta","side":0,"element":7,"value":1}));
        let spawned = engine.request(json!({"cmd":"sandbox","operation":"spawn","side":0,"zone":"hand","code":1028}));
        let uid = spawned["state"]["players"][0]["hand"].as_array().unwrap().last().unwrap()["uid"].as_i64().unwrap();
        let result = engine.request(json!({"cmd":"action","type":"cast","side":0,"source_uid":uid,"target_uid":0}));
        assert_eq!(result["ok"], true);
        let payments: Vec<_> = result["state"]["fx"].as_array().unwrap().iter()
            .filter(|fx| fx["type"]=="quanta" && fx["amount"].as_i64().unwrap_or(0)<0).collect();
        assert_eq!(payments.len(), 1);
        assert_eq!(payments[0]["amount"], -1);
        assert!(payments[0]["element"]==6 || payments[0]["element"]==7);
    }

    #[test]
    fn momentum_and_live_ability_descriptions_use_runtime_state() {
        let mut engine = NativeEngine::default();
        engine.request(json!({"cmd":"start","starting_side":0,"seed":4,
            "decks":[vec![1600;30],vec![1700;30]],"marks":[6,7]}));
        let g = engine.game.as_mut().unwrap();
        let attacker = g.new_thing(1502,1);
        g.addCrea(1,attacker);
        g.set(attacker,Flag::momentum,true);
        let shield = g.new_thing(2205,2);
        g.setShield(2,shield);
        g.setSkill(attacker,Event::Cast,&[Skill::lightning]);
        let before = unit(g,attacker,0,&[]);
        assert!(before["description"].as_str().unwrap().to_lowercase().contains("damage"));
        g.setSkill(attacker,Event::Cast,&[]);
        let after = unit(g,attacker,0,&[]);
        assert_ne!(before["description"],after["description"]);
        let result = engine.request(json!({"cmd":"action","type":"end_turn","side":0}));
        let events = result["state"]["observations"].as_array().unwrap();
        let attack = events.iter().find(|e|e["type"]=="attack").unwrap();
        assert_eq!(attack["uid"],2);
        assert_ne!(attack["outcome"],"dodge");
    }

    #[test]
    fn flooding_snapshot_marks_boundary_and_actual_vulnerability() {
        let mut game = Game::new(1,CardSet::Original,2,0);
        for side in 1..=2 { game.set_leader(side,side); }
        for side in 1..=2 { game.init_player(side,100,100,1,1,1,1,vec![1100;30]); }
        assert_eq!(flooding_safe_slots(&game),23);
        let flood=game.new_thing(1713,1);
        game.addPerm(1,flood);
        assert_eq!(flooding_safe_slots(&game),5);
        game.set(flood,Stat::flooding,5);
        assert_eq!(flooding_safe_slots(&game),5);
        let mut creatures=Vec::new();
        for _ in 0..9 { let uid=game.new_thing(1502,1); game.addCrea(1,uid); creatures.push(uid); }
        assert_eq!(unit(&game,creatures[4],4,&[])["flooded"],false);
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
    fn chaos_seed_observations_name_the_selected_nested_effect() {
        let mut selected = std::collections::BTreeSet::new();
        for seed in 0..64 {
            let mut engine = NativeEngine::default();
            assert_eq!(engine.request(json!({"cmd":"start","starting_side":0,"seed":seed,
                "decks":[vec![1100;30],vec![1600;30]],"marks":[1,6]}))["ok"],true);
            let g = engine.game.as_mut().unwrap();
            let source = g.new_thing(1101,1);
            g.addCrea(1,source);
            g.setSkill(source,Event::Cast,&[Skill::v_cseed]);
            g.set(source,Stat::cast,0);
            g.set(source,Stat::casts,1);
            let target = g.new_thing(1603,2);
            g.addCrea(2,target);
            g.set(target,Stat::hp,40);
            let result = engine.request(json!({"cmd":"action","type":"cast","side":0,
                "source_uid":source,"target_uid":target}));
            assert_eq!(result["ok"],true);
            for event in result["state"]["observations"].as_array().unwrap() {
                if let Some(name) = event["ability_name"].as_str() {
                    if !name.is_empty() && name != "Chaos Seed" { selected.insert(name.to_string()); }
                }
            }
            assert_eq!(result["state"]["observations"].as_array().unwrap().iter()
                .filter(|event| event["type"] == "ability_effect").count(), 1);
        }
        assert!(selected.contains("Shockwave") && selected.contains("Lightning")
            && selected.contains("Fire Bolt"), "selected random effects are exposed: {selected:?}");
    }

    #[test]
    fn direct_permanent_destruction_reports_exact_removal() {
        let mut engine = NativeEngine::default();
        assert_eq!(engine.request(json!({"cmd":"start","starting_side":0,"seed":17,
            "decks":[vec![1600;30],vec![1700;30]],"marks":[6,7]}))["ok"],true);
        let g = engine.game.as_mut().unwrap();
        let target = g.new_thing(2114,1);
        g.addPerm(1,target);
        let source = g.new_thing(1606,1);
        assert!(g.addCard(1,source) >= 0);
        g.get_player_mut(1).quanta[5] = 75;
        let result = engine.request(json!({"cmd":"action","type":"cast","side":0,
            "source_uid":source,"target_uid":target}));
        assert_eq!(result["ok"],true);
        let removals: Vec<_> = result["state"]["observations"].as_array().unwrap().iter()
            .filter(|event|event["type"]=="remove").collect();
        assert_eq!(removals.len(),1);
        assert_eq!((removals[0]["uid"].as_i64().unwrap(),
            removals[0]["source_uid"].as_i64().unwrap()),(target as i64,source as i64));
        assert_eq!(removals[0]["presentation_id"],json!(format!("{}:0",engine.revision)));
    }

    #[test]
    fn phoenix_death_reports_ash_replacement() {
        let mut engine = NativeEngine::default();
        assert_eq!(engine.request(json!({"cmd":"start","starting_side":0,"seed":23,
            "decks":[vec![1600;30],vec![1700;30]],"marks":[6,7]}))["ok"],true);
        let g = engine.game.as_mut().unwrap();
        let phoenix = g.new_thing(1612,2);
        g.addCrea(2,phoenix);
        g.set(phoenix,Stat::hp,1);
        let source = g.new_thing(1606,1);
        g.addCrea(1,source);
        g.setSkill(source,Event::Cast,&[Skill::lightning]);
        g.set(source,Stat::cast,0);
        g.set(source,Stat::casts,1);
        let result = engine.request(json!({"cmd":"action","type":"cast","side":0,
            "source_uid":source,"target_uid":phoenix}));
        assert_eq!(result["ok"],true);
        let events=result["state"]["observations"].as_array().unwrap();
        let death=events.iter().find(|event|event["type"]=="death" && event["uid"]==phoenix).unwrap();
        assert_eq!(death["ability_name"], "Lightning");
        let replacement=events.iter().find(|event|event["type"]=="replace" && event["source_uid"]==phoenix).unwrap();
        assert_eq!(replacement["presentation_id"],death["presentation_id"]);
        let ash_uid=replacement["uid"].as_i64().unwrap();
        assert_ne!(ash_uid,phoenix as i64);
        assert!(result["state"]["players"][1]["creatures"].as_array().unwrap().iter()
            .any(|unit|unit["uid"]==ash_uid && unit["code"]==1613));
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
        assert!(events.iter().any(|event|event["type"]=="heal" && event["uid"]==2 && event["amount"]==2 && event["cause"]=="poison" && event["hp_after"]==92 && event["max_hp"]==100));
    }

    #[test]
    fn player_observations_keep_exact_intermediate_hp_and_capped_healing() {
        let mut engine = NativeEngine::default();
        assert_eq!(engine.request(json!({"cmd":"start","starting_side":0,"seed":13,"decks":[vec![1100;30],vec![1700;30]],"marks":[1,7]}))["ok"],true);
        let g = engine.game.as_mut().unwrap();
        g.set(2, Stat::hp, 99);
        g.set(2, Stat::poison, -2);
        let attacker = g.new_thing(1502, 1);
        g.addCrea(1, attacker);
        g.set(attacker, Stat::atk, 3);
        let result = engine.request(json!({"cmd":"action","type":"end_turn","side":0}));
        let health: Vec<_> = result["state"]["observations"].as_array().unwrap().iter()
            .filter(|event| event["uid"]==2 && matches!(event["type"].as_str(), Some("heal" | "damage"))).collect();
        assert_eq!(health.len(), 2);
        assert_eq!((health[0]["type"].as_str().unwrap(), health[0]["amount"].as_i64().unwrap(), health[0]["hp_after"].as_i64().unwrap()), ("heal", 1, 100));
        assert_eq!((health[1]["type"].as_str().unwrap(), health[1]["amount"].as_i64().unwrap(), health[1]["hp_after"].as_i64().unwrap()), ("damage", 3, 97));
        assert!(result["state"]["observations"].as_array().unwrap().iter()
            .any(|event| event["type"]=="attack" && event["source_uid"]==attacker && event["uid"]==2 && event["amount"]==3));
    }
}

// Expose the existing strict zero-based boundary, without resolving its historical off-by-one.
fn flooding_safe_slots(g: &Game) -> i32 {
    (1..=2).flat_map(|side|g.get_player(side).permanents)
        .filter(|&uid|uid != 0).map(|uid|g.get(uid,Stat::flooding))
        .filter(|&value|value > 0).min().map(|value|if value == 5 { 5 } else { value as i32 + 1 }).unwrap_or(23)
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
    let mut value=json!({"contributors":g.derived_contributors(id),"uid":id,"code":code,"owner":thing.owner-1,"slot":slot,"flooded":flooded,"flooding_danger":flooding_danger,"kind":kind(card.kind,card.flag()&Flag::pillar!=0),"runtime_kind":kind(thing.kind,thing.flag.get(Flag::pillar)),"name":card.name(),"element":card.element,"cost":g.get(id,Stat::cost),"cost_element":g.get(id,Stat::costele),"attack":g.trueatk(id),"full_attack":g.trueatk_adrenaline(id,0),"base_attack":g.get(id,Stat::atk),"printed_attack":card.attack,"printed_hp":card.health,"hp":g.truehp(id),"max_hp":g.get(id,Stat::maxhp),"block":if card.kind==Kind::Shield{g.truedr(id,0)}else{0},"charges":g.get(id,Stat::charges),"poison":g.get(id,Stat::poison),"frozen":g.get(id,Stat::frozen),"delayed":g.get(id,Stat::delayed),"cast_cost":g.get(id,Stat::cast),"cast_element":g.get(id,Stat::castele),"can_activate":available,"capacity_blocked":!g.cast_has_space(id,0),"used":!available,"requires_target":requires,"targets":targets,"legal_targets":targets,"flags":flags(thing.flag.0),"status":status(g,id),"skills":skills,"abilities":abilities(g,id),"text":text,"description":text,"instance_text":g.instance_text(id)});
    if g.is_iconic_s25() {
        use etg::iconic_s25::{self,Element,BuffKind};
        let pips:Map<String,Value>=[Element::Fire,Element::Frost,Element::Storm,Element::Poison,Element::Hex,Element::Shred,Element::Bleed].into_iter().map(|element|(format!("{element:?}"),json!(iconic_s25::stacks(g,id,element)))).collect();
        value["cost"]=json!(iconic_s25::creatures::cost(g,id));
        value["native_activation"]=json!(iconic_s25::refinement::enabled(g) && g.get_kind(id)==Kind::Creature && !g.getSkill(id,Event::Cast).is_empty());
        if g.get_kind(id)==Kind::Creature && iconic_s25::creatures::profile(g,id).is_some() && !(iconic_s25::refinement::enabled(g) && !g.getSkill(id,Event::Cast).is_empty()){
            let available=iconic_s25::actions::ready(g,id) && (!iconic_s25::refinement::enabled(g) || g.get(id,Stat::casts)>0 && g.canspend(g.get_owner(id),g.get(id,Stat::castele),g.get(id,Stat::cast))) && (!iconic_s25::refinement::enabled(g) || iconic_s25::equipment::active_element(g,id)==iconic_s25::equipment::DamageElement::Heal || iconic_s25::creatures::own_keyword(g,id,"LAUNCHER")>0 || iconic_s25::creatures::own_keyword(g,id,"RAISE_DEAD")>0 || iconic_s25::refinement::can_choose_pickpocket(g,id,0));
            let targets:Vec<_>=live_targets.iter().copied().filter(|target|iconic_s25::actions::can_attack(g,id,*target) || iconic_s25::special_actions::can_launch(g,id,*target)).collect();
            value["can_activate"]=json!(available);value["used"]=json!(!available);value["requires_target"]=json!(true);value["targets"]=json!(targets);value["legal_targets"]=json!(targets);
            value["s25_stance_attack"]=json!(iconic_s25::actions::can_change(g,id,false));value["s25_stance_defense"]=json!(iconic_s25::actions::can_change(g,id,true));
        }

 if iconic_s25::refinement::enabled(g) && iconic_s25::creatures::profile(g,id).is_some() {
  if let Some(skills)=value["skills"].as_object_mut(){skills.remove("Attack");}
  if let Some(abilities)=value["abilities"].as_array_mut(){abilities.retain(|row|row["event"]!="Attack");}
  let passive=[("RECRUIT_SKELETON","Recruit Skeleton"),("RECRUIT_IMPERIAL","Recruit Legion Recruit"),("PICKPOCKET","Pickpocket"),("MOMENTUM","Momentum"),("LAUNCHABLE","Launchable")].into_iter().find(|(keyword,_)|iconic_s25::creatures::own_keyword(g,id,keyword)>0);
  if let Some((_,label))=passive {if let Some(rows)=value["abilities"].as_array_mut(){rows.push(json!({"event":"Passive","names":[label]}));}}
 }
 if iconic_s25::refinement::enabled(g) && iconic_s25::creatures::profile(g,id).is_some() && g.getSkill(id,Event::Cast).is_empty() {
  let label=if iconic_s25::creatures::own_keyword(g,id,"LAUNCHER")>0 {"Catapult"} else if iconic_s25::equipment::active_element(g,id)==iconic_s25::equipment::DamageElement::Heal {"Heal"} else {""};
  let label=if label.is_empty() && iconic_s25::creatures::own_keyword(g,id,"RAISE_DEAD")>0 {"Raise Dead"}else if label.is_empty() && iconic_s25::creatures::own_keyword(g,id,"PICKPOCKET")>0 {"Pickpocket"}else{label};
  if !label.is_empty(){value["skills"]["Cast"]=json!(label.to_ascii_lowercase());value["abilities"]=json!([{"event":"Cast","names":[label]}]);}
 }
 if iconic_s25::refinement::enabled(g) && value["native_activation"]==true {
  if let Some(staff)=iconic_s25::equipment::worn(g,id,iconic_s25::equipment::Slot::Weapon).and_then(|uid|iconic_s25::definition(g.get(uid,Stat::card))) {
   let label=match staff.source_id {"mg_flame_staff"=>"Fire Bolt","mg_storm_staff"=>"Lightning Bolt","mg_frost_staff"=>"Ice Lance","mg_heal_staff"=>"Mend",_=>""};
   if !label.is_empty(){value["abilities"]=json!([{"event":"Cast","names":[label]}]);}
  }

  if iconic_s25::equipment::worn(g,id,iconic_s25::equipment::Slot::Weapon).and_then(|uid|iconic_s25::equipment::staff(g,uid)).is_none() && iconic_s25::equipment::active_element(g,id)==iconic_s25::equipment::DamageElement::Heal {value["abilities"]=json!([{"event":"Cast","names":["Heal"]}]);}
  for (key,label) in [("RECRUIT_SKELETON","Recruit Skeleton"),("RECRUIT_IMPERIAL","Recruit Legion Recruit")] {if iconic_s25::equipment::worn(g,id,iconic_s25::equipment::Slot::Weapon).and_then(|uid|iconic_s25::equipment::staff(g,uid)).is_none() && iconic_s25::creatures::own_keyword(g,id,key)>0 {value["abilities"]=json!([{"event":"Cast","names":[label]}]);}}
 }
 if let Some(d)=iconic_s25::definition(code){value["source_id"]=json!(d.source_id);if d.gear.is_some(){value["kind"]=json!("gear");}}

 let (presentation_element,presentation_attack_type)=if iconic_s25::creatures::profile(g,id).is_some(){(iconic_s25::equipment::active_element(g,id),iconic_s25::equipment::active_attack_type(g,id))}else if let Some(d)=iconic_s25::definition(code){d.gear.map(|s|(s.element,s.attack_type)).unwrap_or((d.damage_element,d.attack_type))}else{(iconic_s25::equipment::DamageElement::Physical,iconic_s25::equipment::AttackType::Melee)};
 let equipment_cards:Vec<Value>=iconic_s25::equipment::pieces(g,id,false).iter().map(|uid|{
     let code=g.get(*uid,Stat::card);let c=g.get_card(code);let gear=iconic_s25::equipment::spec(g,*uid).unwrap();
     json!({"uid":uid,"code":code,"owner":g.get_owner(*uid)-1,"kind":"gear","runtime_kind":"spell","name":c.name(),"source_id":iconic_s25::definition(code).map(|d|d.source_id).unwrap_or(""),"slot":-1,"holder_uid":id,"gear_slot":format!("{:?}",gear.slot).to_ascii_uppercase(),"potion_ticks":g.s25.attachments.iter().find(|a|a.uid==*uid).map(|a|a.left).unwrap_or(0),"cost":iconic_s25::creatures::cost(g,*uid),"cost_element":g.get(*uid,Stat::costele),"can_activate":false,"requires_target":false,"used":true,"targets":[],"legal_targets":[],"text":etg::text::rawCardText(g.get_cards(),&c)})
 }).collect();
 value["s25"]=json!({"life":format!("{:?}",iconic_s25::life(g,id)),"overheal":iconic_s25::overheal_value(g,id),"overshield":iconic_s25::lifecycle::overshield(g,id),"kill_attack":iconic_s25::lifecycle::permanent_attack(g,id),"sleeping":g.s25.awakening.contains(&id),"incarnation":iconic_s25::incarnation(g,id),"actions_spent":iconic_s25::actions::spent(g,id),"actions_remaining":iconic_s25::actions::remaining(g,id),"equipment":iconic_s25::equipment::pieces(g,id,false),"equipment_cards":equipment_cards,"stance":i16::from(iconic_s25::actions::defending(g,id)),"speed":iconic_s25::attack_steps(g,id),"damage_element":format!("{:?}",presentation_element).to_ascii_uppercase(),"attack_type":format!("{:?}",presentation_attack_type).to_ascii_uppercase(),"spellweave_active":iconic_s25::special_actions::woven(g,id),"armor":iconic_s25::armor_value(g,id),"dodge":iconic_s25::dodge_chance(g,id),"resist":iconic_s25::buff_value(g,id,BuffKind::Resist),"pips":pips,"frost_freeze":g.s25.frost_flags.contains(&id)});
    }
    value
}
fn parse_overrides(v: &Value) -> Result<Vec<card::Card>, String> {
    let selected=DeckCatalog::request(v)?;
    let Some(value) = v.get("overrides") else { return Ok(Vec::new()); };
    let entries = value.as_array().ok_or("Card overrides must be an array")?;

    if entries.len() > selected.cards().data.len() { return Err("Too many card overrides".into()); }
    let mut cards = Vec::new();
    for entry in entries {
        let object = entry.as_object().ok_or("Invalid card override")?;
        for key in object.keys() {
            if !["code", "element", "attack", "hp", "cost", "cost_element", "cast_cost", "cast_element"].contains(&key.as_str()) {
                return Err(format!("Unsupported card field: {key}"));
            }
        }
        let code = integer(entry, "code", 1, 4999, None)? as i16;
        if selected==DeckCatalog::S25Runtime && etg::iconic_s25::definition(code).is_some() {return Err("Source-owned S25 cards do not accept numeric overrides".into());}
        let mut c = *selected.card(code)?;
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

fn s25_ability_metadata(a:Option<etg::iconic_s25::creatures::Ability>)->Value {
    let Some(a)=a else{return Value::Null;};
    json!({"attack_type":format!("{:?}",a.attack_type).to_ascii_uppercase(),"element":format!("{:?}",a.element).to_ascii_uppercase(),"keyword":a.keyword,"keyword_value":a.keyword_value,"damage_modifier":a.damage_modifier,"shield_modifier":a.shield_modifier,"speed_modifier":a.speed_modifier,"health_modifier":a.health_modifier,"elemental_chance":a.elemental_chance,"elemental_chance_bonus":a.elemental_chance_bonus,"elemental_resistances":a.resistances.iter().map(|e|format!("{e:?}").to_ascii_uppercase()).collect::<Vec<_>>(),"elemental_stack_immunity":a.elemental_stack_immunity,"stack_count":a.stack_count,"use_proc_standard":a.use_proc_standard,"overheals":a.overheals,"area_radius":a.area_radius,"fan_width":a.fan_width,"sweep_distance":a.sweep_distance,"sweep_decay":a.sweep_decay,"damage_pattern":a.damage_pattern})
}
fn s25_definition_metadata(value:&mut Value,d:&etg::iconic_s25::Definition) {
    if d.body.is_none() && d.gear.is_none(){value["special_profile"]=json!({"damage_element":format!("{:?}",d.damage_element).to_ascii_uppercase(),"attack_type":format!("{:?}",d.attack_type).to_ascii_uppercase()});}
    value["life"]=json!(etg::iconic_s25::SOURCE_LIFE.iter().find(|row|row.0==d.code).map(|row|format!("{:?}",row.1).to_ascii_uppercase()).unwrap_or_else(||"LIVING".into()));
    if let Some(p)=d.body.as_ref(){
        value["body_profile"]=json!({"attack":p.attack,"hp":p.hp,"armor":p.armor,"speed":p.speed,"faction":p.faction,"subclass":p.subclass,"companions":p.companions,"bare_keywords":p.bare_keywords,"attack_ability":s25_ability_metadata(p.attack_ability),"defense_ability":s25_ability_metadata(p.defense_ability),"passive_ability":s25_ability_metadata(p.passive_ability)});
    }
    if let Some(p)=d.gear.as_ref(){
        value["gear_profile"]=json!({"slot":format!("{:?}",p.slot).to_ascii_uppercase(),"attack_type":format!("{:?}",p.attack_type).to_ascii_uppercase(),"element":format!("{:?}",p.element).to_ascii_uppercase(),"keyword":p.keyword,"keyword_value":p.keyword_value,"attack":p.attack,"hp":p.hp,"armor":p.armor,"speed":p.speed,"damage_modifier":p.damage_modifier,"health_modifier":p.health_modifier,"elemental_chance_bonus":p.elemental_chance_bonus,"elemental_stack_immunity":p.elemental_stack_immunity,"stack_count":p.stack_count,"overheals":p.overheals});
    }
}
fn catalog_for(selected:DeckCatalog,overrides: &[card::Card]) -> Value {
    let mut g = Game::new(0, CardSet::Original, 2, 0);
    selected.install(&mut g);
    g.set_card_overrides(overrides.to_vec());
    let cards:Vec<_>=selected.cards().data.iter().map(|c|{
        let c = g.get_card(c.code);
        let id=g.new_thing(c.code,1);
        let skills:Map<String,Value>=g.iter_skills(id).map(|(e,_)|(event_name(e).to_string(),json!(g.skill_text(id,e).map(|x|x.to_string()).unwrap_or_default()))).collect();
        let text=etg::text::rawCardText(*selected.cards(),&c);
        let mut value=json!({"code":c.code,"name":c.name(),"kind":kind(c.kind,c.flag()&Flag::pillar!=0),"element":c.element,"rarity":c.rarity,"attack":c.attack,"hp":c.health,"cost":c.cost,"cost_element":c.costele,"cast_cost":c.cast,"cast_element":c.castele,"upgraded":c.upped(),"token":c.flag()&Flag::token!=0,"flags":flags(c.flag()),"status":status(&g,id),"skills":skills,"abilities":abilities(&g,id),"description":text,"text":text});
        if selected!=DeckCatalog::Original {if let Some(definition)=etg::iconic_s25::definition(c.code) {value["source_id"]=json!(definition.source_id);s25_definition_metadata(&mut value,definition);if selected==DeckCatalog::S25Runtime && definition.source_id=="il_imperial_trebuchet"{value["cast_cost"]=json!(2);value["cast_element"]=json!(4);}value["id"]=json!(format!("etg_v_{}",c.code));if let Some(row)=etg::iconic_s25::SOURCE_META.iter().find(|row|row.0==c.code){value["source_class"]=json!(match row.1{etg::iconic_s25::SourceClass::Icon=>"ICON",etg::iconic_s25::SourceClass::Minion=>"MINION",etg::iconic_s25::SourceClass::Gear=>"GEAR",etg::iconic_s25::SourceClass::Special=>"SPECIAL"});value["source_rarity"]=json!(row.2);if row.1==etg::iconic_s25::SourceClass::Gear{value["kind"]=json!("gear");}}}}
        #[cfg(feature = "iconic-s25-runtime")]
        if selected==DeckCatalog::S25Runtime && etg::iconic_s25::RESOURCE_CODES.contains(&c.code) {value["source_id"]=json!(format!("pillar_{}",c.code));value["source_class"]=json!("RESOURCE");value["source_rarity"]=json!(0);}
        value
    }).collect();
    let mut result=json!({"ok":true,"count":cards.len(),"set":"Original","cards":cards});
    if selected==DeckCatalog::S25Runtime {result["refinement_version"]=json!(1);result["catalog_id"]=json!("iconic_s25_v1");result["ready_for_play"]=json!(etg::iconic_s25::DEFINITIONS.len()==197);result["content_digest"]=json!(etg::iconic_s25::CONTENT_DIGEST);result["source_digest"]=json!(etg::iconic_s25::SOURCE_DIGEST);result["base_only"]=json!(true);}
    if selected==DeckCatalog::S25Development {result["catalog_id"]=json!(etg::iconic_s25::CATALOG_ID);result["ready_for_play"]=json!(false);result["content_digest"]=json!(etg::iconic_s25::CONTENT_DIGEST);}
    result
}

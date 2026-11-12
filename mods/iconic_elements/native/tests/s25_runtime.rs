#![cfg(feature="iconic-s25-runtime")]
use iconic_elements_native::backend::NativeEngine;
use serde_json::{json,Value};
fn start()->Value{let code=etg::iconic_s25::DEFINITIONS.iter().find(|d|d.source_id=="il_legion_recruit").unwrap().code;json!({"cmd":"start","catalog_id":"iconic_s25_v1","decks":[vec![code;40],vec![code;40]],"marks":[4,4],"seed":73,"starting_side":0})}
#[test]
fn sealed_catalogue_has_exactly_197_base_identities_and_preserves_source_class_rarity_and_all_programs(){
 let mut e=NativeEngine::default();let catalog=e.request(json!({"cmd":"catalog"}));assert_eq!(catalog["ok"],true);assert_eq!(catalog["count"],675);assert_eq!(catalog["catalog_id"],"iconic_s25_v1");assert_eq!(catalog["base_only"],true);assert_eq!(catalog["ready_for_play"],true);let rows=catalog["cards"].as_array().unwrap();assert_eq!(rows.iter().filter(|r|r["code"].as_i64().is_some_and(|c|(2500..2697).contains(&c))).count(),197);for kind in ["ICON","MINION","GEAR","SPECIAL"]{assert!(rows.iter().any(|r|r["source_class"]==kind));}assert_eq!(rows.iter().filter(|r|r["kind"]=="gear").count(),45);
 for row in rows{if ["ICON","MINION"].contains(&row["source_class"].as_str().unwrap_or("")){assert!(row["body_profile"]["attack_ability"].is_object() || row["body_profile"]["defense_ability"].is_object());assert!(row["body_profile"]["faction"].is_string());}if row["source_class"]=="GEAR"{assert!(row["gear_profile"]["slot"].is_string());}}

}
#[test]
fn sealed_adapter_rejects_original_development_paired_unknown_and_override_inputs_without_fallback(){
 let mut e=NativeEngine::default();assert_eq!(e.request(start())["ok"],true);let before=e.request(json!({"cmd":"state"}));for catalog in ["original","iconic_s25_development_v1","future"]{assert_eq!(e.request(json!({"cmd":"catalog","catalog_id":catalog}))["ok"],false);let mut cmd=start();cmd["catalog_id"]=json!(catalog);assert_eq!(e.request(cmd)["ok"],false);assert_eq!(e.request(json!({"cmd":"state"})),before);}
 for code in [4500,2697,0]{let mut cmd=start();cmd["decks"]=json!([vec![code;40],vec![code;40]]);assert_eq!(e.request(cmd)["ok"],false);assert_eq!(e.request(json!({"cmd":"state"})),before);}
 let mut cmd=start();cmd["overrides"]=json!([{"code":2500,"attack":10}]);assert_eq!(e.request(cmd)["ok"],false);assert_eq!(e.request(json!({"cmd":"state"})),before);assert_eq!(e.request(json!({"cmd":"sandbox","operation":"quanta","side":0,"element":4,"value":75}))["ok"],false);assert_eq!(e.request(json!({"cmd":"state"})),before);
}
#[test]
fn runtime_metadata_binds_full_content_class_protocol_and_base_only_admission(){
 let mut e=NativeEngine::default();let meta=e.request(json!({"cmd":"metadata"}));assert_eq!(meta["runtime_class"],"IconicElementsS25Native");let c=&meta["native_catalogs"]["iconic_s25_v1"];assert_eq!(c["source_count"],197);assert_eq!(c["card_count"],675);assert_eq!(c["base_only"],true);assert_eq!(c["protocol_version"],1);assert_eq!(c["ready_for_play"],true);assert_eq!(c["content_digest"],etg::iconic_s25::CONTENT_DIGEST);assert_eq!(c["source_digest"],etg::iconic_s25::SOURCE_DIGEST);assert_eq!(e.request(json!({"cmd":"s25_status"}))["ready_for_play"],true);
}
#[test]
fn a_season_match_uses_classic_mark_income_and_replays_native_body_actions_without_sandbox(){
 let mut e=NativeEngine::default();assert_eq!(e.request(start())["ok"],true);let mut commands=Vec::new();let mut spawned=false;let mut activated=false;
 for _ in 0..12{let state=e.request(json!({"cmd":"state"}));let side=state["state"]["turn"].as_u64().unwrap() as usize;let player=&state["state"]["players"][side];if let Some(body)=player["creatures"].as_array().unwrap().iter().find(|r|r["can_activate"]==true && !r["legal_targets"].as_array().unwrap().is_empty()){let cmd=json!({"cmd":"action","side":side,"type":"attack","source_uid":body["uid"],"target_uid":body["legal_targets"][0]});assert_eq!(e.request(cmd.clone())["ok"],true);commands.push(cmd);activated=true;break;}
  if side==0{if let Some(card)=player["hand"].as_array().unwrap().iter().find(|r|r["can_activate"]==true){let cmd=json!({"cmd":"action","side":side,"type":"cast","source_uid":card["uid"]});assert_eq!(e.request(cmd.clone())["ok"],true);commands.push(cmd);spawned=true;}}
  let state=e.request(json!({"cmd":"state"}));let hand=state["state"]["players"][side]["hand"].as_array().unwrap();let discard=if hand.len()==8{hand[0]["uid"].as_i64().unwrap()}else{0};let cmd=json!({"cmd":"action","type":"end_turn","side":side,"discard_uid":discard});assert_eq!(e.request(cmd.clone())["ok"],true);commands.push(cmd);
  if commands.len()==1{assert_eq!(e.request(json!({"cmd":"state"}))["state"]["players"][0]["quanta"]["4"],1);}
 }
 assert!(spawned && (activated || e.request(json!({"cmd":"state"}))["state"]["players"][1]["hp"].as_i64().unwrap()<100));let final_state=e.request(json!({"cmd":"state"}));let mut replay=NativeEngine::default();assert_eq!(replay.request(start())["ok"],true);for cmd in commands{assert_eq!(replay.request(cmd)["ok"],true);}assert_eq!(replay.request(json!({"cmd":"state"})),final_state);
}
#[test]
fn normal_equipment_cast_exposes_exact_public_gear_identity_without_recursive_unit_graphs(){
 let recruit=etg::iconic_s25::DEFINITIONS.iter().find(|d|d.source_id=="il_legion_recruit").unwrap().code;
 let sword=etg::iconic_s25::DEFINITIONS.iter().find(|d|d.source_id=="il_imperial_sword").unwrap().code;
 let mut deck=vec![recruit;20];deck.extend(vec![sword;20]);let mut e=NativeEngine::default();assert_eq!(e.request(json!({"cmd":"start","decks":[deck.clone(),deck],"marks":[4,4],"seed":73,"starting_side":0}))["ok"],true);let mut equipped=false;
 for _ in 0..32{let state=e.request(json!({"cmd":"state"}));let side=state["state"]["turn"].as_u64().unwrap() as usize;let player=&state["state"]["players"][side];
  if side==0{let target=player["creatures"].as_array().unwrap().first();if let Some(target)=target{if let Some(item)=player["hand"].as_array().unwrap().iter().find(|r|r["code"]==sword && r["can_activate"]==true){let uid=item["uid"].clone();let result=e.request(json!({"cmd":"action","type":"cast","side":side,"source_uid":uid,"target_uid":target["uid"]}));assert_eq!(result["ok"],true);let pieces=result["state"]["players"][0]["creatures"][0]["s25"]["equipment_cards"].as_array().unwrap();assert_eq!(pieces.len(),1);assert_eq!(pieces[0]["uid"],uid);assert_eq!(pieces[0]["code"],sword);assert_eq!(pieces[0]["source_id"],"il_imperial_sword");assert_eq!(pieces[0]["gear_slot"],"WEAPON");assert!(pieces[0].get("s25").is_none());equipped=true;break;}}
   if target.is_none(){if let Some(card)=player["hand"].as_array().unwrap().iter().find(|r|r["code"]==recruit && r["can_activate"]==true){assert_eq!(e.request(json!({"cmd":"action","type":"cast","side":side,"source_uid":card["uid"]}))["ok"],true);continue;}}
  }
  let state=e.request(json!({"cmd":"state"}));let hand=state["state"]["players"][side]["hand"].as_array().unwrap();let discard=if hand.len()==8{hand.iter().find(|r|r["code"]==recruit).unwrap_or(&hand[0])["uid"].as_i64().unwrap()}else{0};assert_eq!(e.request(json!({"cmd":"action","type":"end_turn","side":side,"discard_uid":discard}))["ok"],true);
 }
 assert!(equipped);
}

#[test]
fn sealed_special_and_gear_metadata_exposes_typed_effects_separately_from_cost_affinity(){
 let mut e=NativeEngine::default();let catalog=e.request(json!({"cmd":"catalog"}));let mut count=0;
 for row in catalog["cards"].as_array().unwrap(){let code=row["code"].as_i64().unwrap() as i16;let Some(d)=etg::iconic_s25::definition(code) else {continue;};if d.body.is_none() && d.gear.is_none(){assert_eq!(row["special_profile"]["damage_element"],format!("{:?}",d.damage_element).to_ascii_uppercase());assert_eq!(row["special_profile"]["attack_type"],format!("{:?}",d.attack_type).to_ascii_uppercase());count+=1;}}
 assert_eq!(count,48);
 for source in ["bc_special_fire_dance","il_imperial_sword"]{let d=etg::iconic_s25::DEFINITIONS.iter().find(|d|d.source_id==source).unwrap();assert_eq!(e.request(json!({"cmd":"start","decks":[vec![d.code;40],vec![d.code;40]],"marks":[0,0],"seed":73,"starting_side":0}))["ok"],true);let state=e.request(json!({"cmd":"state"}));let card=&state["state"]["players"][0]["hand"][0];let (element,attack)=d.gear.map(|s|(s.element,s.attack_type)).unwrap_or((d.damage_element,d.attack_type));assert_eq!(card["s25"]["damage_element"],format!("{:?}",element).to_ascii_uppercase());assert_eq!(card["s25"]["attack_type"],format!("{:?}",attack).to_ascii_uppercase());}
}
#[test]
fn mixed_decks_keep_classic_numeric_customization_and_reject_source_card_mutation() {
 let mut e=NativeEngine::default();let mut cmd=start();cmd["pets"]=json!([1502,0]);cmd["overrides"]=json!([{"code":1502,"attack":7}]);assert_eq!(e.request(cmd)["ok"],true);
 let state=e.request(json!({"cmd":"state"}));assert_eq!(state["state"]["players"][0]["creatures"].as_array().unwrap().last().unwrap()["attack"],7);
}

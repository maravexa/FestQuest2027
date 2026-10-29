//! Observation-only events. State/hash and RNG must be unchanged by capture.
use etg::{card::CardSet, game::{Game, GameMove, Phase, Stat}, skill::{Event, Skill}};
fn game(side:i16)->Game {
    let mut g=Game::new(1327,CardSet::Original,2,0);
    for p in 1..=2 {g.set_leader(p,p);g.init_player(p,100,100,1,1,1,1,vec![1100;30]);}
    g.turn=side;g.phase=Phase::Play;g
}
fn run(g:&mut Game,m:GameMove)->Vec<Vec<i16>> {
    let [a,b,c]=m.into();g.next(a,b,c,true);
    g.take_observations().chunks_exact(15).map(|e|e.to_vec()).collect()
}
#[test]
fn repeated_neuro_hits_keep_each_poison_then_neuro_and_capture_is_neutral() {
 for side in 1..=2 {
    let mut g=game(side);
    for _ in 0..2 {let id=g.new_thing(2013,side);g.addCrea(side,id);g.set(id,Stat::atk,1);}
    let mut silent=g.clone();silent.r#move(GameMove::End(0));
    let events=run(&mut g,GameMove::End(0));
    let semantic:Vec<_>=events.iter().filter(|e|e[0]==10||e[0]==11).map(|e|(e[0],e[1],e[4])).collect();
    assert_eq!(semantic,vec![(10,3-side,1),(11,3-side,1),(10,3-side,1),(11,3-side,1)]);
    assert_eq!(g.hash(),silent.hash());assert_eq!(g.get(3-side,Stat::poison),2);
    g.get_player_mut(3-side).hand=[0;8];
    let id=g.new_thing(1100,3-side);g.addCard(3-side,id);assert!(g.canactive(id));
    let events=run(&mut g,GameMove::Cast(id,0));
    assert_eq!(events.iter().filter(|e|e[0]==10).count(),1);
    assert_eq!(g.get(3-side,Stat::poison),3);
 }
}
#[test]
fn blocked_and_dodged_hits_emit_no_application() {
 for side in 1..=2 {for dodge in [false,true] {
    let mut g=game(side);let id=g.new_thing(2013,side);g.addCrea(side,id);g.set(id,Stat::atk,1);
    let shield=g.new_thing(1036,3-side);g.setShield(3-side,shield);
    if dodge {g.set(shield,Stat::hp,0);g.setSkill(shield,Event::Shield,&[Skill::evade(100)]);}
    let events=run(&mut g,GameMove::End(0));assert!(!events.iter().any(|e|e[0]==10||e[0]==11));
 }}
}
#[test]
fn cure_is_explicit_after_reset_for_both_targets_and_seats() {
 for side in 1..=2 {for creature in [false,true] {
    let mut g=game(side);let t=if creature {let id=g.new_thing(1502,side);g.addCrea(side,id);id}else{side};
    g.set(t,Stat::poison,5);g.add_neuro(t);g.set_quanta(side,7,9);
    g.get_player_mut(side).hand=[0;8];let id=g.new_thing(1706,side);g.addCard(side,id);
    let mut silent=g.clone();silent.r#move(GameMove::Cast(id,t));
    let events=run(&mut g,GameMove::Cast(id,t));
    let cures:Vec<_>=events.iter().filter(|e|e[0]==12).collect();assert_eq!(cures.len(),1);assert_eq!((cures[0][1],cures[0][4]),(t,-2));
    assert_eq!(g.neuro_stacks(t),0);assert_eq!(g.hash(),silent.hash());
 }}
}

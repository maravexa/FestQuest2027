use etg::{card::CardSet,game::{Game,GameMove,Phase,Stat},skill::{Skill,Event}};
fn game(s:i16)->Game {let mut g=Game::new(1327,CardSet::Original,2,0);for p in 1..=2{g.set_leader(p,p);g.init_player(p,100,100,1,1,1,1,vec![1100;30]);}g.turn=s;g.phase=Phase::Play;g}
fn creature(g:&mut Game,s:i16,c:i16)->i16{let id=g.new_thing(c,s);g.addCrea(s,id);id}
fn end(g:&mut Game)->Vec<Vec<i16>>{let [a,b,c]=GameMove::End(0).into();g.next(a,b,c,true);g.take_observations().chunks_exact(15).map(|v|v.to_vec()).collect()}
#[test]fn dragonfly_causal_pools_and_thaw(){for s in 1..=2{for frozen in [0,1,2]{let mut g=game(s);let a=creature(&mut g,s,1901);g.set(a,Stat::frozen,frozen);let es=end(&mut g);assert_eq!(g.get_player(s).quanta(9),if frozen<2{1}else{0});let q=es.iter().position(|e|e[0]==13&&e[2]==a&&e[3]==9);assert_eq!(q.is_some(),frozen<2);if frozen==0{let hit=es.iter().position(|e|e[0]==1&&e[1]==3-s).unwrap();assert!(hit<q.unwrap());}else{assert_eq!(g.get(3-s,Stat::hp),100);}}}}
#[test]fn bond_counts_after_poison_casualty(){for s in 1..=2{let mut g=game(s);g.set(s,Stat::hp,50);let bond=g.new_thing(1510,s);g.addPerm(s,bond);let fly=creature(&mut g,s,1901);g.set(fly,Stat::poison,10);end(&mut g);assert_eq!(g.get(s,Stat::hp),50);assert_eq!(g.get(3-s,Stat::hp),99);assert_eq!(g.get_player(s).quanta(9),1);assert_eq!(g.getIndex(fly),-1);}}
#[test]fn live_hope_and_swarm_are_side_effect_free(){for s in 1..=2{let mut g=game(s);let hope=g.new_thing(1812,s);g.setShield(s,hope);let q=g.get_player(s).quanta;let hp=g.get(s,Stat::hp);assert_eq!(g.truedr(hope,0),0);let ray=creature(&mut g,s,3801);assert_eq!(g.truedr(hope,0),1);assert_eq!(g.derived_contributors(hope),vec![ray]);let a=creature(&mut g,s,2010);let before=g.truehp(a);let b=creature(&mut g,s,2010);assert_eq!(g.truehp(a),before+1);g.remove(b);assert_eq!(g.truehp(a),before);g.remove(ray);assert_eq!(g.truedr(hope,0),0);assert_eq!(g.get_player(s).quanta,q);assert_eq!(g.get(s,Stat::hp),hp);assert!(g.hasskill(a,Event::OwnAttack,Skill::v_swarm));}}
#[test]fn captured_resources_do_not_change_rng_or_hash(){for s in 1..=2{let mut a=game(s);creature(&mut a,s,1901);let mut b=a.clone();let [x,c,t]=GameMove::End(0).into();a.next(x,c,t,true);b.next(x,c,t,false);assert_eq!(a.hash(),b.hash());assert_eq!(a.next32(),b.next32());assert_eq!(a.winner,b.winner);}}
#[test]
fn hope_eligibility_and_full_board_both_upgrades() {
    for s in 1..=2 { for upgraded in [false,true] {
        let mut g=game(s); let hope=g.new_thing(if upgraded {3812}else{1812},s);g.setShield(s,hope);
        let intrinsic=if upgraded {1}else{0};let photon=creature(&mut g,s,1801);
        assert_eq!(g.truedr(hope,0),intrinsic);assert!(g.derived_contributors(hope).is_empty());
        let hp=g.get(s,Stat::hp);let q=g.get_player(s).quanta;
        Skill::luciferin.proc(&mut g,s,0,&mut etg::skill::ProcData::default());
        assert_eq!(g.derived_contributors(hope),vec![photon]);assert_eq!(g.truedr(hope,0),intrinsic+1);
        for _ in 1..23 {creature(&mut g,s,3801);}
        assert_eq!(g.derived_contributors(hope).len(),23);assert_eq!(g.truedr(hope,0),intrinsic+23);
        assert_eq!(g.get(s,Stat::hp),hp);assert_eq!(g.get_player(s).quanta,q);
    }}
}
#[test]
fn capped_generation_and_removed_slot_are_captured() {
    for s in 1..=2 {let mut g=game(s);let fly=creature(&mut g,s,1901);g.set_quanta(s,9,75);g.set(fly,Stat::poison,10);
        let es=end(&mut g);let states=g.take_observation_states();
        let q=es.iter().find(|e|e[0]==13&&e[2]==fly&&e[3]==9).unwrap();assert_eq!((q[4],q[9]),(0,75));
        let death=es.iter().position(|e|e[0]==2&&e[1]==fly).unwrap();assert_eq!(states[death][5],0);
    }
}

//! Static continuation probes. See audit/STATIC_CONTINUATION.md; no original execution.
//! SWF SHA256 ed265382a655c0341d33c4995e31449c5f338e68474150424f1270659946298f.
use etg::{
    card::CardSet,
    game::{Flag, Game, GameMove, Phase},
};
fn game(side: i16) -> Game {
    let mut g = Game::new(1327, CardSet::Original, 2, 0);
    for s in 1..=2 {
        g.set_leader(s, s);
    }
    for s in 1..=2 {
        g.init_player(s, 100, 100, 1, 1, 1, 1, vec![1100; 30]);
    }
    g.turn = side;
    g.phase = Phase::Play;
    g
}
fn copied_aflatoxin(own: bool) -> Vec<bool> {
    let mut actual = vec![];
    for side in 1..=2 {
        let mut g = game(side);
        g.get_player_mut(side).hand = [0; 8];
        g.set_quanta(side, 12, 20);
        let target = g.new_thing(1502, if own { side } else { 3 - side });
        g.addCrea(if own { side } else { 3 - side }, target);
        g.set(target, Flag::aflatoxin, true);
        let spell = g.new_thing(2203, side);
        g.addCard(side, spell);
        assert!(g.canactive(spell) && g.can_target(spell, target));
        g.r#move(GameMove::Cast(spell, target));
        let clone = g
            .get_player(side)
            .creatures
            .iter()
            .copied()
            .find(|&x| x != 0 && x != target)
            .unwrap();
        actual.push(g.get(clone, Flag::aflatoxin));
    }
    actual
}
#[test]
fn same_owner_parallel_preserves_aflatoxin() {
    // A(6261394):1392..1738 and A(6344110):1726..2073 include mythosis on own-side copy.
    assert_eq!(copied_aflatoxin(true), vec![true, true]);
}
#[test]
fn opposing_parallel_does_not_copy_aflatoxin_in_inspected_initialization() {
    // Cross-owner branches omit mythosis, after vacant-slot reset set it to zero.
    // A(6261394):1752..2079 and A(6344110):1385..1712; reset A(6259671):842.
    let actual = copied_aflatoxin(false);
    println!("opposing-copy aflatoxin {actual:?}");
    assert_eq!(actual, vec![false, false]);
}
#[test]
fn positive_neutral_helper_does_not_credit_elemental_pools() {
    // Original qadjust(0,+3) skips debit loop and writes only element-zero tail.
    // A(39737):12815..13301, mirrored14159..14626. Helper comparison, not a legal-card refund test.
    let mut actual = vec![];
    for side in 1..=2 {
        let mut g = game(side);
        for e in 1..=12 {
            g.set_quanta(side, e, 0);
        }
        assert!(g.spend(side, 0, -3));
        actual.push(
            (1..=12)
                .map(|e| g.get_player(side).quanta(e) as i16)
                .sum::<i16>(),
        );
    }
    println!("positive neutral credited {actual:?}");
    assert_eq!(actual, vec![0, 0]);
}

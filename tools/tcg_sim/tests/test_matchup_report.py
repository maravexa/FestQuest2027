"""Known-answer tests for matchup orientation, coverage, and denominators."""
import copy
import sys
import unittest
from unittest.mock import patch
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from matchup_report import enrich_report, pair_detail, scaling_series


def row(i, j, wins, losses, timeouts, damage, enemy_damage):
    games = wins + losses + timeouts
    return {"player_index": i, "opponent_index": j, "games": games,
            "player_wins": wins, "opponent_wins": losses, "timeouts": timeouts,
            "mean_turns": 10, "mean_player_hp": 20, "mean_opponent_hp": 8,
            "stats_totals": {"player_damage_dealt": damage, "opponent_damage_dealt": enemy_damage,
                "player_sp_banked_at_turn_end": 30, "player_turn_ends_recorded": 10,
                "opponent_sp_banked_at_turn_end": 100, "opponent_turn_ends_recorded": 20,
                "gear_equipped_by_subclass": {"weapon": 7}, "opponent_gear_equipped_by_subclass": {},
                "end_causes": {"face_lethal": wins + losses, "turn_limit": timeouts},
                "first_move_outcomes": {"first_mover_wins": losses, "second_mover_wins": wins, "timeouts": timeouts}},
            "keyword_fires": {"p1": {"DODGE": 4}, "p2": {}},
            "flow": {"n": wins + losses, "p1_wins": wins, "comebacks_w1": 1, "comebacks_w2": 0,
                     "p1_volley_turns_sum": 2, "p2_volley_turns_sum": 3,
                     "final_lead_turn_sum": 4 * (wins + losses)}}


class MatchupTests(unittest.TestCase):
    def setUp(self):
        self.a = row(0, 1, 6, 2, 2, 100, 20)
        self.b = row(1, 0, 2, 3, 0, 30, 200)

    def test_reversed_seats_use_totals_and_actual_denominators(self):
        p = pair_detail(self.a, self.b)
        self.assertEqual((p['a']['wins'], p['a']['losses'], p['a']['games']), (9, 4, 15))
        self.assertAlmostEqual(p['a']['win'], 900 / 13)
        damage = p['combat'][0]
        self.assertEqual(damage['a'], {'total': 300, 'samples': 15, 'value': 20})
        self.assertAlmostEqual(damage['b']['value'], 50 / 15)
        self.assertAlmostEqual(p['combat'][-1]['a']['value'], 130 / 30)
        self.assertEqual(p['texture'][0]['value'], 4)
        self.assertEqual(p['flow'][0]['a']['samples'], 13)
        self.assertAlmostEqual(p['flow'][-1]['a']['value'], 100 / 9)
        self.assertEqual(sum(r['total'] for r in p['endings']), 15)
        self.assertEqual(p['first_mover']['wins'], 5)
        self.assertAlmostEqual(p['hp'][0], (20 * 10 + 8 * 5) / 15)

    def test_swap_reverses_sides_without_changing_population(self):
        ab, ba = pair_detail(self.a, self.b), pair_detail(self.b, self.a)
        self.assertEqual(ab['a'], ba['b'])
        self.assertEqual(ab['combat'][0]['a'], ba['combat'][0]['b'])
        self.assertEqual(ab['endings'], ba['endings'])
        self.assertAlmostEqual(ab['hp_margin'], -ba['hp_margin'])

    def test_mirror_is_one_population_with_distinct_seats(self):
        a = copy.deepcopy(self.a)
        a['opponent_index'] = 0
        p = pair_detail(a, a)
        self.assertEqual(p['a']['games'], 10)
        self.assertEqual(p['a']['wins'], 6)
        self.assertEqual(p['hp'], [20, 8])
        self.assertEqual(len(p['seats']), 1)
        self.assertEqual(sum(r['total'] for r in p['endings']), 10)

    def test_missing_is_not_zero_but_sparse_recorded_categories_are_zero(self):
        p = pair_detail(self.a, self.b)
        self.assertIsNone(p['combat'][1]['a']['value'])
        mirror = copy.deepcopy(self.a)
        mirror['opponent_index'] = 0
        p = pair_detail(mirror, mirror)
        self.assertEqual(p['breakdowns'][0]['rows'][0]['b']['value'], 0)
        self.assertEqual(p['breakdowns'][2]['rows'][0]['a']['total'], 7)
        del self.b['stats_totals']['player_damage_dealt']
        self.assertIsNone(pair_detail(self.a, self.b)['combat'][0]['b']['value'])

    def test_all_timeouts_have_no_win_rate_or_flow_rate(self):
        a = row(0, 0, 0, 0, 5, 0, 0)
        p = pair_detail(a, a)
        self.assertIsNone(p['a']['win'])
        self.assertIsNone(p['a']['ci'])
        self.assertIsNone(p['flow'][0]['a']['value'])
        self.assertEqual(p['combat'][0]['a']['value'], 0)

    def test_enrichment_outcome_fallback_and_provenance_rejection(self):
        deck = dict(name='Deck', file='deck.tres', slug='deck', guild='Guild', color='#fff',
                    contrast='#000', shadow=False, page='decks/deck.html', win=50, size=80,
                    unique_cards=20, by_class={})
        row = dict(deck='Deck', opponent='Deck', wins=6, decided=8, games=10, timeouts=2,
                   mean_turns=10, mean_deck_hp=14, mean_opponent_hp=14, mean_hp_margin=0)
        merged = dict(meta=dict(deck_files=['deck'], manifest_id='original'), matchups={'0:0': row})
        data = {'report': {'deck_rows': [deck], 'matchup_rows': [dict(row)],
                           'deck_pages': {'deck': {'matchups': [dict(row)]}}}}
        enrich_report(data, merged)
        detail = data['report']['matchup_detail']
        self.assertFalse(detail['rich_telemetry'])
        self.assertEqual(detail['pairs']['deck:deck']['a']['win'], 75)
        self.assertEqual(detail['pairs']['deck:deck']['hp'], [None, None])
        self.assertEqual(data['report']['matchup_rows'][0]['matchup_page'], 'matchup.html#a=deck&b=deck')
        with patch('matchup_report.load_shards', return_value=({'deck_files': ['deck'], 'manifest_id': 'other'}, [])):
            with self.assertRaisesRegex(ValueError, 'provenance'):
                enrich_report(data, merged, '/unused')

    def test_enrichment_preserves_multi_folder_deck_identity(self):
        deck = dict(name='Redfang', file='redfang_armada/blood_frenzy.tres',
                    slug='redfang', guild='Redfang Armada', color='#80001a',
                    contrast='#fff', shadow=False, page='decks/redfang.html', win=50,
                    size=40, unique_cards=10, by_class={})
        row = dict(deck='Redfang', opponent='Redfang', wins=5, decided=10, games=10,
                   timeouts=0, mean_turns=10, mean_deck_hp=14, mean_opponent_hp=14,
                   mean_hp_margin=0)
        merged = dict(meta=dict(deck_files=['redfang_armada/blood_frenzy']),
                      matchups={'0:0': row})
        data = {'report': {'deck_rows': [deck], 'matchup_rows': [dict(row)],
                          'deck_pages': {'redfang': {'matchups': [dict(row)]}}}}
        enrich_report(data, merged)
        self.assertEqual(data['report']['matchup_detail']['pairs']['redfang:redfang']['a']['win'], 50)

    def test_pair_scaling_pools_moments_and_reverses_seats(self):
        def turn(n, total, squared, keyword=False):
            result = {'survivors': n, 'board_dmg': {'n': n, 'sum': total, 'sum_sq': squared}}
            if keyword:
                result['keywords_fired_cumulative'] = {'HEAL': {'n': 1, 'sum': 4, 'sum_sq': 16}}
            return {'1': result}
        self.a['pair_turn_telemetry'] = {'p1': turn(2, 6, 20, True), 'p2': turn(2, 2, 2)}
        self.b['pair_turn_telemetry'] = {'p1': turn(1, 5, 25), 'p2': turn(1, 6, 36)}
        s = scaling_series(self.a, self.b)
        self.assertEqual(s['board_dmg']['a'][0], [1, 4, 1.633, 3])
        self.assertEqual(s['board_dmg']['b'][0], [1, 2.333, 1.886, 3])
        self.assertEqual(s['keywords_fired_cumulative.HEAL']['a'][0][1], 1.333)
        self.assertEqual(s['keywords_fired_cumulative.HEAL']['b'][0], [1, 0, 0, 3])
        self.assertEqual(s['samples']['a'][0], [1, 3, 0, 3])
        reversed_series = scaling_series(self.b, self.a)
        self.assertEqual(s['board_dmg']['a'], reversed_series['board_dmg']['b'])

    def test_mirror_scaling_is_not_doubled_and_legacy_has_no_pair_curves(self):
        self.assertIsNone(scaling_series(self.a, self.b))
        a = row(0, 0, 1, 1, 0, 0, 0)
        a['pair_turn_telemetry'] = {'p1': {'1': {'survivors': 2, 'board_shd': {'n': 2, 'sum': 6, 'sum_sq': 18}}},
                                  'p2': {'1': {'survivors': 2, 'board_shd': {'n': 2, 'sum': 2, 'sum_sq': 2}}}}
        s = scaling_series(a, a)
        self.assertEqual(s['board_shd']['a'][0], [1, 3, 0, 2])
        self.assertEqual(s['board_shd']['b'][0], [1, 1, 0, 2])


if __name__ == '__main__':
    unittest.main()

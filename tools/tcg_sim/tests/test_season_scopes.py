"""Curated sweep pools and report filters keep experimental seasons explicit."""
import importlib.util
import json
import re
from pathlib import Path
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[3]
TOOLS = ROOT / 'tools/tcg_sim'
spec = importlib.util.spec_from_file_location('sweep_seasons', TOOLS / 'tcg_sweep.py')
sweep = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sweep)


class SeasonScopeTests(unittest.TestCase):
    def test_curated_pools(self):
        for preset, count in [('Standard', 18), ('XL', 183), ('XL_AllSeasons', 186),
                              ('Standard_AllSeasons', 21)]:
            mode, folders = sweep.SWEEP_PRESETS[preset]
            sim = {'decks': folders, 'filter_decks': [], 'mirror': False, 'selftest': False}
            self.assertEqual(sweep.expected_pair_count(ROOT, sim), (count * count, count))
            cards = []
            for folder in folders.split(','):
                for path in (ROOT / folder.removeprefix('res://')).glob('*.tres'):
                    cards.append(path.read_text())
            if not preset.endswith('_AllSeasons'):
                self.assertFalse(any('s26_' in card for card in cards))
            else:
                self.assertEqual(sum('s26_' in card for card in cards), 3)
                self.assertTrue(all('s26_ra_' in card for card in cards if 's26_' in card))
            if preset.startswith('XL'):
                self.assertEqual(mode, 'rainbow')

    def test_shipped_names_omit_rarity_prefixes(self):
        for path in (ROOT / 'shared/data/decks').rglob('*.tres'):
            name = re.search(r'^deck_name = "(.*)"', path.read_text(), re.M)
            if name:
                self.assertNotRegex(name[1], r'^(COMMON|ODD|RARE|EXOTIC)\s*[-–—]')

    def test_season_filter_keeps_cross_season_opponents(self):
        template = (TOOLS / 'balance_report_template.html').read_text()
        function = template.split('function reportForSeason', 1)[1].split('\nconst seasons=', 1)[0]
        report = {
            'deck_rows': [{'name': 'A', 'guild': 'Imperial Legion', 'seasons': ['S25']},
                          {'name': 'B', 'guild': 'Redfang Armada', 'seasons': ['S26']}],
            'guild_bands': [{'name': 'Imperial Legion'}, {'name': 'Redfang Armada'}],
            'matchup_rows': [{'deck': 'A', 'opponent': 'B'}, {'deck': 'B', 'opponent': 'A'}],
            'guild_matchup_rows': [{'guild': 'Redfang Armada', 'opponent': 'Imperial Legion'}],
            'deck_guild_counterplay': [{'deck': 'A'}, {'deck': 'B'}],
            'flow_rows': [{'deck': 'A'}, {'deck': 'B'}],
            'summary': {'total_games': 100},
        }
        script = 'function reportForSeason' + function + '\nconsole.log(JSON.stringify(reportForSeason(' + json.dumps(report) + ', "S26")));'
        result = json.loads(subprocess.check_output(['node', '-e', script], text=True))
        self.assertEqual([d['name'] for d in result['deck_rows']], ['B'])
        self.assertEqual(result['matchup_rows'], [{'deck': 'B', 'opponent': 'A'}])
        self.assertEqual(result['guild_bands'], [{'name': 'Redfang Armada'}])
        self.assertEqual(result['flow_rows'], [{'deck': 'B'}])
        self.assertEqual(result['summary']['total_games'], 100)


if __name__ == '__main__':
    unittest.main()

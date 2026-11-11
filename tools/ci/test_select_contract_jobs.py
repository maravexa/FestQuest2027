#!/usr/bin/env python3

import importlib.util
from pathlib import Path
import unittest


MODULE_PATH = Path(__file__).with_name("select_contract_jobs.py")
SPEC = importlib.util.spec_from_file_location("select_contract_jobs", MODULE_PATH)
selector = importlib.util.module_from_spec(SPEC)
assert SPEC.loader
SPEC.loader.exec_module(selector)


class SelectContractJobsTest(unittest.TestCase):
    def test_shared_ui_selects_every_consumer(self):
        self.assertEqual(selector.select(["shared/ui/speed_button.gd"]),
                         {"tcg": True, "td": True, "elements": True, "mini_games": True})

    def test_shared_settings_and_persistence_select_every_consumer(self):
        for path in ("autoloads/mini_game_settings.gd", "autoloads/profile_manager.gd",
                     "core/save_orchestrator.gd", "shared/util/profile_json.gd"):
            with self.subTest(path=path):
                self.assertTrue(all(selector.select([path]).values()))

    def test_domain_changes_are_bounded(self):
        self.assertEqual(selector.select(["icons_td/battle.gd"]),
                         {"tcg": False, "td": True, "elements": False, "mini_games": False})
        self.assertEqual(selector.select(["icons_tcg/card.gd"]),
                         {"tcg": True, "td": True, "elements": True, "mini_games": True})
        self.assertEqual(selector.select(["mods/iconic_elements/ui/menu.gd"]),
                         {"tcg": False, "td": False, "elements": True, "mini_games": False})

    def test_s25_child_manifest_selects_its_parent_contracts(self):
        self.assertEqual(selector.select(["mods/iconic_elements_s25/mod.json"]),
                         {"tcg": False, "td": False, "elements": True, "mini_games": False})

    def test_native_elements_change_also_exercises_godot_bridge(self):
        self.assertEqual(selector.select(["mods/iconic_elements/native/src/lib.rs"]),
                         {"tcg": False, "td": False, "elements": True, "mini_games": False})
        self.assertEqual(selector.select(["mods/iconic_elements/third_party/openetg/README.md"]),
                         {"tcg": False, "td": False, "elements": True, "mini_games": False})

    def test_shared_roots_are_conservatively_cross_domain(self):
        for path in ("shared/vfx/preset.gd", "shared/types/ui_text_style.gd",
                     "shared/data/particles/fire.tres", "autoloads/audio_mgr.gd", "core/shop.gd"):
            with self.subTest(path=path):
                self.assertTrue(all(selector.select([path]).values()))

    def test_cross_game_tcg_surfaces_select_consumers(self):
        for path in ("icons_tcg/ui/card_view.gd", "icons_tcg/scripts/deck_builder_controller.gd",
                     "icons_tcg/scripts/editor/player_deck_editing_session.gd",
                     "icons_tcg/presentation/card_presenter.gd", "icons_mini/scripts/mini_main_controller.gd",
                     "plugin_api/templates/mods/example_elements_tuning/mod.json"):
            with self.subTest(path=path):
                self.assertTrue(all(selector.select([path]).values()))

    def test_runner_or_engine_change_selects_all(self):
        for path in (".godot-version", "project.godot", "tools/run_tcg_contract_checks.py",
                     "tools/verify_player_deck_editing_session.tscn"):
            with self.subTest(path=path):
                self.assertTrue(all(selector.select([path]).values()))

    def test_mini_game_and_plugin_changes_select_runtime_job(self):
        for path in ("empire_icon/scripts/ui/ei_hud.gd", "icon_arena/scripts/sim/ia_world.gd",
                     "icon_brawl/scripts/input/ib_player_input.gd", "plugin_api/i_mini_game.gd"):
            self.assertTrue(selector.select([path])["mini_games"])

    def test_unrelated_change_selects_nothing(self):
        self.assertFalse(any(selector.select(["docs/games/icon-arena/README.md"]).values()))


if __name__ == "__main__":
    unittest.main()

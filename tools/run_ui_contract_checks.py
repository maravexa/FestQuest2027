#!/usr/bin/env python3
"""Replay retained UI verification scenes with shared isolation, captures and strict results."""
import run_tcg_contract_checks as runner
runner.CHECKS = {
 "ui34": (["tools/verify_ui34.tscn"], r"^UI34: [0-9]+ checks; 0 failures$"),
 "ui36_migration": (["tools/verify_ui36_migration.tscn"], r"^UI36 MIGRATION: PASS \(0 failures\)$"),
 "ui37": (["tools/verify_ui37.tscn"], r"^UI37: [0-9]+ checks, 0 failures$"),
 "ui38": (["tools/verify_ui38.tscn"], r"^UI38: [0-9]+ checks, 0 failures$"),
 "ui39": (["tools/verify_ui39.tscn"], r"^UI39: [0-9]+ checks, 0 failures$"),
 "ui41": (["tools/verify_ui41.tscn"], r"^UI41 checks=[0-9]+ failures=0$"),
 "ui41_editors": (["tools/verify_ui41_editors.tscn"], r"^UI41 PRODUCTION ROUTES COMPLETE$"),
 "ui41_filters": (["tools/verify_ui41_filters.tscn"], r"^UI41 GUI INTERACTION: 0 failures$"),
 "ui41_render": (["tools/verify_ui41_render.tscn"], r"^UI41 PRODUCTION ROUTES COMPLETE$"),
 "ui42": (["tools/verify_ui42.tscn"], r"^UI42: [0-9]+ checks, 0 failures$"),
 "ui42_core": (["tools/verify_ui42_core.tscn"], r"^UI42 CORE: [0-9]+ checks, 0 failures$"),
 "ui43": (["tools/verify_ui43.tscn"], r"^UI43: [0-9]+ checks, 0 failures$"),
 "ui44": (["tools/verify_ui44.tscn"], r"^UI44: [0-9]+ checks, 0 failures$"),
 "ui45": (["tools/verify_ui45.tscn"], r"^UI45: [0-9]+ checks, 0 failures$"),
 "ui50": (["tools/verify_ui50.tscn"], r"^UI50 focused: [0-9]+ checks, 0 failures$"),
 "ui_polish": (["tools/verify_ui_polish.tscn"], r"^UI polish verification: 0 failures$"),
 "dev_editor_menu": (["tools/verify_dev_editor_menu.tscn"], r"^RESULT: PASS$"),
}
runner.VISIBLE_ONLY_CHECKS = {"ui41_editors", "ui41_filters", "ui41_render", "ui42", "ui43", "ui44"}
runner.BUNDLED_MOD_CHECKS = set(runner.CHECKS) - {"ui_polish"}
if __name__=="__main__":raise SystemExit(runner.main())

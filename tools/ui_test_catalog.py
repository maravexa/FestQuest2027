#!/usr/bin/env python3
"""Generate the Testing Editor's complete runner catalogue without executing runner modules."""
from __future__ import annotations
import argparse, ast, hashlib, json
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
RUNNERS = {"tcg": "tools/run_tcg_contract_checks.py", "td": "tools/run_td_contract_checks.py", "ui": "tools/run_ui_contract_checks.py"}
OUTPUT = ROOT / "shared/ui/testing_editor/catalog.json"

def checks_for(path: Path) -> dict:
    for node in ast.parse(path.read_text()).body:
        if isinstance(node, ast.AnnAssign) and isinstance(node.target, ast.Name) and node.target.id == "CHECKS":
            return ast.literal_eval(node.value)
        if isinstance(node, ast.Assign) and any((isinstance(t, ast.Attribute) and t.attr == "CHECKS") or (isinstance(t, ast.Name) and t.id == "CHECKS") for t in node.targets):
            return ast.literal_eval(node.value)
    raise ValueError(f"No literal CHECKS catalogue in {path}")

def visible_only_for(path: Path) -> set[str]:
    for node in ast.parse(path.read_text()).body:
        targets = node.targets if isinstance(node, ast.Assign) else ([node.target] if isinstance(node, ast.AnnAssign) else [])
        if any((isinstance(t, ast.Attribute) and t.attr == "VISIBLE_ONLY_CHECKS") or
               (isinstance(t, ast.Name) and t.id == "VISIBLE_ONLY_CHECKS") for t in targets):
            return set(ast.literal_eval(node.value))
    return set()

def group_for(name: str) -> str:
    if any(word in name for word in ("editor", "modpack", "mod_hierarchy", "asset_picker", "card_skin", "mod_extension")):
        return "Editors and mods"
    if any(word in name for word in ("ui", "menu", "button", "audio", "hover", "inspection", "presentation", "dropdown", "preview", "text", "device", "android", "bars", "help", "filter_chip", "layout", "particle")):
        return "UI and input"
    if any(word in name for word in ("campaign", "reward", "tournament", "oracle", "tutorial", "quest", "score", "lesson")):
        return "Campaign and rewards"
    if any(word in name for word in ("recover", "restart", "checkpoint", "journal", "save", "transaction", "profile", "session", "compatibility")):
        return "Persistence and lifecycle"
    return "Rules and other contracts"

def catalogue() -> dict:
    runners, entries = {}, []
    for runner, relative in RUNNERS.items():
        path = ROOT / relative
        runners[runner] = {"path":relative,"sha256":hashlib.sha256(path.read_bytes()).hexdigest()}
        for name, (commands, marker) in checks_for(path).items():
            stages = commands if commands and isinstance(commands[0], list) else [commands]
            tags = "Buttons Battle Radio reward contexts" if name == "action_ui_context" else ""
            entries.append({"id":f"{runner}:{name}","runner":runner,"selector":name,
                            "label":name.replace("_", " ").capitalize(),"group":group_for(name),
                            "stages":stages,"marker":marker,"tags":tags,
                            "requires_visible":name in visible_only_for(path),
                            "scene_stages":sum(any(str(a).endswith(".tscn") for a in stage) for stage in stages)})
    for entry in entries:
        if entry["selector"] in ("elements_s25_quanta", "elements_s25_refinement", "elements_s25_runtime", "elements_s25_collection", "elements_s25_match", "elements_s25_session", "elements_s25_restart", "elements_s25_player", "elements_s25_flow", "elements_s25_account", "elements_s25_transport", "elements_s25_rendered", "elements_s25_admission"):
            entry["prerequisites"] = "Requires build_s25_native.py and the retained Original engine on this platform. Sealed S25 uses its own checksum-named adapter; this is not physical Android acceptance."
        if entry["selector"] == "elements_s25_native":
            entry["prerequisites"] = "Requires an isolated native build with build_native.py --s25-development. Development binaries cannot be exported."
    return {"version":1,"runners":runners,"entries":entries,
            "conditions":"Linux source checkout; separate processes; disposable profiles per check; restart stages share their check profile. Fixtures choose sizes, input and timing. Some logic checks have no visual UI. Visible runs use compatibility rendering and Dummy audio."}

def main() -> int:
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument("--check",action="store_true");args=parser.parse_args()
    expected=json.dumps(catalogue(),indent=2)+"\n"
    if args.check:
        if not OUTPUT.is_file() or OUTPUT.read_text()!=expected:
            print("Testing Editor catalogue is stale; run python3 tools/ui_test_catalog.py");return 1
    else:
        OUTPUT.parent.mkdir(parents=True,exist_ok=True);OUTPUT.write_text(expected)
    print(f"Testing Editor catalogue: {len(catalogue()['entries'])} selectors");return 0
if __name__=="__main__":raise SystemExit(main())

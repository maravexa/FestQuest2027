#!/usr/bin/env python3
"""Own one isolated, cancellable Testing Editor playlist; never execute a shell command."""
from __future__ import annotations
import argparse, json, os, signal, subprocess, sys, time
from pathlib import Path
from ui_test_catalog import ROOT, RUNNERS, catalogue

def atomic_json(path: Path, data: dict) -> None:
    staging=path.with_suffix(".tmp");staging.write_text(json.dumps(data,indent=2)+"\n");staging.replace(path)

def run(ids: list[str], godot: str, output: Path, visible: bool) -> int:
    if not sys.platform.startswith("linux"):raise ValueError("Linux XDG isolation is required")
    output=output.resolve()
    if output==ROOT or ROOT in output.parents:raise ValueError("Evidence must be outside the source checkout")
    cat=catalogue();entries={e["id"]:e for e in cat["entries"]}
    if not ids or len(set(ids))!=len(ids) or any(i not in entries for i in ids):raise ValueError("Unknown, empty or duplicate check selection")
    if not visible and any(entries[i]["requires_visible"] for i in ids):raise ValueError("Selected fixture requires a visible window")
    if not Path(godot).is_file():raise ValueError("Godot must be an existing executable")
    pinned=(ROOT/".godot-version").read_text().strip()
    version=subprocess.check_output([godot,"--version"],text=True,timeout=15).strip()
    if version!=pinned and not version.startswith(pinned+"."):raise ValueError(f"Pinned Godot {pinned} is required; found {version}")
    output.mkdir(parents=True,exist_ok=False)
    state={"version":1,"engine":version,"status":"running","visible":visible,"audio":"Dummy" if visible else "runner default",
           "conditions":cat["conditions"],"selection":ids,"entries":[],"current":"","log":""}
    state_path=output/"playlist.json";stop=output.parent/(output.name+".stop");atomic_json(state_path,state)
    interrupted=False
    def on_signal(_signum, _frame):
        nonlocal interrupted
        interrupted=True
    previous={sig:signal.signal(sig,on_signal) for sig in (signal.SIGTERM,signal.SIGINT)}
    try:
        for index, identity in enumerate(ids):
            if interrupted or stop.exists():state["status"]="cancelled";break
            item=entries[identity];evidence=output/f"{index:03d}-{item['runner']}-{item['selector']}"
            transcript=output/f"{index:03d}-runner.log"
            state.update(current=identity,log=str(transcript),fixture_log=str(evidence/item["selector"]/"output.log"));atomic_json(state_path,state)
            command=[sys.executable,str(ROOT/RUNNERS[item["runner"]]),"--godot",godot,"--checks",item["selector"],"--output",str(evidence)]
            if visible:command.append("--visible")
            env=os.environ.copy()
            # Capture outputs belong to this run, regardless of a host shell's older capture paths.
            env.pop("PARITY_PCM_DIR",None);env.pop("TCG_CONFORMANCE_CAPTURE_DIR",None)
            with transcript.open("w") as stream:
                process=subprocess.Popen(command,cwd=ROOT,env=env,stdout=stream,stderr=subprocess.STDOUT,start_new_session=True)
                while process.poll() is None:
                    if interrupted or stop.exists():
                        # This process group belongs only to the runner and its child Godot stages.
                        try:os.killpg(process.pid,signal.SIGTERM)
                        except ProcessLookupError:pass
                        try:process.wait(timeout=5)
                        except subprocess.TimeoutExpired:
                            try:os.killpg(process.pid,signal.SIGKILL)
                            except ProcessLookupError:pass
                            process.wait()
                        state["status"]="cancelled";break
                    time.sleep(.1)
            report_path=evidence/"results.json"
            report=json.loads(report_path.read_text()) if report_path.is_file() else {}
            passed=process.returncode==0 and report.get("pass") is True
            state["entries"].append({"id":identity,"status":"cancelled" if state["status"]=="cancelled" else "pass" if passed else "fail",
                                    "returncode":process.returncode,"evidence":str(evidence),"report":report})
            atomic_json(state_path,state)
            if state["status"]=="cancelled":break
        if state["status"]!="cancelled":state["status"]="pass" if all(e["status"]=="pass" for e in state["entries"]) else "fail"
    except Exception as error:
        state.update(status="fail",error=str(error))
    finally:
        state["current"]="";atomic_json(state_path,state)
        for sig,handler in previous.items():signal.signal(sig,handler)
    return 0 if state["status"]=="pass" else 130 if state["status"]=="cancelled" else 1

def main() -> int:
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument("--godot",required=True);parser.add_argument("--output",required=True,type=Path)
    parser.add_argument("--checks",nargs="+",required=True);parser.add_argument("--headless",action="store_true");args=parser.parse_args()
    try:return run(args.checks,args.godot,args.output,not args.headless)
    except (ValueError,OSError) as error:parser.error(str(error))
if __name__=="__main__":raise SystemExit(main())

#!/usr/bin/env python3
"""Resumable local and SSH coordinator for the Icons TCG simulator.

The public workflow is deliberately small::

    tcg_sweep.py plan RUN_DIR [simulation options]
    tcg_sweep.py run RUN_DIR [--workers N] [--inventory hosts.json]
    tcg_sweep.py status RUN_DIR [--json]
    tcg_sweep.py resume RUN_DIR [run options]
    tcg_sweep.py verify RUN_DIR [--inventory hosts.json]

``plan`` writes an immutable manifest. Runtime state lives separately in ``status.json``;
completed task artifacts are gzip-compressed, checksummed, and atomically promoted. SSH hosts are
expected to contain an already-synchronized checkout. A run refuses to start when a participating
checkout's revision, relevant-content fingerprint, or Godot version differs from the manifest.
"""

from __future__ import annotations

import argparse
import collections
import concurrent.futures
import datetime as dt
import gzip
import hashlib
import json
import os
import re
import signal
import shlex
import shutil
import subprocess
import sys
import threading
import time
from pathlib import Path
from typing import Any, Callable


REPO = Path(__file__).resolve().parents[2]
SIM = "tools/tcg_sim/sim_matches.gd"
MANIFEST_SCHEMA = "festquest.tcg-sweep-manifest/v1"
STATUS_SCHEMA = "festquest.tcg-sweep-status/v1"
RESULT_SCHEMA_VERSION = 1
FINGERPRINT_ROOTS = (
    "project.godot", SIM, "tools/tcg_sim/tcg_sweep.py",
    "autoloads", "core", "icons_tcg", "shared",
)
RUN_ID_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_.-]{0,95}$")
PRINT_LOCK = threading.Lock()
PROCESS_LOCK = threading.Lock()
ACTIVE_PROCESSES: set[subprocess.Popen] = set()


SWEEP_PRESETS = {
    "Standard": ("standard", "res://shared/data/decks/exotic/"),
    # The XL pool includes duo and rainbow decks, which require the permissive mixed-pool mode.
    "XL": ("rainbow", ",".join("res://shared/data/decks/xl/" + family + "/"
                                for family in ("pillarmax", "mono_duo", "mono_trio", "duo", "rainbow"))),
    "XL_AllSeasons": ("rainbow", ",".join("res://shared/data/decks/xl/" + family + "/"
                                           for family in ("pillarmax", "mono_duo", "mono_trio", "duo", "rainbow"))
                      + ",res://shared/data/decks/s26/exotic/redfang_armada/"),
    "Standard_AllSeasons": ("standard", "res://shared/data/decks/exotic/,"
                            "res://shared/data/decks/s26/exotic/redfang_armada/"),
}


class SweepError(RuntimeError):
    pass


def utc_now() -> str:
    return dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z")


def canonical_bytes(value: Any) -> bytes:
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode()


def digest(value: Any) -> str:
    return hashlib.sha256(canonical_bytes(value)).hexdigest()


def atomic_json(path: Path, value: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_name(
        f".{path.name}.{os.getpid()}.{threading.get_ident()}.tmp")
    with temporary.open("w", encoding="utf-8") as handle:
        json.dump(value, handle, indent=2, sort_keys=True)
        handle.write("\n")
        handle.flush()
        os.fsync(handle.fileno())
    os.replace(temporary, path)


def atomic_text(path: Path, value: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_name(
        f".{path.name}.{os.getpid()}.{threading.get_ident()}.tmp")
    with temporary.open("w", encoding="ascii") as handle:
        handle.write(value)
        handle.flush()
        os.fsync(handle.fileno())
    os.replace(temporary, path)


def sha256_file(path: Path) -> str:
    checksum = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            checksum.update(chunk)
    return checksum.hexdigest()


def run_capture(command: list[str], cwd: Path = REPO) -> str:
    try:
        result = subprocess.run(command, cwd=cwd, check=True, text=True, capture_output=True)
    except (OSError, subprocess.CalledProcessError) as exc:
        detail = getattr(exc, "stderr", "") or getattr(exc, "stdout", "") or str(exc)
        raise SweepError(f"command failed: {shlex.join(command)}: {detail.strip()}") from exc
    return result.stdout.strip()


def source_revision(repo: Path = REPO) -> str:
    return run_capture(["git", "rev-parse", "HEAD"], repo)


def relevant_files(repo: Path = REPO) -> list[Path]:
    command = ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--"]
    command.extend(FINGERPRINT_ROOTS)
    try:
        raw = subprocess.run(command, cwd=repo, check=True, capture_output=True).stdout
    except (OSError, subprocess.CalledProcessError) as exc:
        raise SweepError(f"cannot enumerate simulation inputs: {exc}") from exc
    paths = []
    for encoded in raw.split(b"\0"):
        if not encoded:
            continue
        path = repo / os.fsdecode(encoded)
        if path.is_file() or path.is_symlink():
            paths.append(path)
    return sorted(paths, key=lambda path: path.relative_to(repo).as_posix())


def content_fingerprint(repo: Path = REPO) -> str:
    checksum = hashlib.sha256()
    for path in relevant_files(repo):
        relative = path.relative_to(repo).as_posix().encode()
        checksum.update(len(relative).to_bytes(4, "big"))
        checksum.update(relative)
        if path.is_symlink():
            payload = os.readlink(path).encode()
        else:
            payload = path.read_bytes()
        checksum.update(len(payload).to_bytes(8, "big"))
        checksum.update(payload)
    return checksum.hexdigest()


def godot_version(godot: str = "godot", repo: Path = REPO) -> str:
    return run_capture([godot, "--version"], repo).splitlines()[0].strip()


def executable_sha256(executable: str, repo: Path = REPO) -> str:
    resolved = shutil.which(executable)
    if resolved is None:
        candidate = (repo / executable).resolve()
        resolved = str(candidate) if candidate.is_file() else None
    if resolved is None:
        raise SweepError(f"executable not found: {executable}")
    return sha256_file(Path(resolved).resolve())


def fingerprint(godot: str = "godot", repo: Path = REPO) -> dict[str, str]:
    return {
        "source_revision": source_revision(repo),
        "content_fingerprint": content_fingerprint(repo),
        "godot_version": godot_version(godot, repo),
        "godot_sha256": executable_sha256(godot, repo),
    }


def manifest_path(run_dir: Path) -> Path:
    return run_dir / "manifest.json"


def status_path(run_dir: Path) -> Path:
    return run_dir / "status.json"


def load_json(path: Path) -> Any:
    try:
        with path.open(encoding="utf-8") as handle:
            return json.load(handle)
    except (OSError, json.JSONDecodeError) as exc:
        raise SweepError(f"cannot read {path}: {exc}") from exc


def load_manifest(run_dir: Path) -> dict[str, Any]:
    manifest = load_json(manifest_path(run_dir))
    if manifest.get("schema") != MANIFEST_SCHEMA:
        raise SweepError(f"unsupported manifest schema: {manifest.get('schema')!r}")
    claimed = manifest.get("manifest_id")
    unsigned = {key: value for key, value in manifest.items() if key != "manifest_id"}
    if claimed != digest(unsigned):
        raise SweepError("manifest_id does not match manifest contents; the plan was modified")
    return manifest


def expected_pair_indices(repo: Path, sim: dict[str, Any]) -> tuple[list[int] | None, int | None]:
    names: list[str] = []
    resource_dirs = sim["decks"].split(",")
    for resource_dir in resource_dirs:
        if not resource_dir.startswith("res://"):
            return None, None
        directory = repo / resource_dir.removeprefix("res://")
        if not directory.is_dir():
            return None, None
        stems = sorted(path.stem for path in directory.iterdir() if path.suffix == ".tres")
        prefix = Path(resource_dir.rstrip("/")).name
        names.extend(f"{prefix}/{stem}" if len(resource_dirs) > 1 else stem for stem in stems)
    deck_count = len(names)
    filters = set(sim.get("filter_decks", []))
    mirror = sim.get("mirror") or sim.get("selftest")
    indices = []
    for player, player_name in enumerate(names):
        for opponent, opponent_name in enumerate(names):
            if mirror and player != opponent:
                continue
            if filters and player_name not in filters and opponent_name not in filters:
                continue
            indices.append(player * deck_count + opponent)
    return indices, deck_count


def expected_pair_count(repo: Path, sim: dict[str, Any]) -> tuple[int | None, int | None]:
    indices, deck_count = expected_pair_indices(repo, sim)
    return (len(indices) if indices is not None else None), deck_count


def initial_status(manifest: dict[str, Any]) -> dict[str, Any]:
    return {
        "schema": STATUS_SCHEMA,
        "run_id": manifest["run_id"],
        "manifest_id": manifest["manifest_id"],
        "phase": "planned",
        "created_at": utc_now(),
        "updated_at": utc_now(),
        "started_at": None,
        "finished_at": None,
        "finished_epoch": None,
        "tasks": {
            task["task_id"]: {
                "state": "pending", "attempts": 0, "host": None, "error": None,
                "progress": {}, "artifact": None,
            }
            for task in manifest["tasks"]
        },
        "summary": {},
    }


def load_status(run_dir: Path, manifest: dict[str, Any]) -> dict[str, Any]:
    path = status_path(run_dir)
    status = load_json(path) if path.exists() else initial_status(manifest)
    if status.get("schema") != STATUS_SCHEMA or status.get("manifest_id") != manifest["manifest_id"]:
        raise SweepError("status.json does not belong to this manifest")
    expected = {task["task_id"] for task in manifest["tasks"]}
    if set(status.get("tasks", {})) != expected:
        raise SweepError("status task set does not match the manifest")
    return status


def update_summary(status: dict[str, Any], manifest: dict[str, Any]) -> None:
    counts = collections.Counter(task["state"] for task in status["tasks"].values())
    games_per_pair = manifest["simulation"]["games"]
    pairs_total = manifest.get("expected_pairs")
    expected_matches = pairs_total * games_per_pair if pairs_total is not None else None
    observed = 0
    for task in status["tasks"].values():
        progress = task.get("progress") or {}
        matches = progress.get("matches_completed", progress.get("games_completed", 0))
        if isinstance(matches, (int, float)):
            if task["state"] != "complete":
                observed += int(matches)
        if task["state"] == "complete":
            artifact = task.get("artifact") or {}
            observed += int(artifact.get("games", matches or 0))
    elapsed = 0.0
    if status.get("started_epoch"):
        endpoint = status.get("finished_epoch") or time.time()
        elapsed = max(0.0, float(endpoint) - float(status["started_epoch"]))
    live_rate = sum(
        float((task.get("progress") or {}).get("rate_matches_per_sec", 0) or 0)
        for task in status["tasks"].values() if task["state"] == "running"
    )
    rate = live_rate if live_rate > 0 else (observed / elapsed if elapsed and observed else 0.0)
    eta = ((expected_matches - observed) / rate
           if expected_matches is not None and rate > 0 and observed <= expected_matches else None)
    status["summary"] = {
        "tasks_total": len(status["tasks"]),
        "tasks_by_state": dict(sorted(counts.items())),
        "matches_completed": observed,
        "matches_total": expected_matches,
        "matches_per_second": round(rate, 3),
        "eta_seconds": round(eta, 1) if eta is not None else None,
    }
    status["updated_at"] = utc_now()


def save_status(run_dir: Path, status: dict[str, Any], manifest: dict[str, Any]) -> None:
    update_summary(status, manifest)
    atomic_json(status_path(run_dir), status)


def simulation_from_args(args: argparse.Namespace) -> dict[str, Any]:
    preset = getattr(args, "preset", None)
    if preset:
        args.deck_mode, args.decks = SWEEP_PRESETS[preset]
    deck_dirs = [part if part.endswith("/") else part + "/"
                 for part in args.decks.split(",") if part]
    return {
        "decks": ",".join(deck_dirs),
        "games": args.games,
        "seed": args.seed,
        "tier": args.tier,
        "tier_p1": args.tier_p1,
        "tier_p2": args.tier_p2,
        "features_p1": args.features_p1,
        "features_p2": args.features_p2,
        "deck_mode": args.deck_mode,
        "rules": args.rules,
        "filter_decks": [part for part in args.filter_decks.split(",") if part],
        "mirror": args.mirror,
        "selftest": args.selftest,
        "telemetry_profile": args.telemetry_profile,
        "progress_interval_ms": args.progress_interval_ms,
        "match_log": args.match_log,
        "events_sample": args.events_sample,
        "extra_args": args.extra_arg,
    }


def command_plan(args: argparse.Namespace) -> None:
    run_dir = args.run_dir.resolve()
    run_id = args.run_id or run_dir.name
    if not RUN_ID_RE.fullmatch(run_id):
        raise SweepError("run id must contain only letters, numbers, '.', '_' and '-' (max 96)")
    if args.tasks < 1:
        raise SweepError("--tasks must be positive")
    if args.games < 1:
        raise SweepError("--games must be positive")
    if args.events_sample < 0:
        raise SweepError("--events-sample cannot be negative")
    if args.progress_interval_ms < 100:
        raise SweepError("--progress-interval-ms must be at least 100")
    if args.telemetry_profile == "events" and args.events_sample < 1:
        raise SweepError("events telemetry requires --events-sample greater than zero")
    if args.selftest and args.tasks != 1:
        raise SweepError("selftest is a single-task validation; use --tasks 1")
    protected = (
        "--out=", "--decks=", "--games=", "--seed=", "--shard=", "--shards=",
        "--run-id=", "--manifest-id=", "--config-id=", "--task-id=", "--task-attempt=",
        "--worker-id=",
        "--source-revision=", "--content-fingerprint=", "--telemetry-profile=",
        "--progress-interval-ms=", "--tier=", "--tier-p1=", "--tier-p2=",
        "--features-p1=", "--features-p2=", "--deck-mode=", "--rules=",
        "--filter-decks=", "--match-log=", "--events-out=", "--events-sample=",
    )
    reserved_flags = {"--no-mods", "--progress", "--progress-json", "--mirror", "--selftest"}
    conflicting = [value for value in args.extra_arg
                   if value.startswith(protected) or value in reserved_flags]
    if conflicting:
        raise SweepError(f"--extra-arg cannot override coordinator fields: {conflicting[0]}")
    if manifest_path(run_dir).exists() or status_path(run_dir).exists():
        raise SweepError(f"{run_dir} already contains a sweep plan")
    if run_dir.exists() and not run_dir.is_dir():
        raise SweepError(f"{run_dir} is not a directory")
    if run_dir.exists() and any(run_dir.iterdir()):
        raise SweepError(f"{run_dir} must be empty before planning a sweep")
    sim = simulation_from_args(args)
    identity = fingerprint(args.godot)
    config_id = digest(sim)
    pair_indices, deck_count = expected_pair_indices(REPO, sim)
    pairs = len(pair_indices) if pair_indices is not None else None
    manifest: dict[str, Any] = {
        "schema": MANIFEST_SCHEMA,
        "run_id": run_id,
        "created_at": utc_now(),
        "source": identity,
        "simulation": sim,
        "config_id": config_id,
        "task_count": args.tasks,
        "expected_pairs": pairs,
        "expected_pair_indices": pair_indices,
        "deck_count": deck_count,
        "tasks": [
            {"task_id": f"shard-{index:05d}", "shard": index, "shards": args.tasks}
            for index in range(args.tasks)
        ],
    }
    manifest["manifest_id"] = digest(manifest)
    run_dir.mkdir(parents=True, exist_ok=True)
    (run_dir / "results").mkdir()
    (run_dir / "logs").mkdir()
    atomic_json(manifest_path(run_dir), manifest)
    status = initial_status(manifest)
    save_status(run_dir, status, manifest)
    print(f"planned {args.tasks} tasks in {run_dir}")
    print(f"run_id={run_id} config_id={config_id} manifest_id={manifest['manifest_id']}")
    if pairs is not None:
        print(f"expected {pairs:,} ordered pairs / {pairs * sim['games']:,} matches")


def parse_inventory(path: Path | None) -> list[dict[str, Any]]:
    if path is None:
        return [{"name": "local", "transport": "local", "slots": os.cpu_count() or 1,
                 "repo": str(REPO), "godot": "godot", "python": sys.executable}]
    blob = load_json(path)
    hosts = blob.get("hosts") if isinstance(blob, dict) else None
    if not isinstance(hosts, list) or not hosts:
        raise SweepError("inventory must contain a non-empty 'hosts' list")
    names = set()
    normalized = []
    for raw in hosts:
        host = dict(raw)
        name = host.get("name")
        if not isinstance(name, str) or not RUN_ID_RE.fullmatch(name) or name in names:
            raise SweepError(f"invalid or duplicate inventory host name: {name!r}")
        names.add(name)
        transport = host.get("transport", "ssh" if host.get("ssh") else "local")
        if transport not in ("local", "ssh"):
            raise SweepError(f"host {name}: transport must be local or ssh")
        slots = host.get("slots", 1)
        if not isinstance(slots, int) or slots < 1:
            raise SweepError(f"host {name}: slots must be a positive integer")
        host.update({"transport": transport, "slots": slots})
        host.setdefault("godot", "godot")
        host.setdefault("python", "python3" if transport == "ssh" else sys.executable)
        host.setdefault("repo", str(REPO))
        host.setdefault("ssh_args", [])
        host.setdefault("scp_args", [])
        if transport == "ssh" and not host.get("ssh"):
            raise SweepError(f"host {name}: ssh target is required")
        if not isinstance(host["ssh_args"], list) or not all(isinstance(x, str) for x in host["ssh_args"]):
            raise SweepError(f"host {name}: ssh_args must be a list of strings")
        if not isinstance(host["scp_args"], list) or not all(isinstance(x, str) for x in host["scp_args"]):
            raise SweepError(f"host {name}: scp_args must be a list of strings")
        normalized.append(host)
    return normalized


def remote_command(host: dict[str, Any], argv: list[str]) -> list[str]:
    command = "cd %s && %s" % (
        shlex.quote(host["repo"]), " ".join(shlex.quote(item) for item in argv),
    )
    return ["ssh", *host["ssh_args"], host["ssh"], command]


def preflight_host(host: dict[str, Any], expected: dict[str, str]) -> None:
    if host["transport"] == "local":
        actual = fingerprint(host["godot"], Path(host["repo"]))
    else:
        tool = "tools/tcg_sim/tcg_sweep.py"
        command = remote_command(host, [host["python"], tool, "fingerprint", "--json",
                                        "--godot", host["godot"]])
        try:
            actual = json.loads(run_capture(command, REPO))
        except json.JSONDecodeError as exc:
            raise SweepError(f"host {host['name']}: invalid fingerprint response") from exc
    differences = [key for key, value in expected.items() if actual.get(key) != value]
    if differences:
        raise SweepError(f"host {host['name']} failed preflight: {', '.join(differences)} differ")


def prepare_remote(host: dict[str, Any], manifest: dict[str, Any], local_manifest: Path) -> Path:
    remote_dir = Path(host["repo"]) / "tools/tcg_sim/out/sweeps" / manifest["run_id"]
    mkdir = remote_command(host, ["mkdir", "-p", str(remote_dir / "results"),
                                  str(remote_dir / "logs"), str(remote_dir / ".work")])
    run_capture(mkdir)
    destination = f"{host['ssh']}:{remote_dir}/manifest.json"
    run_capture(["scp", *host["scp_args"], str(local_manifest), destination])
    return remote_dir


def parse_progress_line(line: str) -> dict[str, Any] | None:
    stripped = line.strip()
    candidates = [stripped]
    for marker in ("TCG_PROGRESS ", "tcg_progress: ", "sim_progress: "):
        if marker in stripped:
            candidates.insert(0, stripped.split(marker, 1)[1])
    for candidate in candidates:
        if not candidate.startswith("{"):
            continue
        try:
            value = json.loads(candidate)
        except json.JSONDecodeError:
            continue
        if isinstance(value, dict):
            return value
    return None


def stream_process(command: list[str], log_path: Path,
                   event_callback: Callable[[dict[str, Any]], None]) -> tuple[int, str]:
    log_path.parent.mkdir(parents=True, exist_ok=True)
    tail: collections.deque[str] = collections.deque(maxlen=20)
    try:
        with log_path.open("w", encoding="utf-8") as log:
            process = subprocess.Popen(
                command, cwd=REPO, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                text=True, bufsize=1,
            )
            with PROCESS_LOCK:
                ACTIVE_PROCESSES.add(process)
            assert process.stdout is not None
            try:
                for line in process.stdout:
                    log.write(line)
                    log.flush()
                    tail.append(line.rstrip())
                    event = parse_progress_line(line)
                    if event is not None:
                        event_callback(event)
                return process.wait(), "\n".join(tail)
            finally:
                with PROCESS_LOCK:
                    ACTIVE_PROCESSES.discard(process)
    except OSError as exc:
        return 127, str(exc)


def terminate_owned_processes() -> None:
    with PROCESS_LOCK:
        processes = list(ACTIVE_PROCESSES)
    for process in processes:
        if process.poll() is None:
            process.terminate()
    deadline = time.monotonic() + 5.0
    for process in processes:
        if process.poll() is not None:
            continue
        try:
            process.wait(timeout=max(0.0, deadline - time.monotonic()))
        except subprocess.TimeoutExpired:
            process.kill()


def sim_arguments(manifest: dict[str, Any], task: dict[str, Any], attempt: int,
                  output: Path, match_log: Path | None, events_out: Path | None,
                  worker_id: str) -> list[str]:
    sim = manifest["simulation"]
    args = [
        "--no-mods", f"--decks={sim['decks']}", f"--games={sim['games']}",
        f"--seed={sim['seed']}", f"--shard={task['shard']}", f"--shards={task['shards']}",
        f"--out={output}", f"--tier={sim['tier']}",
        f"--features-p1={sim['features_p1']}", f"--features-p2={sim['features_p2']}",
        f"--deck-mode={sim['deck_mode']}", f"--rules={sim['rules']}",
        f"--telemetry-profile={sim['telemetry_profile']}", "--progress-json",
        f"--run-id={manifest['run_id']}", f"--manifest-id={manifest['manifest_id']}",
        f"--config-id={manifest['config_id']}",
        f"--task-id={task['task_id']}", f"--task-attempt={attempt}",
        f"--worker-id={worker_id}",
        f"--source-revision={manifest['source']['source_revision']}",
        f"--content-fingerprint={manifest['source']['content_fingerprint']}",
        f"--progress-interval-ms={sim['progress_interval_ms']}",
    ]
    if sim["tier_p1"] is not None:
        args.append(f"--tier-p1={sim['tier_p1']}")
    if sim["tier_p2"] is not None:
        args.append(f"--tier-p2={sim['tier_p2']}")
    if sim["filter_decks"]:
        args.append("--filter-decks=" + ",".join(sim["filter_decks"]))
    if sim["mirror"]:
        args.append("--mirror")
    if sim["selftest"]:
        args.append("--selftest")
    if match_log is not None:
        args.append(f"--match-log={match_log}")
    if events_out is not None:
        args.extend((f"--events-out={events_out}", f"--events-sample={sim['events_sample']}"))
    args.extend(sim["extra_args"])
    return args


def validate_result(path: Path, manifest: dict[str, Any], task: dict[str, Any]) -> dict[str, Any]:
    opener = gzip.open if path.suffix == ".gz" else open
    try:
        with opener(path, "rt", encoding="utf-8") as handle:
            blob = json.load(handle)
    except (OSError, json.JSONDecodeError) as exc:
        raise SweepError(f"invalid result {path}: {exc}") from exc
    meta = blob.get("meta")
    run = blob.get("run")
    task_meta = blob.get("task")
    pairs = blob.get("pairs")
    if (blob.get("schema_version") != RESULT_SCHEMA_VERSION or not isinstance(run, dict)
            or not isinstance(task_meta, dict) or not isinstance(meta, dict)
            or not isinstance(pairs, list)):
        raise SweepError(f"invalid result shape: {path}")
    if not isinstance(task_meta.get("host"), str) or not task_meta["host"]:
        raise SweepError(f"result has no worker identity: {path}")
    if not isinstance(task_meta.get("attempt"), int) or task_meta["attempt"] < 1:
        raise SweepError(f"result has invalid task attempt: {path}")
    expected = {
        "run.id": (run.get("id"), manifest["run_id"]),
        "run.manifest_id": (run.get("manifest_id"), manifest["manifest_id"]),
        "run.config_id": (run.get("config_id"), manifest["config_id"]),
        "run.source_revision": (
            run.get("source_revision"), manifest["source"]["source_revision"]),
        "run.content_fingerprint": (
            run.get("content_fingerprint"), manifest["source"]["content_fingerprint"]),
        "task.id": (task_meta.get("id"), task["task_id"]),
        "task.shard": (task_meta.get("shard"), task["shard"]),
        "task.shards": (task_meta.get("shards"), task["shards"]),
        "meta.shard": (meta.get("shard"), task["shard"]),
        "meta.shards": (meta.get("shards"), task["shards"]),
        "meta.deck_dir": (meta.get("deck_dir"), manifest["simulation"]["decks"]),
        "meta.games_per_pair": (meta.get("games_per_pair"), manifest["simulation"]["games"]),
        "meta.base_seed": (meta.get("base_seed"), manifest["simulation"]["seed"]),
        "meta.difficulty_tier": (meta.get("difficulty_tier"), manifest["simulation"]["tier"]),
        "meta.tier_p1": (meta.get("tier_p1"), manifest["simulation"]["tier_p1"]
                         or manifest["simulation"]["tier"]),
        "meta.tier_p2": (meta.get("tier_p2"), manifest["simulation"]["tier_p2"]
                         or manifest["simulation"]["tier"]),
        "meta.features_p1": (meta.get("features_p1"), manifest["simulation"]["features_p1"]),
        "meta.features_p2": (meta.get("features_p2"), manifest["simulation"]["features_p2"]),
        "meta.rules_path": (meta.get("rules_path"), manifest["simulation"]["rules"]),
        "meta.mirror_only": (meta.get("mirror_only"),
                             manifest["simulation"]["mirror"] or manifest["simulation"]["selftest"]),
        "meta.filter_decks": (meta.get("filter_decks"), manifest["simulation"]["filter_decks"]),
    }
    mismatches = [key for key, (actual, wanted) in expected.items() if actual != wanted]
    if mismatches:
        raise SweepError(f"result provenance mismatch ({', '.join(mismatches)}): {path}")
    if meta.get("telemetry_profile") != manifest["simulation"]["telemetry_profile"]:
        raise SweepError(f"result telemetry profile mismatch: {path}")
    pair_indices = [row.get("pair_index") for row in pairs if isinstance(row, dict)]
    if len(pair_indices) != len(pairs) or len(set(pair_indices)) != len(pair_indices):
        raise SweepError(f"result contains invalid or duplicate pair indices: {path}")
    if any(not isinstance(index, int) or index < 0 for index in pair_indices):
        raise SweepError(f"result contains invalid pair index: {path}")
    expected_games = manifest["simulation"]["games"]
    if any(row.get("games") != expected_games for row in pairs):
        raise SweepError(f"result contains incomplete pair games: {path}")
    if meta.get("pairs_played") != len(pairs):
        raise SweepError(f"result pair count disagrees with metadata: {path}")
    planned_indices = manifest.get("expected_pair_indices")
    if planned_indices is not None:
        expected_for_task = set(planned_indices[task["shard"]::task["shards"]])
        actual_for_task = set(pair_indices)
        if actual_for_task != expected_for_task:
            missing = sorted(expected_for_task - actual_for_task)
            extra = sorted(actual_for_task - expected_for_task)
            raise SweepError(
                f"result pair ownership mismatch (missing={missing[:10]}, extra={extra[:10]}): "
                f"{path}"
            )
    games = sum(int(row.get("games", 0)) for row in pairs)
    return {"pairs": len(pairs), "games": games, "meta": meta}


def compress_atomic(source: Path, destination: Path) -> str:
    destination.parent.mkdir(parents=True, exist_ok=True)
    temporary = destination.with_name(f".{destination.name}.{os.getpid()}.tmp")
    with source.open("rb") as incoming, temporary.open("wb") as raw:
        with gzip.GzipFile(filename="", mode="wb", compresslevel=3, fileobj=raw, mtime=0) as zipped:
            shutil.copyfileobj(incoming, zipped, length=1024 * 1024)
        raw.flush()
        os.fsync(raw.fileno())
    os.replace(temporary, destination)
    checksum = sha256_file(destination)
    checksum_path = destination.with_suffix(destination.suffix + ".sha256")
    atomic_text(checksum_path, f"{checksum}  {destination.name}\n")
    return checksum


def artifact_paths(run_dir: Path, task_id: str) -> tuple[Path, Path]:
    artifact = run_dir / "results" / f"{task_id}.json.gz"
    return artifact, artifact.with_suffix(artifact.suffix + ".sha256")


def command_worker(args: argparse.Namespace) -> None:
    def stop_worker(_signum: int, _frame: Any) -> None:
        terminate_owned_processes()
        raise SweepError("worker interrupted")

    signal.signal(signal.SIGTERM, stop_worker)
    signal.signal(signal.SIGINT, stop_worker)
    run_dir = args.manifest.resolve().parent
    manifest = load_manifest(run_dir)
    tasks = {task["task_id"]: task for task in manifest["tasks"]}
    if args.task_id not in tasks:
        raise SweepError(f"unknown task: {args.task_id}")
    task = tasks[args.task_id]
    work = run_dir / ".work"
    work.mkdir(parents=True, exist_ok=True)
    raw = work / f"{args.task_id}.a{args.attempt}.json"
    match_log = work / f"matches.{args.task_id}.jsonl" if manifest["simulation"]["match_log"] else None
    events = (work / f"events.{args.task_id}.jsonl"
              if manifest["simulation"]["events_sample"] > 0 else None)
    godot_log = run_dir / "logs" / f"godot.{args.task_id}.a{args.attempt}.log"
    command = [args.godot, "--headless", "--log-file", str(godot_log), "--script", SIM, "--"]
    command.extend(sim_arguments(
        manifest, task, args.attempt, raw, match_log, events, args.worker_name))
    returncode, tail = stream_process(command, run_dir / "logs" / f"{args.task_id}.a{args.attempt}.log",
                                      lambda event: print(json.dumps(event), flush=True))
    if returncode:
        raise SweepError(f"simulator exited {returncode}\n{tail}")
    summary = validate_result(raw, manifest, task)
    artifact, _ = artifact_paths(run_dir, task["task_id"])
    checksum = compress_atomic(raw, artifact)
    raw.unlink()
    auxiliary = []
    for kind, requested in (("matches", match_log), ("events", events)):
        if requested is None:
            continue
        produced = requested.with_name(
            f"{requested.stem}.s{task['shard']}{requested.suffix}")
        if not produced.is_file():
            raise SweepError(f"simulator did not produce requested {kind} log: {produced}")
        destination = run_dir / "results" / f"{task['task_id']}.{kind}.jsonl.gz"
        auxiliary.append({"kind": kind, "path": destination.name,
                          "sha256": compress_atomic(produced, destination)})
        produced.unlink()
    event = {"event": "artifact", "task_id": task["task_id"], "sha256": checksum,
             "pairs_completed": summary["pairs"], "matches_completed": summary["games"],
             "auxiliary": auxiliary}
    print(json.dumps(event), flush=True)


def verify_artifact(run_dir: Path, manifest: dict[str, Any], task: dict[str, Any]) -> dict[str, Any]:
    artifact, checksum_path = artifact_paths(run_dir, task["task_id"])
    if not artifact.is_file() or not checksum_path.is_file():
        raise SweepError(f"missing artifact or checksum for {task['task_id']}")
    fields = checksum_path.read_text(encoding="ascii").split()
    if not fields or fields[0] != sha256_file(artifact):
        raise SweepError(f"checksum mismatch for {task['task_id']}")
    result_checksum = fields[0]
    summary = validate_result(artifact, manifest, task)
    auxiliary = []
    requested = []
    if manifest["simulation"].get("match_log"):
        requested.append("matches")
    if manifest["simulation"].get("events_sample", 0) > 0:
        requested.append("events")
    for kind in requested:
        path = run_dir / "results" / f"{task['task_id']}.{kind}.jsonl.gz"
        sidecar = path.with_suffix(path.suffix + ".sha256")
        if not path.is_file() or not sidecar.is_file():
            raise SweepError(f"missing {kind} artifact or checksum for {task['task_id']}")
        fields = sidecar.read_text(encoding="ascii").split()
        if not fields or fields[0] != sha256_file(path):
            raise SweepError(f"checksum mismatch for {task['task_id']} {kind} artifact")
        auxiliary.append({"kind": kind, "path": str(path.relative_to(run_dir)), "sha256": fields[0]})
    return {"path": str(artifact.relative_to(run_dir)), "sha256": result_checksum,
            "pairs": summary["pairs"], "games": summary["games"], "auxiliary": auxiliary,
            "verified_at": utc_now()}


def copy_remote_artifact(host: dict[str, Any], remote_dir: Path, run_dir: Path,
                         task: dict[str, Any]) -> None:
    artifact, checksum = artifact_paths(run_dir, task["task_id"])
    incoming = run_dir / ".incoming"
    incoming.mkdir(exist_ok=True)
    remote_artifact, remote_checksum = artifact_paths(remote_dir, task["task_id"])
    copies = [(remote_artifact, artifact), (remote_checksum, checksum)]
    # Auxiliary logs are identified by their task prefix. The caller requests only the fixed,
    # manifest-derived names; no remote glob is trusted.
    for kind in ("matches", "events"):
        remote_aux = remote_dir / "results" / f"{task['task_id']}.{kind}.jsonl.gz"
        remote_aux_checksum = remote_aux.with_suffix(remote_aux.suffix + ".sha256")
        local_aux = run_dir / "results" / remote_aux.name
        local_aux_checksum = local_aux.with_suffix(local_aux.suffix + ".sha256")
        # The task dictionary gets these flags from execute_task below.
        if task.get(f"retrieve_{kind}"):
            copies.extend(((remote_aux, local_aux), (remote_aux_checksum, local_aux_checksum)))
    for remote, final in copies:
        local = incoming / final.name
        run_capture(["scp", *host["scp_args"], f"{host['ssh']}:{remote}", str(local)])
        final.parent.mkdir(exist_ok=True)
        os.replace(local, final)


def execute_task(host: dict[str, Any], run_dir: Path, remote_dirs: dict[str, Path],
                 manifest: dict[str, Any], task: dict[str, Any], attempt: int,
                 callback: Callable[[dict[str, Any]], None]) -> dict[str, Any]:
    if host["transport"] == "local":
        command = [host["python"], str(Path(__file__).resolve()), "worker",
                   "--manifest", str(manifest_path(run_dir)), "--task-id", task["task_id"],
                   "--attempt", str(attempt), "--godot", host["godot"],
                   "--worker-name", host["name"]]
    else:
        remote_dir = remote_dirs[host["name"]]
        command = remote_command(host, [host["python"], "tools/tcg_sim/tcg_sweep.py", "worker",
                                        "--manifest", str(remote_dir / "manifest.json"),
                                        "--task-id", task["task_id"], "--attempt", str(attempt),
                                        "--godot", host["godot"], "--worker-name", host["name"]])
    returncode, tail = stream_process(command, run_dir / "logs" /
                                      f"{task['task_id']}.a{attempt}.{host['name']}.log", callback)
    if returncode:
        raise SweepError(f"worker on {host['name']} exited {returncode}: {tail[-2000:]}")
    if host["transport"] == "ssh":
        retrieval_task = dict(task)
        retrieval_task["retrieve_matches"] = manifest["simulation"].get("match_log", False)
        retrieval_task["retrieve_events"] = manifest["simulation"].get("events_sample", 0) > 0
        copy_remote_artifact(host, remote_dirs[host["name"]], run_dir, retrieval_task)
    return verify_artifact(run_dir, manifest, task)


def print_progress(status: dict[str, Any]) -> None:
    summary = status["summary"]
    complete = summary["tasks_by_state"].get("complete", 0)
    total = summary["tasks_total"]
    matches = summary["matches_completed"]
    expected = summary["matches_total"]
    rate = summary["matches_per_second"]
    eta = summary["eta_seconds"]
    match_text = f"{matches:,}" + (f"/{expected:,}" if expected is not None else "")
    eta_text = f" ETA {int(eta // 60):02d}:{int(eta % 60):02d}" if eta is not None else ""
    with PRINT_LOCK:
        print(f"[{status['run_id']}] {complete}/{total} tasks | {match_text} matches | "
              f"{rate:.1f}/s{eta_text}", flush=True)


def command_run(args: argparse.Namespace) -> None:
    run_dir = args.run_dir.resolve()
    manifest = load_manifest(run_dir)
    hosts = parse_inventory(args.inventory)
    workers = args.workers or sum(host["slots"] for host in hosts)
    if workers < 1:
        raise SweepError("--workers must be positive")
    for host in hosts:
        preflight_host(host, manifest["source"])
        print(f"preflight {host['name']}: compatible ({host['slots']} slots)")
    remote_dirs = {
        host["name"]: prepare_remote(host, manifest, manifest_path(run_dir))
        for host in hosts if host["transport"] == "ssh"
    }
    status = load_status(run_dir, manifest)
    tasks = {task["task_id"]: task for task in manifest["tasks"]}
    lock = threading.Lock()
    last_print = [0.0]

    # Trust no old status entry without re-verifying its bytes and embedded provenance.
    for task_id, state in status["tasks"].items():
        if state["state"] == "complete":
            try:
                state["artifact"] = verify_artifact(run_dir, manifest, tasks[task_id])
            except SweepError as exc:
                state.update({"state": "pending", "artifact": None, "error": str(exc)})
        elif state["state"] == "running":
            state["state"] = "pending"
    pending = collections.deque(
        tasks[task_id] for task_id, state in status["tasks"].items() if state["state"] != "complete"
    )
    if not pending:
        status.update({"phase": "complete", "finished_at": status.get("finished_at") or utc_now(),
                       "finished_epoch": status.get("finished_epoch") or time.time()})
        save_status(run_dir, status, manifest)
        print("all tasks are already complete and verified")
        return
    status["phase"] = "running"
    status["started_at"] = status.get("started_at") or utc_now()
    status["started_epoch"] = status.get("started_epoch") or time.time()
    status["finished_at"] = None
    status["finished_epoch"] = None
    save_status(run_dir, status, manifest)

    def on_event(task_id: str, event: dict[str, Any]) -> None:
        with lock:
            state = status["tasks"][task_id]
            if event.get("event") in ("progress", "heartbeat", None) or "matches_completed" in event:
                state["progress"] = event
            save_status(run_dir, status, manifest)
            if time.monotonic() - last_print[0] >= 1.0:
                print_progress(status)
                last_print[0] = time.monotonic()

    slots: list[dict[str, Any]] = []
    for slot_index in range(max(host["slots"] for host in hosts)):
        slots.extend(host for host in hosts if slot_index < host["slots"])
    slots = slots[:workers]
    if not slots:
        raise SweepError("inventory has no execution slots")

    active: dict[concurrent.futures.Future, tuple[dict[str, Any], dict[str, Any]]] = {}
    failures: list[str] = []
    attempts_this_run: collections.Counter[str] = collections.Counter()
    pool = concurrent.futures.ThreadPoolExecutor(max_workers=len(slots))
    interrupted = False
    try:
        available = collections.deque(slots)
        while pending or active:
            while pending and available:
                task = pending.popleft()
                host = available.popleft()
                state = status["tasks"][task["task_id"]]
                state["attempts"] += 1
                attempts_this_run[task["task_id"]] += 1
                state.update({"state": "running", "host": host["name"], "error": None,
                              "progress": {}})
                save_status(run_dir, status, manifest)
                future = pool.submit(execute_task, host, run_dir, remote_dirs, manifest, task,
                                     state["attempts"],
                                     lambda event, task_id=task["task_id"]: on_event(task_id, event))
                active[future] = (host, task)
            if not active:
                break
            done, _ = concurrent.futures.wait(active, return_when=concurrent.futures.FIRST_COMPLETED)
            for future in done:
                host, task = active.pop(future)
                available.append(host)
                state = status["tasks"][task["task_id"]]
                try:
                    state["artifact"] = future.result()
                    state.update({"state": "complete", "error": None, "progress": {}})
                except Exception as exc:  # worker failures are data captured into status.json
                    state.update({"state": "failed", "error": str(exc), "artifact": None})
                    if attempts_this_run[task["task_id"]] <= args.retries:
                        state["state"] = "pending"
                        pending.append(task)
                    else:
                        failures.append(task["task_id"])
                save_status(run_dir, status, manifest)
                print_progress(status)
    except KeyboardInterrupt:
        interrupted = True
        terminate_owned_processes()
        for future in active:
            future.cancel()
        for state in status["tasks"].values():
            if state["state"] == "running":
                state.update({"state": "pending", "error": "coordinator interrupted"})
        status.update({"phase": "interrupted", "finished_at": None, "finished_epoch": None})
        save_status(run_dir, status, manifest)
    finally:
        pool.shutdown(wait=not interrupted, cancel_futures=interrupted)
    if interrupted:
        raise SweepError("interrupted; running children terminated and status is resumable")
    if failures:
        status.update({"phase": "failed", "finished_at": utc_now(),
                       "finished_epoch": time.time()})
        save_status(run_dir, status, manifest)
        raise SweepError(f"{len(failures)} task(s) exhausted retries: {', '.join(failures[:10])}")
    status.update({"phase": "complete", "finished_at": utc_now(),
                   "finished_epoch": time.time()})
    save_status(run_dir, status, manifest)
    print(f"completed and verified {len(tasks)} tasks in {run_dir}")


def command_status(args: argparse.Namespace) -> None:
    manifest = load_manifest(args.run_dir.resolve())
    status = load_status(args.run_dir.resolve(), manifest)
    update_summary(status, manifest)
    if args.json:
        print(json.dumps(status, indent=2, sort_keys=True))
    else:
        print(f"run {status['run_id']}: {status['phase']}")
        print_progress(status)
        for task_id, task in status["tasks"].items():
            if task["state"] in ("failed", "running"):
                suffix = f": {task['error']}" if task.get("error") else ""
                print(f"  {task_id}: {task['state']} on {task.get('host')}{suffix}")


def command_verify(args: argparse.Namespace) -> None:
    run_dir = args.run_dir.resolve()
    manifest = load_manifest(run_dir)
    hosts = parse_inventory(args.inventory) if args.inventory else []
    for host in hosts:
        preflight_host(host, manifest["source"])
        print(f"preflight {host['name']}: compatible")
    failures = []
    total_pairs = total_games = 0
    pair_indices: set[int] = set()
    for task in manifest["tasks"]:
        try:
            artifact = verify_artifact(run_dir, manifest, task)
            result_path = run_dir / artifact["path"]
            with gzip.open(result_path, "rt", encoding="utf-8") as handle:
                rows = json.load(handle)["pairs"]
            current = {row["pair_index"] for row in rows}
            overlap = pair_indices & current
            if overlap:
                raise SweepError(f"overlapping pair indices, e.g. {sorted(overlap)[:5]}")
            pair_indices.update(current)
            total_pairs += artifact["pairs"]
            total_games += artifact["games"]
        except SweepError as exc:
            failures.append(f"{task['task_id']}: {exc}")
    if failures:
        raise SweepError("verification failed:\n  " + "\n  ".join(failures))
    expected = manifest.get("expected_pairs")
    if expected is not None and total_pairs != expected:
        raise SweepError(f"pair coverage mismatch: expected {expected}, found {total_pairs}")
    expected_games = expected * manifest["simulation"]["games"] if expected is not None else None
    if expected_games is not None and total_games != expected_games:
        raise SweepError(f"match coverage mismatch: expected {expected_games}, found {total_games}")
    expected_indices = manifest.get("expected_pair_indices")
    if expected_indices is not None and pair_indices != set(expected_indices):
        missing = sorted(set(expected_indices) - pair_indices)
        extra = sorted(pair_indices - set(expected_indices))
        raise SweepError(
            f"pair membership mismatch: missing={missing[:10]}, extra={extra[:10]}"
        )
    print(f"verified {len(manifest['tasks'])} artifacts / {total_pairs:,} pairs / "
          f"{total_games:,} matches")


def command_merge(args: argparse.Namespace) -> None:
    manifest = load_manifest(args.run_dir.resolve())
    sim = manifest["simulation"]
    if sim["mirror"] or sim["selftest"] or sim["filter_decks"]:
        raise SweepError("seat-combined merge requires a complete ordered grid, not a subset run")
    verify_args = argparse.Namespace(run_dir=args.run_dir, inventory=None)
    command_verify(verify_args)
    pattern = str(args.run_dir.resolve() / "results" /
                  "shard-[0-9][0-9][0-9][0-9][0-9].json.gz")
    output = args.out.resolve() if args.out else args.run_dir.resolve() / "merged.json"
    command = [sys.executable, str(REPO / "tools/tcg_sim/merge_results.py"),
               "--glob", pattern, "--out", str(output), "--stats", str(args.stats)]
    result = subprocess.run(command, cwd=REPO)
    if result.returncode:
        raise SweepError(f"merge_results.py exited {result.returncode}")


def add_run_options(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("run_dir", type=Path)
    parser.add_argument("--workers", type=int, help="global concurrent processes (separate from tasks)")
    parser.add_argument("--inventory", type=Path, help="JSON host inventory; default is this machine")
    parser.add_argument("--retries", type=int, default=1, help="retries after the first attempt")


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    plan = sub.add_parser("plan", help="write an immutable sweep manifest")
    plan.add_argument("run_dir", type=Path)
    plan.add_argument("--run-id")
    plan.add_argument("--tasks", type=int, default=64)
    plan.add_argument("--godot", default="godot")
    plan.add_argument("--preset", choices=tuple(SWEEP_PRESETS), help="curated season-scoped deck pool")
    plan.add_argument("--decks", default="res://shared/data/decks/exotic/")
    plan.add_argument("--games", type=int, default=400)
    plan.add_argument("--seed", type=int, default=20250)
    plan.add_argument("--tier", type=int, choices=range(1, 5), default=2)
    plan.add_argument("--tier-p1", type=int, choices=range(1, 5))
    plan.add_argument("--tier-p2", type=int, choices=range(1, 5))
    plan.add_argument("--features-p1", default="all")
    plan.add_argument("--features-p2", default="all")
    plan.add_argument("--deck-mode", choices=("standard", "xl", "rainbow"), default="standard")
    plan.add_argument("--rules", default="res://icons_tcg/data/match_rules/default.tres")
    plan.add_argument("--filter-decks", default="")
    plan.add_argument("--mirror", action="store_true")
    plan.add_argument("--selftest", action="store_true")
    plan.add_argument("--telemetry-profile", choices=("outcomes", "balance", "audit", "events"),
                      default="audit")
    plan.add_argument("--progress-interval-ms", type=int, default=2000)
    plan.add_argument("--match-log", action="store_true")
    plan.add_argument("--events-sample", type=int, default=0)
    plan.add_argument("--extra-arg", action="append", default=[],
                      help="additional simulator argument, captured by the config fingerprint")
    plan.set_defaults(func=command_plan)

    run = sub.add_parser("run", help="execute pending tasks")
    add_run_options(run)
    run.set_defaults(func=command_run)
    resume = sub.add_parser("resume", help="verify completed artifacts and execute remaining tasks")
    add_run_options(resume)
    resume.set_defaults(func=command_run)
    status = sub.add_parser("status", help="show durable task progress")
    status.add_argument("run_dir", type=Path)
    status.add_argument("--json", action="store_true")
    status.set_defaults(func=command_status)
    verify = sub.add_parser("verify", help="verify checksums, provenance, and pair coverage")
    verify.add_argument("run_dir", type=Path)
    verify.add_argument("--inventory", type=Path, help="also preflight these checkouts")
    verify.set_defaults(func=command_verify)
    merge = sub.add_parser("merge", help="verify and merge a completed sweep")
    merge.add_argument("run_dir", type=Path)
    merge.add_argument("--out", type=Path)
    merge.add_argument("--stats", type=Path, default=Path("tools/tcg_sim/out/deck_stats.json"))
    merge.set_defaults(func=command_merge)

    worker = sub.add_parser("worker", help=argparse.SUPPRESS)
    worker.add_argument("--manifest", required=True, type=Path)
    worker.add_argument("--task-id", required=True)
    worker.add_argument("--attempt", required=True, type=int)
    worker.add_argument("--godot", default="godot")
    worker.add_argument("--worker-name", required=True)
    worker.set_defaults(func=command_worker)
    fp = sub.add_parser("fingerprint", help=argparse.SUPPRESS)
    fp.add_argument("--godot", default="godot")
    fp.add_argument("--json", action="store_true")
    fp.set_defaults(func=lambda args: print(json.dumps(fingerprint(args.godot), sort_keys=True)))
    return parser


def main() -> None:
    args = build_parser().parse_args()
    if getattr(args, "retries", 0) < 0:
        raise SweepError("--retries cannot be negative")
    try:
        args.func(args)
    except SweepError as exc:
        print(f"tcg_sweep: ERROR: {exc}", file=sys.stderr)
        raise SystemExit(1) from exc


if __name__ == "__main__":
    main()

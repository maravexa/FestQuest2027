#!/usr/bin/env python3
"""Check active TCG documentation links, context boundaries, and Git visibility.

Run from any directory: python3 tools/verify_tcg_docs.py
Historical archives are deliberately not scanned as current documentation.
"""

from __future__ import annotations

from pathlib import Path
import re
import subprocess
import sys
from urllib.parse import unquote, urlsplit


ROOT = Path(__file__).resolve().parents[1]
ENTRYPOINTS = (
    "README.md", "AGENTS.md", "CLAUDE.md", "KNOWN_ISSUES.md",
    "icons_tcg/AGENTS.md", "docs/README.md", "docs/architecture/overview.md",
    "docs/systems/build-and-export.md", "docs/systems/verification.md",
    "docs/systems/combat/elements.md", "docs/systems/combat/README.md",
    "docs/systems/data-spine.md", "docs/systems/data-spine/cards-seasons-and-mods.md",
    "docs/systems/data-spine/autoloads-and-save.md",
)
RETIRED = (
    "docs/ICONS_AND_MINIONS.md", "docs/STANDALONE_TCG_BUILD.md",
    "docs/WEB_BUILD.md", "docs/GUILD_IDENTITY.md", "docs/0.5_BALANCE_AUDIT.md",
    "docs/TCG_MICRO_BUILD_AUDIT.md", "docs/MULTIPLAYER_FOLLOWUP_PROMPT.md",
)
BORROWED = re.compile(
    r"\b(?:gwent|mtg|hearthstone|skyrim|witcher|balatro|runeterra)\b"
    r"|magic\s*:?\s+the gathering|yu[- ]?gi[- ]?oh|pok[eé]mon|slay the spire|marvel snap",
    re.IGNORECASE,
)
LINK = re.compile(r"(?<!!)\[[^\]\n]*\]\(([^\s)]+)(?:\s+\"[^\"]*\")?\)")


def main() -> int:
    git_root = subprocess.run(["git", "rev-parse", "--show-toplevel"], cwd=ROOT,
                              capture_output=True, text=True, check=False)
    has_git = git_root.returncode == 0 and Path(git_root.stdout.strip()).resolve() == ROOT
    if not has_git:
        print("Git visibility: unavailable in source snapshot; checking content and links.")
    paths = {Path(p) for p in ENTRYPOINTS}
    for folder in ("docs/games/icons-tcg", "docs/systems/build"):
        paths.update(p.relative_to(ROOT) for p in (ROOT / folder).glob("*.md"))

    failures: list[str] = []
    for relative in sorted(paths):
        path = ROOT / relative
        if not path.is_file():
            failures.append(f"{relative}: missing canonical document")
            continue
        ignored = subprocess.run(
            ["git", "check-ignore", "--no-index", "-q", str(path.relative_to(ROOT))],
            cwd=ROOT, check=False, capture_output=True, text=True,
        ) if has_git else None
        if ignored is not None and ignored.returncode == 0:
            failures.append(f"{relative}: canonical source is hidden by Git ignore rules")
        elif ignored is not None and ignored.returncode != 1:
            failures.append(f"{relative}: git check-ignore failed: {ignored.stderr.strip()}")
        fenced = False
        for number, line in enumerate(path.read_text().splitlines(), 1):
            if line.lstrip().startswith("```"):
                fenced = not fenced
                continue
            if BORROWED.search(line):
                failures.append(f"{relative}:{number}: borrowed product reference")
            for retired in RETIRED:
                if retired in line:
                    failures.append(f"{relative}:{number}: retired context dependency {retired}")
            if fenced:
                continue
            for target in LINK.findall(line):
                parts = urlsplit(target.strip("<>"))
                if parts.scheme or parts.netloc or not parts.path:
                    continue
                resolved = (ROOT / relative.parent / unquote(parts.path)).resolve()
                try:
                    target_relative = resolved.relative_to(ROOT)
                except ValueError:
                    failures.append(f"{relative}:{number}: link leaves repository: {target}")
                    continue
                target_path = ROOT / target_relative
                if not target_path.exists():
                    failures.append(f"{relative}:{number}: missing link target: {target}")
                if target_relative.parts[0] in {"archive", "proposed_docs"} or \
                        target_relative.parts[:2] == ("docs", "archive"):
                    failures.append(f"{relative}:{number}: retired review material is not canonical TCG context")

    for failure in failures:
        print(f"FAIL: {failure}")
    print(f"TCG_DOCS: {'FAIL' if failures else 'PASS'} ({len(paths)} files, {len(failures)} issues)")
    return int(bool(failures))


if __name__ == "__main__":
    sys.exit(main())

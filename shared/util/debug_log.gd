## DebugLog — gated diagnostic logger.
## Coding standard bans bare print() in committed code; route stdout
## diagnostics through here instead. Output must land on stdout (not
## push_warning) so a DEVELOPER running the editor or a verbose build sees it.
## Each diagnostic family has its own gate so it can be silenced with a
## one-line flip once its investigation is closed.
##
## Two gates, both of which must pass before anything prints:
##   1. the release guard (_diagnostics_allowed) — editor or `--verbose` only;
##   2. the per-family flag below.
##
## The release guard exists because these families print to stdout by design, and a
## shipped binary launched from a terminal was therefore dumping developer diagnostics —
## including raw save-file contents and absolute home directory paths — at every player.
## A family flag alone could not prevent that, because the flags are meant to be left on
## while an investigation is open. Run an exported build with `--verbose` to get them back.
class_name DebugLog


## True only where diagnostics have an audience: the editor, a debug build, or an exported
## binary the user explicitly launched with `--verbose`. False in a normal release run, which
## is what keeps every family below out of a player's terminal regardless of its own flag.
static func _diagnostics_allowed() -> bool:
	return OS.has_feature("editor") or OS.is_debug_build() or OS.is_stdout_verbose()


## Gate for the persistence diagnostics ([PERSIST-DIAG] family in
## ProfileMgr / CardCollectionMgr / CurrencyMgr).
## OFF: the persistence root cause is closed — profiles, collections and currency load
## correctly from disk. These call sites echo raw save-file JSON and globalized absolute
## paths, so they stay off unless that investigation is reopened.
const PERSIST_DIAG_ENABLED: bool = false

## Gate for the card-database load diagnostics ([DIAG] family in CardDatabase).
## OFF: the card-loading root cause is closed — the manifest resolves and all 489 cards
## register in both editor and exported contexts.
const CARDDB_DIAG_ENABLED: bool = false


## Persistence diagnostics. Message should carry its own [PERSIST-DIAG] tag.
static func persist(msg: String) -> void:
	if PERSIST_DIAG_ENABLED and _diagnostics_allowed():
		print(msg)


## Card-database load diagnostics. Message should carry its own [DIAG] tag.
static func carddb(msg: String) -> void:
	if CARDDB_DIAG_ENABLED and _diagnostics_allowed():
		print(msg)


## Gate for the match engine's fizzle notes ([MATCH] family in SpecialResolver /
## GraveyardResolver): a resurrect with no free board slot, a recycle into a full hand, and the
## other "this play resolved to nothing" outcomes.
##
## OFF, and these are the reason this family exists. They are not errors — they are legal plays
## whose result is already returned to the caller as `special_effect: "no_space" / "no_target"` and
## shown to the player — but they were push_warning()s, which in a deep call stack prints a full
## GDScript backtrace. A single 7,200-match balance run emitted 268 of them and ~30,000 lines of
## backtrace, which buried the run's actual output and dominated its wall-clock time.
const MATCH_DIAG_ENABLED: bool = false


## Match-engine fizzle notes. Message should carry its own [MATCH] tag.
static func match_event(msg: String) -> void:
	if MATCH_DIAG_ENABLED and _diagnostics_allowed():
		print(msg)


## Gate for the Performance panel's scene-cost dumps ([PERF] family in
## OverworldPerformancePanel), so a measure run can be copy-pasted from the
## terminal into a PR description. Left on: it only emits when a developer presses
## "Measure Scene Costs", and the release guard keeps it out of player builds.
const PERF_DIAG_ENABLED: bool = true


## Performance measurements. Message should carry its own [PERF] tag.
static func perf(msg: String) -> void:
	if PERF_DIAG_ENABLED and _diagnostics_allowed():
		print(msg)


## Gate for the character-standard check ([CHARSTD] family in
## tools/character_standard_check.gd + the Phase-0 character demo), so the
## bone-map / registry validation report can be read from the terminal. Left on for the
## same reason as PERF: it is developer-triggered and release-guarded.
const CHARSTD_DIAG_ENABLED: bool = true


## Character-standard validation output. Message should carry its own [CHARSTD] tag.
static func character(msg: String) -> void:
	if CHARSTD_DIAG_ENABLED and _diagnostics_allowed():
		print(msg)

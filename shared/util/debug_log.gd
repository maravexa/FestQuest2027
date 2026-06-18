## DebugLog — gated diagnostic logger.
## Coding standard bans bare print() in committed code; route stdout
## diagnostics through here instead. Output must land on stdout (not
## push_warning) so an exported binary launched from a terminal shows it.
## Each diagnostic family has its own gate so it can be silenced with a
## one-line flip once its investigation is closed.
class_name DebugLog


## Gate for the persistence diagnostics ([PERSIST-DIAG] family in
## ProfileMgr / CardCollectionMgr / CurrencyMgr). Flip to false once the
## persistence root cause is closed.
const PERSIST_DIAG_ENABLED: bool = true

## Gate for the card-database load diagnostics ([DIAG] family in
## CardDatabase). Flip to false once the card-loading root cause is closed.
const CARDDB_DIAG_ENABLED: bool = true


## Persistence diagnostics. Message should carry its own [PERSIST-DIAG] tag.
static func persist(msg: String) -> void:
	if PERSIST_DIAG_ENABLED:
		print(msg)


## Card-database load diagnostics. Message should carry its own [DIAG] tag.
static func carddb(msg: String) -> void:
	if CARDDB_DIAG_ENABLED:
		print(msg)


## Gate for the Performance panel's scene-cost dumps ([PERF] family in
## OverworldPerformancePanel), so a measure run can be copy-pasted from the
## terminal into a PR description.
const PERF_DIAG_ENABLED: bool = true


## Performance measurements. Message should carry its own [PERF] tag.
static func perf(msg: String) -> void:
	if PERF_DIAG_ENABLED:
		print(msg)


## Gate for the character-standard check ([CHARSTD] family in
## tools/character_standard_check.gd + the Phase-0 character demo), so the
## bone-map / registry validation report can be read from the terminal.
const CHARSTD_DIAG_ENABLED: bool = true


## Character-standard validation output. Message should carry its own [CHARSTD] tag.
static func character(msg: String) -> void:
	if CHARSTD_DIAG_ENABLED:
		print(msg)

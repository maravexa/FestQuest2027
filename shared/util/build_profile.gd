## BuildProfile — which product this binary is. One project, two shipping builds:
##
##   FestQuest 2027 — the full game: FQ meta layer, VR RPG overworlds, the CyberGIRL, and
##                    every mini-game (Icons TCG / TD / Empire Icon / Arena / Brawl).
##   Icons TCG      — a portable standalone of the Icons & Minions card game alone. Boots
##                    straight to the TCG title screen; no CyberGIRL, no overworld, no
##                    sibling mini-games, no shipped content packs, no Save-to-Core.
##
## The standalone is selected by the `tcg_only` CUSTOM FEATURE declared on its export presets
## (see export_presets.cfg → "Icons TCG — Linux/Windows"). Two things follow from that tag:
##
##   1. project.godot's feature-tag overrides swap the boot scene and window title
##      (`run/main_scene.tcg_only`, `config/name.tcg_only`). Godot applies these before the
##      main scene is read, so no boot-redirect shim is needed.
##   2. Every runtime difference funnels through the predicates below. Call these — never
##      `OS.has_feature("tcg_only")` directly — so the whole product split stays greppable
##      from one file.
##
## Autoloads are deliberately NOT trimmed for the standalone: Godot does not honour feature-tag
## overrides in the [autoload] section (an `autoload/Foo.tcg_only` key registers a SECOND autoload
## named `Foo_tcg_only`, and an empty value fails to instantiate). The full autoload list is a few
## hundred KB of scripts that idle at zero cost when their layer never loads, so the standalone
## keeps them and sheds weight through the export presets' exclude_filter instead.
##
## Testing the standalone from the editor: run with `--tcg-only` (Project Settings → Run, or
## `godot --tcg-only`). That flips every predicate here without an export. The boot-scene SETTING
## override still needs a real export (it is keyed on the feature tag), so `MainMenu._ready()`
## redirects to tcg_main.tscn when this predicate is true — an editor run lands on the same Icons &
## Minions menu the exported standalone boots into.
class_name BuildProfile

## Custom feature tag declared by the standalone export presets.
const TCG_ONLY_FEATURE: String = "tcg_only"

## Command-line flag that forces standalone behaviour in an editor run (see class docs).
const TCG_ONLY_CLI_FLAG: String = "--tcg-only"

## Tri-state cache of the standalone check: -1 unresolved, 0 full build, 1 standalone.
## The answer cannot change within a process, so it is resolved once on first call.
static var _tcg_only: int = -1

# ---------------------------------------------------------------------------
# Shipped seasons
# ---------------------------------------------------------------------------

## Folder slug for each Constants.Season, indexed by the enum's own value: S25=0, S26=1, S27=2.
## Season.MOD (3) is deliberately absent — content packs carry their own gating and are never
## filtered by this axis. Keep in step with Constants.Season and with the on-disk layout, which
## uses these same slugs for cards (shared/data/cards/<slug>/), art (assets/card_art/<slug>/),
## concept art and the S26 deck folders.
const SEASON_SLUGS: PackedStringArray = ["s25", "s26", "s27"]

## Custom feature tag prefix a preset uses to declare that it ships a season: `season_s25`.
## Tags are ADDITIVE and a preset lists every season it carries.
const SEASON_FEATURE_PREFIX: String = "season_"

## Command-line equivalent for editor runs: `--seasons=s25,s26`. See shipped_seasons().
const SEASONS_CLI_PREFIX: String = "--seasons="

## Cached result of shipped_seasons(); empty until resolved. The answer cannot change within a
## process, so the feature/argument scan runs once.
static var _shipped_seasons: PackedStringArray = PackedStringArray()
static var _shipped_seasons_resolved: bool = false

# ---------------------------------------------------------------------------
# The product
# ---------------------------------------------------------------------------

## True in the portable Icons TCG standalone; false in the full FestQuest 2027 build.
static func is_tcg_only() -> bool:
	if _tcg_only < 0:
		_tcg_only = 1 if (OS.has_feature(TCG_ONLY_FEATURE) or _has_cli_flag()) else 0
	return _tcg_only == 1


## True in the full FestQuest 2027 build — the inverse of is_tcg_only(), spelled out so call
## sites can read in whichever direction is clearer.
static func is_full_build() -> bool:
	return not is_tcg_only()


## The season folder slugs this BINARY physically contains, in season order.
##
## This is a different question from "has the player unlocked it" (StatsMgr.is_season_unlocked) and
## from "is the season finished" (Constants.S26_RELEASED). It answers whether the cards, art, decks
## and concept art are in the pack at all. The three compose: a season shows up only when the build
## ships it, the release flag admits it, and the profile has earned it — and the build axis is the
## outermost, so no cheat can open a season whose content was never exported.
##
## Declared by additive `season_<slug>` custom feature tags on the export preset:
##
##     custom_features="tcg_only,season_s25"           # the S25 micro build
##     custom_features="tcg_only,season_s25,season_s26" # the S25+S26 release
##
## **No season tag at all means every season**, which is what makes the full FestQuest presets work
## unchanged: they declare nothing and get the whole catalogue. That default also keeps an editor
## run, a headless tool script and a `--export-pack` without tags behaving exactly as before.
##
## Editor runs can force a narrower set with `--seasons=s25` (or `--seasons=s25,s26`) — the season
## equivalent of `--tcg-only`, and the way to test a season-gated build without exporting.
static func shipped_seasons() -> PackedStringArray:
	if _shipped_seasons_resolved:
		return _shipped_seasons
	_shipped_seasons_resolved = true
	var from_cli: PackedStringArray = _seasons_from_cli()
	if not from_cli.is_empty():
		_shipped_seasons = from_cli
		return _shipped_seasons
	var tagged: PackedStringArray = PackedStringArray()
	for slug: String in SEASON_SLUGS:
		if OS.has_feature(SEASON_FEATURE_PREFIX + slug):
			tagged.append(slug)
	# No tag declared → this build carries everything. See the docs above.
	_shipped_seasons = tagged if not tagged.is_empty() else SEASON_SLUGS.duplicate()
	return _shipped_seasons


## Whether this build ships the season folder [slug] ("s25"/"s26"/"s27"). Unknown slugs are false.
static func ships_season_slug(slug: String) -> bool:
	return shipped_seasons().has(slug)


## Whether this build ships [season], a Constants.Season value.
##
## Season.MOD — and any value outside SEASON_SLUGS — returns true: modded content is gated by the
## mod loader, not by which seasons were exported, and a caller passing an unknown season should not
## have it silently swallowed by this axis.
static func ships_season(season: int) -> bool:
	if season < 0 or season >= SEASON_SLUGS.size():
		return true
	return ships_season_slug(SEASON_SLUGS[season])


## Filters [seasons] (Constants.Season values) down to the ones this build ships, preserving order.
## The build-axis counterpart of StatsMgr.filter_unlocked_seasons, for the few callers that need to
## narrow a season list before any profile state exists.
static func filter_shipped_seasons(seasons: Array) -> Array:
	var out: Array = []
	for season: int in seasons:
		if ships_season(season):
			out.append(season)
	return out


## The slugs named by a `--seasons=` argument, or empty when the flag is absent. Unknown slugs are
## dropped with a warning rather than silently ignored, so a typo shows up as a season that stayed
## missing instead of a build that mysteriously shipped everything.
static func _seasons_from_cli() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var args: PackedStringArray = OS.get_cmdline_args() + OS.get_cmdline_user_args()
	for arg: String in args:
		if not arg.begins_with(SEASONS_CLI_PREFIX):
			continue
		for raw: String in arg.trim_prefix(SEASONS_CLI_PREFIX).split(",", false):
			var slug: String = raw.strip_edges().to_lower()
			if SEASON_SLUGS.has(slug):
				if not out.has(slug):
					out.append(slug)
			else:
				push_warning("BuildProfile: unknown season '%s' in %s (expected one of %s)" % [
					slug, arg, ", ".join(SEASON_SLUGS)])
	return out

# ---------------------------------------------------------------------------
# Capability predicates — what this build is allowed to show or do
# ---------------------------------------------------------------------------

## Whether the CyberGIRL layer stack, the overworld layers, and the sibling mini-games exist.
## False in the standalone, where Icons TCG is the whole game and its own root scene.
static func has_layer_stack() -> bool:
	return is_full_build()


## Whether the dev-tool editors may offer their "Save to Core" commit action — the button that
## writes an edited resource back into res://. Meaningful only in the full development build:
## res:// is read-only in any exported binary, and the standalone ships no core content to
## rewrite, so the button is hidden there rather than left to fail.
static func allow_save_to_core() -> bool:
	return is_full_build()


## Whether this binary has the engine's 3D half at all.
##
## The Icons TCG standalone ships on a CUSTOM export template compiled with `disable_3d=yes`
## (see docs/STANDALONE_TCG_BUILD.md → "The custom engine template"), which removes Node3D and
## everything under it — 29 MiB of engine, 41% of the stock template. In such a binary a script
## that so much as NAMES a 3D class fails to compile, and GDScript resolves those names at PARSE
## time: one `var x: CharacterBody3D` in an autoload takes the whole boot down.
##
## So this predicate is not about hiding a feature — it guards the seams where 3D-bearing scripts
## are pulled in, and every one of those seams must reference its 3D script through a runtime
## `load()` rather than a `preload()` or a bare class name. Grep for callers before adding a new
## 3D dependency to anything an autoload or the TCG boot path can reach.
static func has_3d() -> bool:
	return is_full_build()


## Whether the content packs bundled under res://mods/ load. The standalone ships no default
## modpack — its Mods menu carries the Dev Tools toggle alone — while user-installed packs
## under user://mods/ keep working in both builds.
static func allow_builtin_modpacks() -> bool:
	return is_full_build()


# ---------------------------------------------------------------------------
# Memory budget
# ---------------------------------------------------------------------------

## Default cap on CardDatabase's resident card-texture cache, in textures.
##
## Card art decodes to uncompressed RGB8 — 768x512x3 = 1.13 MiB per card — so an uncapped cache
## over the 258 art-bearing cards costs 291 MiB, which is most of a 2 GB machine's budget spent
## before a match starts. 96 covers every screen's working set with headroom (a full board of 26 +
## both hands at 7 + the preview + a filtered deck-builder guild page) at ~108 MiB.
##
## Deck sizes bound the true requirement: STANDARD is 40 cards a side and XL 80, so even the worst
## case (two 80-card decks, all distinct) is 160 — and copy limits make that unreachable in practice.
const CARD_TEXTURE_CACHE_CAP: int = 96

## Resident card-texture cap for this build. Single place to retune the memory budget — lower it
## for a low-spec profile, or return 0 to disable eviction entirely (the pre-0.4.2 behaviour).
static func card_texture_cache_cap() -> int:
	return CARD_TEXTURE_CACHE_CAP

# ---------------------------------------------------------------------------
# Capability predicates, continued
# ---------------------------------------------------------------------------

## Whether a mini-game is part of this build, keyed by the ids used across the profile UI
## (AchievementMgr's GAME_* ids) and by PluginLoader (IMiniGame.get_game_id()). Both id
## spellings for the card game — `icons_tcg` in the profile taxonomy, `icons_and_minions` as
## the plugin id — resolve to the same game, and both are the only ones the standalone keeps.
static func is_game_available(game_id: StringName) -> bool:
	if is_full_build():
		return true
	return game_id == &"icons_tcg" or game_id == &"icons_and_minions"

# ---------------------------------------------------------------------------
# Internal
# ---------------------------------------------------------------------------

## Whether --tcg-only was passed, on either side of the `--` separator, so the flag works both
## as an editor run argument and as a user argument on an exported binary.
static func _has_cli_flag() -> bool:
	return OS.get_cmdline_args().has(TCG_ONLY_CLI_FLAG) \
		or OS.get_cmdline_user_args().has(TCG_ONLY_CLI_FLAG)

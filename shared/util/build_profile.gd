## BuildProfile — which product this binary is. One project, three shipping builds:
##
##   FestQuest 2027 — the full game: FQ meta layer, VR RPG overworlds, the CyberGIRL, and
##                    every mini-game (Icons TCG / TD / Empire Icon / Arena / Brawl).
##   Icons TCG      — a portable standalone of the Icons & Minions card game alone. Boots
##                    straight to the TCG title screen; no CyberGIRL, no overworld, no
##                    sibling mini-games, no shipped content packs, no Save-to-Core.
##   Icons Mini     — the unified mini-games build: boots to the Icons Mini title screen
##                    (icons_mini/scenes/mini_main.tscn), which lists every shipped mini-game
##                    and launches each standalone. No CyberGIRL, no overworld layers. Two
##                    branches, selected by a second tag: the 2D branch (`mini_2d`, Icons TCG +
##                    Icons TD only, desktop presets on the disable_3d engine template) and the
##                    3D branch (no extra tag, all five mini-games).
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

## Custom feature tag declared by the Icons Mini export presets — the unified mini-games build.
const ICONS_MINI_FEATURE: String = "icons_mini"

## Command-line flag that forces Icons Mini behaviour in an editor run, mirroring --tcg-only.
const ICONS_MINI_CLI_FLAG: String = "--icons-mini"

## Custom feature tag the Icons Mini 2D presets declare ON TOP of ICONS_MINI_FEATURE: the 2D-only
## branch, which ships just the 2D mini-games (Icons TCG + Icons TD) and — on desktop — exports on
## the same disable_3d engine template the Icons TCG standalone uses.
const MINI_2D_FEATURE: String = "mini_2d"

## Command-line flag equivalent of MINI_2D_FEATURE for editor runs. Implies --icons-mini.
const MINI_2D_CLI_FLAG: String = "--mini-2d"

## Tri-state caches mirroring _tcg_only: -1 unresolved, 0 no, 1 yes.
static var _icons_mini: int = -1
static var _mini_2d: int = -1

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


## True in the Icons Mini unified mini-games build (either branch); false in the full game and
## in the Icons TCG standalone.
static func is_icons_mini() -> bool:
	if _icons_mini < 0:
		var tagged: bool = OS.has_feature(ICONS_MINI_FEATURE)
		var forced: bool = _has_flag(ICONS_MINI_CLI_FLAG) or _has_flag(MINI_2D_CLI_FLAG)
		_icons_mini = 1 if (tagged or forced) else 0
	return _icons_mini == 1


## True in the Icons Mini 2D branch — the icons_mini build that ships only the 2D mini-games.
## Always false outside is_icons_mini().
static func is_mini_2d() -> bool:
	if _mini_2d < 0:
		var tagged: bool = OS.has_feature(MINI_2D_FEATURE) or _has_flag(MINI_2D_CLI_FLAG)
		_mini_2d = 1 if (is_icons_mini() and tagged) else 0
	return _mini_2d == 1


## True in the full FestQuest 2027 build — i.e. in neither standalone product (Icons TCG,
## Icons Mini), spelled out so call sites can read in whichever direction is clearer.
static func is_full_build() -> bool:
	return not is_tcg_only() and not is_icons_mini()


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


## Export plugins run in the editor, so resolve the target's feature list rather
## than the editor process's OS features. No season tag preserves the full catalogue.
static func seasons_for_export_features(features: PackedStringArray) -> PackedStringArray:
	var seasons := PackedStringArray()
	for slug: String in SEASON_SLUGS:
		if features.has(SEASON_FEATURE_PREFIX + slug):
			seasons.append(slug)
	return seasons if not seasons.is_empty() else SEASON_SLUGS.duplicate()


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
## (see docs/systems/build/icons-tcg.md → "The custom engine template"), which removes Node3D and
## everything under it — 29 MiB of engine, 41% of the stock template. In such a binary a script
## that so much as NAMES a 3D class fails to compile, and GDScript resolves those names at PARSE
## time: one `var x: CharacterBody3D` in an autoload takes the whole boot down.
##
## So this predicate is not about hiding a feature — it guards the seams where 3D-bearing scripts
## are pulled in, and every one of those seams must reference its 3D script through a runtime
## `load()` rather than a `preload()` or a bare class name. Grep for callers before adding a new
## 3D dependency to anything an autoload or the TCG boot path can reach.
static func has_3d() -> bool:
	if is_icons_mini():
		# The 3D branch ships the stock engine (Empire Icon / Arena / Brawl render 3D matches);
		# the 2D branch mirrors the Icons TCG standalone and its desktop presets use the
		# disable_3d template.
		return not is_mini_2d()
	return is_full_build()


## True when this binary is running inside a browser — the Web export.
##
## Unlike the product tags above this is not a custom feature: `web` is one of Godot's own platform
## tags, so it is true for the web build of ANY product. It is here rather than at its call sites
## for the same reason every other split is: so the whole "what does the browser not have" surface
## stays greppable from one file.
static func is_web() -> bool:
	return OS.has_feature("web")


## Whether LAN multiplayer is reachable from this build.
##
## The Icons TCG LAN flow is built on ENet plus a UDP broadcast for the server browser
## (docs/games/icons-tcg/networking.md). A browser tab has neither: it cannot open a UDP socket, cannot accept
## an inbound connection, and cannot see a local network at all. The flow would not fail with an
## error, it would simply advertise nothing and find nothing — so the web build hides the entry
## point rather than offering a menu item that can never succeed.
static func has_lan_multiplayer() -> bool:
	return not is_web()


## Whether the program can end its own session.
##
## `SceneTree.quit()` in a browser stops the main loop and leaves a frozen canvas on screen — the
## tab is still there, and nothing about it reads as "the game exited". So the web build drops the
## EXIT item, the title screen's ✕ and the Esc-at-title confirmation, and lets the browser's own
## tab controls be the way out.
static func can_quit() -> bool:
	return not is_web()


## Whether this build offers the shared Mods screen at all — the UnifiedMods page that hosts the
## content-pack list and the Dev Tools toggle.
##
## Distinct from allow_builtin_modpacks(), which answers "does res://mods/ load"; this answers
## "is there a Mods menu item". False in the browser, where there is no filesystem for a player to
## install a pack into and no reason to expose developer tooling on a public URL. With this and
## has_lan_multiplayer() both false the Icons TCG title screen is CAMPAIGN + QUICKPLAY and nothing
## else, which is the whole product on the web.
##
## It also decides whether the Mods screen's script is in the pack at all: TCGMainController reaches
## UnifiedMods through UNIFIED_MODS_PATH rather than by name, so the web preset can exclude the file.
static func has_mods_menu() -> bool:
	return not is_web()


## Whether the content packs bundled under res://mods/ load. Native Icons TCG and supported Icons
## Mini 2D exports ship Iconic Elements alongside the full game; unsupported target presets strip
## that pack. User-installed packs under user://mods/ keep working in both builds.
static func allow_builtin_modpacks() -> bool:
	return is_full_build() or is_tcg_only() or (is_icons_mini() and is_mini_2d())


# ---------------------------------------------------------------------------
# Icons Mini 3D asset pruning
# ---------------------------------------------------------------------------

## Source paths the Icons Mini 3D branch deliberately does NOT ship, as Godot wildcard globs.
##
## Kept deliberately SMALL, because the obvious bigger prune is wrong. The 3D asset packs here ship
## their textures as loose .png/.jpg beside each model, and it is tempting to read a model's imported
## .scn, see no texture reference in it, and strip them all — that is what a first pass at this did,
## and it produced a build whose card rigs died with "Can't load dependency" on the first boot.
## A .scn is a COMPRESSED binary file: grepping its bytes proves nothing. Godot's own answer,
## `ResourceLoader.get_dependencies()` (see tools/model_deps.gd), says 1047 MB of those textures ARE
## referenced and only ~125 MB are dead — and 95 MB of that dead weight is inside ModularOutfitsFantasy,
## which this list removes wholesale anyway. **Measure with tools/model_deps.gd before adding a glob.**
##
## So what is left here is only what nothing references at all:
##   ModularOutfitsFantasy — the FF27 clothing pack. No .tres or .tscn anywhere references it;
##                           OutfitRegistry finds it by a runtime directory scan, which simply comes
##                           back empty. Its models and textures leave together (~531 MB).
##   dungeon / props / building — overworld-only prop sets (~3 MB).
##
## What is deliberately KEPT, and why:
##   ff27/assets/characters/**  — 100 S25 cards hard-reference the UE base rigs via model_scene, and
##                                HumanoidAnimator loads the shared animation GLBs by path
##   ff27/assets/creatures/**   — Fox.glb (one card)
##   ff27/assets/terrain/**     — the 12 tree models Empire Icon names per biome, and their textures
##   ff27/assets/gear/components/** — 211 weapon-component .tres hold hard ExtResource deps on these
##   shared/3d/bodies, shared/data/outfits — the avatar pipeline behind the one card that sets
##                                model_character_id (mg_arch_mage_mara)
##
## The REMAINING lever is real but needs a mechanism this list cannot express: most of the models in
## terrain/ and characters/ are not reachable from any mini-game, yet Godot's exclude_filter cannot
## state a whitelist (exclude is applied after include, so exclude always wins). Cutting those means
## an export plugin that walks the reachable set and calls skip() on the rest — the same shape as
## addons/tcg_only_strip. See docs/systems/build/icons-tcg.md → "Pruning the 3D branch".
##
## **This list and the "Icons Mini 3D" presets' exclude_filter must move together**, the same rule the
## season tags and the strip plugin follow: this list is what the asset manifest prunes itself by, the
## filter is what actually keeps the bytes out.
const MINI_3D_STRIPPED_GLOBS: PackedStringArray = [
	"res://ff27/assets/gear/ModularOutfitsFantasy/*",
	"res://ff27/assets/dungeon/*",
	"res://ff27/assets/props/*",
	"res://ff27/assets/building/*",
]


## Whether [path] (a res:// source path) is stripped from the Icons Mini 3D branch. Used by
## addons/asset_manifest so the injected catalogue never names a file the pack does not carry.
static func is_mini_3d_stripped_path(path: String) -> bool:
	for pattern: String in MINI_3D_STRIPPED_GLOBS:
		if path.matchn(pattern):
			return true
	return false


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
const CARD_TEXTURE_CACHE_BYTES: int = 96 * 1024 * 1024

static func card_texture_cache_bytes() -> int:
	return CARD_TEXTURE_CACHE_BYTES

## Resident card-texture cap for this build. Single place to retune the memory budget — lower it
## for a low-spec profile, or return 0 to disable the entry-count limit. The artwork service
## independently retains its byte limit.
static func card_texture_cache_cap() -> int:
	return CARD_TEXTURE_CACHE_CAP

# ---------------------------------------------------------------------------
# Capability predicates, continued
# ---------------------------------------------------------------------------

## Every id spelling in use for each mini-game, folded to one canonical id. The profile UI uses
## AchievementMgr's GAME_* ids (icons_tcg, ...), PluginLoader uses IMiniGame.get_game_id()
## (icons_and_minions, ...), and MiniGameSettings uses short keys (tcg, td, ...).
const _GAME_ID_ALIASES: Dictionary = {
	&"tcg": &"icons_tcg", &"icons_and_minions": &"icons_tcg",
	&"td": &"icons_td",
	&"empire": &"empire_icon",
	&"arena": &"icon_arena",
	&"brawl": &"icon_brawl",
}

## Canonical ids of all five mini-games (the Icons Mini 3D branch roster), and of the 2D-only
## subset the mini_2d branch keeps.
const ALL_MINI_GAMES: Array[StringName] = [
	&"icons_tcg", &"icons_td", &"empire_icon", &"icon_arena", &"icon_brawl",
]
const MINI_2D_GAMES: Array[StringName] = [&"icons_tcg", &"icons_td"]


## Whether a mini-game is part of this build, keyed by any of its id spellings (see
## _GAME_ID_ALIASES). The Icons TCG standalone keeps only the card game; Icons Mini keeps the
## 2D subset (mini_2d branch) or all five mini-games (3D branch); the full build keeps everything.
static func is_game_available(game_id: StringName) -> bool:
	if is_full_build():
		return true
	var canon: StringName = _GAME_ID_ALIASES.get(game_id, game_id)
	if is_icons_mini():
		return MINI_2D_GAMES.has(canon) if is_mini_2d() else ALL_MINI_GAMES.has(canon)
	return canon == &"icons_tcg"

# ---------------------------------------------------------------------------
# Internal
# ---------------------------------------------------------------------------

## Whether [flag] was passed, on either side of the `--` separator, so product flags work both
## as editor run arguments and as user arguments on an exported binary.
static func _has_flag(flag: String) -> bool:
	return OS.get_cmdline_args().has(flag) \
		or OS.get_cmdline_user_args().has(flag)


## Whether --tcg-only was passed. Kept as its own name for the call in is_tcg_only().
static func _has_cli_flag() -> bool:
	return _has_flag(TCG_ONLY_CLI_FLAG)

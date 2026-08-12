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
## `godot --tcg-only`). That flips every predicate here without an export, though the boot-scene
## override still needs a real export since it is keyed on the feature tag.
class_name BuildProfile

## Custom feature tag declared by the standalone export presets.
const TCG_ONLY_FEATURE: String = "tcg_only"

## Command-line flag that forces standalone behaviour in an editor run (see class docs).
const TCG_ONLY_CLI_FLAG: String = "--tcg-only"

## Tri-state cache of the standalone check: -1 unresolved, 0 full build, 1 standalone.
## The answer cannot change within a process, so it is resolved once on first call.
static var _tcg_only: int = -1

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

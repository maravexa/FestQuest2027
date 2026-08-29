@tool
extends EditorExportPlugin

## TCGOnlyStripExportPlugin — makes the portable Icons TCG standalone shed the 3D character models
## it can never use.
##
## THE PROBLEM. CardDefinition carries an optional 3D representation for the layers that render
## cards as world objects (`model_scene`, consumed by shared/util/unit_model_factory.gd for the
## Empire Icon RTS). 278 of the 489 shipped cards set it, and each one is a HARD ExtResource
## dependency on a rig under res://ff27/assets/characters/ or res://ff27/assets/creatures/ —
## ~165 MB of GLB that the card game itself never touches. Because the dependency is hard, simply
## adding those directories to the standalone preset's exclude_filter does not shrink the build,
## it BREAKS it: every affected card .tres fails to load with "Can't load dependency", taking the
## whole card database down with it.
##
## THE FIX. During an export that carries the `tcg_only` custom feature, hand Godot a copy of each
## CardDefinition with `model_scene` cleared. With no resource left referencing them, the model
## directories can be excluded, and the standalone drops from ~264 MB to ~100 MB.
##
## SCOPE. Every other export — the full FestQuest 2027 presets above all — sees
## _begin_customize_resources() return false and is not touched at all: no copies, no traversal,
## no cost. The stripping is export-time only; the .tres on disk are never modified.
##
## The paired half of this change is the standalone presets' exclude_filter in export_presets.cfg.
## The two must move together: clear `model_scene` without excluding the models and the build just
## stays big; exclude the models without clearing `model_scene` and the build stops loading cards.

## The custom feature tag that marks the standalone presets. Mirrors BuildProfile.TCG_ONLY_FEATURE,
## duplicated here because an export plugin runs in the editor with no access to game autoloads or
## runtime classes (the same reason the Card Manifest plugin re-declares CardDatabase's paths).
const TCG_ONLY_FEATURE: String = "tcg_only"

## The Icons Mini tags, mirroring BuildProfile.ICONS_MINI_FEATURE / MINI_2D_FEATURE. The 2D branch
## excludes ff27/assets exactly like the Icons TCG standalone, so it needs the same strip; the 3D
## branch SHIPS the model rigs (Empire Icon / Arena / Brawl render cards as world objects) and must
## keep model_scene intact.
const ICONS_MINI_FEATURE: String = "icons_mini"
const MINI_2D_FEATURE: String = "mini_2d"

## Bumped whenever the customization below changes what it emits. Godot keys its per-resource export
## cache on _get_customization_configuration_hash(), so a stale value would serve cached copies made
## by an older version of this plugin.
const CUSTOMIZATION_VERSION: int = 2

## True for the duration of an export that carries TCG_ONLY_FEATURE.
var _stripping: bool = false

## How many CardDefinitions were stripped this export, for the completion heartbeat.
var _stripped_count: int = 0


func _get_name() -> String:
	return "TCGOnlyStripExporter"


## Whether this export wants resource customization at all. Returning false (every non-standalone
## preset) means Godot skips _customize_resource entirely, so the full build pays nothing.
func _begin_customize_resources(_platform: EditorExportPlatform, features: PackedStringArray) -> bool:
	var mini_2d: bool = features.has(ICONS_MINI_FEATURE) and features.has(MINI_2D_FEATURE)
	_stripping = features.has(TCG_ONLY_FEATURE) or mini_2d
	_stripped_count = 0
	if _stripping:
		print("[TCGOnlyStrip] %s export — clearing CardDefinition.model_scene"
			% ("tcg_only" if features.has(TCG_ONLY_FEATURE) else "icons_mini 2D"))
	return _stripping


## Cache key for customized resources. It must differ between the stripped and unstripped forms,
## otherwise a full-build export could be served copies cached from a standalone export (or the
## reverse) — the two produce different bytes for the same source path.
func _get_customization_configuration_hash() -> int:
	return hash([_get_name(), CUSTOMIZATION_VERSION, _stripping])


## Called for each resource being exported. Returns a replacement to substitute it, or null to keep
## the original untouched — which is the answer for everything that is not a CardDefinition holding
## a model.
##
## The replacement is a DUPLICATE: the resource handed in is the editor's own loaded instance, and
## mutating it would clear model_scene in the live editor session (and risk that reaching disk on
## the next save). duplicate() is deliberately shallow — the abilities and ArtFocus sub-resources
## are shared with the original and serialize identically either way; only the top-level
## model_scene reference differs.
func _customize_resource(resource: Resource, _path: String) -> Resource:
	if not _stripping:
		return null
	if not (resource is CardDefinition):
		return null
	var card: CardDefinition = resource as CardDefinition
	if card.model_scene == null:
		return null  # Nothing to strip — let the original through unmodified.
	var stripped: CardDefinition = card.duplicate() as CardDefinition
	stripped.model_scene = null
	_stripped_count += 1
	return stripped


## A count of 0 here does NOT mean the strip failed. Godot caches customized resources under
## .godot/exported/<configuration-hash>/, so a repeat export with nothing changed reuses the copies
## made last time and never calls _customize_resource — the output is correct, the counter simply
## saw no work. The signal that the strip is ACTIVE is the _begin_customize_resources line above,
## which prints on every tcg_only export.
func _end_customize_resources() -> void:
	if _stripping:
		print("[TCGOnlyStrip] Cleared model_scene on %d CardDefinitions (0 = served from the export cache)"
			% _stripped_count)
	_stripping = false

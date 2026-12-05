## PlayerCharacter — the player's chosen overworld character (which CharacterRoster model they walk
## around as) plus the persistence + change signal for it.
##
## Mirrors VideoSettings / KeybindManager: an autoload single source of truth, loaded from disk on
## startup and re-saved on every change, so the choice survives launches. Stored globally (a device
## preference), not per save — the Character Creator is reached from the main menu before any save
## is loaded, and the selection then applies to every overworld scene.
##
## Persisted to:  user://settings/character.json  → { "selected": "<id>", "cosmetics": {}, "wardrobes": {} }
##
## Consumers: PlayerAvatar.build_player() reads get_selected() to build the live overworld player
## and the CyberGIRL inventory preview; the Character Creator writes via set_selected_id(); the live
## player (PlayerController) listens to `selection_changed` to rebuild when it changes.
extends Node

## Emitted when the selected character changes (to a genuinely different id).
## Lazily-loaded CosmeticsCatalog script, resolved on first cosmetics query (see _cosmetics_catalog).
static var _cosmetics_catalog_script: GDScript = null


## The CosmeticsCatalog script, loaded on demand.
##
## Reached through a runtime load() instead of by name ON PURPOSE. This is an AUTOLOAD, so naming
## CosmeticsCatalog here makes GDScript resolve that class while compiling this autoload at boot —
## and its _static_init() eagerly ResourceLoader.loads every .tres under shared/data/cosmetics/,
## 37 hair and eyebrow resources. That was happening at boot of the standalone Icons TCG, a card
## game with no character rig to put hair on. Deferring to first use keeps overworld behaviour
## identical and costs the card game nothing, because it never queries cosmetics.
func _cosmetics_catalog() -> GDScript:
	if _cosmetics_catalog_script == null:
		_cosmetics_catalog_script = load("res://ff27/scripts/cosmetics_catalog.gd") as GDScript
	return _cosmetics_catalog_script


signal selection_changed(id: StringName)

## Emitted when a character's cosmetics (hair / brows / colours) change. `id` is the character whose
## look changed. Listeners (the live player, previews) re-apply when it's the active character.
signal cosmetics_changed(id: StringName)

const SETTINGS_DIR: String = "user://settings/"
const SETTINGS_FILE: String = "user://settings/character.json"
const ProfileJson = preload("res://shared/util/profile_json.gd")
## Match the Creator when direct entry has no valid saved identity. Explicit legacy choices remain.
const DEFAULT_CREATOR_RIG: StringName = &"makehuman"

## The two halves of the card→avatar model bridge, referenced by path rather than by class name.
## See _register_avatar_model_builder() for why.
const UNIT_MODEL_FACTORY_PATH: String = "res://shared/util/unit_model_factory.gd"
const PLAYER_AVATAR_PATH: String = "res://ff27/scripts/player_avatar.gd"

## The current selection. Seeded to the Creator default in _ready, then overlaid from disk.
var _selected_id: StringName = &""

## Per-character cosmetics, keyed by character id (String) → cosmetics dict (see CosmeticsCatalog).
## Stored per character because hair / colours are meaningful only on the playable base characters and
## differ between them. Persisted alongside the selection.
var _cosmetics: Dictionary = {}

## Explicit Creator wardrobes per character; campaign saves still own live equipment.
var _wardrobes: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_selected_id = DEFAULT_CREATOR_RIG
	_load()
	_register_avatar_model_builder()


## Wires the ff27 avatar pipeline into the shared model factory so a card can map its 3D object to a
## saved character (base rig + cosmetics + loadout). UnitModelFactory stays ff27-free — it only holds
## the Callable; PlayerAvatar (ff27) supplies the build. Done from _ready because this autoload
## already owns the character system and loads before any layer that renders cards as world objects.
##
## Both scripts are loaded by PATH rather than named, and only in a build that has 3D at all. They
## name Node3D, and this autoload is parsed at boot in every build — including the Icons TCG
## standalone, whose engine template is compiled with disable_3d=yes (see BuildProfile.has_3d).
## Nothing is lost there: the standalone renders no card as a world object, and the export strips
## CardDefinition.model_scene outright (see addons/tcg_only_strip).
func _register_avatar_model_builder() -> void:
	if not BuildProfile.has_3d():
		return
	var factory: GDScript = load(UNIT_MODEL_FACTORY_PATH) as GDScript
	var avatar: GDScript = load(PLAYER_AVATAR_PATH) as GDScript
	if factory == null or avatar == null:
		push_warning("PlayerCharacter: avatar model builder unavailable; cards will render as primitives.")
		return
	factory.register_character_builder(Callable(avatar, "build_card_model"))
	factory.register_arena_builder(Callable(avatar, "build_arena_card_model"))


## The selected character's id. Always coerced to a PLAYABLE roster id — the Character Creator only
## offers playable characters, so a stale / non-playable saved id (e.g. from before the roster split
## the NPC bodies out) falls back to the default playable character.
func get_selected_id() -> StringName:
	if not CharacterRoster.is_playable(_selected_id):
		_selected_id = DEFAULT_CREATOR_RIG
	return _selected_id


## The selected character's normalised roster entry (id, display_name, description, glb, transform).
func get_selected() -> Dictionary:
	return CharacterRoster.get_by_id(get_selected_id())


## The GLB model path for the current selection (see PlayerAvatar for the load + fallback).
func get_glb_path() -> String:
	return CharacterRoster.glb_path_for(get_selected_id())


## True when the selected character's GLB model file is present on disk.
func has_model() -> bool:
	return CharacterRoster.model_exists(get_selected_id())


## Selects `id` (must be a playable roster id), persists, and signals. No-op for a non-playable /
## unknown id or when it's already the current selection.
func set_selected_id(id: StringName) -> void:
	if not CharacterRoster.is_playable(id) or id == _selected_id:
		return
	_selected_id = id
	_save()
	selection_changed.emit(_selected_id)


## The cosmetics for `id` (hair / brows / colours), normalised. Resolution order: a saved per-id
## override (the player tweaked this character) → the character's authored look when it's a custom
## CharacterDef (core / mod) → the base-rig defaults. Always returns all keys (see CosmeticsCatalog).
func get_cosmetics(id: StringName) -> Dictionary:
	var cat: GDScript = _cosmetics_catalog()
	var key: String = String(id)
	if _cosmetics.has(key):
		return cat.normalize(_cosmetics[key])
	var def: CharacterDef = CharacterRegistry.get_def(id)
	if def != null and not def.cosmetics.is_empty():
		return cat.normalize(def.cosmetics)
	return cat.default_for(id)


## The cosmetics for the currently selected character.
func get_selected_cosmetics() -> Dictionary:
	return get_cosmetics(get_selected_id())


func has_cosmetics_override(id: StringName) -> bool:
	return _cosmetics.has(String(id))


## Stores `cosmetics` for `id`, persists, and signals cosmetics_changed. No-op for a non-playable id.
func set_cosmetics(id: StringName, cosmetics: Dictionary) -> void:
	if not CharacterRoster.is_playable(id):
		return
	_cosmetics[String(id)] = _cosmetics_catalog().normalize(cosmetics)
	_save()
	cosmetics_changed.emit(id)


## An empty equipped map can be a deliberate choice. An empty snapshot means no choice exists.
func get_starter_wardrobe(id: StringName) -> Dictionary:
	var snapshot: Variant = _wardrobes.get(String(id), {})
	return snapshot.duplicate(true) if snapshot is Dictionary else {}


func set_starter_wardrobe(id: StringName, snapshot: Dictionary) -> void:
	if not CharacterRoster.is_playable(id):
		return
	_wardrobes[String(id)] = snapshot.duplicate(true)
	_save()


# ---------------------------------------------------------------------------
# Persistence
# ---------------------------------------------------------------------------

func _load() -> void:
	if not FileAccess.file_exists(SETTINGS_FILE):
		return
	var file: FileAccess = FileAccess.open(SETTINGS_FILE, FileAccess.READ)
	if file == null:
		push_warning("PlayerCharacter: cannot read '%s'" % SETTINGS_FILE)
		return
	var text: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return
	var data: Dictionary = parsed as Dictionary
	# Store the saved id as-is rather than gating on is_playable here: at load time (an early
	# autoload) mod characters aren't registered yet, so a perfectly valid modded selection would
	# look non-playable and get discarded. get_selected_id() coerces lazily once everything's loaded.
	var saved: StringName = StringName(str(data.get("selected", "")))
	if saved != &"":
		_selected_id = saved
	var cos: Variant = data.get("cosmetics", {})
	if cos is Dictionary:
		_cosmetics = cos as Dictionary
	var wardrobes: Variant = data.get("wardrobes", {})
	if wardrobes is Dictionary:
		_wardrobes = wardrobes


func _save() -> void:
	var result := ProfileJson.write(SETTINGS_FILE, {
		"selected": String(_selected_id), "cosmetics": _cosmetics, "wardrobes": _wardrobes,
	})
	if result != OK:
		push_warning("PlayerCharacter: cannot write '%s': %s" % [SETTINGS_FILE, error_string(result)])

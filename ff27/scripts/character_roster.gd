## CharacterRoster — the BUILT-IN seed of selectable overworld player characters (the shipped bodies
## the Character Creator offers and that the player walks around as in the 3D overworld), PLUS the
## public facade the rest of the game queries the roster through.
##
## As of the character-modding work this file plays two roles:
##   • It owns the hardcoded built-in roster (CHARACTERS) — the base rigs that ship with the game.
##   • Its public query methods (all / playable / get_by_id / is_playable / glb_path_for / …) now
##     DELEGATE to CharacterRegistry, which merges these built-ins with the developer's core
##     CharacterDef .tres files and any mod characters. So callers keep using CharacterRoster.* and
##     transparently see custom characters too. The built-in-only helpers (builtin_all / get_builtin /
##     is_builtin_playable) read the const directly and are what CharacterRegistry seeds from (no
##     recursion).
##
## Pure data, no scene dependencies — any script can call CharacterRoster.*. Each built-in character
## is backed by its own GLB model file under CHARACTER_DIR, named by the entry's `file` key (the art
## files keep their free-form names like "Sci Fi Character.glb", so the filename is stored per entry
## rather than derived from the id). The GLB files are hand-dropped art assets: until a character's
## model is present, the avatar builder (PlayerAvatar) falls back to the procedural low-poly humanoid,
## so the roster is safe to ship before the models arrive.
##
## The current selection lives in the PlayerCharacter autoload (which persists it).
class_name CharacterRoster

## Folder that holds the character GLB models (one per roster entry, named by its `file` key). Kept
## separate from the prop / scenery art so character models are easy to find and manage — see the
## README there.
const CHARACTER_DIR: String = "res://ff27/assets/characters/"

## Per-character placement defaults, applied to the instanced GLB so a standard "feet at the
## origin, ~1 unit ≈ 1 metre" export stands correctly on the player capsule. Override any of these
## per entry (the optional "scale" / "y_offset" / "yaw_deg" keys) once the real models are in and
## you can see how each one sits.
const DEFAULT_SCALE: float = 1.0
## The player capsule's centre sits PLAYER_FOOT_OFFSET (0.9) above its feet, and a character GLB is
## modelled with its feet at the origin — so the model is dropped by 0.9 to plant it on the ground.
const DEFAULT_Y_OFFSET: float = -0.9
## Yaw correction (degrees). 0 assumes the model faces -Z like the procedural humanoid; set 180 for
## a model that imports facing the other way.
const DEFAULT_YAW_DEG: float = 0.0

## The selectable characters. `id` is the stable saved-selection key (keep ids stable); `file` is the
## model filename (relative to CHARACTER_DIR) for that character; `display_name` / `description` are
## free to edit. Add the optional `scale` / `y_offset` / `yaw_deg` keys to an entry to correct a model
## that imports too big / small, sunk / floating, or facing the wrong way.
##
## The first ten are the Quaternius "Ultimate Animated Characters" (their own rig + 24 baked clips).
## They are NOT player-selectable (`playable` is absent / false): they're reserved as static / NPC
## bodies for the world, kept in the roster so NPC spawners can pull them by id. The playable entries
## offered in the Character Creator are the two Quaternius "Universal Base Characters" (the UE-Mannequin
## rig), whose cosmetic add-ons (hair / eyebrows) are authored for that rig, PLUS the MakeHuman-derived
## "MakeHuman Base" — the only body that carries morph-target blendshapes, so the BUILD-tab sliders reshape
## it (the UE rigs have no blendshapes, so their BUILD sliders are silent no-ops by design).
## The base characters ship with NO baked clips, so they're animated entirely by the Universal
## Animation Library packs the HumanoidAnimator merges in (see shared/3d/humanoid_animator.gd →
## SUPPLEMENTAL_ANIM_GLBS). They are ~1.8 m tall with feet at the origin, so the default placement
## (scale 1, y_offset -0.9) fits. Cosmetic options for the playable characters live in CosmeticsCatalog.
const CHARACTERS: Array[Dictionary] = [
	{"id": &"adventurer", "display_name": "The Adventurer", "file": "Adventurer.glb",                "description": "An all-rounder ready for the open world."},
	{"id": &"soldier",    "display_name": "The Soldier",    "file": "Soldier.glb",                   "description": "Disciplined veteran of the festival guard."},
	{"id": &"knight",     "display_name": "The Knight",     "file": "Medieval.glb",                  "description": "Heavy-armoured champion of the brackets."},
	{"id": &"punk",       "display_name": "The Punk",       "file": "Punk.glb",                      "description": "Scrappy brawler from the back alleys."},
	{"id": &"spacer",     "display_name": "The Spacer",     "file": "Sci Fi Character.glb",          "description": "Cyber-clad traveller from beyond the grid."},
	{"id": &"suit",       "display_name": "The Suit",       "file": "Suit.glb",                      "description": "Smooth-talking deal-maker in sharp attire."},
	{"id": &"witch",      "display_name": "The Witch",      "file": "Witch.glb",                     "description": "Scholar of the elemental matrix."},
	{"id": &"worker",     "display_name": "The Worker",     "file": "Worker.glb",                     "description": "Hard-hatted hand of the festival grounds."},
	{"id": &"wanderer",   "display_name": "The Wanderer",   "file": "Animated Woman.glb",            "description": "Free spirit roaming the festival circuit."},
	{"id": &"traveller",  "display_name": "The Traveller",  "file": "Animated Woman-nIItLV9nxS.glb", "description": "Seasoned roamer chasing the next bracket."},
	{"id": &"hero",       "display_name": "The Hero",       "file": "Universal Base Characters[Standard]/Base Characters/Godot - UE/Superhero_Male_FullBody.gltf",   "description": "Universal-build champion. Fully customisable hair, brows and colours.", "playable": true},
	{"id": &"heroine",    "display_name": "The Heroine",    "file": "Universal Base Characters[Standard]/Base Characters/Godot - UE/Superhero_Female_FullBody.gltf", "description": "Universal-build champion. Fully customisable hair, brows and colours.", "playable": true},
	# MakeHuman-derived base body (CharacterStandard.BODY_V1_SCENE). Unlike the UE-Mannequin rigs above, this
	# mesh ships the body.* / face.* BLENDSHAPES, so the BUILD-tab morph sliders (gender / shoulders / chest /
	# hips / weight / muscle) actually reshape it. The file is produced by tools/blender/export_body_v1.py and
	# dropped in at the path below; until then the avatar builder falls back to the procedural placeholder.
	{"id": &"makehuman",  "display_name": "MakeHuman Base", "file": "res://shared/3d/bodies/body_v1.glb", "description": "Morph-target base body — full BUILD sliders. Requires body_v1.glb (see tools/blender/export_body_v1.py).", "playable": true},
]


## Every roster entry (built-ins + core + mod characters), normalised so consumers never have to
## guard for a missing key. Includes the non-playable / NPC bodies — use playable() for the
## Character Creator's selectable list. Delegates to CharacterRegistry.
static func all() -> Array[Dictionary]:
	return CharacterRegistry.all_entries()


## The player-selectable characters only (the ones the Character Creator offers), normalised —
## built-ins flagged playable plus every core / mod custom character. Delegates to CharacterRegistry.
static func playable() -> Array[Dictionary]:
	return CharacterRegistry.playable_entries()


## True when `id` is a player-selectable character (vs an NPC-only body). Cosmetics + the Character
## Creator are gated on this. Spans built-ins, core, and mod characters.
static func is_playable(id: StringName) -> bool:
	return CharacterRegistry.is_playable(id)


# ── Built-in-only helpers (read the const directly; CharacterRegistry seeds from these) ────────────

## Every BUILT-IN roster entry, normalised. CharacterRegistry merges these with custom characters;
## this is the un-merged seed (no recursion through the registry).
static func builtin_all() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw: Dictionary in CHARACTERS:
		out.append(_normalize(raw))
	return out


## The normalised BUILT-IN entry for `id`, or {} when `id` is not a built-in. Used to resolve a
## custom character's base-rig body (CharacterDef.to_roster_entry borrows the base glb / placement).
static func get_builtin(id: StringName) -> Dictionary:
	for raw: Dictionary in CHARACTERS:
		if raw["id"] == id:
			return _normalize(raw)
	return {}


## True when `id` is a BUILT-IN playable base rig — the only valid base_id for a custom character.
static func is_builtin_playable(id: StringName) -> bool:
	for raw: Dictionary in CHARACTERS:
		if raw["id"] == id:
			return bool(raw.get("playable", false))
	return false


## The id of the first character — the default selection before the player chooses one.
static func default_id() -> StringName:
	if CHARACTERS.is_empty():
		return &""
	var id: StringName = CHARACTERS[0]["id"]
	return id


## The id of the first PLAYABLE character — the default the player starts as (the Character Creator
## only offers playable characters, so the live player must be one). Falls back to default_id().
static func default_playable_id() -> StringName:
	for raw: Dictionary in CHARACTERS:
		if bool(raw.get("playable", false)):
			return raw["id"]
	return default_id()


## True when `id` names a roster character (built-in, core, or mod). Delegates to CharacterRegistry.
static func has(id: StringName) -> bool:
	return CharacterRegistry.has(id)


## The normalised entry for `id`, or an empty dictionary when `id` is unknown. Spans built-ins, core,
## and mod characters. Delegates to CharacterRegistry.
static func get_by_id(id: StringName) -> Dictionary:
	return CharacterRegistry.get_entry(id)


## The index of `id` in the merged roster, or 0 when it isn't found.
static func index_of(id: StringName) -> int:
	var entries: Array[Dictionary] = CharacterRegistry.all_entries()
	for i: int in range(entries.size()):
		if entries[i].get("id", &"") == id:
			return i
	return 0


## The GLB model path for `id` — for a custom character this resolves to its base rig's model.
## Returns "" when `id` isn't a roster character or has no model. Does not check the file exists —
## the avatar builder does that and falls back to the procedural humanoid when it doesn't.
static func glb_path_for(id: StringName) -> String:
	return str(CharacterRegistry.get_entry(id).get("glb", ""))


## Joins a model filename to CHARACTER_DIR, or returns "" for an empty filename.
static func _glb_path(file: String) -> String:
	if file == "":
		return ""
	# An absolute res:// path is used verbatim (the MakeHuman body_v1 base lives outside CHARACTER_DIR, under
	# shared/3d/bodies/); plain filenames resolve relative to the character art folder.
	if file.begins_with("res://"):
		return file
	return CHARACTER_DIR + file


## True when `id`'s GLB model file is present on disk (imported). Used by the Character Creator to
## show a "placeholder" note while the art is still being dropped in.
static func model_exists(id: StringName) -> bool:
	return ResourceLoader.exists(glb_path_for(id))


## Fills an entry's optional keys with the defaults and derives its glb path.
static func _normalize(raw: Dictionary) -> Dictionary:
	var id: StringName = raw.get("id", &"")
	return {
		"id": id,
		"display_name": str(raw.get("display_name", String(id))),
		"description": str(raw.get("description", "")),
		"glb": _glb_path(str(raw.get("file", ""))),
		"scale": float(raw.get("scale", DEFAULT_SCALE)),
		"y_offset": float(raw.get("y_offset", DEFAULT_Y_OFFSET)),
		"yaw_deg": float(raw.get("yaw_deg", DEFAULT_YAW_DEG)),
		"playable": bool(raw.get("playable", false)),
	}

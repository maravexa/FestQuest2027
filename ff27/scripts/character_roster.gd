## CharacterRoster — the catalogue of selectable overworld player characters (the bodies the
## Character Creator offers and that the player walks around as in the 3D overworld).
##
## Pure data, no scene/autoload dependencies — any script can call CharacterRoster.all(). Each
## character is backed by its own GLB model file under CHARACTER_DIR, named "<id>.glb". The GLB
## files are hand-dropped art assets: until a character's model is present, the avatar builder
## (PlayerAvatar) falls back to the procedural low-poly humanoid, so the roster is safe to ship
## before the models arrive.
##
## The current selection lives in the PlayerCharacter autoload (which persists it); this script is
## only the static "what characters exist" table.
class_name CharacterRoster

## Folder that holds the character GLB models, one per roster id ("<id>.glb"). Kept separate from
## the prop / scenery art so character models are easy to find and manage — see the README there.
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

## The ten characters. `id` drives the model filename ("<id>.glb") and the saved selection, so keep
## ids stable. `display_name` / `description` are free to edit. Add the optional `scale` /
## `y_offset` / `yaw_deg` keys to an entry to correct a model that imports too big / small, sunk /
## floating, or facing the wrong way.
const CHARACTERS: Array[Dictionary] = [
	{"id": &"legate",       "display_name": "The Legate",       "description": "Banner-bearer of the festival guard."},
	{"id": &"mage",         "display_name": "The Mage",         "description": "Scholar of the elemental matrix."},
	{"id": &"trashfighter", "display_name": "The Trashfighter", "description": "Scrappy brawler from the back alleys."},
	{"id": &"bard",         "display_name": "The Bard",         "description": "Wandering player of crowd-pleasing tunes."},
	{"id": &"gourmet",      "display_name": "The Gourmet",      "description": "Connoisseur of herb-infused festival fare."},
	{"id": &"adventurer",   "display_name": "The Adventurer",   "description": "An all-rounder ready for the open world."},
	{"id": &"knight",       "display_name": "The Knight",       "description": "Heavy-armoured veteran of the brackets."},
	{"id": &"rogue",        "display_name": "The Rogue",        "description": "Light-fingered, and lighter on their feet."},
	{"id": &"ranger",       "display_name": "The Ranger",       "description": "Sharp-eyed tracker of the wilds."},
	{"id": &"mystic",       "display_name": "The Mystic",       "description": "Keeper of quiet, cyber-arcane secrets."},
]


## Every roster entry, normalised (all optional keys filled with the defaults plus the derived glb
## path) so consumers never have to guard for a missing key.
static func all() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw: Dictionary in CHARACTERS:
		out.append(_normalize(raw))
	return out


## The id of the first character — the default selection before the player chooses one.
static func default_id() -> StringName:
	if CHARACTERS.is_empty():
		return &""
	var id: StringName = CHARACTERS[0]["id"]
	return id


## True when `id` names a roster character.
static func has(id: StringName) -> bool:
	for raw: Dictionary in CHARACTERS:
		if raw["id"] == id:
			return true
	return false


## The normalised entry for `id`, or an empty dictionary when `id` is unknown.
static func get_by_id(id: StringName) -> Dictionary:
	for raw: Dictionary in CHARACTERS:
		if raw["id"] == id:
			return _normalize(raw)
	return {}


## The index of `id` in the roster, or 0 when it isn't found.
static func index_of(id: StringName) -> int:
	for i: int in range(CHARACTERS.size()):
		if CHARACTERS[i]["id"] == id:
			return i
	return 0


## The GLB model path for `id` ("<CHARACTER_DIR>/<id>.glb"). Does not check the file exists — the
## avatar builder does that and falls back to the procedural humanoid when it doesn't.
static func glb_path_for(id: StringName) -> String:
	return CHARACTER_DIR + String(id) + ".glb"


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
		"glb": glb_path_for(id),
		"scale": float(raw.get("scale", DEFAULT_SCALE)),
		"y_offset": float(raw.get("y_offset", DEFAULT_Y_OFFSET)),
		"yaw_deg": float(raw.get("yaw_deg", DEFAULT_YAW_DEG)),
	}

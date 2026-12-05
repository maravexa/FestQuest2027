## Stable product layer classification. Map ids remain compatible with old save files.
class_name FestQuestMapLayer
extends RefCounted

enum Kind { UNKNOWN, OVERWORLD, YOUNGER_SCROLLS, VAMPIRATES }

const APARTMENT: StringName = &"fq_apartment"
const ROCHESTER: StringName = &"fq_rochester"
const START_MAP: StringName = ROCHESTER
const YOUNGER_SCROLLS_ENTRY: StringName = &"festival"
const VAMPIRATES_ENTRY: StringName = &"island_27_crimson"


static func for_map(map_id: StringName) -> Kind:
	match map_id:
		APARTMENT, ROCHESTER, &"fq_road_lab":
			return Kind.OVERWORLD
		&"festival", &"plaza":
			return Kind.YOUNGER_SCROLLS
	var prefix: String = String(map_id).get_slice("_", 0)
	match prefix:
		"procgen", "dungeon", "blank", "infinite", "idungeon":
			return Kind.YOUNGER_SCROLLS
		"island", "isldungeon":
			return Kind.VAMPIRATES
	return Kind.UNKNOWN


static func is_vr(map_id: StringName) -> bool:
	var kind := for_map(map_id)
	return kind == Kind.YOUNGER_SCROLLS or kind == Kind.VAMPIRATES

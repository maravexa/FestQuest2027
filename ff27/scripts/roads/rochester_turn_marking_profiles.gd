## Versioned, opt-in game marking layouts, not a survey of real turn restrictions.
## The South Avenue two-lane pilot is an explicit representative profile on the
## existing one-way carriageway, never a fallback for arbitrary local roads.
extends RefCounted

const SOUTH_BROAD := Vector2(404.04,-200.01)
const SOUTH_INBOUND_ID := "437631564"
const SOUTH_FEED := [Vector2(339.19,-409.36),Vector2(370.86,-313.21),
	Vector2(379.97,-281.69),Vector2(387.54,-256.0),SOUTH_BROAD]
const SOUTH_EXITS := {"left":"800009975","through":"437631914","right":"437631592"}
const SOUTH_TURNS := ["left","through_right"]


static func south_lanes(row: Array) -> bool:
	if str(row[9])!=SOUTH_INBOUND_ID or str(row[7])!="South Avenue" or str(row[8])!="FT" 			or absf(float(row[4]))>0.01 or absf(float(row[5]))>0.01 or float(row[6])<3.9:
		return false
	for i in range(1,SOUTH_FEED.size()):
		if Vector2(row[0],row[1]).distance_squared_to(SOUTH_FEED[i-1])<0.002 				and Vector2(row[2],row[3]).distance_squared_to(SOUTH_FEED[i])<0.002:
			return true
	return false


static func south_junction(row: Array, topology: RefCounted) -> bool:
	if not south_lanes(row) or Vector2(row[2],row[3]).distance_squared_to(SOUTH_BROAD)>0.002:
		return false
	var port: Dictionary = topology.port(row,false)
	var found := {}
	for leg: Dictionary in port.legs:
		var connected: Array = leg.row
		var id := str(connected[9])
		var oneway := str(connected[8])
		# An exit direction must travel out of the shared grade-zero node.
		if leg.start and oneway=="TF" or not leg.start and oneway=="FT":
			continue
		if absf(float(connected[4 if leg.start else 5]))>0.01:
			continue
		found[id] = true
	return SOUTH_EXITS.values().all(func(id: String): return found.has(id))

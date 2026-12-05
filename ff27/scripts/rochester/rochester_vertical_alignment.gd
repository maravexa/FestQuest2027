## Longitudinal game alignment authored against NYS centerline topology and USGS
## bare-earth terrain. Grade IDs still define connectivity, not physical height.
## Bounded profiles: I-490/590 east interchange and East Main across the Genesee.
extends RefCounted

const OrdinaryAlignment = preload("res://ff27/scripts/rochester/rochester_ordinary_alignment.gd")
const DeckRepairs = preload("res://ff27/scripts/rochester/rochester_deck_repairs.gd")
const CorridorPilot = preload("res://ff27/scripts/rochester/rochester_south_broad_pilot.gd")
const CITY_MAIN := "East Main Street"
const CITY_WEST := Vector2(154.96,-351.47)
const CITY_EAST := Vector2(339.19,-409.36)
const CITY_WEST_NEIGHBOR := Vector2(104.33,-337.09)
const CITY_EAST_NEIGHBOR := Vector2(411.90,-428.88)
const MAIN := "I-490"
const NORTH_RAMP := "Exit 5 Interstate 590 Northbound to Interstate 490 Eastbound"
const SOUTH_RAMP := "Exit 5 State Route 590 Southbound to Interstate 490 Westbound"
const WINTON := "Exit 20 Interstate 490 Westbound to Winton Road North"
const NORTH_JOIN := Vector2(5333.15,1260.02)
const SOUTH_JOIN := Vector2(5380.4,1258.79)
const WEST_JOIN := Vector2(5079.35,1153.03)

const MAIN_PROFILE := [
	Vector2(4983.02,144.02), Vector2(5040.0,144.50), Vector2(5140.0,145.65),
	Vector2(5300.0,143.70), Vector2(5420.0,146.28), Vector2(5500.0,145.15),
	Vector2(5620.0,141.60), Vector2(5700.0,141.05)
]
const NORTH_PROFILE := [
	Vector2(5025.0,147.96), Vector2(5100.0,147.10), Vector2(5211.9,145.15),
	Vector2(5270.0,142.74), Vector2(5302.0,142.95), Vector2(NORTH_JOIN.x,144.18)
]
const SOUTH_PROFILE := [
	Vector2(SOUTH_JOIN.x,145.80),Vector2(5455.0,145.14),Vector2(5540.29,142.10),
	Vector2(5605.12,139.28),Vector2(5670.0,138.83),Vector2(5729.8,138.48)
]
var inventory_decks := preload("res://ff27/scripts/rochester/rochester_inventory_profiles.gd").new()
var _north: Array = []
var _south: Array = []
var _winton_correction := 0.0
var enabled := false
var city_enabled := false
var _city: Array = []
var _city_ties := Vector2.ZERO
var corridor := CorridorPilot.new()
var repairs := DeckRepairs.new()
const CompanionRecords = preload("res://ff27/data/rochester/rochester_companion_carriageways.gd")
var companions := DeckRepairs.new()
var ordinary := OrdinaryAlignment.new()
var monroe_cut := preload("res://ff27/scripts/rochester/rochester_monroe_cut.gd").new()
var network_fit := preload("res://ff27/scripts/rochester/rochester_network_alignment.gd").new()


func prepare(roads: Dictionary, imported: Callable) -> void:
	_prepare_existing(roads,imported)
	inventory_decks.prepare(roads,true,repairs.supersedes_inventory_edge)
	ordinary.prepare(roads,imported,intersects_segment)
	network_fit.prepare(roads)
	monroe_cut.prepare(roads)


func _prepare_existing(roads: Dictionary, imported: Callable) -> void:
	_prepare_city(roads,imported)
	corridor.prepare(imported)
	repairs.prepare(roads,imported)
	var companion_tiles := {}
	for tile: String in CompanionRecords.TILES:
		if roads.has(tile):
			companion_tiles[tile] = roads[tile]
	companions.prepare(companion_tiles,imported,CompanionRecords.PATHS)
	# Fail closed on a rebuilt/mismatched pack: the chosen ramp seams must
	# still be exact same-tag connections. Never substitute a nearby crossing.
	var needed := [[NORTH_JOIN,NORTH_RAMP],[SOUTH_JOIN,SOUTH_RAMP],[WEST_JOIN,WINTON]]
	for pair: Array in needed:
		if not _has_port(roads,pair[0],MAIN) or not _has_port(roads,pair[0],pair[1]):
			return
	_north = NORTH_PROFILE.duplicate()
	_south = SOUTH_PROFILE.duplicate()
	_north[-1].y = _main_height(NORTH_JOIN,float(imported.call(NORTH_JOIN,0.0,MAIN)))
	_south[0].y = _main_height(SOUTH_JOIN,float(imported.call(SOUTH_JOIN,0.0,MAIN)))
	_south[-1].y = float(imported.call(Vector2(5729.8,986.73),0.0,SOUTH_RAMP))
	var west_base := float(imported.call(WEST_JOIN,0.0,MAIN))
	_winton_correction = _main_height(WEST_JOIN,west_base)-west_base
	enabled=true


func _prepare_city(roads: Dictionary, imported: Callable) -> void:
	if not (_has_port(roads,CITY_WEST,CITY_MAIN) and _has_port(roads,CITY_EAST,CITY_MAIN) \
			and _has_port(roads,CITY_WEST,"Graves Street") and _has_port(roads,CITY_EAST,"South Avenue")):
		return
	var west := float(imported.call(CITY_WEST,0.0,CITY_MAIN))
	var east := float(imported.call(CITY_EAST,0.0,CITY_MAIN))
	if east-west<3.5 or east-west>8.0:
		return # Changed source/terrain; revalidate planned abutments before use.
	_city = [
		Vector2(CITY_WEST.x,west),Vector2(178.0,west+0.28),
		Vector2(226.0,west+1.62),Vector2(266.0,west+3.58),
		Vector2(310.0,east-0.75),Vector2(CITY_EAST.x,east)
	]
	var previous := CITY_WEST.move_toward(CITY_WEST_NEIGHBOR,2.5)
	var next := CITY_EAST.move_toward(CITY_EAST_NEIGHBOR,2.5)
	_city_ties.x=clampf((west-float(imported.call(previous,0.0,CITY_MAIN)))/(CITY_WEST.x-previous.x),-0.02,0.045)
	_city_ties.y=clampf((float(imported.call(next,0.0,CITY_MAIN))-east)/(next.x-CITY_EAST.x),-0.025,0.045)
	city_enabled=true


func covers(p: Vector2, route: String) -> bool:
	if route==CITY_MAIN:
		return city_enabled and p.x>=CITY_WEST.x-0.002 and p.x<=CITY_EAST.x+0.002 \
			and absf(p.y-lerpf(CITY_WEST.y,CITY_EAST.y,(p.x-CITY_WEST.x)/(CITY_EAST.x-CITY_WEST.x)))<8.0
	if not enabled or p.x<4983.02 or p.x>5731.0 or p.y<980.0 or p.y>1510.0:
		return false
	match route:
		MAIN:
			return p.x<5700.0 and absf(p.y-(1180.0+(p.x-5140.0)*0.45))<98.0
		NORTH_RAMP:
			return p.x>5025.0 and p.x<=NORTH_JOIN.x+0.005
		SOUTH_RAMP:
			return p.x>=SOUTH_JOIN.x-0.005 and p.x<=5729.8
		WINTON:
			return p.distance_squared_to(WEST_JOIN)<110.0*110.0
	return false


func pilot_manifest() -> Dictionary:
	return corridor.manifest


func intersects_segment(a: Vector2,b: Vector2,route: String,ga:float=INF,gb:float=INF) -> bool:
	if companions.matches_segment(a,b,route,ga,gb):
		return true
	if inventory_decks.matches_segment(a,b,route,ga,gb) or corridor.matches_segment(a,b,route,ga,gb) or repairs.matches_segment(a,b,route,ga,gb):
		return true
	if route==CITY_MAIN:
		return city_enabled and maxf(a.x,b.x)>CITY_WEST.x and minf(a.x,b.x)<CITY_EAST.x \
			and maxf(a.y,b.y)>CITY_EAST.y-10.0 and minf(a.y,b.y)<CITY_WEST.y+10.0
	return enabled and route in [MAIN,NORTH_RAMP,SOUTH_RAMP,WINTON] \
		and maxf(a.x,b.x)>4983.0 and minf(a.x,b.x)<5731.0 \
		and maxf(a.y,b.y)>980.0 and minf(a.y,b.y)<1510.0


func height(p: Vector2, route: String, original: float, level:float=0.0) -> float:
	# The creek BIN's old eastbound fit inferred a hump. Actual station
	# returns on both carriageways supersede it, never the road below.
	var companion:float=companions.height_at(p,route,level)
	if is_finite(companion):
		return companion
	var surface:=inventory_decks.height_at(p,route,level)
	if is_finite(surface):
		# Heights are packed as integer mm. A pinned tie representing exactly
		# the imported elevation must return it, not introduce a 0.5mm ledge
		# against a neighboring row that correctly keeps the original float.
		return original if absf(surface-original)<=0.000505 else surface
	return monroe_cut.height(p,route,level,_base_height(p,route,original,level))


func _base_height(p: Vector2, route: String, original: float, level:float) -> float:
	var pilot_height:=corridor.height_at(p,level,route)
	if is_finite(pilot_height):
		return pilot_height
	if not covers(p,route):
		var corrected := repairs.height_at(p,route,level)
		if is_finite(corrected):
			return corrected
		var conditioned := ordinary.height_at(p,route,level)
		return conditioned if is_finite(conditioned) else original + network_fit.correction(p,route,level)
	match route:
		CITY_MAIN:
			return _curve(_city,p.x,_city_ties.x,_city_ties.y)
		MAIN:
			return _main_height(p,original)
		NORTH_RAMP:
			# Preserve the original grade-separated west crossing before the
			# designed segment; fade before the sharp DEM valley appears.
			return lerpf(original,_curve(_north,p.x),smoothstep(5025.0,5091.0,p.x))
		SOUTH_RAMP:
			return lerpf(original,_curve(_south,p.x),1.0-smoothstep(5700.0,5729.8,p.x))
		WINTON:
			return original + _winton_correction*(1.0-smoothstep(0.0,110.0,p.distance_to(WEST_JOIN)))
	return original


static func _main_height(p: Vector2, original: float) -> float:
	return lerpf(original,_curve(MAIN_PROFILE,p.x),
		smoothstep(4983.02,5052.0,p.x)*(1.0-smoothstep(5610.0,5700.0,p.x)))


# Shape-preserving cubic Hermite. Opposed secants make a level crest/sag,
# not a flat road. Monotone derivatives prevent spline overshoot or phantom dips.
static func _curve(knots: Array, station: float, start_slope: float = INF, end_slope: float = INF) -> float:
	for i in range(1,knots.size()):
		var a: Vector2 = knots[i-1]
		var b: Vector2 = knots[i]
		if station>b.x and i<knots.size()-1:
			continue
		var length := b.x-a.x
		var t := clampf((station-a.x)/length,0.0,1.0)
		var slope := (b.y-a.y)/length
		var m0 := (start_slope if is_finite(start_slope) else slope) if i==1 else _slope(knots[i-2],a,b)
		var m1 := (end_slope if is_finite(end_slope) else slope) if i==knots.size()-1 else _slope(a,b,knots[i+1])
		return lerpf(a.y,b.y,t*t*(3.0-2.0*t))+length*t*(1.0-t)*((1.0-t)*m0-t*m1)
	return knots[-1].y


static func _slope(a: Vector2,b: Vector2,c: Vector2) -> float:
	var prev := (b.y-a.y)/(b.x-a.x)
	var next := (c.y-b.y)/(c.x-b.x)
	if prev*next<=0.0:
		return 0.0
	return 2.0*prev*next/(prev+next)


static func _has_port(roads: Dictionary, p: Vector2, route: String) -> bool:
	var tile := Vector2i(floori(p.x/256.0),floori(p.y/256.0))
	for y in range(-1,2):
		for x in range(-1,2):
			for row: Array in roads.get("%d,%d"%[tile.x+x,tile.y+y],[]):
				if row[7]!=route:
					continue
				for i in [0,2]:
					if absf(row[4+(1 if i==2 else 0)])<0.01 and p.distance_squared_to(Vector2(row[i],row[i+1]))<0.0001:
						return true
	return false

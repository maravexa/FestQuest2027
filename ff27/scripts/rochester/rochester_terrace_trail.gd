## First evidence-backed park strip: east Pont de Rennes landing to the
## Brewery Line overlook. Fit independently from public 2023 state RGB and
## USGS 3DEP; no raw City vectors, imagery, proposed Heritage Walk or lower
## bank shortcuts ship. See rochester-citygen-evidence.md.
extends "res://ff27/scripts/rochester/rochester_park_path.gd"

const ARRIVAL := Vector2(-95.8,-1163.6)
const LABEL := "High Falls Terrace Trail"
const APPROACH_ID := "437628563"
const KNOBS: Array[Vector3] = [
	Vector3(-107.32,151.32,-1171.89), Vector3(-104.0,151.53,-1170.5),
	Vector3(-95.8,151.94,-1163.6), Vector3(-83.2,152.55,-1159.5),
	Vector3(-56.0,153.26,-1151.48), Vector3(-33.25,153.70,-1143.35),
	Vector3(-9.85,154.18,-1134.90), Vector3(4.12,154.43,-1129.72),
	Vector3(14.7,154.55,-1122.62), Vector3(20.38,154.60,-1118.98),
]


func configure() -> bool:
	return prepare(KNOBS,PackedFloat32Array([2.05,2.0,1.66,1.60,1.62,1.6,1.64,1.68,1.94,2.10]))



func fit_bridge_approach(rows:Dictionary,sample:Callable)->void:
	var strips:Array[Array]=[]
	for row:Array in rows.get("-1,-5",[]):
		if str(row[9])==APPROACH_ID and maxf(absf(row[4]),absf(row[5]))<0.1:
			strips.append(sample.call(row))
	fit_pavement_edges(strips)

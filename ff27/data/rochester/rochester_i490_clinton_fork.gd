## I-490 westbound Exit 16 at South Clinton. Published 2023 aerial measurements
## in a frame parallel to the carriageways, not a replacement GPS centerline.
extends RefCounted

const SITES := [
	{
		"id": "clinton_wb_exit",
		"axis": Vector2(0.46710628, 0.88420118),
		"tiles": Rect2i(3, 1, 2, 4),
		"direction": -1.0,
		"shared_side": 1.0,
		"main_ids": ["441656524", "437658710", "437658709", "437634079", "437634189", "437634417", "437635039"],
		"ramp_ids": ["437995387", "442403721", "437658712", "441656530"],
		"join": Vector2(986.25, 788.80),
		"mouth": 856.14146,
		"main_control": [Vector2(834.35,512.00), Vector2(873.19,579.30)],
		"ramp_control": [Vector2(943.32,695.54), Vector2(851.06,512.00)],
		"inventory": 812,
		"through": 2,
		"far_lanes": 4,
		"lane_m": 3.749,
		"aux_lane_count": 2,
		"aux_lane_m": 3.749,
		"ramp_half_m": 4.9,
		"aux_shoulder_m": 1.25,
		"normal_shoulder_m": 1.55,
		"inner_shoulder_m": 0.6096,
		# Stations are axis dot world X/Z. Relative to the graph port the
		# separate physical mouth is at -302m; paint opens near -115m and
		# lane-drop dots start near the west side of the Averill overpass.
		"stations": [
			[811.14146, -1.0, 1.0, 0.0],
			[856.14146, -1.0, 1.0, 1.0],
			[878.14146, 4.20, 1.0, 1.0],
			[908.14146, 3.65, 1.0, 1.0],
			[938.14146, 2.85, 1.0, 1.0],
			[968.14146, 2.25, 1.0, 1.0],
			[1003.14146, 1.30, 1.0, 1.0],
			[1033.14146, 0.10, 1.0, 1.0],
			[1045.14146, 0.0, 1.0, 1.0],
			[1243.14146, 0.0, 1.0, 1.0],
			[1298.14146, 0.0, 1.0, 1.0],
			[1425.31146, 0.0, 1.0, 0.0],
		],
		"paint_shift": [
			[811.14146, 2.65], [856.14146, 2.55], [908.14146, 0.7],
			[968.14146, -0.3], [1045.14146, -0.5], [1158.14146, -1.8],
			[1243.14146, -1.7], [1298.14146, -1.6], [1425.31146, -3.749],
		],
		"aux_marking_mix": [[811.14146,1.0], [1245.14146,1.0], [1268.14146,0.0], [1425.31146,0.0]],
	},
]

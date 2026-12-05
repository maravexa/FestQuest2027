## Rochester motorway fork recipes. All coordinates are world metres (EPSG:26918).
extends RefCounted

const Exit21 := preload("res://ff27/data/rochester/rochester_i490_exit21_merge.gd")
const Clinton := preload("res://ff27/data/rochester/rochester_i490_clinton_fork.gd")

## A site's axis points toward increasing station, regardless of traffic.
## traffic direction=+1 / -1 relative to the axis; shared_side=+1 / -1
## says which side of the cross-mouth carries the auxiliary surface.
## Optional tile filter is a Rect2i; default covers the recipes on tile row 4.
## Road-aligned section profiles: [easting, painted gore width, aux lane
## fraction, extent of full authored carriageway (0=return to base)].
## Control points derived from the spring 2023 state aerial, not a survey.
## Each entrance/exit reuses the same geometry and marking machinery.
const SITES := [
	{
		"id":"culver_wb_exit", "direction":-1.0, "main_ids":["442396988","515877788"],
		"ramp_ids":["515877736"], "join":Vector2(3410.22,1119.33), "mouth":3176.0,
		"main_control":[Vector2(3103.62,1147.49),Vector2(3229.02,1135.45)],
		"ramp_control":[Vector2(3093.16,1132.94),Vector2(3185.57,1124.11)],
		"lane_m":3.749, "inventory":12684, "through":3,
		"stations":[[3131.0,-1.0,1.0,0.0],[3176.0,-1.0,1.0,1.0],
			[3228.0,5.85,1.0,1.0],[3290.0,2.10,1.0,1.0],[3328.0,.70,1.0,1.0],
			[3352.0,0.0,1.0,1.0],[3505.0,0.0,1.0,1.0],[3556.73,0.0,1.0,0.0]],
		"paint_shift":[[3131.0,0.0],[3328.0,0.0],[3490.0,-1.8745],[3556.73,-1.8745]],
		"far_lanes":4,
	},
	{
		"id":"culver_eb_entry", "direction":1.0, "main_ids":["437635126","515877706"],
		"ramp_ids":["437635184"], "join":Vector2(3380.27,1159.10), "mouth":3260.0,
		"main_control":[Vector2(3197.47,1158.15),Vector2(3328.0,1158.83)],
		"ramp_control":[Vector2(3226.14,1170.82),Vector2(3304.24,1166.99)],
		"lane_m":3.6576, "inventory":50083, "through":3,
		"stations":[[3215.0,-1.0,1.0,0.0],[3260.0,-1.0,1.0,1.0],
			[3290.0,3.1,1.0,1.0],[3328.0,1.75,1.0,1.0],[3372.0,0.0,1.0,1.0],
			[3424.0,0.0,1.0,1.0],[3520.0,0.0,0.0,1.0],[3552.09,0.0,0.0,0.0]],
		"paint_shift":[[3215.0,0.0],[3552.09,0.0]],
		"far_lanes":3,
	},
	{
		# West-side Culver entrance, heading toward Monroe. The route graph
		# joins at 2729.30, but the aerial shows a joined merge taper earlier.
		"id":"culver_wb_entry", "direction":-1.0, "shared_side":-1.0,
		"main_ids":["437635260","442397021"], "ramp_ids":["437635261"],
		"join":Vector2(2729.30,1180.32), "mouth":2880.0,
		"main_control":[Vector2(2864.75,1169.82),Vector2(3034.07,1153.69)],
		"ramp_control":[Vector2(2901.11,1152.04),Vector2(2816.0,1164.19)],
		"lane_m":3.81, "inventory":19066, "through":3,
		"stations":[[2594.03,0.0,1.0,1.0],[2670.0,0.0,1.0,1.0],
			[2729.30,0.0,1.0,1.0],[2790.25,0.0,1.0,1.0],[2835.0,1.4,1.0,1.0],
			[2880.0,-1.0,1.0,1.0],[2925.0,-1.0,1.0,0.0]],
		"paint_shift":[[2594.03,0.0],[2925.0,0.0]],
		"far_lanes":3,
	},
	{
		# Monroe WB shares the continuous auxiliary lane from the Culver
		# entrance. At X2594.03 both sites use this same transverse section.
		"id":"monroe_wb_exit", "direction":-1.0,
		"main_ids":["437635517","437635348","442397021"], "ramp_ids":["515877620"],
		"join":Vector2(2510.42,1201.04), "mouth":2320.0,
		"main_control":[Vector2(2304.0,1221.61),Vector2(2398.36,1213.37)],
		"ramp_control":[Vector2(2357.75,1205.22),Vector2(2312.79,1205.95)],
		"lane_m":3.81, "inventory":27457, "through":3,
		"stations":[[2275.0,-1.0,1.0,0.0],[2320.0,-1.0,1.0,1.0],
			[2360.0,5.5,1.0,1.0],[2398.36,3.2,1.0,1.0],[2420.0,.7,1.0,1.0],
			[2450.0,0.0,1.0,1.0],[2594.03,0.0,1.0,1.0]],
		"paint_shift":[[2275.0,0.0],[2594.03,0.0]],
		"far_lanes":3,
	},
	{
		# Monroe EB entry joins the continuous right auxiliary lane toward
		# Culver. The extension is matched to the state aerial at X2560.0.
		"id":"monroe_eb_entry", "direction":1.0,
		"main_ids":["437635576","437635425","437635406"], "ramp_ids":["437635623"],
		"join":Vector2(2477.44,1222.47), "mouth":2350.0,
		"main_control":[Vector2(2329.79,1235.37),Vector2(2477.44,1222.47)],
		"ramp_control":[Vector2(2334.41,1246.41),Vector2(2397.53,1237.57)],
		"lane_m":3.6576, "inventory":57957, "through":3,
		"stations":[[2305.0,-1.0,1.0,0.0],[2350.0,-1.0,1.0,1.0],
			[2397.53,1.0,1.0,1.0],[2425.0,.15,1.0,1.0],[2477.44,0.0,1.0,1.0],
			[2560.0,0.0,1.0,1.0]],
		"paint_shift":[[2305.0,0.0],[2560.0,0.0]],
		"far_lanes":3,
	},
	{
		"id":"culver_eb_exit", "direction":1.0, "shared_side":-1.0,
		"main_ids":["437635406","437635366"], "ramp_ids":["515877799"],
		"join":Vector2(2606.22,1209.44), "mouth":2880.0,
		"main_control":[Vector2(2816.0,1189.36),Vector2(2937.44,1177.73)],
		"ramp_control":[Vector2(2868.96,1199.52),Vector2(2901.63,1196.19)],
		"lane_m":3.6576, "inventory":57957, "through":3,
		"stations":[[2560.0,0.0,1.0,1.0],[2606.22,0.0,1.0,1.0],
			[2690.0,0.0,1.0,1.0],[2740.0,2.9,1.0,1.0],[2805.77,5.6,1.0,1.0],
			[2880.0,-1.0,1.0,1.0],[2925.0,-1.0,1.0,0.0]],
		"paint_shift":[[2560.0,0.0],[2925.0,0.0]],
		"far_lanes":3,
	},
] + Clinton.SITES + [Exit21.SITE]

## Registered NYS 2023 aerial tapers: shared stations are projected metres.
## Inventory rows: start XYZ in the same axis, directional lanes, width m, RIS object ID.
## Keep NYS Streets graph endpoints for routing, separate from paved mouths.
extends RefCounted

const CORRIDORS := [
	{"id":"goodman_west_wb","axis":Vector2(.72,.694),"tiles":Rect2i(4,3,2,2),
		"main":["437635174","437635344","442397052"],"direction":-1.0,
		"inventory":[[Vector2(1067.5,941.2),4,3.74904,54673],[Vector2(1149.4,1079.6),3,3.74904,29210]],
		"branches":[["goodman_wb_entry",["437635316","442397058"],Vector2(1183.15,1116.96),1714.0,-1.0,-1.0,103.0]]},
	{"id":"goodman_west_eb","axis":Vector2(.72,.694),"tiles":Rect2i(4,3,2,2),
		"main":["437635287","437635393","437635680"],"direction":1.0,
		"inventory":[[Vector2(968.3,793.9),4,3.81,44163],[Vector2(1213.2,1167.9),3,3.6576,12662]],
		"branches":[["goodman_eb_exit",["437635420","437635727"],Vector2(1180.43,1139.11),1745.0,-1.0,1.0,110.0]]},
	{"id":"goodman_monroe_eb","axis":Vector2.RIGHT,"tiles":Rect2i(5,4,4,3),
		"main":["442397104","442397098","442397082","437635631"],"direction":1.0,
		"inventory":[[Vector2(1415.3,1263.0),3,3.6576,55276],[Vector2(1862.1,1280.5),3,3.6576,687]],
		"branches":[["goodman_eb_entry",["442397105"],Vector2(1763.50,1289.69),1616.0,1.0,1.0,224.0,65.0],
			["monroe_eb_exit",["437635705"],Vector2(1790.34,1287.63),1945.0,-1.0,1.0,222.0]]},
	{"id":"goodman_monroe_wb","axis":Vector2.RIGHT,"tiles":Rect2i(5,4,4,3),
		"main":["442397089","437635661","437635652","437635560"],"direction":-1.0,
		"inventory":[[Vector2(1447.7,1255.7),3,3.74904,13133],[Vector2(1495.0,1265.3),3,3.74904,61465],
			[Vector2(1639.0,1279.6),3,3.74904,4605],[Vector2(1799.6,1270.8),3,3.74904,14920]],
		"branches":[["goodman_wb_exit",["515877814"],Vector2(1792.14,1271.56),1645.0,1.0,-1.0,215.0],
			["monroe_wb_entry",["437635653"],Vector2(1821.70,1268.59),1930.0,-1.0,-1.0,203.0]]},
	{"id":"clinton_south_eb","axis":Vector2(.55,.835),"tiles":Rect2i(2,1,2,3),
		"main":["437633419","441656504","441656506","437633645","437634101"],"direction":1.0,
		"inventory":[[Vector2(590.3,333.6),3,3.6576,64237],[Vector2(700.5,426.4),3,3.6576,24238],
			[Vector2(756.4,458.4),4,3.6576,52553],[Vector2(807.4,497.2),4,3.81,43986]],
		"branches":[["south_sh940t_entry",["441656517","441656518"],Vector2(814.84,505.45),798.0,1.0,-1.0,117.0,106.0],
			["south_avenue_eb_entry",["441656500","441656497"],Vector2(834.55,539.30),838.0,1.0,1.0,133.0]]},
]

# Rochester Map Presentation

The **M** key opens the Overworld map edge-to-edge. Pan, zoom, and waypoint
selection use the cartography layer underneath translucent status chips and
floating button groups. These overlays do not take height away from the map.
Status and help do not intercept map input. Close with **M**, **Esc**, or the
Close button. Use the on-screen **+ / −** controls or the scroll wheel to zoom;
drag to pan and click/tap to choose a waypoint. **Playtest** opens a compact selector with the four existing named markers;
**Clear Waypoint** is shown only when a waypoint exists, and **Fast Travel**
is for Dev on-foot relocation. The selector closes on Escape or an outside
press without replacing the selected destination. **Center on me** restores
the map center. A single compact route chip reports the current selection;
when there is no selection or travel message, the chip is hidden.

Both map views draw the same street-following route when the route service has
one. Without it, they show the waypoint marker without drawing a false
straight-line driving guide. The minimap shares the cartographic cache with
the main map; there is no second rendered world.

The regular waypoint contract
`res://tools/verify_festquest_rochester_waypoints.tscn` checks the full map
extent, zoom controls, input routing, layout at 1920×1080 and 720×540,
and normal/Dev waypoint interactions. Set `FQ_ROCHESTER_CAPTURE=1` in a
private GPU session for matching screen captures. These checks do not replace
physical Android-device testing.

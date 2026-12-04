# Rochester Map Presentation

The **M** key opens the Overworld map edge-to-edge. Pan, zoom, and waypoint
selection use the cartography layer underneath translucent status chips and
floating button groups. These overlays do not take height away from the map.
Status and help do not intercept map input. Close with **M**, **Esc**, or the
Close button. Use the on-screen **+ / −** controls or the scroll wheel to zoom;
Mouse-wheel and trackpad wheel pulses ease around the pointer, keeping its
world location fixed unless the camera reaches the map edge. Dragging
grabs the displayed map directly, with no inertial coast or waypoint placed
on release. A click or named shortcut cancels pending wheel motion. Click/tap
to choose a waypoint. **Playtest** opens a compact selector with the four existing named markers;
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

## Scale, layer order, and simulation

The metro lens draws the Interstate and signed regional spines. City scale
adds connecting streets. Neighborhood scale reveals local streets, while
street scale adds service ways, local names, and landmarks. Importance and
duplicate-name suppression run before the visible label budget; text
collision checks respect floating controls. The ordered layers are
water/terrain context → roads → optional traffic → labels → GPS → pins.
The map uses the same map data and route lines as the minimap. Road ranks are
visual: the format-1 GIS retains route shields but does not contain a general
functional-class field. Long unshielded streets can be promoted as recognizable
corridors without asserting a jurisdiction, legal road class, or speed.

**Traffic** is off initially and is only drawn in the full map. It displays
simulated free-flow, slow and heavy roads for the in-game time and day; it is
not live Rochester traffic. Coverage varies by road and zoom; uncolored roads
are not reports of light traffic. At metro scale the overlay shows highways
only. At city scale it adds arterials; ramps and collectors appear closer in,
and lightly colored streets only appear at street scale.
The map samples at most twice per second while the layer is open, rebuilds
its tile index only when model geometry changes, and draws at most nine batched tones
from green to red without a separate 3D pass. GPS stays above the traffic ink.

The optional Lake Ontario extension uses separately supplied surveyed water
and pier shapes and game POIs. Both maps share pre-triangulated water geometry;
the world map fits the envelope of the city and optional north extension. The
**Port & Waterfront** Playtest choice marks a land point and opens at street
scale when the extension is installed. **High Falls / Pont de Rennes** opens
the west-bank street-detail map when the river viewport fixture is available.
Not all terrain or authored locations can be routed to.

The progressive scale and feature ranking follow
[MapLibre's layer and label guidance](https://maplibre.org/maplibre-style-spec/layers/);
no external tile provider or client is used. Road and traffic draw batches
store world coordinates, reuse a one-tile margin through small camera moves,
and apply a shared view transform rather than reprojecting every line vertex.
Water batching uses
[Godot CanvasItem meshes](https://docs.godotengine.org/en/stable/classes/class_canvasitem.html).

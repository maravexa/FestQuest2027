# Rochester Ambient Road Traffic

Rochester traffic takes legal directed arcs from the same grade-aware graph as GPS. Nothing infers a turn from a 2D crossing, a road name or a tile boundary. Through-lane offsets use the existing road paint profiles and state-backed highway lane widths. Vehicle speeds use the same posted, overridden and class-default limits as the player HUD. Ambient demand samples the time-of-day model behind the optional map overlay; the overlay is a demand estimate, not live counts of the bounded game vehicles.

## Simulation and Draw Budget

- Vehicles have a stable ID, position, lane, color and a procedural driver's skin and clothing seed. Motion is capped at 68 kinematic actors with eight updates per second. At typical streaming speeds an actor continues into the near ring instead of being replaced by a different car. A long teleport deliberately reseeds; no vehicles are simulated permanently across the whole map or carried between saves.
- Eight pooled mesh batches draw two real-car detail tiers from the same CC0
  Spectral GT RS used by the player: paint/bodywork, trim/wheels, clear glass,
  and head/tail lamps. The near tier retains the closed doors, real window
  frames and tire silhouette, draws bounded near shadows, and adds one shared
  seated MakeHuman driver batch. Both tiers are baked offline; the distant tier
  still has the actual car shape. The renderer never replaces an approaching
  car with a different simulated ID. It switches tiers with distance hysteresis.
  Lamp faces brighten on braking without allocating dynamic lights per car.
  A collision pool of at most 18 contacts is separate from both visual tiers.
- Segment changes blend adjacent lane samples. Grade-separated roads keep separate route connections and signal checks reject wrong headings or decks. Existing collision/detail readiness controls drawing; it never rerolls a vehicle's itinerary. The first ambient population is built only after the world can be entered.
- Player autopilot and NPCs are consumers of the same braking envelope. Validated signal plans and paint stop bars constrain speed even if the signal's meshes are beyond the visual cap. Yield decisions account for opposing vehicles and active pedestrian crossings. Signal phases are game plans, not measured live hardware timings.

The draw budget follows [Godot's MultiMesh optimization guidance](https://docs.godotengine.org/en/stable/tutorials/performance/using_multimesh.html).
A MultiMesh cannot cull individual instances, so population/streaming rules
bound the submitted instances before the renderer sees them.

## Player Road Pilot

While seated in a road vehicle, use **M** to drop a road waypoint, then close the
map. Face the route and press **K** to engage Road Pilot. Steer, brake, or use
the pedals to take over. The pilot shares the speed limits, traffic constraints
and verified signal phases above; it is a waypoint-following feature, not a
guarantee of navigating an unmapped sign, blocked intersection or off-road
shortcut. Initial live verification used the stock menus and drove 39 metres on
Fitzhugh, peaked at 24 mph under the 25 mph limit and came to a standstill 1.8
metres from the pin.

## Verification and Limits

`tools/verify_rochester_road_traffic.tscn` exercises route IDs, one-way lanes, grade-aware ports, red/yellow and crossing policy, lead pacing, population bounds, tile-readiness gating and identity continuity. `tools/verify_rochester_live_traffic.tscn` opens the stock menus and checks spawned traffic, deck collisions and validated signal plans in downtown Rochester. Run both with a disposable Godot user-data directory; the live fixture also requires `FQ_CONTRACT_USER_ROOT` to name its parent.

The current traffic lineup uses a single credible car model with color
variation. There are no opportunistic lane changes, network-wide OD journeys,
blocked-route replanning, parking lifecycle, or real-time agency counts. Keep the visual and collision budgets when adding any higher-detail traffic models; don't instance the full player avatar and vehicle scenes at every spawn. Keep road graph legality authoritative when refining junction conflict behavior and mapped stop control.

On native Compatibility (RX 6700 XT), the real-car pack installed its shared
batches in 1.03 ms of CPU after the city was playable. All 30 observed cars
retained their IDs and moved in the 4.1-second trial; all 19 sampled visible
lanes hit actual road colliders. The matched close reference showed the retained
vehicle shell, real wheels and glazing with the fitted seated MakeHuman driver
under the roof. The street view submitted 62,129 triangles for two near cars,
17 distant cars and two drivers. Present intervals for this frozen street
camera were 16.75 ms median / 17.73 ms p95 with traffic in the warmed pass,
compared to 16.63 / 17.95 ms with the traffic visuals hidden. The first on
sample had a 31.43 ms p95; this short capture does not establish a GPU frame
cost or sustained high-speed frame rate. The runtime shape pool deliberately
delays recycling a retired contact and does not add a new collider within eight
metres of the player. Geometry-only fixtures can disable contacts without
changing normal-campaign defaults.

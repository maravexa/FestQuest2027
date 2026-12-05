# Rochester Ambient Road Traffic

Rochester traffic takes legal directed arcs from the same grade-aware graph as GPS. Nothing infers a turn from a 2D crossing, a road name or a tile boundary. Through-lane offsets use the existing road paint profiles and state-backed highway lane widths. Vehicle speeds use the same posted, overridden and class-default limits as the player HUD. Ambient demand samples the time-of-day model behind the optional map overlay; the overlay is a demand estimate, not live counts of the bounded game vehicles.

## Simulation and Draw Budget

- Vehicles have a stable ID, position, lane, color and a procedural driver's skin and clothing seed. Motion is capped at 68 kinematic actors with eight updates per second. At typical streaming speeds an actor continues into the near ring instead of being replaced by a different car. A long teleport deliberately reseeds; no vehicles are simulated permanently across the whole map or carried between saves.
- Each car model has eight pooled mesh batches across two real-car tiers:
  paint/bodywork, trim/wheels, clear glass, and head/tail lamps. The fleet uses
  the CC0 Spectral GT RS and the curved, cabin-furnished Innerscene four-door sedan. The civilian model is
  assigned to 70% of stable traffic IDs. Near detail is capped at 16 cars across
  both models, with one shared seated MakeHuman driver batch and bounded near
  shadows. Both tiers are baked offline and maintain the real model shape. The new sedan
  uses 23,754 near or 3,750 distant triangles and no uploaded textures.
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

The two current traffic models additionally vary in paint color. There are no opportunistic lane changes, network-wide OD journeys,
blocked-route replanning, parking lifecycle, or real-time agency counts. Keep the visual and collision budgets when adding any higher-detail traffic models; don't instance the full player avatar and vehicle scenes at every spawn. Keep road graph legality authoritative when refining junction conflict behavior and mapped stop control.

The current sedan passed all 103 focused checks. On Xena (Godot 4.7.2,
Vulkan Forward+, RX 6700 XT, 1920×1080), its shared batches installed in 0.55 ms
of CPU after launch. All 30 observed cars kept their IDs and moved in the
4.1-second trial. All 19 sampled visible vehicle lanes hit real road colliders.
The matched close view showed true glazing with a seated MakeHuman driver below
the stock interior roof. The street view submitted 97,641 triangles for two
near cars, 17 distant cars and two drivers.

With `FQ_NATIVE_TRAFFIC_CAPTURE=1 FQ_TRAFFIC_MOVING_CAP=1`, the live fixture
also sweeps a 36 m/s camera through the same loaded downtown streets while
traffic continues; it feeds the traffic renderer the moving viewpoint. In
three 240-frame measured passes (traffic visible/hidden/visible), p95 present
intervals were 17.79 / 17.33 / 17.50 ms and medians 16.64 / 16.79 / 16.75 ms.
The passes each exercised three stable-ID LOD switches with unchanged model
and paint. The two visible samples saw 21 and 23 cars at peak, and 0 and 1
frames over 33.33 ms (the last sample also contains one screenshot write).
The hidden pass had no frame over 33.33 ms. This exercises changing LOD;
it does not measure sustained high-speed tile streaming, isolated GPU cost, or
the marginal price of the new sedan compared with the old one.

The runtime shape pool deliberately delays recycling a retired contact and
does not add a new collider within eight metres of the player. Geometry-only
fixtures can disable contacts without changing normal-campaign defaults.

## Physical pedestrian contacts

When its actual Character Creator view mounts, a walker also gains a
dedicated kinematic capsule. The road, terrain queries and ordinary camera
do not see this capsule. Vehicle and breakaway-device callers share
`receive_rochester_impact(point, velocity, gameplay_severity)`; a graze
does not knock a person down, and a downed actor ignores repeat standing
contacts. All values tune game feel, not real-world injury.
The actual on-foot Rochester player's capsule exposes its own dedicated
traffic sensor bit, with no new hit receiver in VR.

The same skinned mesh, animation rig and clothes survive the impact:
Godot's physical-bone modifier briefly simulates eleven mapped limbs.
Only struck walkers allocate bodies (four concurrent NPC simulations).
Surviving pedestrians rest briefly and rejoin their route. A downed
walker occupying a crossing stays represented in the traffic-yield
query. Motorcycle ejection reuses this component with a separate player
recovery gate; menu input, travel and death remain separate authorities.
An unsupported custom rig does not leave its controls disabled.

Game-only physics verification:
`godot --headless --path . res://tools/verify_rochester_actor_impacts.tscn`.

# Rochester Ambient Road Traffic

Rochester traffic takes legal directed arcs from the same grade-aware graph as GPS. Nothing infers a turn from a 2D crossing, a road name or a tile boundary. Through-lane offsets use the existing road paint profiles and state-backed highway lane widths. Vehicle speeds use the same posted, overridden and class-default limits as the player HUD. Ambient demand samples the time-of-day model behind the optional map overlay; the overlay is a demand estimate, not live counts of the bounded game vehicles.

## Simulation and Draw Budget

- Vehicles have a stable ID, position, lane, color and a procedural driver's skin and clothing seed. Motion is capped at 68 kinematic actors with eight updates per second. At typical streaming speeds an actor continues into the near ring instead of being replaced by a different car. A long teleport deliberately reseeds; no vehicles are simulated permanently across the whole map or carried between saves.
- Seven pooled mesh batches show bodies, glazing, wheels, driver silhouettes and visible head/tail faces. Each actor stays one record through detail changes. Light faces are unshaded; these cars do not allocate dynamic lamps per vehicle. A collision pool of at most 18 near contacts keeps background actors useful as obstacles without a fleet of simulated rigid bodies.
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

This is an initial ambient traffic tier. There are no opportunistic lane changes, network-wide OD journeys, blocked-route re-planning, parking lifecycle, real-time agency counts, or final-quality animated heads/hands. Keep the visual and collision budgets when adding any higher-detail traffic models; don't instance the full player avatar and vehicle scenes at every spawn. Keep road graph legality authoritative when refining junction conflict behavior and mapped stop control.

On Xena, the initial integrated headless run submitted 19 vehicles from 28
simulated IDs. All 28 retained identity and advanced during the 4.1-second
sample; all 20 visible lane probe positions hit actual road colliders. Initial
traffic setup and draw submission took 8.58 ms of CPU in that one run. That is
not GPU timing, a sustained frame rate, or a profiling claim for rated-speed
cross-city driving. A separate native Compatibility run on Xena's RX 6700 XT
submitted 17 from 30 actors at the first observation, kept and moved all 30,
and hit actual road colliders at all 19 sampled visible lanes. Initial traffic
CPU setup and submission in that run took 12.47 ms. The runtime shape pool
deliberately delays recycling a
retired contact and doesn't add a new collider within eight metres of the
player. Geometry-only fixtures can disable contact bodies without changing
normal campaign defaults.

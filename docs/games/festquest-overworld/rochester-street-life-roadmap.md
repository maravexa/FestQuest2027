# Rochester: Street Life and the Open-World Loop

Audit baseline: Xena local main `0fac398c`. The Overworld hosts the city;
VR titles and mini-games remain separate. This is a component audit and
development sequence, not a commitment to clone GTA or Cyberpunk feature for
feature.

| Capability | Reuse first | Missing or follow-up |
|---|---|---|
| Cold entry and world streaming | Budgeted loader, JobSystem, Rochester startup stages, tile publication guard and existing performance capture | Profile actual first menu-to-control separately from warm starts and isolated content import; record wall time plus longest frame, then move pure compilation to workers and stagger GPU resources |
| NPC streets | GIS road router for direction and grade; signal network and existing simulated WALK; compiled sidewalk centers and marked crossings; traffic demand by local time | Connect walks into a district pedestrian graph, add destination choices, and validate stable car/driver identities across visual tiers. Existing named NPC spawner and WanderMover should remain encounter components, not be repurposed as unsupervised road navigation. |
| Everyday activities | Interactable, CyberGIRL UI, existing delivery destination, road GPS, RouteProgress, inventory and save managers | Build one repeatable downtown-to-KROC courier job. Accept at a known terminal, drive by GPS to the landside observatory entrance, dismount, deliver, see one reward. Store a small versioned stage/receipt with stable locations; confirm reload, abort/retry, VR round-trip and duplicate prevention. |
| Player vehicles | RochesterVehicle physics and controls, shared package asset assembly, existing save serializer | Start with one owned parked vehicle and safe restore on a matched road deck. Save its pose/condition and valid on-foot fallback; never serialize the whole ambient population. Later add storage, purchases, repairs and customization only if they drive meaningful play. |
| District consequences | Current bounded districts, city clock and weather, signed route metadata, signals and events/interactions | Prototype district/time-dependent events triggered by world state. Defer police and fines to a separately designed rule set; the user previously requested speeding penalties later. |
| Authoring and content | BuildMode, persistent RoadGraph/core store, editor QA and mapped/derived distinction | Add reusable scenario fixtures with stable POI IDs, not scene-specific scripts for every mission. Keep landmark, inferred, and actual data provenance separate. |
| Realism and performance | Existing road lightfield budget, phase plans, material library and spatially partitioned meshes | Native High route checks by day/night, at high speed, with actors on/off. Measure frame p50/p95/p99/worst, >50 ms counts, instance counts and visible handoff; report rendering tier and filename/commit. |

## Small slices and acceptance

1. Make one street intersection legible: an identifiable approaching driver,
   a pedestrian waiting for WALK, a crossing finishing, and cars obeying
   conflicting traffic. Cover legal directions, stacked roads, mid-crossing
   camera/LOD changes and a daylight-to-night drive.
2. Make one trip worth taking. Ship the courier test before building a
   general mission editor, police simulation, traffic economy or live city
   schedule. Prove saving and restoring a half-completed trip without duplicate
   items/rewards. A freeway below the destination never counts as arrival.
3. Expand one neighborhood at a time against measurable streaming budgets.
   Keep far actor state data-only and stable; limit near rig, light, physics,
   and animation cost. A real vehicle arriving near should be the one the
   player saw earlier. Cap workloads by spatial area, not camera quality alone.

## Primary references

- [CD Projekt Red: Building Night City, GDC](https://www.gdcvault.com/play/1028981/Building-Night-City-The-Technology) covers prefab world composition, separating system streaming and managing CPU/memory. It does not establish Rockstar's implementation.
- [Epic City Sample](https://dev.epicgames.com/documentation/en-us/unreal-engine/city-sample-project-unreal-engine-demonstration) demonstrates lane data/entity simulation separately from representations. Use the design principle in Godot, not a parallel engine stack.
- Godot [background loading](https://docs.godotengine.org/en/stable/tutorials/io/background_loading.html), [visibility ranges](https://docs.godotengine.org/en/stable/tutorials/3d/visibility_ranges.html) and [MultiMesh](https://docs.godotengine.org/en/stable/classes/class_multimesh.html). Spatial batches preserve culling. A thread request is not enough if the main thread blocks to retrieve it.
- [Rochester streetlighting](https://www.cityofrochester.gov/departments/department-environmental-services-des/street-lighting)
  and [NYSDOT Highway Design Manual chapter 12](https://www.dot.ny.gov/divisions/engineering/design/dqab/hdm/chapter12).
  Use city points when available, support the requested in-game coverage with
  explicit inferred placements, and never imply that NYSDOT requires a lamp
  at every intersection or that the game has achieved photometric compliance.


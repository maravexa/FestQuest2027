## VegetationEnums — shared enums for the procedural vegetation schema (Phase 1, inert).
##
## Not wired into the live pipeline yet; consumed by VegetationSpecies / VegetationProfile and the
## later promotion/growth phases. The plant `layer` is NOT redefined here — species carry the
## existing ZoneProfiles.LAYER_* int (0 = tall trees … 9 = aquatic).
class_name VegetationEnums
extends RefCounted

## The four growth mechanisms the 7 permaculture layers collapse onto (Phase 0 decision):
##   CLUMP — grass, herbs, flowers, fungi: growth = instance count + per-blade scale + clump radius.
##   SHRUB — bushes, cactus, bush-like fruit: growth = scale + foliage density.
##   TREE  — small fruit, large nut: structural stages with scale-lerp within a stage.
##   VINE  — spline between mature anchors: growth = coverage + leaf density.
enum Archetype { CLUMP, SHRUB, TREE, VINE }

## Tree-mesh sourcing mode. BAKED_POOL = pick from an offline-baked variant pool (default, all
## profiles). RUNTIME_HERO = additionally generate unique hero trees live at promotion — a Quality
## stub for a possible future option; no consumer this phase.
enum TreeGenMode { BAKED_POOL, RUNTIME_HERO }

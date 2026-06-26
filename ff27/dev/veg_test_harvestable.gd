## Dev test-double for a promotable Harvestable* prop (Phase 4c test only, inert). It provides just the
## common `interaction_started` signal the promotion manager connects to for modified-detection, so the
## headless test can simulate "player harvested this" without instancing a full harvesting/ scene. Not used
## by the game.
extends Node3D

signal interaction_started(node: Node)

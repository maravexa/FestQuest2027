# FestQuest 2027 — 3D Overworld Architecture Reference

## Overview

Minimal 3D scene. Player walks around, interacts with terminals to open CyberGIRL. All game content is accessed THROUGH CyberGIRL (card game, RPG, deck builder, card editor). The 3D world is the hub.

## Scene Structure

```
ff27/
├── scenes/
│   └── overworld.tscn
├── scripts/
│   ├── overworld_controller.gd
│   ├── player_controller.gd
│   └── terminal.gd
└── assets/
```

## Player Controller

CharacterBody3D. Third-person camera (CameraPivot → Camera3D). WASD movement relative to camera yaw. Mouse look with pitch clamping. move_speed=5.0, mouse_sensitivity=0.003. Direction indicator (green cone at feet). Input disable/enable via set_input_enabled().

## Terminal Interaction

StaticBody3D with Area3D proximity trigger. When player enters range: Label3D prompt "Press E to open CyberGIRL" + UI prompt. E key emits interaction_requested signal.

## CyberGIRL Integration

Opening: pause tree (get_tree().paused = true), show mouse, instance CyberGIRL menu into UILayer/CyberGIRLContainer. UILayer has process_mode = PROCESS_MODE_ALWAYS so menus work while tree is paused.

Closing: CyberGIRL emits close_requested → overworld controller removes CyberGIRL instance, unpauses tree, re-enables player input, captures mouse.

## Layer Transition Flow

3D World → E on terminal → CyberGIRL menu → Icons & Minions → Quickplay → Guild Select → Match → Post-game → Back chain → CyberGIRL menu → Back → 3D World resumes.

## Renderer

Compatibility (OpenGL 3.3). No advanced 3D features required for the current shell.

## Current State

Flat dark ground plane, blue capsule player, glowing terminal box. Functional vertical loop through all game layers. Future: multiple areas, NPCs, resource pickups, datashard drops.

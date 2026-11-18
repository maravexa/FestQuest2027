# ADR 0215: MakeHuman character defaults in Icon Brawl

- Status: Accepted
- Date: 2026-11-18

Brawl uses the character-building seam in UnitModelFactory. It honors a card's
mapped character and otherwise requests the existing DemonTwink preset. Default
fighters wear the existing MakeHuman tunic, leggings and boots. Brawl supplies
the tunic dye by match seat so the colors agree across LAN peers.

The avatar builder accepts an optional default outfit and dye map. A character's
authored loadout takes precedence. The default outfit only applies to the built
model instance and does not modify cards, presets or player appearance saves.
The Arena migration in [ADR 0209](0209-arena-operative-avatar-adapter.md) retains
its separate routing.

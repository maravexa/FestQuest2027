# Phased catalogue control construction

Status: Accepted

Extends 0132 without changing its readiness or ownership contract.

Faction controls are built in scene-owned bounded phases. Browser readiness includes all faction controls, including collapsed sections, and every visible card. Repeated layout callbacks share one binding budget per browser per process frame; they cannot each reset that budget. Hidden detail previews are instantiated on demand.

Quickplay prepares one fresh catalogue snapshot for both seat panels. Card metadata is collected from the current database once per refresh; the picker and seat identity retain their distinct existing tie policies. No snapshot survives a completed refresh. A revision change during preparation restarts before input reopens.

Elements campaign resolves opponent and portrait selection in original order before yielding visual work. Poster construction has a generation token; rebuilt or canceled menus cannot receive old posters. Initial and in-place transition gates include poster completion. Phasing changes presentation scheduling, not combat RNG, rewards, save ownership or available actions.

Shutdown diagnostics must distinguish scene-owned objects from engine loader behavior. A native threaded PackedScene load without menu instantiation reproduces two zero-reference RefCounted shutdown warnings in the pinned engine; synchronous loading does not. This is an unresolved loader-path finding, not proof of a harmless baseline or a reason to return to blocking loads.

# Rochester pedestrian melee and recovery

In Rochester, an unarmed left click uses the existing overworld melee swing. A civilian starts neutral at the player's default **100 HP**. A fast fist hit uses the same base damage as before (3 HP, before supported modifiers). A rendered pedestrian's standing capsule answers the existing melee query, uses the player's hit confirmation, and shows the shared health bar only while retaliating. An obstruction, a higher/lower deck, or an off-target swing does not start a fight. This does not add NPCs to spell or projectile masks.

The same walker can turn, close a short distance on supported ground, and answer with the Character Creator rig's jab/cross clips. The counter lands at most once and rechecks distance and solid visibility after the windup. A player can step away. Retaliation ends if the player leaves the local leash (9 m from the initial encounter), leaves normal on-foot control, or the encounter times out (12 s since damage). The walker rejoins its original route with retained health and identity while it stays loaded. At 0 HP it can't punch or rearm; temporary ragdolls stay within the existing budget. Standing traffic and breakaway-fixture collisions still use their own impact entry point.

Living road-impact victims settle before recovery. The same skinned rig blends from its final physical bone pose into the retargeted UAL2 `LayToIdle` clip and rises at a checked standing position. Restoration waits for both blending and the get-up; the actor can't deal melee/collide as a standing subject during the transition, and rider input cannot reopen a menu-owned gate. A supported custom rig without that exact clip uses a longer pose blend rather than snapping straight to the old pose. Dead NPCs do not get up.

Replay on Godot 4.7.2 in a disposable user profile:

- `res://tools/verify_rochester_pedestrian_combat.tscn` boots both ordinary menus and tests a controlled encounter on the production player, physics and Character Creator view. Headless supplies the press/release through the same hand controller because headless has no captured pointer; a windowed run sends actual input events.
- `res://tools/verify_rochester_actor_impacts.tscn` checks real rigid-body impacts, limbs and skinned pose, both get-up clips before reactivation, and the existing player/menu/layer guards.

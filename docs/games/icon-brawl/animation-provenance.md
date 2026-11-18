# Icon Brawl combat animation provenance

The Brawl move library reuses these installed source assets. Each creator page explicitly identifies
the work as [CC0 1.0 Universal](https://creativecommons.org/publicdomain/zero/1.0/). No external
bundle or new character mesh was added.

| Publisher and work | Checked source in the repository | SHA-256 |
| --- | --- | --- |
| Quaternius, [Universal Animation Library](https://quaternius.itch.io/universal-animation-library) | `ff27/assets/characters/animations/UAL1_Standard.glb` | `d867292451e432b735e2a910c2db6640fbea97b205d85a2e8ffed26da87972cf` |
| Quaternius, [Universal Animation Library 2](https://quaternius.com/packs/universalanimationlibrary2.html) | `ff27/assets/characters/animations/UAL2_Standard.glb` | `9a0ffda4931f934f13fb584002c51673723b03f9655a581167e7e5dae744f086` |
| Quaternius, [Ultimate Animated Character Pack](https://quaternius.com/packs/ultimatedanimatedcharacter) | `ff27/assets/characters/Suit.glb` (shipped example of the legacy humanoid) | `12aece21fecd08fb079d2fa390faa40c705e26ea8f779b5005b8bf6cbe501837` |

UAL1 and UAL2 were added in `5f350bf4`. The hashes identify the exact locally checked bytes,
independent of the version currently served on the download pages. The original names and the
selection for each of the two rigs are recorded in
[`ib_combat_choreography.gd`](../../../icon_brawl/data/animation/ib_combat_choreography.gd).
The new clip cuts and authored accent keyframes in that file are dedicated under CC0 1.0.
HumanoidAnimator and the Brawl runtime continue to use the project's code license.

The Brawl library samples rotation and pelvis height, removes horizontal and root travel, and adds
small pose accents through each rig's rest axes. The slide grounds the lowest boot joint, and the
paired grab poses hold sampled CC0 stances with authored arm positions. Each attack has a separate windup and follow-through
whose boundary is the simulation's first active tick. Names represent move families, so authored
fighters use the same poses and retain their own damage, timing, cues and collision. The default
humanoid uses the already-merged UAL clips. The legacy humanoid uses its baked clips. Nonhumanoid
or incomplete rigs retain their available generic animations. The Brawl library is attached only
to Brawl fighters.

[KayKit Character Animations](https://kaylousberg.com/game-assets/character-animations) is another
publisher-verified CC0 option. Its Medium and Large rigs require a retargeting pass. This batch uses
the two rigs already in the game. There are no KayKit or Mixamo files in this change.

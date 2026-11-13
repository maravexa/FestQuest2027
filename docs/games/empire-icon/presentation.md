# Empire battle presentation

`EIBattlePresenter` is a scene-owned, presentation-only consumer of `EIWorld`
events. Add it beneath the world's 3D content root and call `configure(world)`
before live spawning. Set `world.presenter` to the presenter. The world owns
calling `on_spawn(subject)`, `on_hit(subject, actual_damage, source)`,
`on_projectile_fired(projectile, source, target)` and
`on_ability_cast(faction, position, definition)` at their authoritative event
points. The match owner calls `on_match_started()` and
`on_match_ended(player_won)`. Reconstruction must bracket all event-producing work
with `set_suppressed(true)` / `set_suppressed(false)`.

Hits use the source card's attack ability, specials use `get_special_ability()`,
and ships/buildings fall back to physical. `TracerConfiguration` resolves authored
shape, element, size and audio. Shared `ProjectileFx3D` and `ImpactBurst` supply
the 3D palette and geometry. Named `ParticlePreset` resources currently author
2D emitters: the 3D consumer uses an element burst/core fallback for those IDs
(including missing IDs), while explicit `__none__` suppresses its corresponding
decorative channel. Shape None suppresses decorative travel; impact suppression
is independently controlled by `impact_particle_id`. A Beam
is a short travelling streak on the existing projectile; it never draws a line
to an unseen endpoint.

The normal `EIProjectile` mesh remains visible with Effects Off; a separate
accent follows the existing projectile. No decorative node replaces travel,
chooses targets, changes damage, rolls simulation RNG or invokes a hit callback.
Hit audio runs from the resolved hit event, so ranged impacts sound on arrival.
A committed god Special owns one semantic event at its area center. Its synchronous
victim damage does not also emit the generic source-less physical presenter hit;
otherwise authored cues and explicit silence would acquire a second physical
layer. Existing damage/area feedback remains, and normal generic hits after the
Special plus independent terminal cues retain their ordinary presentation.
`AudioMgr.play_ability_hit` owns empty/missing ID fallback and explicit `__none__`
silence. Optional cast/spawn clips play only registered IDs; empty, missing and
`__none__` stay quiet. Projectile metadata retains the launch configuration when
the shooter disappears and is overwritten when a pooled projectile fires again.
All audio uses a
scene owner and zero pitch randomness. Clear, restore suppression and scene exit
stop only that owner's voices and discard decorative nodes.

Foreign event locations require current tactical sight, including sound. A missing
fog object denies foreign presentation during admission. Travelling accents are
discarded when pooled, hidden or outside current sight; shared particle quality
owns effect caps and removal when quality changes.

`tools/verify_empire_presentation.tscn` probes authored configuration, real shared
3D effects and captured `AudioMgr.sfx_started` events, hit-time playback, override
fallback/silence, independent travel/impact suppression, freed shooters and pooled
reuse, the actual god-cast → world → unit/building damage chain (including explicit
silence and terminal cues), fog, restore suppression, Effects Off readability and owner cleanup. Run
with pinned Godot and disposable XDG data/config/cache directories, setting
`TCG_CONTRACT_USER_ROOT` to that disposable XDG data root, after imports are
prepared. It is headless event evidence, not physical touch,
speaker, rendering or device-performance acceptance.

# Icon Brawl

## Scope

Icon Brawl is the Season-25 2.5D platform-fighter mini-game in `icon_brawl/`, registered through `addons/icon_brawl/`. It translates Icon cards through `IconUnitProfile` and resolves attacks through frame-data combat.

## Match contract

- A fighter uses startup → active → recovery frames for weak, strong, and special attacks.
- Damage increases smooth, percent-based knockback; KOs occur only beyond stage blast bounds.
- The combat resolver owns hit arbitration, hit-stop, clash/priority, counter-hits, shielding, grabs, and dodge interaction.
- Fighters support DI, ledges, teching, stale-move handling, combos, charged smashes, special meter, input buffering, and reactive AI.

## Music

Menu and match music use the shared Music volume, mute and crossfade settings.
Both original Ogg Vorbis uploads are bundled as published, with 1,301,628 bytes
of source audio in total. Godot loops each stream while its screen is active.

| Use | Creator and CC0 source | Original file and SHA-256 |
| --- | --- | --- |
| Menu | Écrivain, [From Here to Where?](https://opengameart.org/content/from-here-to-where) | `music.ogg`, `6a912959f7f5886c8dbba551ac9d3b2d30b36e2c9a069d15b40195db808e1530` |
| Match | beardalaxy, [Basilisk Boss Battle Loop](https://opengameart.org/content/basilisk-boss-battle-loop) | `basilisk_boss_battle_in_game.ogg`, `3ca99a4fdc962bbb7a2ef314f0eaafd153cae2ff2220aadd32071348bae5d6b2` |

Both creator listings dedicate the tracks under [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).

## Local boundaries

- `icon_brawl/scripts/sim/`: fighter, resolver, stage, AI, damage model
- `icon_brawl/scripts/input/`, `render/`, `ui/`: local presentation/input
- `icon_brawl/data/`, `scenes/`, `types/`: stages, frame data, and runtime scenes

## Related knowledge

- Shared card-to-unit contract: `shared/combat/icon_unit_profile.gd`
- Character animation: [../../systems/character/animation.md](../../systems/character/animation.md)
- Historical combined source: [../../archive/games/ICON_BRAWL_ARENA.md](../../archive/games/ICON_BRAWL_ARENA.md)

## Runtime and devices

Movement is analog; dodge, grab and shield consume rebindable namespaced actions. Controller combat
buttons are consumed before menu back handling. The shared touch adapter supports simultaneous
movement, jump/attack and held shield/charge. Local pause and focus loss clear buffered actions;
terminal results freeze fighters before showing the shared result screen. Help is accessible from
the menu and pause descriptor.

Brawl uses the existing MakeHuman character builder. Cards with a mapped character
keep that character. Unmapped fighters use DemonTwink in a seat-colored tunic, with
the existing MakeHuman leggings and boots. Bright treaded platforms use cyan for
solid surfaces and yellow for one-way surfaces. See [ADR 0215](../../architecture/decisions/0215-brawl-makehuman-character-default.md).

The optional 3D renderer consumes per-game shadow, object shadow, AA and atmospheric fog settings.
Compatibility FXAA requests use 2x MSAA. Scoped decorative particle quality preserves simple impact
and shield feedback at Off. The launch receipt retains the initiating profile; AI-disabled matches,
custom stages and custom move sessions remain practice. Save failures expose Retry Save and explicit
Leave Without Saving. Main-menu navigation never settles the same result again.

Trusted providers can use `IBMoveLibrary.register_card_move(card_id, move, mod_id)` to supply a
validated `IBAttackDef` for one fighter slot. Registration stores a detached copy, rejects nonfinite
or unbounded workload fields, and is consumed when the fighter is constructed. `unregister_mod`
removes owned overrides; live fighters retain their starting definitions. Core default moves stay
unchanged for other cards.

`tools/verify_arena_brawl_runtime.tscn` exercises scoring, simultaneous touch ownership, reset behavior,
move validation and once-only navigation. Rendered Android/controller/thermal acceptance is still
required separately.


## One-on-one baseline (phases 0–1)

Play selects fighters from the profile's unlocked Season 25 Icons, plus stage,
AI difficulty and a rule preset. Fight becomes available after the first unlock.
Use **Favorites** in the profile bar, select a fighter, then use **Add Favorite**
or **Remove Favorite** and **Save Favorites**. Saved rosters carry over as
favorites. Up to eight favorites appear first in the picker, followed by every
other unlocked fighter. Campaign opponents still draw from the core pool, and
LAN seats use the shared built-in Season 25 fighter pool. Standard is 3 stocks / 180 seconds;
Quick is 1 stock / 60 seconds and counts as practice. Training has unlimited time/stocks,
an initially idle dummy, reset/refill, 0/50/100% foe damage controls and optional active-hitbox/timing
visuals in Pause. Training is always practice. Saved results offer Rematch with a new run receipt.

The player Jump action is independent of Aim Up (default Up Arrow / left-stick up).
Existing keyboard/controller bindings remain per-game and rebindable. Horizontal analog movement
uses the shared 0.2 axis deadzone. Controller disconnect and focus loss pause and clear held/buffered
intent. Short attacks and jump presses during hit-stop are retained until the fighter can act.
Local two-player device assignment remains outside this single-player-versus-AI slice.

The fighter/resolver retain their existing seconds-based timers on the 60 Hz physics loop;
render rate does not advance combat. Fighters mark pending blast KOs and stop participating in
combat. The match controller adjudicates all KOs after fighters and the resolver have advanced.
A same-tick final double KO grants no victory, independent of fighter iteration order. Timeout
compares stocks first, then lower accumulated damage; exact ties grant no victory. The existing
boolean progression schema records these no-victory outcomes as losses. No sudden death is implied.
A respawn resets state, separates spawn positions and grants 1.5 seconds of invulnerability;
starting an attack, charge or grab ends that protection.

Scene-owned audio consumes attack starts, committed hits/blocks/clashes/shield breaks/grabs,
KOs and terminal results using the shared AudioMgr registry and global mixer. Existing special
cast IDs are honored; leaving a match stops its voices and restores menu music.

The landscape touch trial uses eight explicit buttons including independent Jump, plus a Move/Aim
region. Movement no longer triggers Jump; full charge/shield holds remain available. HUD panels
move above touch regions. Layout/ownership checks and desktop simulations are evidence of routing,
not physical mobile acceptance. Adjustable layouts and controller-level touch precision are
not claimed. Fighter authoring and LAN play are described below.

### Verification

With pinned Godot and prepared imports, run:

```sh
python3 tools/run_tcg_contract_checks.py --godot <godot-4.7.2> --checks brawl_slice arena_brawl_runtime minigame_rebinding gameplay_device_actions particle_runtime_quality
python3 tools/run_tcg_contract_checks.py --godot <godot-4.7.2> --checks brawl_rendered --visible
```

The focused slice uses synthetic cards and actual fighters/resolver; the rendered fixture launches
production setup/match/results with owned source Icons and a disposable profile. Its screenshots
are written to `/tmp/ib-verification/rendered`. Rendering is required for `brawl_rendered`.
Physical USB/Bluetooth controllers, Android multitouch/Back/app switching, audio listening and
15–20-minute mobile thermal/frame-time measurements remain acceptance tasks. Target sustained
60 fps on an agreed supported device; no mobile performance measurement is supplied by headless tests.


## Fighter selection and launch balance

Both seats use Brawl-local adapters of the shared Quickplay `deck_picker_grid.gd`.
Each Icon is a detached one-card display entry; no display deck is saved or registered.
The picker adapts to the available width and scrolls when the list exceeds its visible rows. Player selection
uses a blue border and opponent selection uses orange. Seats remain independent, permit mirror
matches and preserve selected IDs on refresh when those IDs remain eligible. The shared grid
continues to own artwork loading/cancellation, captions and keyboard/controller button behavior.

Brawl compresses card attack into a 4.8–7.5 base strength before move, charge, stale and counter
modifiers. Default uncharged weak/strong/special hits therefore deal about 3–4.5 / 10–15 / 9–13.5%.
All fighters share the 123% danger-color reference; card HP adds a bounded 0.92–1.08 weight factor.
HUD colors are bands only: crossing a band does not multiply launch abruptly.

Launch speed is `(6 + 30 * (post_hit_percent / 123)^1.7) * clamp(sqrt(strength / 12), .55, 1.8)
/ weight`, followed by the existing move/counter knockback scale. This is a danger curve rather
than a KO trigger. Stage position, direction, move strength, charge, weight, DI and recovery all
remain relevant. Even a low-percent fighter can fall after being knocked offstage if it does not
recover; no low-percent invulnerability or scripted KO threshold is added.

`verify_brawl_balance.gd`, called by `brawl_slice`, runs 411 assertions and nine repeatable launch
scenarios through actual fighter physics on Skybridge. Reference attack-5/HP-10 strong hits at
19% and 123% start at center; the former stays onstage while the latter crosses the blast line.
A weak hit at 123% survives. Edge, vertical, DI, heavier and charged-counter scenarios preserve
position/move differences. These fixtures are reproducible tuning evidence, not a statistical
claim about every matchup or a substitute for human playtesting.


## Fighter authoring

FIGHTER EDITOR is available from the game menu. Start with an unlocked Icon and choose a
complete All-rounder, Rushdown, Heavy / grappler or Zoner preset. Name the fighter, tint its
existing model, change moves and select one passive. Every preset fills 18 slots: ground/air ×
weak/strong/special × side/up/down. The editor uses separate small context selectors and paged
asset/save catalogues, with no wheel-dependent grid. Appearance reuses the source Icon's existing
character/animation pipeline; tint does not alter body collision geometry.

Move presets include jab, sweep, launcher, aerial strike, chargeable smash, dash strike,
projectile, recovery burst, elemental burst and a three-pulse attack. Compatible choices depend
on the attack kind. Per-slot damage/launch tuning is bounded to 0.75–1.25×. Archetype movement,
weight and offense are Brawl-local; additional run/jump/weight tuning is bounded to 0.9–1.1×.
Passives are None, Extra Jump (+1), Air Control (+25%), Shield Regen (+3/sec after the existing
regeneration delay), and Meter Flow (+2/sec). Heavy also improves grab reach and throw strength.
Element chooses special presentation; this does not import TCG elemental-stack rules.

Test Fighter launches the exact detached draft in Training with the existing hitbox/timing
controls. Save Fighter stores the build under the active profile; ordinary edits to a loaded
fighter retain its identity. New/Duplicate allocate independent IDs. Import/export uses bounded
schema-1 plain JSON, never executable scenes/scripts. Duplicate imports receive fresh IDs.
There are at most 64 fighters and 256 KiB per library/import. File replacement uses a temporary
file plus a last-good `.bak`; a corrupt library is preserved and further saves fail with a visible
message. The backup can be recovered from the profile directory; automatic recovery is not claimed.
Changing profiles requires reopening the editor before saving or testing.

Saved builds appear beside the corresponding Icon in match setup. Both seats support variants
and mirror matches, with six builds per page. An empty build selection uses the card’s default Brawl archetype. Validated legacy `brawl_moves.json` provider overrides retain precedence in solo matches. Custom builds always
start practice runs. Saving/editing a build does not mutate a live match, source card, other game,
or another profile. Schema/version, ranges, required slots, preset compatibility and cue IDs are
validated before execution; missing cue dependencies are shown in the editor and retain their IDs.

### Runtime and presentation boundaries

`ib_fighter_catalog.gd` owns presets/validation; `ib_fighter_library.gd` owns profile persistence.
Runtime fighters resolve detached move resources once at configuration. Existing enum values and
legacy move fields remain intact. Projectile transport advances at priority 90; the central combat
resolver handles strikes and projectiles before held-grab decisions and new grabs at priority 100. Projectiles use swept
segment contact, solid-platform blocking, a 1.5-second lifetime and a four-per-fighter cap.
They retain readable shared core meshes with particles Off. Multi-hit moves re-arm contact only
at their authored pulse boundaries; the existing staling/DI/shield/hit-stop rules still apply.

Named particle cues use existing shared `ParticlePreset` emitters and companion renderers
(lightning, paths and explosions), projected into Brawl's side view and scaled with the camera.
They render below the HUD, follow pause, and expire within three seconds. Shared `ParticleQuality`
caps allocation and suppresses decoration at Off; presentation never schedules damage. Automatic
and explicit None remain distinct. Missing named impact presets use a readable shared fallback.
Cast/hit sound IDs consume AudioMgr and its global mix/owner cleanup; audition voices belong to
the editor. No new particle/audio library or TCG resolver was introduced.

### Acceptance evidence and limits

`brawl_slice` includes 43 original slice assertions, 411 launch-curve assertions and 127 fighter
checks covering all presets/slots, persistence, corruption preservation/backup, import rejection,
immutable snapshots, projectiles/pulses, quality gating, paging and profile isolation.
The proposed two-finger regression holds movement plus attack, releases them in either order,
cancels either finger independently, and interrupts through pause/focus/teardown. These synthetic
cases pass; they were proposed acceptance cases, not a previously demonstrated defect.

`brawl_rendered --visible` also visits all four editor pages at 960×540, 1280×720 and 1024×768,
tests an unsaved draft, saves/loads a custom variant, checks paged selection and launches the saved
fighter through production match setup. Desktop rendering uses Dummy audio. Physical Android
multitouch/Back, USB/Bluetooth controllers, audio listening, broad balance playtests and sustained
15–20-minute mobile thermal/frame-time acceptance are still outstanding. No phone performance,
controller-latency, portrait support or full touch precision claim follows from these fixtures.


## Stages and movement recovery

Skybridge remains the default. Its saved resource (including the upper one-way platform at y=7)
is authoritative when present; the distinct assetless code fallback is retained. Flatform
(`ib_flatform`) contains one 24-unit solid floor, with no respawn shelf. Crucible
(`ib_crucible`) adds one-unit side walls and two solid roof overhangs at y=10–11, leaving a
four-unit central opening. Both respawn at (0,13), with the existing separated fighter offsets,
and use blast bounds (-26,-16)–(26,20). New maps retain the existing non-Skybridge practice
classification. Walls do not inflict damage or automatically bounce fighters. Crucible permits
roof/exterior play; blast bounds still adjudicate KOs after escaping the enclosure.

For the same authored rectangle, a one-way slab is one third the equivalent solid thickness.
The original top surface stays fixed; runtime mesh, collision and stage-editor preview share
`IBStage.effective_rect`. Each fighter independently collides with a one-way top only while
descending from above. Fast-fall does not disable the layer. A single Down tap, released
within 240 ms on the same one-way support, starts a drop. Holding Down crouches. A simultaneous
attack, jump or defensive press cancels the pending tap. The drop ignores only that support
until the feet are safely below the slab or clear it horizontally.
Lower platforms still catch the fighter. Solid floors never drop through. Aerial fighters
can pass over opponents without landing on their bodies.

Shield is also the impact-tech action: Space / right shoulder / the existing touch Shield button.
A fresh press buffers for 180 ms; holds do not repeat. Only a fresh stage contact approached at
at least 4 units/s qualifies. Floor, solid wall and ceiling contacts count; a one-way platform
only qualifies on its top. Other fighters and persistent contacts do not count. A damage/throw
launch episode must be active, hit-stun and shield-stun must have ended, and no attack, charge,
grab or dodge may be committed. Tech never cancels stun. It arrests motion and gives 250 ms
invulnerability. Shield retains its ordinary held behavior; Dodge no longer doubles as Tech.

While airborne against a solid wall, a fresh horizontal press away triggers a wall jump, with
7.5 units/s outward speed and the fighter's normal jump impulse. The input buffer is 130 ms
and contact grace is 100 ms; outward motion is preserved for 100 ms. A contact-tick away press
preserves the incoming approach long enough to evaluate the actual collision. A tech and
away press on the same wall impact resolve tech first, then wall jump, without spending a
simultaneous normal Jump. Wall jumps do not refill jumps, air dodge or up-special. Separation
plus a new contact is required before reusing that wall; grace cannot be reused. Launch
eligibility survives wall-jump/tech chains, ending on grounded recovery, ledge capture,
combat commitment, KO or respawn. Exposed ledges are clearance-filtered and deduplicated;
Crucible's internal seams cannot be grabbed.

Player/controller/touch gestures use 0.55 press / below-0.25 release hysteresis, independent
of the ordinary movement deadzone. Touch uses a Down flick back to center and away drags, with an
independent Shield finger. Recovery edges survive hit-stop and their timers freeze with it.
Pause/focus loss, disconnect and reset clear player and AI gesture buffers, contact grace and
drop exceptions. AI anticipates post-stun impacts with bounded difficulty-sensitive attempts,
uses the same wall-jump eligibility, drops toward lower foes and exits solid roofs
through useful edges while suppressing accidental ledge regrabs.

`verify_brawl_movement.gd`, included in `brawl_slice`, runs 66 assertions using actual fighter physics for drops,
stacked platforms, impact eligibility, wall grace/chains, corner arbitration, respawn clearance
and AI roof descent. It also exercises input reset, hit-stop, synthetic controller events and
owned/canceled touch fingers. `brawl_rendered --visible` opens the production stage selector,
all three stages and recovery Help at 1280×720, 1920×1080, 1024×600 and 1024×768, with simulated
touch and enlarged Help text. It records window, canvas and SubViewport dimensions rather
than assuming they match. Help participates in the shared overlay owner so it remains above
Pause; wrapped HUD guidance and the clock must not intersect. These checks do not establish
physical controller timing, phone ergonomics, thermal performance or matchup balance.

## Match identity presentation

The passive [shared HUD identity](../../../shared/ui/hud_identity.gd) enforces the
same square portrait dimensions and authored crop as Arena, and wraps identifying
names without ellipsis. The local player supplies ProfileMgr account identity;
opponents retain explicit fighter identity. Percent, stocks, shield and special
meter remain Brawl-owned. See the [shared contract](../icon-arena/sky-combat-and-hud.md#shared-hud-identity)
and `arena_sky_combat --visible` for cross-game/resolution evidence.


## Expanded combat

- Hold Down on the ground to crouch. Crouch reduces the body height and movement speed. Down with Weak or Strong attacks low. Add a horizontal direction for longer low-diagonal reach. Two deliberate Down presses still drop through the same one-way platform.
- Jump and aim Up or Down to strike overhead or spike below. Air drift preserves facing. Attack with the facing direction for a forward air, against it for a back air, or with no direction for a close neutral air. The core strong aerials have distinct hammer and spike timings.
- Default archetypes use card data. Ranged and spell Icons are zoners (Arch Mage Mara). High-HP melee Icons are heavy (Royal General Daniel). Fast melee Icons and rostered specialists such as Slippin’ Cyd are rushdown. Other melee Icons are all-rounders. Authored builds can set their own archetype, and existing 18-slot builds keep their saved moves. See [Named fighter kits](fighter-identities.md) for the seven core identities. The runtime maps low diagonal to the ground-down slot and neutral/back air to the air-side slot before applying the corresponding geometry. The low-diagonal attack plays a grounded slide and advances only during contact.
- Zoners hold side Special to grow a shot, and release or reach full charge to launch it. The orb and shot use the shared elemental projectile mesh. Charge increases both contact radius and damage. Heavy side Special is a hard-hitting melee breaker with a long startup and recovery. Rushdown side Special is a three-pulse spin that strikes both sides and knocks away from its center. The all-rounder uses an elemental burst. Empty-meter fighters get one weaker Special per airtime. Full-power Specials spend 40% meter. Up-Special also gives one upward boost per airtime. Hit, grab, dodge, drop, tech, and blast decisions remain in the existing simulation.
- Taunts are grounded and cosmetic. D-pad Up / Right / Down / Left and keyboard 1 / 2 / 3 / 4 select Cheer / Challenge / Bow / Wave. The four actions appear in Brawl’s Controls and can be rebound. Touch movement and attacks use the existing buttons.
- Skybridge has drifting aurora bands, Flatform a liquid rosette and Crucible mirrored heat currents. Each uses one unlit background quad. The Particle Off setting holds the palette in a static frame.

## Campaign

**Campaign** opens the shared bounty board with Common, Odd, Rare and Exotic buttons.
They launch one-on-one Skybridge fights at Easy, Normal, Hard and Expert respectively. Easy approaches at
48% of normal run speed and pauses before and between weak attacks. Shield counters
and reaction punishes begin at Normal.
All buttons draw independently from the same built-in Season 25 Icon pool. The art
identifies the fighter actually launched. Card rarity is independent of button rarity,
and a fighter can appear on multiple buttons. The player chooses an owned Icon in the
shared picker. Refresh Opponents rolls new encounters. Results return to the board
using ordinary Brawl settlement.

## Grabs

Press Grab to catch a nearby opponent, including one holding Shield. A catch does no
damage by itself. Press Weak while holding to pummel. A hold allows up to three pummels
with a 220 ms interval. Return to neutral after the catch, then tap or flick forward,
back, up or down to throw. A direction held through the catch or a pummel waits for a
fresh input. A back throw releases behind the holder where there is space, with temporary
collision clearance between the pair. A grabbed fighter can escape with four fresh
button presses or stick flicks. At most one
press counts per 85 ms. Escape wins a same-tick throw. A hold also expires after 1.2 s.
A clean third-party hit, a blocked follow path, a KO or a departure releases the pair.
Released fighters have 400 ms of protection from another grab.

## LAN play

Open **Multiplayer** on two to four devices with the same build. The host chooses a
fighter, stage and rules, then selects **Host Server**. Guests choose an owned fighter,
select the room in the shared IconsTCG browser, and choose **Join Game**. Direct IP on the
browser is available when a room does not appear. The host selects **Start Match** once
the intended guests have joined. Discovery uses UDP 27138 and ENet match traffic uses
UDP 27137. The Icons Mini Android preset includes Internet permission.

The host owns seat assignment and the ready barrier, validates each guest's own input
stream, and runs combat, holds, clock and stocks. Guests interpolate host snapshots.
The last fighter with stocks wins. Timeout compares stocks, then damage. Same-tick KOs
can draw. A guest leaving a three- or four-seat round forfeits that seat, and remaining
contenders continue. Host departure, a departure during loading, and a two-seat disconnect
end the round as interrupted. LAN rounds do not write progression. Supported LAN loadouts
are built-in Season 25 fighters, Standard or Quick rules and the three built-in stages.

With pinned Godot, run `python3 tools/run_brawl_lan_checks.py --godot <native-godot>`.
It exercises the production browser and UDP discovery plus two-, three- and four-process
ENet rounds, per-seat input, replicated grab state and disconnect behavior. Rendered
fixtures cover the browser, Campaign and four-seat HUD. These checks use local processes
and simulated input. Desktop–Android discovery and play, physical controller/touch and
sustained mobile performance remain separate acceptance work.

## Component ownership

| Area | Owner |
| --- | --- |
| LAN screen, action rail, room list, live discovery and selection | IconsTCG browser and discovery with Brawl-supplied namespace, actions and loadout |
| Fighter selection | Shared saved-deck picker with detached Brawl fighter entries. Campaign and LAN use one loadout adapter |
| Campaign tiles | Shared CampaignBoard, bounty poster shell, rarity colors and portrait |
| HUD, pause, results and touch routing | Existing shared HUD identity, PauseOverlay, MatchResultOverlay and gameplay touch controls |
| Brawl-specific state | Authoritative real-time session and snapshot, fighters, paired grabs, roster rules and Campaign difficulty |

See [ADR 0214](../../architecture/decisions/0214-brawl-shared-lan-and-campaign.md).

## Combat motion and practice

[Platform-fighter coverage](platform-fighter-coverage.md) compares Brawl's playable starter features
with three shipped platform fighters and gives four hands-on Training drills.
[Animation provenance](animation-provenance.md) records the rig matches, exact source files, and
CC0 links for the dedicated Brawl combat clips.

Choose **Multiplayer → Local Versus** for two people at one desktop. Player 1 uses the keyboard
and Player 2 uses the first connected controller. Roster selection and custom builds use the
existing Quickplay picker. A controller disconnect pauses the round until a controller reconnects.
Local Versus and LAN rounds skip progression. The LAN protocol requires the same version at both ends.

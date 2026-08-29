# Icon Brawl & Icon Arena

Two nested mini-game layers that field Season-25 **Icons** (`CardClass.ICON` cards) as 3D
humanoid units, exactly like Empire Icon. Built scaffold-first: **Phase 1** (this doc's
"Scaffold" section) ships navigable menus + the content pipeline with **no match gameplay**;
**Phase 2** (Icon Arena match) and **Phase 3** (Icon Brawl match) bootstrap each game's match
code and can be built **in parallel** because every shared/cross-cutting edit already landed in
Phase 1.

| Game | Style | Folder | File prefix | Classes | game_id | Theme contexts |
|------|-------|--------|-------------|---------|---------|----------------|
| **Icon Arena** | Halo / Battlefront 3rd-person shooter | `icon_arena/` | `ia_` | `IconArena*` / `IA*` | `&"icon_arena"` | `arena_{menu,play,profile}` |
| **Icon Brawl** | Smash Bros / Brawlhalla platform fighter | `icon_brawl/` | `ib_` | `IconBrawl*` / `IB*` | `&"icon_brawl"` | `brawl_{menu,play,profile}` |

Both are scoped to **S25 only** (`SEASON_FILTER = [Constants.Season.S25]`), mirroring Empire Icon
and IconsTD. Menu title colours: **ICON** word in Icons & Minions purple (`#8E44AD`) + gold
(`#FFD24A`) outline; the suffix **ARENA** is green (`#2ECC71`), **BRAWL** is orange (`#E67E22`).

## The shared "Icon → playable unit" standard

`shared/combat/icon_unit_profile.gd` (`IconUnitProfile`, RefCounted) is the one place the
card→unit translation lives, composing the existing `CardStatProfile` kernel:

- `IconUnitProfile.from_card(card)` → base stats (`hp`, `shield_base` = `card.defense`, `attack`,
  `speed`, `attack_type`, `element`, `proc_chance`); keeps `definition` for `get_special()`.
- `IconUnitProfile.build_unit_visual(card, shape_override)` → `{model, animator}` via
  `UnitModelFactory.build` + `HumanoidAnimator.attach` + the EIUnit `+PI` Y-flip. `animator` is
  null for primitives — **always null-check it**.
- `IconUnitProfile.icon_cards(seasons)` → all `CardClass.ICON` cards in the seasons (the canonical
  roster filter). The fighter, the shooter pawn, and EIUnit all derive units from this; it is
  card-data only (no gear/aura/status — that boundary matches `CardStatProfile`).

## Scaffold (Phase 1 — DONE)

Each game mirrors the Empire Icon / IconsTD template:

- **Addon**: `addons/<game>/{plugin.cfg, plugin.gd, <game>_entry.gd}` — the entry extends
  `IMiniGame` and `start()` calls `GameLayerMgr.push_layer(MAIN_SCENE, ctx)`. Registered in
  `core/plugin_loader.gd` `_FIRST_PARTY_PLUGINS` and `project.godot` `[editor_plugins]`. The
  CyberGIRL MiniGames panel auto-lists them via `PluginLoader.get_all_game_ids()`.
- **Save manager**: `<game>/scripts/{ia,ib}_save_manager.gd` (autoload, **no `class_name`**) —
  flat 8-Icon roster (`get_deck`/`set_deck`/`DECK_SIZE`), `record_result`/`is_cleared`/`get_wins`,
  `serialize`/`deserialize`. Registered as `IconArenaSaveManager` / `IconBrawlSaveManager`.
- **Menu**: `<game>/scenes/<game>_main.tscn` (bare PanelContainer) + `<game>/scripts/ui/<…>_main_controller.gd`
  (`IAMainController` / `IBMainController`), built in code like `EIMainController`. Reuses the
  shared `ProfileBar` (roster mode), `UnifiedMods` (`game_id` set), dev console (via ProfileBar),
  and the `UIThemeMgr` title-word theming. PLAY → setup → a **stub "bootstrap pending" screen**;
  MAP/STAGE EDITOR → stub. These stubs are the only placeholders — replaced in Phase 2/3.
- **Theme contexts**: the six `arena_*`/`brawl_*` contexts are in `UIThemeMgr.CONTEXTS` /
  `CONTEXT_NAMES`; `arena_menu`/`brawl_menu` are in `TITLE_WORDS`. `DevCheats.Game` gained
  `ICON_ARENA`/`ICON_BRAWL` (appended), and `ProfileBar._profile_context()` maps them.

## Phase 2 — Icon Arena match (DONE — old-school arena shooter, ability-weapons, pickups)

Lives entirely in `icon_arena/` + `addons/icon_arena/`. A playable bootstrap: real hitscan, a
toggleable third-/first-person camera, and the shared overworld locomotion feel.

**Design = Quake / Doom / Unreal, not Halo.** There are **no reloads** (a weapon fires at its rate
until its ammo pool runs dry) and **no authored guns** — every weapon is an **Icon card ABILITY**. The
two slots are the **ATTACK slot** (the card's attack ability) and the **DEFENSE slot** (its defense
ability); the active slot fires with LEFT-CLICK and **Q swaps** which slot is active. Each ability's
`AttackType` fixes the weapon style + ammo type: **MELEE → short-range shotgun** (a pellet spread),
**RANGED → medium-range rifle**, **SPELL → long-range sniper**. Element / proc / damage all come from
the source card (via `CardStatProfile`), so a picked-up weapon keeps its card's element. Ammo is held
**per type** (MELEE / RANGED / SPELL) on the pawn. On death an operative **drops its abilities as orbs**
— a **red** attack orb + a **blue** defense orb + an **ammo orb** for the active type — that a survivor
walks over to grab (replacing the matching slot / topping up ammo); ungrabbed orbs **despawn after 30 s**.

### Shared character controller (`CharacterMotor`)

Movement is **not** re-implemented here — it runs through `shared/3d/character_motor.gd`
(`CharacterMotor`, RefCounted), the SAME locomotion core the FF27 overworld player uses. It owns
walk / sprint / crouch / jump / dodge-roll / asymmetric-gravity, slope + floor-snap config, turning a
facing node toward either the movement heading (`FacingMode.MOVEMENT`, overworld) or a fixed aim yaw
(`FacingMode.AIM`, shooter — body faces the crosshair and strafes), and driving the HumanoidAnimator.
Stamina is injected (`get_stamina` / `spend_stamina` Callables) — the overworld points them at
PlayerVitals; the shooter leaves them at "unlimited". `IAPawn._build_motor()` wires it in AIM mode
with `move_speed` from the card; `step_locomotion()` hands it the per-frame move dir + intents. The
overworld (`ff27/scripts/player_controller.gd`) configures it per-frame for mounted / wading and layers
water / horse / fly / the 3-mode camera on top. See `CHARACTER_ANIMATION.md` → "Shared locomotion".

### Match pieces

- `scripts/ui/ia_match_controller.gd` (`IAMatchController`): SubViewport world + HUD (health/shield
  bars, crosshair, ammo) + ESC pause (`arena_play`). The pause menu carries a **Perspective toggle
  (third- ⇄ first-person)**; a **hold-TAB scoreboard** overlays each operative's card portrait + name +
  kill score (sorted). `setup(config)`/`match_finished`/`handle_back()`.
- `scripts/render/ia_tps_camera_rig.gd` (`IATPSCameraRig`): switchable **THIRD_PERSON** (spring-arm
  over-the-shoulder) / **FIRST_PERSON** (boom collapses; the pivot moves to the eyes, nudged forward
  of the face so the camera clears the operative's own head — the local model stays **visible in both
  views**, so looking down shows the player's own body) via `set_view_mode()`; mouse-look
  (**non-inverted pitch** — mouse up looks up);
  `set_zoom_fov`; `get_aim_direction()` (the camera forward shots trace along).
- `scripts/sim/ia_pawn.gd` (`IAPawn extends CharacterBody3D`): `setup(card)` via `IconUnitProfile` +
  `CharacterMotor` + starting ammo. `equip_from_card()` derives the **ATTACK / DEFENSE** ability-weapon
  slots from the card; `active_weapon` is a getter over the active `Slot`; `swap_weapon()` toggles it
  (the inactive weapon shows as the **back-holster model**). `fire()` spends **one round** of the active
  weapon's ammo type and emits `fired` **once per pellet** (a shotgun sprays a cone); `equip_attack_weapon`
  / `equip_defense_weapon` / `add_ammo` are the pickup entry points; `ammo_for` / `active_ammo` read the
  pools. `kills`/`deaths` + `respawn()` (refills ammo) keep the loop testable; `set_model_visible`.
- `scripts/sim/ia_pickup.gd` (`IAPickup extends Area3D`): a floating drop orb — `Kind.{ATTACK, DEFENSE,
  AMMO}`. `make_ability(kind, weapon)` (red / blue orb, element-tinted core) and `make_ammo(type, amount)`
  (neutral orb floating the **Icons-TCG `AttackType` badge** — swords / bow / pentagram — via
  `Constants.get_attack_type_icon`). Grants its payload to the first live `IAPawn` that overlaps it, then
  frees; ungrabbed orbs **despawn after `LIFETIME` (30 s)**. Bobs + spins under the pausable world.
- `scripts/input/ia_player_input.gd`: **LEFT-CLICK = shoot** (hold = auto-fire until out of ammo);
  **Q = swap** the active ability-weapon slot. Move / **sprint (Shift)** / **crouch (Ctrl)** / jump /
  dodge-roll read the **shared project actions** (so keybinds match the overworld and rebinding in the
  overworld Controls panel rebinds them here), with a physical-key fallback. (No reload / zoom / dual-wield.)
- `scripts/sim/ia_world.gd` (`IAWorld`, **land-only** map): spawns every pawn from its **own** card
  (`equip_from_card`), and resolves every `fired` into a real hitscan — a **tracer** (`IADebugFx.spawn_tracer`,
  tinted by the **weapon's element**) along the shot and, on a pawn hit, an `ImpactBurst` + the weapon's
  damage; a kill **drops the victim's pickups** (`_drop_death_pickups`), scores the killer, and schedules a
  respawn. `scripts/render/ia_debug_fx.gd` (`IADebugFx`) is the throwaway-FX factory. Dummies idle-tick.
- `types/ia_weapon.gd` (`IAWeapon extends Resource`): an **ability-weapon**. `from_card_ability(card,
  is_defense)` reads the ability + `CardStatProfile` into `ammo_type` / `pellets` / `spread_deg` /
  `fire_rate` / `damage` / `range` / `element` / `proc_chance`; the **style / ammo tables** (shotgun /
  rifle / sniper, per-type `start_ammo` / `pickup_ammo`) are static funcs keyed by `AttackType`.
  `style_label()` → SHOTGUN / RIFLE / SNIPER for the HUD. (The old `ia_weapon_library.gd` pistol/rifle/
  sniper defaults are **gone** — weapons come from cards now.)
- **GameMode**: `scripts/sim/ia_game_mode.gd` (`IAGameMode`) + `modes/ia_mode_{deathmatch,ctf,control}.gd`
  + `scripts/sim/ia_mode_registry.gd`. Deathmatch counts toward 25 kills but does not auto-end yet.
- `types/ia_map_def.gd` + `data/ia_map_library.gd` (code-default map); `scripts/ui/ia_map_editor.gd`
  (`IAMapEditor`, Save-to-Core → `icon_arena/data/maps/<id>.tres`).

## Phase 3 — Icon Brawl match bootstrap (DONE)

Lives **only** in `icon_brawl/` + `addons/icon_brawl/`. 2.5D = a 3D scene on the XY plane, side camera.

- `scenes/ib_match.tscn` + `scripts/ui/ib_match_controller.gd` (`IBMatchController`): SubViewport +
  side camera; ESC pause (`brawl_play`). The HUD draws a per-fighter readout along each bottom corner:
  a **card-art portrait square** (via `CardDatabase.get_card_texture`) to the LEFT of the stacked
  **name / damage-% / stocks**, with the shield rendered **below stocks as little blue squares (one per
  shield point)** — `_update_shield_row` lights `shield_points()` of `shield_capacity()`. The % readout
  is tinted by the damage **zone colour** (`IBDamageModel.zone_color()`). The pause menu carries an **AI
  On/Off toggle** (`_set_ai_enabled` → every non-player fighter's `ai_enabled`; off = the AI idles). On each
  hitbox connect the `IBCombatResolver` pings the controller's `on_hit_connected`, which drops a **red debug
  damage sphere** via `scripts/render/ib_debug_fx.gd` (`IBDebugFx`, mirrors Arena's `IADebugFx`) and tints
  the status line by the hit's element.
- `scripts/render/ib_side_camera.gd` (`IBSideCamera`), `scripts/sim/ib_fighter.gd`
  (`IBFighter extends CharacterBody3D`, `setup(card)` via `IconUnitProfile`): **double jump**; three
  attacks in **3 directions up/down/side** (side = neutral default), read by `scripts/input/ib_player_input.gd`.
  Every attack runs through ONE **frame-data state machine** — `STARTUP → ACTIVE → RECOVERY` (`AttackState`)
  with per-move timings from `IBMoveLibrary` / `IBAttackDef` (see "Fighting-feel rework" below) — so a swing
  has a real wind-up and a punishable recovery instead of landing the instant a key is pressed:
  - **weak** neutral jab (**J**) — a fast poke; **alternates `PUNCH_JAB` → `PUNCH_CROSS`**: the first punch
    (or the first after a > 1 s gap) is the jab; each further punch inside the 1 s chain window
    (`WEAK_CHAIN_WINDOW`) toggles to the next.
  - **strong** melee hook (**K**) — a **committed, telegraphed heavy** (long startup + long recovery): the
    `MELEE_HOOK` swing is the **vulnerable** window (the fighter **cannot raise its shield**), flowing into a
    `MELEE_HOOK_REC` **recovery tempo pause**; the fighter is **rooted** and **locked out of attacking until
    the whole move completes** (no spam).
  - **special** (**L**) — card `special_ability` element → `CAST`.

  Struck **mid-attack** (during any committed frame) → **`HIT_CHEST` stagger**, stunned at least
  `ATTACK_INTERRUPT_STUN` (0.5 s), which also interrupts the move. The five clips resolve through
  `HumanoidClipMap` states (jab / cross / hook / hook-rec / hit-chest), each falling back to the generic
  attack / hit clips (`MELEE_HOOK_REC` has no fallback), so a fighter on the shipped rig still reads.
- `scripts/sim/ib_damage_model.gd` (`IBDamageModel`): per-fighter `damage_percent` read as **5 equidistant
  zones** between 0 and the **red-zone threshold (`card.hp * 10`)** — BLUE → GREEN → YELLOW → ORANGE → RED.
  `zone_color()` drives the HUD tint; `zone_knockback_mult()` scales knockback **1× (blue) up to 10× (red)**.
  There is **no damage-threshold instant KO** — `knockback_for()` returns a finite, zone-scaled impulse and
  a fighter is KO'd **only by being launched past the stage blast bounds** (off the screen). To make that
  read, the fighter applies **hit-stun** on any unshielded hit (`_apply_hitstun`): it is locked out of
  acting and its launch momentum is **preserved** (no idle damping) for as long as the hit animation runs —
  scaled by the knockback taken so a clean red-zone hit carries it off-screen before it can recover. (This
  fixed the old bug where a hit either did nothing or teleported the fighter out instantly.)
- `scripts/render/ib_shield_ring.gd` (`IBShieldRing`): a **blue bubble shield** drawn as **countable tick
  rings** — concentric torus lines **stood up 90° about X** (a sibling of the model, so it never inherits
  the facing flip) framing the fighter head-to-feet. **One thin ring line per remaining shield point** (each
  line 33% the old single bubble's thickness, with half-a-line padding between), so the player can count
  ticks left; a ring drops as the shield drains and returns as it regenerates. **Up only while the shield
  button (Space) is held** (`set_raised`); a committed hook forces it down (vulnerability). While raised it
  **soaks hits** (`card.defense` capacity). `points_remaining()` / `max_shield` feed the HUD squares.
- Fighters sit on a **fighter collision layer** (`IBStage.LAYER_FIGHTER`) so the two bodies crowd but never
  share the exact same space; the AI keeps a **stop-distance** + **facing dead zone** and the model yaw
  **eases** (`_update_facing_visual`) so a foe at the same X can't make it flip-flop into "two mirror ghosts".
- `scripts/sim/ib_stage.gd` (`IBStage`, floating platforms + blast bounds + **top respawn platform**),
  `types/ib_stage_def.gd` + `data/ib_stage_library.gd` (code-default stage), `scripts/ui/ib_stage_editor.gd`
  (`IBStageEditor`, mirror `td_map_editor.gd`, Save-to-Core → `icon_brawl/data/stages/<id>.tres`). The
  STAGE EDITOR button opens it inside the shared `EditorTabHost` (`IBMainController._open_stage_editor`).

## Fighting-feel rework (in progress)

Phase 3 shipped the brawl loop but with arcade-thin combat — hits resolved the instant a key was pressed, so
attacks had no commitment (spam went unpunished), no priority (two attacks just traded), and no impact. The
rework adds real fighting-game mechanics in tiers. **All phases are DONE** — A (frame-windowed hits), B
(hit-stop / clash / counter-hit), C (dodge / shield depth / grab), D (DI / ledges / tech / combos), E (smash
charge / meter / buffering) and F (the reactive AI).

### Phase A — frame-windowed attack model (DONE)

Replaces "resolve the hit the instant the button is pressed" with a startup / active / recovery model fed by
a data-driven move table and arbitrated by a central resolver:

- `types/ib_attack_def.gd` (`IBAttackDef extends Resource`): the **frame data** for one move — `startup` /
  `active` / `recovery` (seconds), `damage_mult`, `knockback_scale`, `priority` (reserved for the Phase B
  clash), `reach` / `radius`. Pure data, promotable to `.tres` for modding later.
- `data/ib_move_library.gd` (`IBMoveLibrary`, static): the **code-default move table** (weak / strong /
  special), keyed by `IBFighter.AttackKind`. A fast poke, a telegraphed heavy, an elemental mid — the
  multipliers + geometry reproduce the old per-kind constants, now fronted by startup and tailed by a
  punishable recovery. Mirrors `IBStageLibrary`'s code-default pattern.
- `scripts/sim/ib_fighter.gd`: the old hook-only `StrongPhase` FSM is generalised to the unified
  `AttackState` (`NONE / STARTUP / ACTIVE / RECOVERY`) for **all** attacks. While in any non-NONE state the
  fighter is rooted (on the ground) and its shield is forced down. During **ACTIVE** it publishes a
  `live_hitbox` dictionary (world_pos / radius / strength / element / knock_dir / knock_scale / priority);
  `_swing_hit` enforces **one connect per swing** across the multi-frame active window. `take_hit(strength,
  knock_dir, knock_scale)` is the new entry point (the resolver calls it; the old `_spawn_hitbox` /
  `_do_attack` / `_start_strong` instant path is gone).
- `scripts/sim/ib_combat_resolver.gd` (`IBCombatResolver extends Node`): spawned into the match SubViewport
  with `process_physics_priority = 100` so it runs **after** every fighter each frame. It reads each
  fighter's `live_hitbox`, tests it against opposing fighters (torso proximity), applies the hit via
  `take_hit`, and pings `IBMatchController.on_hit_connected` for the element flash + red debug sphere. This is
  the seam Phase B extends with **clash / priority / counter-hit / hitstop** (comparing two overlapping
  hitboxes instead of letting both land).

### Phase B — hit-stop + clash / priority + counter-hit (DONE)

Builds on the resolver seam: it now gathers ALL of a frame's connects before applying any, then arbitrates.

- **Hit-stop** (`IBFighter.apply_hitstop` / `_hitstop_time`): every connect freezes BOTH parties for a few
  frames (scaled by hit strength, longer on a counter), holding velocity + pausing the model subtree so the
  impact "sticks"; the stored launch applies once the freeze ends. This is the weight / momentum that was
  missing. Durations live on `IBCombatResolver` (`HITSTOP_*`).
- **Clash / priority**: when two fighters' hitboxes reach each other the same frame, the resolver compares
  the moves' `IBAttackDef.priority` (jab 1 < special 2 < hook 3). Equal → a **clash** (`IBFighter.clash`):
  both swings cancel and the fighters bounce apart with a brief lockout, no damage. Unequal → the higher move
  wins and the lower attacker is hit before its swing lands. (Two attacks no longer just trade.)
- **Counter-hit**: `take_hit` detects being caught mid-attack (any committed frame) and adds
  `COUNTER_DAMAGE_MULT` / `COUNTER_KNOCK_MULT` on top of the Hit Chest stagger; the resolver grants extra
  hit-stop. Rewards reads / whiff-punishes and discourages mashing.
- FX: `IBMatchController.on_hit_connected(pos, element, is_counter)` tints gold + drops a gold marker on a
  counter; `on_clash(pos)` flashes yellow. (Debug-FX level, per the bootstrap.)

### Phase C — defensive options: dodge, shield depth, grab (DONE)

Completes the attack / block / grab / dodge triangle. New keys: **Shift** dodge, **I** grab.

- **Dodge** (`IBFighter` `_dodge_*` + `is_invulnerable`): **Shift** starts a roll (held direction, dashes
  through the foe — a crossup), a spot-dodge (neutral, in place) or an air-dodge (airborne, a stall + drift,
  once per airtime). All grant **invulnerability frames** during the middle window (vulnerable startup +
  recovery). The resolver skips an `is_invulnerable()` target, so a well-timed dodge makes a strike OR grab
  whiff — then its recovery is punishable.
- **Shield depth** (`IBShieldRing.block_cost` / `drain`, `IBFighter._apply_shieldstun` / `_shield_break`):
  a blocked strike now drains shield by a strength-scaled cost, locks the defender in **shieldstun**, and
  **shoves it back** (no damage). If the hit overwhelms the remaining shield it **breaks** → a long, very
  punishable daze. `take_hit` returns a `HitResult` (HIT / BLOCKED / BROKEN) so the resolver picks the FX.
- **Grab / throw** (`IBFighter` `_grab_*` + `on_grab_connect`, `live_grabbox`): **I** starts a committed
  grab (startup / active / recovery) that publishes a grab box; the resolver's grab pass (after strikes)
  catches a grabbable target and the grabber **throws** it immediately — a strong launch that **ignores the
  shield** (`take_hit(..., ignore_shield = true)`). Grab **beats shield**, **loses to a faster strike** (a
  strike interrupting the grab clears its box before the grab pass), and is **evaded by i-frames**.
- FX: `IBMatchController.on_blocked` (light-blue), `on_shield_break` (magenta), `on_grab` (purple) flashes +
  markers, alongside the existing hit / counter / clash tints.

> The built-in AI still only walks-and-jabs (it does not yet shield / dodge / grab) — a reactive AI that
> uses the full kit is **Phase F**. Phase C ships the mechanics + the player's controls.

### Phase D — survival depth: DI, ledges, tech, combos (DONE)

The platform-fighter survival layer — what keeps a launched fighter alive and rewards stringing hits.

- **Directional Influence** (inline in `IBFighter._physics_process`, the hit-stun branch): while launched the
  player holds a direction to curve the trajectory (`DI_STRENGTH`) — enough to angle toward the stage / away
  from a blast zone, not to cancel the knockback. (The AI has no input, so it does not DI yet — Phase F.)
- **Ledges + recovery** (`IBStage.ledge_points`, `IBFighter._try_grab_ledge` / `_grab_ledge` / `_update_ledge`):
  every SOLID platform exposes its two top corners as grabbable ledges. A falling fighter near one (from the
  open-air side) grabs it → a hang with i-frames, then **W** ledge-jumps, toward-stage climbs up, **J/K**
  getup-attacks, **S** / away drops (auto-getup after a long hang). An airborne **up + special** is a
  one-per-airtime **recovery boost** (`RECOVERY_BOOST`). Edge-guarding falls out: a hit lands on a hanging
  fighter once its ledge i-frames lapse (knocking it off).
- **Teching** (`_tech_buffer` / `_do_tech`): pressing **Shift** in hit-stun buffers a tech; landing hard
  within the window cancels the hit-stun into a quick invulnerable getup (no bounce / combo extension).
- **Damage staling + combo counter** (`_stale_queue` / `_stale_factor` / `on_move_landed`, `_combo_count`):
  a landed move is queued and hits softer while it stays in the queue (down to `STALE_MIN`), so spamming one
  move decays while varied offence stays fresh. A combo counter tracks consecutive hits taken (reset on
  recovery) and shows as `×N` next to the victim's damage % on the HUD.

### Phase E — charged smashes, special meter, input buffering (DONE)

- **Charged smash** (`IBAttackDef.chargeable` / `charge_bonus`; `IBFighter._begin_charge` / `_update_charge`
  / `_release_charge`): the **strong** hook is now a smash — holding **K** winds it up (rooted + vulnerable),
  releasing (or auto at full charge over `SMASH_CHARGE_TIME`) swings with up to +100% strength. A hit while
  charging is a counter-hit punish.
- **Special meter** (`IBFighter._meter`, `add_meter` / `gain_meter_for_dealing`): a 0–`METER_MAX` resource
  the special spends (`SPECIAL_COST`) so it is no longer free-spammable. It builds from damage dealt + taken
  (the resolver awards the dealer on a clean hit). With too little meter the special does nothing — but an air
  up-special still gives its free recovery boost. A gold bar on the HUD shows it (brightening when ready).
- **Input buffering** (`_capture_buffer` / `_consume_buffer`, `BUFFER_WINDOW`): an attack / dodge / grab
  pressed slightly before the fighter frees up is queued and fires the instant it can (a forgiving feel),
  replacing the old "a press during lockout is dropped".

### Phase F — reactive AI (DONE)

`scripts/sim/ib_fighter_ai.gd` (`IBFighterAI`) replaces the old walk-and-jab `_ai_tick`. The key move: the AI
produces the **same intent fields as `IBPlayerInput`** (move_x, the attack / dodge / grab edges, shield_held,
…) and the fighter drives it through the **identical code path** — `input` now holds either an `IBPlayerInput`
or an `IBFighterAI`, and `is_player` picks `poll()` vs `decide()`. So the AI gets DI, shielding, dodging,
grabbing, the input buffer, smash charge and ledge recovery **for free**; `decide()` just chooses which
buttons to press from the situation:

- **Survival** — DI toward the stage + buffer a tech when launched.
- **Recovery** — drift back + double-jump / up-special when knocked off-stage; ledge-jump off a grabbed ledge.
- **Defence** — shield (or, higher difficulty, roll away from) a foe's live attack.
- **Whiff-punish** — dash in and hit a foe stuck in attack recovery.
- **Anti-shield** — grab a turtling foe.
- **Offence** — a varied attack in range (meter-gated special, avoids the staling repeat), else footsies / spacing.

Difficulty (1–4, `set_ai_difficulty`, default 2, set per-match from `config.ai_difficulty`) scales reaction
reliability, dodge frequency and the gap between commitments. The pause-menu AI toggle still idles it
(`ai_enabled` → `decide` returns neutral). This completes the fighting-feel rework.

## Verification

No Godot binary in this environment — verify by static review (diff each `addons/<game>/*` against
`empire_icon`; confirm `game_id` matches across plugin/entry/loader and `MAIN_SCENE` resolves; every
`*SaveManager` has a matching `[autoload]` line with **no `class_name`**; title-word order matches
`TITLE_WORDS`; new `DevCheats.Game` values appended; null-check every `HumanoidAnimator`; controllers
leave via `GameLayerMgr.pop_layer`, never `queue_free` self) plus a human click-through (open each
game from CyberGIRL → verify title colours, ProfileBar/MODS/dev-console, PLAY → stub → BACK, EXIT,
persistence across relaunch).


## End of match

`IBMatchController._on_match_over()` builds the shared `MatchResultOverlay` (`shared/ui/`) —
`VictoryScreenFrame`'s full-screen five-band screen, the same one Icons TCG, Icons TD and Empire
Icon end on. `_result_opts()` fills the three columns: **POST GAME REVIEW** (stocks left, KOs
landed, damage taken — player against opponent), **SPOILS OF WAR** (how many of the opponent's
stocks were taken) and **REWARDS**, which is honest about banking nothing yet. Action bar is a
single **RETURN TO MENU**: a stage is rebuilt from the menu, so there is no Retry.

**Icon Arena has no end-of-match screen at all** — `IAMatchController` declares `_ended` /
`_ended_won` but nothing ever sets them, so no result is ever shown. Wiring its deathmatch
conclusion into the same overlay (kills/deaths per operative into the review column) is the
outstanding piece of this unification.

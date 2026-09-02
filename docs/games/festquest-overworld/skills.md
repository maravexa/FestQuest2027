# Character Level & Skill Trees

The overworld Character Level menu (P hotkey): the player's level + XP bar and the per-sub-context
skill-tree tabs. Read this before touching levelling, skill points, or the skill-tree UI.

## Overworld sub-contexts

The `ff27/` overworld folder hosts three sub-contexts. Which one the player is in is inferred from the
active map id (there is no per-map context field) by `SkillTreeLibrary.context_for_map()` /
`current_context()`:

| Context | Name | Maps | Skill trees |
|---------|------|------|-------------|
| `FF25` | The Younger Scrolls | festival, plaza, infinite, procgen, dungeons (everything non-island) | 6 guild trees: Might, Magic, Life, Heart, Sustain, Shadow |
| `FF26` | Vampirates | island maps + islet dungeons (`island_*`, `isldungeon_*`) — incl. Crimson Cove | The 7 deadly sins: Wrath, Pride, Envy, Lust, Sloth, Gluttony, Greed |
| `FF27` | Cyberfest | none yet (not implemented) | A single "Coming Soon" stub tree |

Each tree maps to a `Constants.GuildFaction` and carries authored vivid colours. Island detection uses
`ProceduralMapRegistry.is_island_id()` / `is_island_dungeon_id()`.

## Data model

- **`CharacterProgression`** (autoload, `autoloads/character_progression.gd`) — the single source of truth
  for `level`, `xp`, `skill_points`, and the flat set of unlocked node ids. Levelling grants exactly one
  skill point (`add_xp()` rolls over level boundaries). `try_unlock(node_id, prerequisites, cost)` spends
  points; `can_unlock` (prerequisites) and `can_afford` (points) are kept separate so the UI can show
  "reachable but you need points" distinctly. **Per-save**: serialized by `FF27SaveManager`
  (`save_data["progression"]`), reset by its `new_game()`. Intentionally decoupled from `SkillNodeDef` —
  it takes ids/prereqs/cost as plain values, so it has no load-order dependency on the tree data.
- **`SkillNodeDef`** / **`SkillTreeDef`** (`ff27/scripts/skills/`) — runtime data holders (not `.tres`).
  `SkillNodeDef` carries an `effects: Array[SkillEffectDef]` — empty for the FF27 stub, populated for FF25
  guild + FF26 Vampirate nodes.
- **`SkillTreeLibrary`** (`ff27/scripts/skills/skill_tree_library.gd`) — the context resolver + tree data.
  FF27 (and any tree without an authored table) uses ONE canonical stub layout (`CANONICAL_LAYOUT`) via
  `_build_tree()`. **FF25 guild + FF26 Vampirate trees** each have their OWN bespoke layout + real perks,
  built by `_build_authored_tree(meta, table)` from `GuildPerks` (FF25) / `VampiratePerks` (FF26). Node ids
  are `"<tree_id>_n<index>"` (globally unique across contexts).

## Skill perks (the effect system) — FF25 guilds + FF26 Vampirates

Both authored contexts grant real gameplay perks (the FF27 stub still doesn't).

- **`SkillEffectDef`** (`ff27/scripts/skills/skill_effect_def.gd`) — one modifier: a `Channel` (the
  authoritative enum, defined here on the leaf class to avoid a cyclic dependency), an `Op` (ADD / MULT),
  and a `magnitude`. MULT magnitudes are fractions (0.08 = +8%, −0.10 = 10% less); flags author as ADD 1.0.
  Mirrors Empire Icon's `EIResearchEffect`. New channels are **appended** (never renumbered) so saves stay stable.
- **`VampiratePerks`** / **`GuildPerks`** (`ff27/scripts/skills/`) — pure data: one node table per tree
  (`{tier, col, prereqs, name, desc, cost, effects}`). Each table IS its tree's custom layout + perks.
  Themed silhouettes — FF26: Wrath arrowhead, Pride pyramid, Lust twin-tail, Envy salvage-web, Gluttony
  chalice, Sloth vine, Greed treasure-pile; FF25: Might fortress, Magic spire, Life river, Heart lyre,
  Sustain chalice, Shadow dagger. `SkillTreeCanvas` renders any `(tier, column, prereqs)` graph unchanged.
- **`SkillEffects`** (autoload, `autoloads/skill_effects.gd`, registered after `CharacterProgression` +
  `PlayerVitals`) — the coupling layer. Builds an id→effects lookup from BOTH the FF25 and FF26 trees,
  listens to `CharacterProgression.node_unlocked` (+ `skill_points_changed` for a save load) and
  re-aggregates per-channel totals. **PUSHES** pool perks (max health/magic/stamina → `PlayerVitals`);
  consumers **PULL** everything else via `get_mult(channel)` (1.0 + Σ), `get_add(channel)` (Σ), `has_flag()`.
- **Wired consumers** (point-of-use pulls): `player_controller.gd` (move/sprint/jump/roll/swim + per-frame
  incoming-damage scale for block mitigation & roll i-frames), `player_vitals.gd` (armor `DAMAGE_TAKEN` +
  dynamic `_incoming_scale` in `damage()`, passive `HEALTH_REGEN`, stamina/magic regen, food heal, herb
  potency/duration, Well Fed), `overworld_melee.gd` (damage, attack speed, stamina, charged/finisher,
  low-HP, poison rider), `overworld_magic.gd` (cost, charge, cooldown, damage), `07_crafting_manager.gd`
  (cost, output), `shop_data.gd` (buy/sell), `loot_container.gd` (gold, loot qty),
  `harvesting/world_harvest.gd` + `harvestable_structure.gd` (`HARVEST_YIELD`), `shark_creature.gd`
  (`DETECTION` range). (`target_dummy.gd` only applies the incoming poison rider as a DoT — it does
  not itself pull `SkillEffects`; the `POISON` flag pull lives in `overworld_melee.gd`, above.) Max
  stamina pushed by `SkillEffects`.
- **Not yet consumed** (effect data present; scheduled follow-ups): flags DOUBLE_JUMP, RESTED_BONUS, CHARM,
  WATERBREATH, SALVAGE, MERC_COIN, SPELL_PIERCE, CONSUMABLE_NOCD; and HIT_RADIUS, RAM_BUDGET, RESOURCE_YIELD,
  DATASHARD_RARITY, LOOT_EXTRA_ROLL, CREDIT_REWARD, FALL_DAMAGE.

### Dual-wield proficiency (Might tree)

The Might guild tree's left column is a **progressive 3-node dual-wield chain** (each node's prerequisite is
the one below it), gating what the OFF hand may hold. The flags are consumed by `EquipmentMgr.equip_to_hand()`:
`DUAL_WIELD` (53, "Dual Wield I") — a 1-handed weapon in the off-hand; `DUAL_WIELD_2H_MAIN` (54, "Dual Wield
II") — single-wield a two-handed weapon in the main hand; `DUAL_WIELD_2H_OFF` (55, "Dual Wield III") —
single-wield a two-handed weapon in the off hand. Without any perk the off-hand accepts only shields + spells.
See the per-hand combat + equipping notes in `docs/FESTQUEST_2027.md`.

## UI

- **`SkillTreeCanvas`** (`ff27/scripts/skills/skill_tree_canvas.gd`) — one tab. Modeled on
  `EIResearchTreeCanvas`: square image-only node buttons laid out by `(tier, column)` with dependency
  lines drawn behind them in `_draw()`, unlocking UPWARD from the bottom. The whole canvas is painted the
  tree's faction colour under a black translucent overlay (a muted tint) with the tree name across the
  top. Node styling reflects live `CharacterProgression` state (owned / available+affordable / reachable /
  locked). Emits `node_hovered` / `node_unhovered` / `node_clicked`.
- **`CharacterLevelMenu`** (`ff27/scripts/skills/character_level_menu.gd`) — the full screen: level + XP
  bar + skill-point count across the top, then the context's trees as Q/E carousel tabs (the standard
  `cybergirl_tab_left` / `cybergirl_tab_right` rotation), a hover detail popup parked beside the hovered
  node, and a footer hint. Hosted on the overworld's station `CanvasLayer` (`PROCESS_MODE_ALWAYS`) over the
  paused tree, same pattern as the pause/station menus.
- **Opening**: `OverworldController._open_character()` (P hotkey, `open_character` action seeded by
  `KeybindManager`, default `KEY_P`) pauses the tree, frees the cursor, and calls `open()`. Esc / Close
  emits `closed` to restore.

## No live XP source yet

Combat/quests don't grant XP yet, so the menu carries a clearly-labelled **"Gain XP (dev)"** button to
exercise the level-up → skill-point → spend loop. Replace it with a real XP source when one lands.

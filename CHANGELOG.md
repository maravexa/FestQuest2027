# Changelog

All notable changes to **Icons & Minions** are recorded here. Versions follow the build number in
`Constants.BUILD_VERSION`, which is the single source of truth and is shown in-game under
Player Profile → Settings → About.

---

## Unreleased

### 0.5.3-Alpha — Icons TCG in the browser, aggressive art pruning, campaign arrow alignment

- **Icons TCG now ships a fourth product: a browser build**, hosted on Cloudflare Pages. New
  `Icons TCG — Web` preset (`tcg_only,season_s25,lowres_art`), a custom web engine template
  (`tools/build_web_template.sh`), and `tools/build_web.sh`, which exports, assembles the deploy
  directory and enforces the host's limits locally instead of letting the upload fail. Full
  mechanism, ledger and deployment notes in the new `docs/WEB_BUILD.md`.
- **Everything about the web build is shaped by one hard constraint**: Cloudflare Pages refuses any
  single asset over 25 MiB, on every plan. A stock Godot web export puts both of its large files
  over it — `index.wasm` at 37.0 MiB and `index.pck` at 39.7 MiB — so neither "make it smaller if
  convenient" nor "deploy it anyway" was an option. Both now fit:

  | | stock | shipped |
  |---|---:|---:|
  | `index.wasm` | 37.0 MiB | **22.8 MiB** |
  | `index.pck` | 39.7 MiB | **19.6 MiB** |

- **The engine template**, built with `disable_3d`, `optimize=size_extra` (`-Oz`) and a set of
  verified-unused module opt-outs. `-Oz` plus the module trims is what closed the gap; the advanced
  text server (ICU + HarfBuzz) was measured at only ~1.5 MiB and is therefore **kept**, so web text
  shapes and kerns exactly as desktop text does. Each opt-out is documented at the call site,
  including the ones deliberately kept — `enet` above all, because `MultiplayerSession` names
  `ENetMultiplayerPeer` and GDScript resolves class names at parse time, so removing the module
  would take the boot down the same way a missing 3D class does.
- **`addons/lowres_art/`** re-encodes card and concept art at export time — 768 px q0.90 → 512 px
  q0.80 — for exports carrying the new `lowres_art` feature, and no others. It uses the same
  `_customize_resource()` seam as `addons/tcg_only_strip/`, which turns out to be called for
  **imported textures** too: Godot then rewrites that path's `.import` inside the pack to point at
  the replacement, so no second art tree exists and the `assets/card_art/<season>/<id>.png`
  convention every consumer resolves against is untouched. 294 images, 26.0 MiB → 9.4 MiB. UI icons
  and achievement badges stay lossless — crisp edges, and under 1 MiB for the set.
- **Fixed: the project icon shipped 3.5 MiB of raw SVG into every pack.** `config/icon` pointed at
  `assets/icon.svg`, a 3.6 MiB file that was really a 1920×1920 PNG in a base64 wrapper, and Godot
  force-exports the configured icon as a RAW file. It is now `assets/icon.png` (512×512, 101 KiB),
  with the master moved to `shared/migrate/assets/icon_master.svg`, which every preset already
  excludes. **This saves 3.5 MiB on every build** — desktop, Android and web alike — and is
  unrelated to the web work; the same audit simply found it.
- **The browser does not get LAN multiplayer or EXIT**, gated through the new
  `BuildProfile.is_web()` / `has_lan_multiplayer()` / `can_quit()` rather than a bare
  `OS.has_feature("web")` at each call site. A tab cannot broadcast UDP for the server browser or
  accept an inbound ENet connection, and `SceneTree.quit()` in a browser leaves a frozen canvas that
  reads as a crash — so the MULTIPLAYER item, the EXIT item, the title screen's ✕ and the
  Esc-at-title confirmation are all absent there instead of failing when pressed.
- **The web title screen is now CAMPAIGN and QUICKPLAY vs AI, and nothing else.** LAN multiplayer
  and the Mods screen (with its Dev Tools toggle) are gone from the browser build: a tab cannot
  broadcast UDP or accept an inbound ENet connection, and it has no filesystem to install a mod pack
  into. New `BuildProfile.has_mods_menu()` joins `has_lan_multiplayer()`; the two remaining buttons
  are `SIZE_EXPAND_FILL`, so they take the freed height rather than leaving a gap.
- **Those sections are left out of the web pack too**, which needed a code change rather than a
  filter. `TCGMainController` named `MultiplayerSession`, `NetTournamentBridge`,
  `TournamentLeaderController`, `TournamentClientController` and `UnifiedMods` directly, and GDScript
  resolves class names at parse time — naming them made the files impossible to exclude. They now go
  through path constants and load on first use: the same seam pattern the `disable_3d` 3D classes
  use, applied to a **product** axis instead of an engine one. Worth **80.7 KiB**, which is 0.4% of
  the pack — the reason to do it is the product, not the bytes.
- **`tools/card_cost.py`** — what one more card costs, and how many more fit. It attributes pack
  bytes to individual cards (art via the imported `.ctex` / the `lowres_art` re-encode, data via the
  customised `.res`, plus the `.tres.remap` stub) and projects forward, measuring the new season's
  art from **its own images** rather than assuming the current season's average.

  | marginal cost of one more card | desktop | web |
  |---|---:|---:|
  | data only, no art yet | 2.10 KiB | 2.18 KiB |
  | data + its art image | 78.9 KiB | 28.5 KiB |

  **Art is 97% of what a card costs.** Rules, stats, keywords and flavour text are two kilobytes; the
  picture is seventy-seven.
- **Web art dropped to 448 px q0.75**, from 512 px q0.80. `index.pck` **19.52 → 16.54 MiB**, and
  the headroom under Cloudflare's 25 MiB per-file ceiling went from 5.48 to **8.46 MiB**.

  This was a scheduling decision, not an aesthetic one. At 512/q0.80 a complete Season 26 (251 cards
  + 251 images) projected to 25.82 MiB — **over the ceiling by 0.82 MiB**, so the web build would
  have stopped being deployable partway through the season. At 448/q0.75 the same season lands at
  20.91 MiB with 4.09 MiB spare, and room goes from 218 to **485 more fully-arted cards**. The cost:
  the card detail preview is now sampled slightly below its ~500 px display size; everywhere else
  card art appears — board, hand, deck builder, bounty posters — 448 px is still above 1:1.

  Marginal cost of one more card on web is now **2.16 KiB** (data only) or **19.9 KiB** (with art),
  down from 2.18 / 28.5. Art is still 89% of what a card costs. `tools/card_cost.py` reads the live
  `ART_RULES`, so the projection retunes with the setting.
- **The 3D seams now guard the `load()`, not just the use.** `OceanState`, `ZoneData`,
  `SkillTreeLibrary`, `FF27SaveManager` (map context, world builder, dropped items, new-game seed
  reset) and `AssetPickerGrid` asked for their overworld scripts unconditionally and handled the null
  that came back. Correct, but not quiet: in a `disable_3d` build Godot logs the whole parse failure
  first — 25 `Parse Error` lines per session, which on desktop nobody reads and in a browser is 25
  red errors in every player's devtools. Each now checks `BuildProfile.has_3d()` before loading.
  Both the desktop standalone and the web build now boot with **zero** errors.
- **Web engine template: −1.63 MiB more** from `disable_physics_2d`, `disable_navigation_2d` and
  `disable_xr` — the repo has zero references to any 2D physics, 2D navigation or XR class, so a card
  game pays for none of them. `index.wasm` is now **21.15 MiB** (5.47 MiB over the wire). Two further
  levers were built and measured and **declined**, recorded so nobody re-measures them: `deprecated=no`
  (−0.45 MiB raw, but deprecated calls fail at run time) and dropping the advanced text server
  (−1.53 MiB, but it costs OpenType shaping and every future non-Latin locale — and note it is far
  less than the ~8 MiB of ICU you would expect, because `-Oz` and LTO already strip the unused half).
- **`tools/pack_reach.py`** — a new tool that answers "what can this product actually drop". It walks
  every reference kind (`preload`, `class_name`, `ExtResource`, run-time `load()` path strings) and
  separates **hard** edges, which the engine resolves for you, from **soft** ones, which a
  `BuildProfile` predicate can gate. `--why <path>` prints the shortest chain that drags a file in.
- **Two dead ends closed on the sibling-layer prune, with measurements.** Excluding
  `empire_icon/*` and friends from the Icons TCG product breaks the boot — each layer registers a
  save-manager autoload and Godot instantiates those regardless of feature tags. And an export plugin
  cannot do it either: `_export_file()` is **never called for `.gd`**, because Godot compiles
  GDScript in a separate pass that bypasses export plugins (instrumented: it saw scenes and resources
  and not one script). The prize is 0.66 MiB and the unlock is a small refactor — `pack_reach.py`
  proves the four save managers have zero hard dependencies on their own layers. See
  `docs/TCG_MICRO_BUILD_AUDIT.md` Finding 10.
- **Measured, for the record: converting the source PNGs to WebP saves nothing in any build.**
  180.95 MiB of sources would become 25.26 MiB on disk, and 0 bytes would leave any pack — Godot
  ships the `.ctex`, never the source, and for card and concept art that `.ctex` already holds lossy
  WebP. It is a git-repository lever, not a build one, and it would break the `<id>.png` convention
  five systems resolve against.
- **The Campaign board's paging arrows now line up with the bounty posters.** They were anchored to
  the screen's vertical midpoint at a fixed 55% of the season area's height, so they were both
  shorter than the posters and centred on a different line. They now copy the active page's poster
  row rect exactly — same top, same bottom, same height — re-derived on every resize and carried
  across a Q/E page turn. Verified by `tools/probe_campaign.tscn`, which gained the alignment check:
  row and both arrows at top 394 / bottom 1019 / height 625 on both pages.

### 0.5.3-Alpha — Griller damage, Blight Spores chip, Soul Reaper overheal (in testing)

Build number bumped to **0.5.3-Alpha**. Not a release cut: `README.md` and `KNOWN_ISSUES.md` still
describe 0.4.3 and are updated when the release is actually cut.

- **Hot Coals replaces Smokescreen** on Grilldaddy Keen and Pit Boss. The Gourmet Guild's only two
  DODGE carriers now run `ELEMENTAL_WARD` at FIRE instead: a melee attacker that connects takes one
  burn stack, no roll, no reflected damage. Shield values are unchanged (3 / 2), so the swap moves
  exactly one thing — evasion out, a status ward in. Measured on the standard Exotic pool it cost
  the guild 2.3 points on its own; the Griller buff below is the compensating half.
- **The Griller pillar hits for +1 across the board** — Red Hot 2→3 (Griller), Sear 2→3 (Pit Boss),
  Flamebroil 4→5 (Grilldaddy Keen), Flaming Fork 4→5 (Grilldaddy Seth). Note this pushes against the
  printed guild identity in `docs/GUILD_IDENTITY.md`, which lists "low damage" as what Gourmet pays
  for its HP band; the pillar was chosen because it is already the guild's designated damage arm.
- **Blight Spores now does three things** instead of two: 1 POISON damage, 1 poison pip, and the
  existing "enemy refreshes 1 fewer SP" tax. The instant point of damage was added because the card
  read as affecting nothing on the turn it landed. Its `SPECIAL_PREVIEW` mirror carries the damage
  number alongside the stack so the AI and the tracers both see the full payload. UNDEAD are still
  poison-immune and ROTBORN still transmutes, so against those bodies the card remains SP-tax-only.
- **SOUL_REAPER overheals.** The half-max-HP reap used to be clipped by the printed maximum, so a
  reaper already at full HP banked nothing for the kill. The surplus is now granted through
  `add_overheal()` — the same eroding, un-healable body AURA_FARM's growth and an `overheals`
  forager's overflow are paid in, which damage removes and healing cannot restore.

Measured together on the standard Exotic pool (18 decks, 400 games/pair, 129,600 matches, seed
20250), the guild band **tightened from 10.0 to 7.5 points** (SD 3.89 → 2.97): Gourmet +1.8 and
Shadow +1.6 against the previous sweep, with every other guild drifting down 0.7–0.9 as the
zero-sum mirror. Deck spread narrowed 20.9 → 18.7 points. Within Gourmet the change is uneven —
Scrumptious Sizzle +2.6 and Iron Chef +2.9 recover what Hot Coals cost them, but Forager's Table
runs only Pit Boss and lands at −0.7, making it the deck worst served by the pair of changes.

### 0.5.2-Alpha — Icons Mini build, 3D asset prune (in testing)

Build number bumped to **0.5.2-Alpha**. Not a release cut: `README.md` and `KNOWN_ISSUES.md` still
describe 0.4.3 and are updated when the release is actually cut.

- **New canon: ONE stat modifier per stance ability.** An attack or defense ability may move exactly
  one of DMG / SHD / SPD / HP. Two is an ability paid twice for one slot — Royal Guard's Twin Strike
  was +1 DMG *and* +1 SPD, a damage buff and an extra attack on one line, priced as if it were one
  thing. Six abilities violated it:
  - **Royal Guard** — Twin Strike is +1 SPD only, and the damage it used to add moved into the
    printed stat (base DMG 2 → **3**). ATTACK stance therefore hits for exactly the 3 it always did,
    while DEFENSE stance gains the point it was never paid.
  - **Gem & Zozo** — Twin Strike is +1 SPD only.
  - **Beast Herder Arty** — Adrenaline is **+2 SPD** only (was +2 DMG / +1 SPD); flavour text cleared.
  - **Gemini Fang** (S26) — Twin Fang carried the same +2 DMG / +1 SPD shape on a card whose whole
    identity is "only ever hunts in pairs", so it is resolved the same way, to **+2 SPD**.
  - **Pirate Frankie / Hudson** — their `damage_modifier` was never a stat modifier: on a DEFENSE
    ability it does not reach `get_effective_attack()` at all, it was REGENERATE's amount parked in a
    stat field. `regenerate_amount()` now reads `keyword_value` first (the precedence every other
    parameterised keyword uses, and backwards compatible), and the two pirates moved onto it. They
    still heal 1 HP a turn.

  Gated by `godot --headless tools/verify_card_canon.tscn`, which fails the build on any second
  modifier — it checks all 491 stance abilities, not just the ones we knew about.
- **Fire and Storm lost their damage affinities and gained suppression instead.** Both elements used
  to claim their pool with a +50% DAMAGE multiplier (`FLAME_HP_POOL_MULT` /
  `STORM_SHIELD_POOL_MULT`, applied by `take_pool_weighted_damage()`). Both constants, that function
  and the whole affinity concept are **gone** — they had already been tuned to 1.0 in the 0.5 reset,
  so removing them changes no number. Each element now states its pool by stopping it coming back:
  - **STORM** — plain damage tick, plus its existing **−1 shield RECHARGE per pip**.
  - **FIRE** — plain damage tick, plus **−1 HP of HEALING per pip**, the exact mirror. Spent from a
    per-turn budget armed beside the shield reset, and applied at `heal_up_to_max()` — the one door
    every heal in the game goes through (upkeep keywords, heal attacks, potions, lifesteal, soul
    reaper) — so a burn cannot be healed around by picking a different source.

  A damage affinity only made the tick bigger; suppression stops the damage being *undone*, which is
  what "eats shields" and "eats health" should mean. Both are once-per-turn, so the board card's
  SHD/HP dashes forecast them exactly. **This is a real buff to fire against healing decks** — re-run
  `tools/tcg_sim/` alongside the storm change before trusting existing sweep numbers. The Elements
  lesson's FIRE and STORM hints were rewritten to teach it (the fire one used to say "heal through
  them", which is now precisely the wrong advice).
- **Mages Guild card fixes.**
  - **Arch Mage Mara actually splashes now.** Her Stormbolt has been printed "Deals splash DMG" since
    it shipped and carried no SPLASH keyword, so it never did. The keyword rides the ATTACK ability,
    so it is live in attack stance and off in defense, where Greater Ward is the active ability.
  - **The Novice Mages' ward narrowed to spells.** "Half magic DMG" was an element-matched MAGIC
    RESIST, and `resist_covers` widens MAGIC to every spell — but it also still catches anything
    carrying the MAGIC *element*, weapon blows included (Baker Julie's MELEE Sweet Roll, Chef
    Ironhide's RANGED War Bark). The robes were quietly blunting swords. New keyword **RESIST_SPELL**,
    the exact mirror of RESIST_MELEE: the attack TYPE and nothing else. Arch Mage Mara's Greater Ward
    deliberately stays element-matched — that is the difference between an apprentice's robes and an
    arch mage's. Regression gate: `godot --headless tools/verify_mages_guild.tscn`.
- **STORM now blocks shield RECHARGE — one point per pip.** Every shield resets to full at its
  controller's upkeep, which is what made storm's grinding pointless against a braced defender: the
  tick chewed the buffer down and the next turn handed all of it back. `reset_shields()` now assigns
  `projected_shield()` = `max(current, max(effective + overshield − STORM stacks, 0))`, so three pips
  on a 4-shield body bring it back to 1, not 4. Floored at 0, and never below the shield already held
  — only damage takes shield away. **This is a real buff to storm**; re-run `tools/tcg_sim/` before
  trusting existing sweep numbers against Mages Guild or Bards College storm decks.
- **The SHD/HP bars now forecast the next upkeep.** The stance-switch preview is gone; the marked
  cells are the ones that come BACK next turn, and the mark is a small coloured dash — a minus sign
  inside the empty cell — instead of a border around it (a bordered cell reads as a second kind of
  FILLED cell at board scale, the exact confusion the mark exists to avoid). Shield dashes come from
  `TCGCardInstance.projected_shield()`, which is the very expression the reset assigns; HP dashes from
  `TCGUpkeepResolver.project_upkeep_heal()`, built from the same helpers that pay MAX_HEAL /
  REGENERATE / FORAGE / SCAVENGER / MENDING out and cached onto the instance by the aura refresh,
  since a `CardSlot` cannot see the MENDING singer three squares away. So what a card promises and
  what the turn delivers cannot drift.
- **Element pips sit on the card art, centred**, as a child of the portrait panel. They used to hang
  off the bottom edge of the SLOT, straddling the border — outside the card, over the gap between
  squares, where on a packed board they read as belonging to the row rather than to any one creature.
- **New Help menu — the whole rules script, readable on demand.** `HelpMenu` flattens every
  tutorial hint into one page per hint in authored order, rendered through the same pieces the live
  popup uses (`TutorialPopup.render_body`, now a public static, over the hint's own looping demo
  board) — a second READER over TutorialLevels, never a second copy of it, so adding a hint to a
  lesson puts it here with no other edit. A collapsible table of contents on the left lists every
  page grouped under its lesson and jumps to one on click; LEFT/RIGHT arrow keys page the whole
  script, clamped rather than wrapped, since an ordered course that silently loops loses the
  reader their place. Opens from the in-match pause menu (between **Settings** and **Quit**) and
  from Player Profile → **Settings** (between **About** and **Profile Manager**). The pause menu
  offers it only for a mini-game that HAS a reader — `PauseOverlay.HELP_MENU_PATHS` maps game id to
  script path, and a context with no entry hides the button rather than opening an empty screen.
  Escape is taken in `_input`, the seam the settings popup already sits on, so a reader opened from
  the pause menu closes itself rather than the menu behind it. Regression gate:
  `godot --headless tools/verify_help_menu.tscn`.
- **Icons TCG Tutorial — nine new mechanic lessons, and the popups that were teaching wrong.**
  - **Nine new hints**, distributed to the lesson whose trainer deck can actually raise them:
    **stances** and **gear** (armor/shield/amulet, and potions in their own slot) in Basics;
    **resistance vs immunity** and **healing / overheal / overshield** in Elements; **weapons**
    (how they rewrite attack TYPE and ELEMENT, and how a bow walks past melee retaliation) and
    **spacing** (empty squares stop splash and momentum dead) in Speed & Bleed; **the four shapes a
    SPECIAL comes in** — buff, single target, splash, AoE — in Stun & Aura; and **dodge** in Steal &
    Loot. Five new trigger types back them (`gear_equipped` with a slot filter, `splash`, `dodge`,
    `resisted`, `heal`), read off the results the damage pipeline already reports rather than off new
    signals. The trainer decks gained the cards those triggers need, and `verify_tutorial.tscn` now
    fails the build if any hint's trigger is unreachable from its own lesson's deck — a hint nothing
    can fire is invisible, and nothing at run time would ever say so.
  - **"Attack the Enemy" now teaches the interaction, not the damage.** Three separate huntresses
    take one swing each in round-robin, each through a full click-cycle — attacker lights up yellow,
    target lights up red, blow lands, selection clears. The old loop had one creature hit three times
    with nothing between the blows, which reads as "attacking is automatic".
  - **"Strike the Player" shows the player square where it actually is.** The demo board grew a
    three-rank shape — your line, their line, and their BACK rank above it — with a real
    `IdentitySquare` carrying the trainer's guild colours and profile picture in the centre cell of
    five, exactly where the live board puts it. It was a hand-rolled red "TRAINER" tile hung off the
    right-hand end of the enemy row, which is nowhere on the real board.
  - **"The Undead" names why its two numbers differ**, flashing RESIST on the recruit's blunted
    physical hit and WEAK on Misha's heal burning the skeleton. A bare `-1` and `-3` just looked like
    two ordinary hits of different sizes.
  - **Popups are full width.** The panel was capped at 1040px "so desktop text lines stay readable",
    which folded almost every authored sentence onto a second line mid-clause.
  - **A cleared lesson pays a flat 5 doubloons** (shown on the poster where a bounty prints its
    payout range) and still spins **no reward reels**. Flat rather than scaled: a payout that grew
    with the beating you gave a tutorial would be the best doubloon rate in the game.
  - **A tutorial can never unlock First Blood.** It already recorded no campaign win — this pins it:
    the reward path is now gated end to end, and the verification drives it for real to prove a
    lesson moves no campaign counter, charges no loss penalty, and leaves the profile it tested on
    exactly as it found it.
- **Icons TCG match-screen UI polish.**
  - **Every modal now draws over the hand panel.** The hand is anchored across the bottom of the
    screen at z 10, and the pause menu, its Settings popup, the theme editor, the graveyard/conjure
    viewer and the sandbox debug menus all sat at the default z — so each lost its lowest rows behind
    the cards (Quit included). They now carry explicit z bands expressed against
    `PauseOverlay.OVERLAY_Z_INDEX`, and the post-game results screen is raised above the pause menu
    too, since the tree is not paused while that menu is open and a match can end underneath it. The
    3D Object Editor was always fine because it opens on its own `CanvasLayer`.
  - **Theme and 3D Objects moved into a `Dev Settings` submenu** on the shared pause menu, and that
    submenu's button only appears while DEV TOOLS is enabled in Mods. Both are authoring tools and
    were being offered to players mid-match between Resume and Quit. Escape now unwinds one level at
    a time: out of the submenu first, then out of the pause menu.
  - **Frozen creatures can no longer attack.** FROST is a passive speed tax and `is_frozen` is raised
    at upkeep when it has taken all of a creature's speed — but the next step of the same END phase
    decays a frost pip off the very creatures the flag was just raised on, and one pip is exactly what
    locks a 1-speed body. `prepare_for_combat()` then re-derived a speed of 1 and the creature swung a
    full turn with FROZEN painted across it. The flag is now a hard gate in `_is_combat_ready()`; a
    *stun* is unchanged and still only taxes sub-turns. Regression gate:
    `godot --headless tools/verify_freeze_lock.tscn`.
  - **The END button stays on screen.** Hand card tiles were sized from the panel height alone, and a
    tile's size is a minimum an `HBoxContainer` will never shrink below — so a full hand overflowed
    the row and shoved the END box off the right-hand edge of the window. Tile width is now also
    capped (and floored, since a minimum size is reported as an integer and rounds up once per card)
    to the strip between the two flanking boxes. Those boxes also shrank from 150px to 104px, which
    is what the SP readout actually needs and removes the dead space that made END look like a
    mostly-empty plate. Regression gate:
    `godot --headless tools/verify_battle_overlay_order.tscn`.
  - **HP / SHIELD segment bars rescaled.** In SIMPLE board-card mode the two bars each spread their
    own segments across the full width, so 1 shield drew one box exactly as wide as five HP boxes.
    They now share a denominator: one segment is one width in both, and a bar with fewer segments
    stops short of the right edge. Each bar also spans BOTH stances, so its cell count no longer
    changes on a flip — and the cells the other stance would add are outlined in the stat's own
    colour (green HP, blue SHIELD) as a live stance-switch preview.
- **Icons TCG Tutorial mode — "Icons 101".** The bounty board grew a Tutorial page, one **Q**
  press to the LEFT of "Season 25 - The Younger Scrolls" (never the landing page): five lesson
  posters in the standard five-poster layout, each themed in the guild it teaches and always
  unlocked — **Basics** (Imperial Legion — spawning, attacking, striking the player square),
  **Elements** (Mages Guild — Fire→Frost→Storm waves with the weather scrolls), **Speed & Bleed**
  (Trashfighters — poison, burrows, the growing Deer Herd, SPD multi-attacks, counterdamage,
  Momentum), **Stun & Aura** (Bards College — HEX, the stun scrolls, the Icon Minstrels' auras) and
  **Steal & Loot** (Shadow Legion — sanguine, undead rules, gear theft, shred, DIRECT assassins,
  Assassinate, Blight Spores SP denial, Necromancy). Each lesson is a real match against a
  hand-authored, wave-ordered trainer deck (`shared/data/decks/tutorial/` — tutorial decks ignore
  the standard deck limits on purpose) played **unshuffled** with the trainer pinned to **20 HP**;
  Basics additionally caps the trainer at 2 minion spawns per turn. Full-screen hint popups fire
  the first time each mechanic actually occurs (mobile-sized text, card-text colouring, the
  melee/ranged/spell icons), each embedding a looping two-rank × five-slot mini board of real card
  instances replaying the mechanic through the live board widgets; the AI freezes on an engine
  action gate while a popup is up. Lessons pay no doubloons and touch no bounty track — completion
  is per-profile in StatsMgr, shown as **✓ COMPLETE** on the posters, and finishing all five earns
  the new **Icons 101** achievement. Regression gate:
  `godot --headless tools/verify_tutorial.tscn`. See `docs/ICONS_AND_MINIONS.md` → "Tutorial mode".
- **New product: Icons Mini**, the unified mini-games build. Boots to its own title screen
  (`icons_mini/scenes/mini_main.tscn`): the shared top bar, a single **MINI GAMES** entry opening a
  game list tagged 2D/3D per row, and MODS / EXIT beneath it. Games launch standalone, so each
  one's own Exit returns to this title; exiting the title exits the program. A new profile gets the
  usual username + starter-deck prompt before anything launches. Two branches selected by custom
  feature tags — `icons_mini,mini_2d` (Icons TCG + Icons TD, on the `disable_3d` engine template)
  and `icons_mini` (all five mini-games) — across Linux, Windows and Android.
  See `docs/STANDALONE_TCG_BUILD.md` → "The Icons Mini build".
- **The Icons Mini 3D branch ships 637 MB instead of ~1.1 GB.** The FF27 ModularOutfitsFantasy
  clothing pack (~531 MB) and the overworld-only dungeon / props / building prop sets are dropped:
  nothing references them — `OutfitRegistry` finds the clothing by a runtime directory scan, which
  simply comes back empty. Everything the mini-games actually reach is kept, listed in
  `BuildProfile.MINI_3D_STRIPPED_GLOBS`, and the asset manifest prunes itself by the same list so it
  never advertises a file the pack lacks. A larger prune of the loose asset-pack textures was tried
  and reverted: a model's imported `.scn` is compressed, so grepping it for texture references finds
  nothing and looks like they are unused, but `ResourceLoader.get_dependencies()` reports 1047 MB of
  them are genuinely referenced — the stripped build died on its first boot with
  `Can't load dependency`. `tools/model_deps.gd` now reports that properly.
- **The Icons TCG post-match screen is now a full-screen five-band layout.** It was a small centred
  card that grew and re-centred itself under the cursor whenever the slot machine or a won card
  appeared. It now claims the whole viewport: a title band (VICTORY / DEFEAT at 96 px, the matchup
  line and the tournament progress line), a body row of three exact thirds — **POST GAME REVIEW**
  (the quick stats as a STAT / YOU / OPPONENT table, values in each side's guild colour), **SPOILS
  OF WAR** (the slot machine) and **REWARDS** (the doubloon settlement plus the won-card grid) —
  and a full-width green all-caps **CONTINUE** bar three times the old button height. The three
  columns are exact thirds because each sits in a plain Control cell, which reports no minimum size
  for its child, so the row splits by stretch ratio rather than by the widest content. The slot
  reels and the reward tiles are sized from the real width of a third and rescale on every window
  resize (`SlotMachineController.set_reel_scale()`), so the columns fill instead of floating. Every
  size still comes from a `UITextStandard` role. A match with no spins — a defeat, or any
  non-Campaign match — keeps all three columns and says why they are empty, rather than collapsing
  the layout. The rewards grid scrolls, which retires the footprint-reservation hack the old centred
  panel needed.
- **Every mini-game now ends on that same screen.** The layout lives in a new shared
  `VictoryScreenFrame` (`shared/ui/victory_screen_frame.gd`); `PostGameController` (Icons TCG) and
  `MatchResultOverlay` (Icons TD, Empire Icon, Icon Brawl) are both content-only subclasses of it,
  so a finished match looks the same whichever layer finished it. `MatchResultOverlay` was a small
  centred headline with one or two buttons; it now takes `review_rows` / `spoils_lines` /
  `reward_lines` and each host feeds its own numbers in:
  - **Icons TD** — waves survived, enemies killed, base HP left, towers standing, essence unspent;
    the star row at display size in Spoils; level cleared + stars banked in Rewards. Keeps its
    RETRY button beside CONTINUE. The stale "promote `TDResultOverlay` to a shared overlay" note in
    `docs/ICONS_TD.md` is retired — this is that promotion, finished.
  - **Empire Icon** — units standing, buildings held and population against the enemy's; which
    side's command center was razed; what was left in the four resource stores.
  - **Icon Brawl** — stocks left, KOs landed and damage taken per fighter; stocks taken in Spoils.
  A column a host says nothing about shows its empty-state line rather than collapsing, so the
  screen keeps one shape across every layer and every outcome. **Icon Arena is the gap**: it
  declares `_ended` / `_ended_won` and never sets them, so it shows no result screen at all and
  there was nothing to convert.
- **Four achievements gained their photos, and one was renamed.** `Shredder`, `What a Stunner` and
  `Potion Master` had been sitting on `AchievementButton`'s placeholder sword since they were
  written; they now carry their own badges, as does the renamed `Bewitched`. **`sabrina` →
  `bewitched`** ("Sabrina" → "Bewitched", same 1000-Hex-pip condition), and the old Sabrina photo
  was renamed `achievement_disenchanted.png` and attached to **Disenchanted**
  (`faction_beat_mages_guild`), which had no art of its own. All five badges are 512×512 and import
  lossless, matching the rest of the set.
  - The rename is **migrated, not breaking**. Two things on disk are keyed by an achievement id:
    this profile's unlocked set (`achievements.json`) and a profile picture stored as
    `"achievement:<id>"`. `AchievementMgr.LEGACY_IDS` maps `sabrina` → `bewitched`, `migrate_id()`
    is the single read point, and `_load_from_disk()` rewrites the id and saves once so the
    migration is paid one time rather than on every boot. `ProfileMgr._migrate_picture_id()` does
    the same for a worn picture — without it the picker would stop recognising the wearer's own
    picture as worn and orphan any re-crop override. A player who had earned Sabrina keeps the
    achievement and keeps it wearable; the picture they wear becomes the new Bewitched art, since
    the old art now belongs to a different achievement.
- **The achievement completion readout moved onto the Achievements tab's own filter row.** It had
  ended up in the ProfileBar's right-hand slot when the bottom bar was deleted — a screen-level
  readout parked on a shared bar, gated on the active tab from the host controller. It is now
  right-anchored on the same line as the mini-game filter tabs, inside `ProfileAchievementsPanel`,
  which owns both the number and the tabs it sits beside. The row gained the achievement list's own
  40 px side inset, so the tabs line up with the rows below and the readout is no longer flush
  against the screen edge. The tabs keep their horizontal scroller for narrow windows; the readout
  is a *sibling* of that scroller rather than a child, so it stays pinned right instead of scrolling
  away. A single-mini-game build (the Icons TCG standalone) drops the tabs but keeps the row, so the
  readout survives there too. **The fraction is scoped to the active filter** — "All" reads the whole
  roster (44 / 44), "Icons TD" reads only Icons TD's (1 / 1) — since a number sitting on the filter
  row that ignored the filter would contradict the tab the player just pressed. It is counted over
  `get_roster()`, which AchievementMgr has already scoped to the mini-games the build ships, so the
  per-game figures sum to the "All" figure and "All" still agrees with `get_unlocked_count()` /
  `get_total_count()`. An unlock landing while the panel is open now restyles its row as well as
  moving the readout. `PlayerProfileController` loses `_achievement_progress`,
  `_refresh_achievement_progress()` and `ACHIEVEMENTS_TAB` with it. `ProfileBar.add_right_widget()`
  is kept — it is the sanctioned way for a screen to put a readout on that bar — but now documents
  that it has no consumer.
- **New achievement: "Supersized"** — *Save your first XL Deck*. Earned the moment a DeckXL deck is
  written from the deck editor; `_on_save_pressed` re-checks on the XL branch so the unlock and its
  popup fire there rather than on whatever screen the player opens next. The condition is derived
  from `DeckMgr.get_all_xl_decks()` being non-empty rather than a "have they ever" flag, matching
  every other roster condition — and since `check_all()` only ever ADDS to the unlocked set,
  deleting the deck afterwards cannot take the achievement back. No bespoke photo yet, so it shows
  `AchievementButton`'s placeholder sword. Roster is now 45 (41 Icons & Minions).
- **Concept art: three pieces retired, one refiled.** Deleted `Firedancer_Angie` and
  `Skydancer_Jess` (Bard's College) and `Demolitions_Expert_Mik` (Imperial Legion); moved
  `Apprentice_Smith` from the Mages Guild section to Imperial Legion. The gallery is a directory
  scan, so the folder IS the grouping and no registration changed — `ConceptArtLibrary` now lists 93
  pieces (Bard's College 16, Imperial Legion 20, Mages Guild 22). Note that moving a PNG makes Godot
  re-import it at the project default (lossless), silently dropping concept art's lossy q=0.9: run
  `python3 tools/set_art_compression.py` after any concept/card-art move, then reimport. Similarly
  named pieces that were NOT touched: `Firedancer_Mikelena`, `Spellweaver_Jess`, `Recycler_Angie`,
  `Blacksmith_Michael`.
- **The Jukebox's control block folds away, so the visualiser can have the whole tab.** The
  now-playing line and the switch grid beneath the stage are now one block behind a `▼` / `▲`
  chevron; the browser already folded sideways, so the two together hand the visualiser the entire
  screen. Measured at 1600×900: folding the controls takes the stage from 878 to 1036 logical px
  tall, and folding both leaves it 2044 × 1036. Content is hidden rather than freed, so the filter,
  the playing clip and every switch survive the round trip. `JukeboxPanel.set_controls_collapsed()`
  / `are_controls_collapsed()` drive it from code.
- **`CollapsiblePanel` folds on either axis now.** It only understood left/right edges; it gained an
  `Edge` enum and `wrap_edge()`, with `wrap(panel, edge_left)` kept intact for the nine existing
  side-panel call sites. A top/bottom panel folds to a horizontal strip with `▲`/`▼` chevrons (the
  `⌃`/`⌄` carets were tried first — the project font draws them off the baseline at button size).
  The two axes place the chevron differently on purpose: a side panel is tall and narrow, so its
  chevron overlays the inner-edge top corner as before, while a top/bottom panel is wide and short,
  where an overlay would land on its controls — it gets a reserved strip along the inner edge, which
  is also what stays on screen once it folds.
- **Locked achievements now read as locked.** A locked row was the same plate as an unlocked one
  with a white title instead of gold — the two barely separated down a long list. Locked rows are
  now a near-black plate (darker than the page behind them), a border that nearly vanishes, a muted
  grey title and description, a heavily dimmed icon, and a grey rather than gold mini-game badge;
  unlocked rows got a *lighter* plate so the split is structural rather than a title colour. Both
  states are written explicitly in `AchievementButton._apply_row_palette()`, so a future change to
  the shared menu-button fill cannot quietly close the gap.
  - **The text is dimmed to the legibility floor and no further**, and the remaining contrast is
    spent on the plate/border/icon instead. Dimming locked-state text past
    `docs/TEXT_LEGIBILITY_AUDIT.md`'s 0.60 luminance floor is a defect that audit already found and
    fixed once — its "alpha-dimmed information" class, plus the campaign and DataShard locked-name
    greys it had to lift. A locked row is precisely the row whose text the player still needs to
    read: it says how to unlock it. Recorded as a standing rule in the audit doc.
- **New tools for auditing an export.** `tools/pck_contents.py` reads a `.pck`'s own file table —
  weight by directory, weight attributed back to the source asset tree it came from, and
  `--require` / `--forbid` globs that exit non-zero, so a wrong `exclude_filter` fails loudly instead
  of silently. `tools/model_deps.gd` reports every 3D model's real external dependencies via
  `ResourceLoader.get_dependencies()`, which is the only trustworthy answer for "may this texture be
  stripped".
- **Fixed:** the project icon pointed at `res://icon.svg`, which does not exist — every Windows and
  Android export logged an invalid-icon error and shipped without one. It now points at
  `res://assets/icon.svg`.
- **Fixed:** `MainMenu` redirected to a product's boot scene from `_ready()`, where
  `change_scene_to_file()` cannot free the scene the tree is still adding — the swap errored with
  "Parent node is busy adding/removing children". It is deferred now.

### 0.5.1-Alpha — starter-deck picker, pillar chassis, Shadow rework (in testing)

Build number bumped to **0.5.1-Alpha**. Not a release cut: `README.md` and `KNOWN_ISSUES.md` still
describe 0.4.3 and are updated when the release is actually cut. The Icons TCG standalone was
exported for Windows and Linux at 0.5.0-Alpha immediately before this bump.

- **DeckXL game mode.** 80-card decks with every deck limit doubled — COMMON/ODD copy caps ×2
  (minions 20/10, gear/Specials 10/6), 12 Icons, 40 minions — while RARE and EXOTIC keep 1 copy
  per unique card (`Constants.DECK_RULES`, `DeckDefinition.validate()` copy multiplier). The Deck
  Builder's new top-bar **Format: Standard/XL** toggle edits and saves XL decks into a separate
  `DeckMgr` store with its own active deck. The bounty board gained a **Season 25 XL** page
  between S25 and S26: the same ladder against pools of generated XL decks (Common = Pillarmax
  → Exotic/Tournament = + cross-faction Rainbow exploit decks) on a doubled win track
  (10/20/30/50, `xl_*` in `StatsMgr.TIER_PREREQS`). 183 XL opponent decks were generated under
  `shared/data/decks/xl/` and balance-swept end to end; findings in `docs/XL_SWEEP_0.5.0.md`.
- **AoE specials no longer cancel when you click near a target instead of on one.** A special that
  covers a whole side (`ALL_ENEMIES` / `ALL_ALLIES` / `ALL_EITHER_SIDE` — 31 of the 48 S25 specials,
  Arrow Volley among them) now fires from a click anywhere on an accepted side: empty squares, the
  identity square, and the bare board between squares all count, because the effect covers the side
  rather than the square. Clipping a gap while throwing a volley at the enemy board used to cancel
  the cast. The empty squares of a targeted side now light up too, so the board states the rule.
  Firing into an empty side is still refused (the aim stays up rather than wasting the card), a
  click on a side the special does not accept still cancels, and single/splash specials are
  unchanged. The LAN guest seat mirrors the same rule.
- **SYNC filter toggle.** A third lone toggle in the card-picker filter bar, shown on the Deck
  Builder and Deck Editor: it mirrors the catalogue's filters and sort onto the deck panel beside
  it, so the deck being built can be sliced for analysis instead of only the catalogue. GROUP,
  UNLOCKED and SYNC are now each pinned to a fixed quarter of their row, in the same columns as the
  Type / Rarity / Sort grids above, rather than sharing the line out between however many are
  visible.
- **DeckXL deck building: fuse two decks, overfill, then gate on Save.** The XL saved-deck
  dropdown lists every saved standard deck in a second section; picking one appends its 40 cards
  to the working deck, so an XL deck is assembled by dropping two 40s in. XL deck limits are
  advisory while building (the working deck may overfill past 80 and past the copy caps) and are
  enforced at the Save button, which disables itself and names every unmet condition — including
  the singleton Icons a duplicated deck doubles, and any card the collection is short of. XL now
  permits up to six guilds, since a rainbow build is one of the mode's five deck styles.
- **The minion-pillar readouts became multi-guild.** Both `DeckPillarStrip` and `MinionPillarBars`
  used to read the guild off the first minion they found, which mis-described every cross-guild XL
  deck. Pillars are now gathered per guild, each cell/row is plated in its own guild's colour, and
  the strip wraps at five pillars per line (an 18-pillar rainbow deck reads as four lines). Blank
  pillars are kept only while a deck runs fewer than three, then give up their slots to real ones.
- **Minion copy caps raised, and decks rebuilt on three PILLARS.** COMMON minions cap at 10 (was 5)
  and ODD at 5 (was 3) — minions only; gear and Specials keep 5/3 so the Special rarity standard
  still holds. Every guild's three COMMON and three ODD minions pair into three pillars
  (`Constants.MINION_PILLARS`), and all 90 decks across five tiers were reseeded onto a per-tier
  pattern: a COMMON deck is two pure pillars, an EXOTIC deck blends all three.
- **Every guild's Specials are now 4 ODD / 3 RARE / 1 EXOTIC.** Rarity is the copy cap, so this is a
  deck-building constraint: only the four ODD Specials can be run in multiples. Bombard and Nature's
  Mending became EXOTIC; Fortify, Magic Surge, Overgrowth and Iron Chef became RARE; Steal became
  ODD. Their effects were retuned with their rarities.
- **The four removal effects were split apart.** RECALL returns a creature and everything it holds
  to hand; CLEANSE subtracts element stacks; DISPEL subtracts gear, over-stats and temporary buffs
  and nothing else; **Mass Dispel became MASS RESET**, which respawns a whole side — gear back to
  hand, stats restored, summoning sickness reimposed.
- **Assassin retired; Minor Vampire replaces it.** An UNDEAD Common on Skeleton Warrior's chassis
  with SANGUINE attacks and a 20% Shadowblend dodge. The Assassin's art became a *Concept Art* skin
  for Shadow Assassin, unlockable from the post-game slot machine.
- **New starter-deck picker.** A wrapping faction carousel: three pillar decks per guild, each the
  COMMON-tier build with RARE Icons only, with pros/cons, both pillar readouts and a card preview.
- **New dev cheats** — `/curator` (all concept art and card-art skins) and `/deckmaxxing` (all S25
  cards plus every Exotic deck in the deck editor).

### 0.5.0-Alpha — the gameplay redesign (in testing)

Build number bumped to **0.5.0-Alpha**. Not a release cut: `README.md` and `KNOWN_ISSUES.md` still
describe 0.4.3 and are updated when the release is actually cut.

- **Turns are now DRAW → PLAY → END.** PLAY and COMBAT are one free-form phase: spawn, attack,
  equip and cast in any order until you end the turn. HASTE creatures can attack the turn they land.
- **Spawn points are the only limit.** The one-Special-per-turn cap and the per-creature gear /
  potion allowances are gone.
- **Spawn points per turn: 3 → 4.** Support is flat: **every Gear and every Special costs 1**, except
  Common Gear — the potion tier — which stays free.
- **Your hand is always 7 cards.** The DRAW phase now refills the hand to full instead of dealing a
  fixed 3, and the opening hand is 7 rather than 5. Emptying your hand is no longer punished with a
  short hand next turn, and holding cards is no longer punished with dead draws — the only thing
  that leaves you short is a deck that cannot cover the difference.
- **Deck-out costs 10 HP per turn** (was 4 per card you failed to draw). It is charged once per DRAW
  phase however many cards went unfilled, so an exhausted deck is a flat ten-turn clock rather than a
  penalty that swung with how empty your hand happened to be that turn.
- **New keyword DESPAWN** — while an enemy carrier holds it, your turn refreshes 1 fewer spawn point.
  Carried by **Mushroom Spirit Taylor**, whose attack ability is now *Spore Blight*: she only taxes
  you while she is holding ATTACK stance, so an opponent who braces gives the point back.
- **New keyword RECRUIT** — one Common-or-Odd Minion per turn costs 1 less while a carrier is
  alive. Carried by Empress Rachel and Bonehunter Squatch (replacing their defense abilities).
- **COMMAND** now grants +1 DMG to all allies instead of scaling with the friendly minion count.
- **Royal General Daniel** and **Royal Captain Tony** trade VALOR for INSPIRE (+1 SHD).
- **Resurrection** raises any creature, not only Minions, and costs spawn points (Minion = its
  spawn cost, Icon = 4).
- **Hand UI** — a large spawn-point counter at the far left, a half-second slide instead of a pop, a
  half-drop when an Icon is selected so the back row is reachable, and an "are you sure" prompt
  (the game's own `StyledConfirmDialog`, not the OS one) when ending a turn with attacks or points
  still unspent.
- **Stance is free to flip until a creature attacks**, then locks for the turn — the first swing
  commits the sub-turn count from the stance it swung in. A creature's SPD number on the board now
  counts DOWN as it spends attacks, so "how many swings are left" is readable off the card.
- **The hand hides itself for the opponent's turn**, so the whole field is visible while the AI
  plays, and slides back out when your turn opens.
- **Animation Speed** setting (Settings → Video): Instant, **Fast** (the default, half a second
  between moves) or Slow (a full second). It paces both the opponent's moves and your own attack
  volley; Instant resolves a turn in one frame.
- **The match is playable without a mouse.** A pulsing gold selector rides the hand and the board:
  ←/→ walk the hand and ↑/↓ raise and lower it, **SPACE** picks up the card under the selector, and
  the hand drops to half height while the selector moves to the board — pinned to the legal squares
  only, so it cannot be steered at an illegal target. SPACE again commits. **ESC** (or a click off a
  playable square) cancels and brings the hand back up full.
- **F is Freeform navigation** — the arrows come off the hand and the legal-target set, and the
  cursor roams every square on the board, showing the same previews a mouse hover would. SPACE opens
  that square's details: the card panel, the graveyard viewer, the deck panel, the player stats. It
  works during the opponent's turn too, which is the point — a controller player needs some way to
  read the board while the AI moves.
- Controllers come along for free: the selector moves on the d-pad and left stick, with **A** to
  confirm, **B** to cancel and **L3** for freeform.
- **A speed button on the match top bar**, beside the audio speaker: one press cycles `>` Slow →
  `>>` Fast → `>>>` Instant. Same setting as Settings → Video → Animation Speed, and the two stay in
  lockstep — pacing is something you fix mid-match, not something to go hunting for in a menu.
- **Element pips now scale.** Five burn pips deal five damage, not one — then one pip decays. Fire,
  Storm and Poison used to deal a flat 1 per tick no matter how deep the stack, so stacking them was
  worth nothing and any shield erased the tick outright. Hex, Shred and Frost always scaled; now
  everything does. (Sanguine stays at 1/turn on purpose — it is permanent max-HP loss.)
- **Flame eats health, Storm eats shields.** Burn that gets past a shield lands for 50% more; storm
  absorbed by a shield strips 50% more of it. The two damage-over-time elements had been
  interchangeable chip damage; now they have opposite jobs.
- **Storm no longer bypasses shields.** It used to flip a coin each tick between true damage and
  normal damage — half its ticks skipped the pool it is now built to attack. It always goes through
  the shield.
- **HIGH_HEAT halves burn instead of deleting it.** It only ever deleted burn as an accident of
  arithmetic (a flat 1 tick, halved and floored); now that burn scales, a 5-stack gets through a
  Griller for 2 instead of 0. A single pip still does nothing to it.

- **A creature that attacks more than once per turn has its elemental proc chance halved.** It rolls
  that proc once per swing, which double-dips now that stacks scale. No current card is affected —
  every multi-attack card in S25 happens to carry no elemental proc — so this is forward pricing for
  the first card printed with both, not a balance change.
- **Fire and Storm are priced at half a point per stack; Poison stays at a full point.** Scaling at a
  full point for all three was measured and was too strong — a shield-deck killer and a
  resistance-deck gift (guild band 16.5 → 25.5). Fire and Storm are the two that also carry a pool
  affinity, so their damage was compounding twice. Poison keeps the full point: it is the only
  ticking element with counterplay already on cards (UNDEAD immunity, ROTBORN, ANTIDOTE) and has no
  affinity to compound with. Ticks round UP, so a single pip is never worthless.
- **Each element gets its own row of pips** on a creature's square instead of all of them sharing one
  line. Every row is a single colour and its length is that element's stack count, so "which elements
  am I under, and how many of each" is answered by looking rather than counting.
- **Eight Exotic decks reseeded** toward a healthier offense/defense mix of gear and specials, with
  sparse crossover inside each guild (Magical Music now runs Fire Dance alongside a trimmed Ring
  Toss). Bards College gained 5 points and left the tier floor: Magical Music +7.1, Showstoppers
  +6.9. Deck spread 28.1 → 21.3. Elemental Storm's cuts were reverted — it was the one deck using
  its splash and tempo well, and taking them away cost it 3.5 points.
- **Two new in-match popups**, matching the one the graveyard square already had. Clicking a **deck**
  square shows how many cards are left out of that deck's starting size, the 7-card hand cap, the
  refill-to-full draw rule and the deck-out damage. Clicking a **player** square shows that player's name, their deck's
  name, and the deck's stat pillars — the same strip the deck builder shows. (A LAN opponent's
  pillars stay hidden; their deck list isn't yours to read mid-match.)

#### Fixed
- **Most of the game's buttons could not be reached from a keyboard or controller.** The distinctive
  branded buttons are panels with a mouse-click handler rather than real Buttons (a themed Button
  cannot carry the fill/border/hover treatment), which left them unfocusable and deaf to every key:
  the ProfileBar's SHOP, DECK, `>_`, profile row and banner, the in-match audio button, and every
  card tile in the hand, the deck builder, the card browser and the graveyard viewer. They are now
  focusable, activate on the same button that presses a real Button, and show a gold focus ring.
- A further **17 real Buttons across the Icons & Minions menus were explicitly set unfocusable** —
  the Player Profile tabs and sub-tabs, the banner picker, the Gallery's season tabs, the deck
  builder's art-theme scroller, the Jukebox's whole control set, the achievement rows and filters,
  the tournament bracket tabs, and the Icon grid tiles. The shared menu styling has defined a focus
  look this whole time; these buttons were simply never allowed to have focus. They can now.
- **Keywords ignored stance.** Which slot a keyword is printed on is supposed to decide when it is
  live — attack ability in ATTACK stance, defense ability in DEFENSE, passive always — but two things
  defeated that: the engine's keyword check read all three slots at once, and 110 of the 363 shipped
  cards also list their ability's keyword in the always-on top-level array. So Mages splashed in
  defense stance, PARRY countered in attack stance, and VALOR / COMMAND never switched off. The slot
  now wins over that array copy, and the aura system reads broadcasters stance-aware. No card data
  changed. (Royal General Daniel's and Royal Captain Tony's INSPIRE is on their *passive* slot and
  stays on in both stances by design.)
- The turn auto-ended the moment the last attack was spent, throwing away any spawn points still in
  the pool. It now ends only when there is nothing left at all — no attack **and** no point that
  could still pay for a card in hand, the same test the End Turn prompt asks.
- The AI still refused to cast a second Special per turn, a rule the player is no longer bound by.
- Turns advanced twice per AI turn, consuming the player's turn and letting the AI win unopposed
  (`_run_ai_play_phase` ended the turn after `_run_ai_combat`, which already ends it).
- Creatures could not be selected to attack: the yellow "attackable" highlight was painted only by
  the manager's old combat prompt, which the one-phase turn removed. The controller paints it now,
  and a board click with nothing selected picks an attacker again.
- End Turn stopped auto-attacking when the enemy board was empty. With no creatures left to block,
  End Turn again swings every attacker that can reach the player square — and does **not** prompt,
  since spending those attacks is the whole point of the press.
- The enemy player square can be attacked manually while the damage tracers are up; clicking it
  during the arrow preview was a no-op.
- The end-turn confirmation drew underneath the damage tracers.

### Card renames

Five S25 cards renamed. Each moved its card file, `id`, `card_name`, `creature_tag`, art (and
`.import`), every deck list that runs it, and — for the specials — its `SpecialResolver` arm and
`SPECIAL_PREVIEW` key, which address cards by id.

| was | now | id |
|---|---|---|
| Seth's Amulet | **Grilldaddy Amulet** | `gg_grilldaddy_amulet` |
| Cleaver | **Gourmet Cleaver** | `gg_gourmet_cleaver` |
| Chain Lightning | **Ball Lightning** | `mg_special_ball_lightning` |
| Mana Surge | **Magic Surge** | `mg_special_magic_surge` |
| Venomcloud | **Noxmist** | `tf_special_noxmist` |

The Grilldaddy Amulet's gear ability also drops the old proper noun (`AmuletSeth` →
`AmuletGrilldaddy`). Shadow Legion's **Steal** keeps its name: renaming it to Pickpocket would have
collided with the PICKPOCKET keyword the Shadow bandits already carry on defence — same guild,
adjacent idea, unrelated mechanics.

### Card text — the S25 description audit

Every S25 card description was read against the code that actually runs it. Descriptions are display
only, so none of this changes a match; the numbers on the cards were simply wrong.

- **The storm trio deal 2, not 3.** Firestorm, Blizzard and Thunderstorm each printed "3 DMG to all
  enemies"; the resolver deals **2**, plus 2 element stacks, before the 50% roll for a third (or the
  stun). `SPECIAL_PREVIEW` — which the AI and the hover previews read — already had the correct 2, so
  the card text was the only thing still claiming 3.
- **Blight Spores deals no damage at all.** It printed "2 poison damage … 2 poison stacks". It
  applies **1 poison and taxes the enemy 1 spawn point** — the spawn-point tax, its whole reason to
  exist, was not mentioned anywhere on the card.
- **Noxmist** (then Venomcloud) applies 2 poison, not 3. **Forest Stampede** is not a flat 4: it deals 3 +1 per four
  living allies. **Nature's Mending** also clears poison. **Blood Ritual** hits the *strongest* enemy,
  not one you pick. **Grave Robbing and Necromancy run identical code** and now read identically.
- **Consolidated shared wording.** One mechanic now reads one way: RECYCLE/Loot/Scavenger had four
  sentences for the same action, PARRY had three spellings of "counter", DODGE had eight. Stat
  shorthand is uniform (DMG / SHD / HP / SPD — no more "+2 Def", "+2 DEF", "+1 ATK", "+3 damage").
- **Cut to fit the cell.** ATK/DEF/PASSIVE cells are small and were cropping. The longest creature
  description went from 144 characters to 47, the average from 39 to 24; the longest gear/special
  from 138 to 70. Enchanter Luke's Dispel, Scraphopper's Burrow and Hearty Mead were the worst.

### Balance — Mages Guild

- **The elemental sweep trio no longer roll a bonus.** Firestorm, Blizzard and Thunderstorm each
  ended on a 50% chance for a third element pip — a stun, in Thunderstorm's case. All three are now
  flat: **2 DMG to all enemies plus 2 stacks of their element**, identical bar the colour. The trio
  were priced as one card in three elements, but Thunderstorm's roll was a skipped enemy turn, which
  is not the same card at all.
- **Ball Lightning is Siege Volley in storm.** It was a narrower chain — 4 to the primary, 2 to each
  neighbour, radius 1, a 33% proc. It now uses the same banded footprint: **5 STORM DMG and a
  guaranteed storm stack to the aimed creature and both its neighbours, half damage and a 50% stack
  to the two beyond** — the same damage, proc chance and radius as Siege Volley. Both cards run one
  shared `_banded_splash` rather than two hand-copied bands that could drift.

### Balance — Bards College

- **Skydancer Ruby** and **Skydancer Rachel** trade Pole Climb (+3 SHD) for **Spinning Pole**: +2 SHD
  and PARRY. The Skydancers brace behind the biggest raw shield in the guild and did nothing with it;
  a point of shield for a counter-attack gives the DEF stance a reason to be held.

### Dev tools

- **The Card Editor can edit Gear and Special cards.** Clicking a gear or special card's ability cell
  opened the *Attack* form — a slot those classes do not have — so their one driving ability could not
  be edited at all, and saving a gear card stamped a junk "Basic Attack" onto it. The cell now reports
  itself as GEAR/SPECIAL (it is the same widget the ATK cell uses), and the ability form retitles and
  rebinds to whichever slot the card class actually carries.
- **Deck Editor and Card Editor wear the dev-tool badge** — black fill, green border and text, the
  same treatment as the ProfileBar ">_" Dev Console button, replacing the orange fill. The style now
  lives once in `MenuStyle.style_dev_tool_button` instead of being redrawn per screen.

### Icons TD — audio and tracers

- **IconsTD tower shots now draw the card game's tracer.** A tracer's look is
  `(element colour) × (damage type)`, and IconsTD was passing no damage type — so every tower drew
  the legacy single arrow whatever it fired. Melee towers now draw the solid bar, ranged towers the
  marching dart run, and spell towers the slithering wave, off the same `get_attack_type()` the
  stun/crit damage triangle already keys off.
- **IconsTD levels have sound.** The layer was silent apart from button clicks. It now plays the
  **same clips as the card game** — element hits, the shield-break tink, card-on-table, creep death,
  turn bell, victory/defeat — from a new `TDBattleAudioPresenter` built as the twin of the TCG's
  `BattleAudioPresenter`. Battle music runs for the length of a level and hands back to the menu loop
  on the way out; the IconsTD main menu now starts that loop like the TCG menu does.
- **The four mouse-on-the-field actions are audible too** — placing, selling, flipping a tower's
  stance, and a refused placement. None of them is a Button, so the global click hook never saw them.
- Deliberately still silent, matching the card game: a **DODGE** and an **IMMUNE** hit. The floating
  label already says what happened, and a shot that connected with nothing must not sound like one
  that did.

### Credits

- **About names the mini-game you are actually in.** The Build Details "Game" row was hard-coded to
  *Icons & Minions* on a screen that is opened from all five layers' Player Profiles, so IconsTD,
  Empire Icon, Icon Arena and Icon Brawl all claimed to be the card game. It now follows the layer
  you opened it from, and the title screen's Credits button names the project itself. The **Build**
  row stays shared — one `BUILD_VERSION` for one binary.
- **Special Thanks now names the Season 25 roster.** The subtitle reads "Iconic Fantasy Fest Friends
  (Season 25)" and lists all 59 people behind the S25 Icons after Mara Vexa, alphabetically, deduped
  across guilds.

### Card art

- **Card art "variants" are now Skins**, everywhere: the deck-builder scroller reads `Skin: Beach`,
  and the code follows (`CardSkinMgr`, `CardDatabase.get_available_skins`, `card_skins.json`). Both
  old words were already taken here — Godot's `Variant` type and `UIThemeMgr`'s UI themes, which has
  its own `set_active_theme` — so a reader had to guess which system a name belonged to. Saves and
  profiles written before the rename still load and migrate on the next save.
- **The placeholder skin art is gone.** The beach and halloween sets were 45 flat-colour rectangles
  each — solid blue and solid orange, one per S26 card — so the scroller offered every S26 card a
  "skin" that was a blank swatch. Only **Headmistress Mara** keeps hers in each set; every other card
  now correctly reports having no skins and hides the scroller. Dropping real art back in is still
  drop-in, no code change.

---

## 0.4.3-Alpha — profiles, and a balance pass

Several profiles on one device, a Profile Manager to keep them straight, and a round of card
balance across the Bards College and the rarity tiers.

### Added

- **Multiple profiles.** The game can now hold as many saved profiles as you like and switch
  between them at any time from the menus — no restart, no reinstall. Each keeps its own cards,
  decks, doubloons, stats, achievements, custom cards and cosmetics.
- **Profile Manager**, a new sub-menu at Player Profile → Settings. It lists every profile on the
  device (avatar, name, when you last played it) and gathers every whole-profile action in one
  place: **Switch**, **New Profile**, **Export**, **Import**, **Refresh Active** and **Delete**.
  Refresh, Export, Import and Delete used to be four loose buttons on the Settings tab; with more
  than one profile around, each of them needs to say *which* profile it means.
- **Export any profile**, not only the one you are playing. Backing up an old account no longer
  means switching to it first.

### Changed

- **Importing a profile whose name is already on this device now asks what you meant** — *Replace*
  (restore over it) or *Add as New* (import a second profile beside it), instead of silently
  overwriting the local profile of that name.
- **Deleting a profile no longer drops you to the first-run prompt** unless it was your last one.
  Delete the profile you are playing and the next most recent one takes over.
- Creating a profile with a name you already have no longer moves into — and overwrites — the
  existing profile's save. It gets its own storage.

### Balance — Bards College

- **Fire Dance** goes from 1 copy to 3 (its Odd-rarity maximum) in the **Bards College starter
  deck**, trading out 2 Murkwater Wine. The starter had almost no way to push damage; it now opens
  with three castings of a board-wide burn.
- **Tangled Silks** is now **Odd** rarity and stuns for **2 turns** (was Common, 1 turn). As a
  Common it was a one-turn tap you could run five of — the same effect Ring Toss carries as a
  rider. It is now the guild's dedicated single-target lock, at 3 copies.
- **Ring Toss** now **hits the target and both of its row neighbours for 2 physical damage each**,
  and stuns **only the target**, for **1 turn** (was 2 physical to one target, stun 2 turns).
  Unlike the banded scrolls, the neighbours take the full damage rather than half. The stun
  deliberately does not spread — a three-wide stun plus three-wide damage would leave Tangled
  Silks with no reason to exist.

### Balance — rarity pass

- **Fortify** (Imperial Legion) is now **Odd** rarity, matching **Arcane Barrier**, the Mages Guild
  card it mirrors. Both are the same effect — 50% damage resistance to your whole side — and there
  was no reason one of them cost a Rare slot and the other did not. Side effect: the Imperial
  Legion starter deck's two copies of Fortify are now legal (Odd allows 3, Rare allowed 1).
- **Slippin Cyd** and **Oak Witch Hannah** (Trashfighters) swap rarities — Cyd becomes **Exotic**,
  Hannah becomes **Rare**. The guild had two Exotic witches; it now has one.
- **Decks reseeded around that swap.** Slippin Cyd is now an Exotic-only pick: he is out of the
  Trashfighters **starter deck** and out of every Common, Odd and Rare bounty deck, with Oak Witch
  Hannah taking his slot in each. Both still appear together in the Exotic and Tournament decks.

### Season 26 (still switched off)

- **Flamesurfer Michalena is now Flamesurfer Michelena** — card name, id, creature tag and filename.
- **The 126 Season 26 Minion, Gear and Special cards with no art yet have been removed**, ahead of
  reauthoring that half of the season. Icons all stay (art or not), as does every card that already
  has art, so what remains is 125 cards: 83 Icons, 28 Minions and 14 Gear — every one of the
  non-Icons illustrated. Season 26 decks still reference the removed cards and will be rebuilt
  alongside the new ones.

### Fixed

- Card art variant (theme) choices leaked between profiles: they were never reloaded when the
  saved data was refreshed, so one profile's per-card themes could paint another's cards and be
  written into its file.

---

## 0.4.2-Alpha — first public alpha

The first build published outside the project. Focused on making the game honest about what it
is, and small enough to run on modest hardware.

### Season 26 is not in this build

Season 26 (Vampirates) is **switched off**. Its card art is 22% complete — 196 of its 251 cards
have no illustration yet — so unlocking it would have handed you a set of coloured placeholders as
the reward for finishing Season 25. Season 25 is complete and is the whole of this alpha.

S26 returns when its art is finished and it has been balance-tested. Nothing is lost in the
meantime: progress on the Season 25 board is kept.

### Added

- **New battle music.** "Rock theme" by **obscure music** (CC0) — 1:07, replacing the
  25-second placeholder.
- **Licenses & Attribution** panel in the About screen. The game's audio is entirely third-party
  CC0 work and now says so in the build itself rather than only in the repository, since `.md`
  files are not exported and never reach a player.
- **Audio is now formally CC0-only**, documented as a hard rule in `assets/audio/LICENSES.md`.
  Attribution-required licences are excluded even when otherwise compatible: under CC0 a missed
  credit is impolite, under CC-BY it is infringement.
- `THIRD_PARTY_NOTICES.md`, `CHANGELOG.md` and `KNOWN_ISSUES.md`.
- **Jukebox**, a new Player Profile tab between Gallery and Settings: browse every music track and
  sound effect in the game, play any of them, and watch a live visualiser. **Ten visualisations
  ship** — Waveform, Spectrum Bars, Radial Spectrum, Circular Wave, Kaleidoscope, Vectorscope,
  Pulse Rings, Particle Splash, Starfield Tunnel and Spectrogram — and custom ones can be
  registered by mods.
- **Jukebox colour palettes.** A second selector repaints whichever visualiser is up: the screen's
  own gold, a Rainbow that walks the hue wheel, or the colours of any guild from a season you have
  unlocked. Cycle rotates through them on a timer you set, with a fade you set. Your visualiser,
  palette and cycle settings are remembered per profile.
- **A MENU MUSIC toggle in the Jukebox**, so the game's ambient loop can be silenced while you
  listen to a sound effect. It is released when you leave the tab.
- **A speaker button on the top bar** — on the Icons & Minions bar between `>_` and DECK, and in a
  match beside the Exit button. It opens the same volume/mute panel as every other audio setting,
  and shows crossed-out while the game is muted, so the mixer is one click away from anywhere.

### Changed

- **Memory use roughly halved.** Card art is now loaded on demand and held in a bounded cache
  instead of loading the entire catalogue at startup and keeping it forever. Measured on a
  headless run: 400 MiB → 112 MiB at startup, and 400 MiB → 218 MiB after browsing every card in
  the game.
- **The concept-art gallery no longer holds full-resolution images to draw thumbnails**, which cost
  296 MiB for one season. Thumbnails are downscaled to the size actually displayed: 296 MiB → 35 MiB.
  Opening an image still shows it at full resolution.
- Startup no longer spends ~2 seconds pre-loading card art that the title screen does not display.
- Audio credits corrected: "Music" and "Sound Design" were attributed to the project author over
  third-party CC0 work. They now credit RandomMind, XCVG, Kenney, rubberduck, Bart Kelsey,
  LEGIT Audio, IgnasD, faxcorp, Kistol and qubodup.
- **Four element attack sounds re-sourced** (all CC0, as ever). Lightning now cracks instead of
  thudding, fire has body instead of hissing, frost shatters instead of fading in, and a physical
  hit has a snap on top of the thump. The remaining six are still placeholders.

### Fixed

- The release build printed developer diagnostics to the terminal on every launch — including the
  raw contents of your save file and absolute paths to your home directory. Diagnostics are now
  off in release builds entirely.
- 235 "card art not found" warnings per launch collapsed into a single summary line.
- 72 stale resource references across 36 card definitions, which produced load warnings on every
  launch.
- Removed an orphaned developer test scene that shipped in the build.

### Developer-facing

- `/vampirates26` — dev-console cheat revealing Season 26 for authoring and balance testing.
  `Constants.S26_RELEASED` is the single switch that ships the season for real.
- `BuildProfile.card_texture_cache_cap()` — one place to retune the resident card-art budget.
- `docs/audit/` — the full pre-launch audit this release was built from: 97 findings across seven
  areas, a remediation plan, a hardware-tier memory budget, and every measurement command.

---

## 0.4.1-Alpha and earlier

Internal development builds. No changelog was kept; the project history is in the git log.

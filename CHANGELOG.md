# Changelog

All notable changes to **Icons & Minions** are recorded here. Versions follow the build number in
`Constants.BUILD_VERSION`, which is the single source of truth and is shown in-game under
Player Profile → Settings → About.

---

## Unreleased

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

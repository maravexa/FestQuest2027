# Iconic Elements

For the bounded original 1.327 rules mapping, stable evidence references and unresolved fidelity decisions, see the [engine reconstruction specification](ENGINE_RECONSTRUCTION.md) and [coverage ledger](ENGINE_EVIDENCE.md).

Original Elements cards and rules inside the Godot Icons & Minions interface, illustrated only with bundled Iconic Elements artwork. The mod runs the pinned openEtG **Original** Rust engine with reviewed wiki-supported corrections. S25 is an optional season of additional native cards; it shares Elements presentation, economy and progression. The dormant generic converter is not used. Original remains the faithful base.

## Packaging conditions

Mara's project-specific authorization (2026-11-16) permits packaging original
Elements assets for this open-source hobby project without commercial motive or
profit. This records the project's permitted use conditions; it grants no commercial
license or broader redistribution rights. Preserve upstream copyright, MIT notices
and existing asset attribution and packaging requirements, including the private
audio boundary below. Remastered sounds remain future work. The S25 provenance
check is an integrity contract, separate from these use conditions; its frozen
source witnesses allow core TCG balance edits without blocking native packaging.

## Build and play

Build the mod's optional native engine from the repository root with Rust/Cargo installed:

```sh
python3 mods/iconic_elements/native/build_native.py --test
```

Enable **Icons & Minions → MODS → Iconic Elements**. While enabled, **CAMPAIGN**
opens the mod challenge menu, **QUICKPLAY** opens the same two-seat deck selection
scene with only the **EtG** catalogue, and **MULTIPLAYER** opens the shared LAN
browser/lobby with the mod selected. Mods and Exit retain their usual behavior.
Disabling the pack restores the core TCG routes. The Mods screen uses the
**Iconic Elements** ON/OFF row as its only entry; there is no second launch button.
While active, the main title reads **ICONIC ELEMENTS** in the twelve-element
gradient. Campaign uses saved player decks and exposes **QUESTS**, **ORACLE**,
**VIEW SELECTED DECK** and **CARD LIBRARY**. Quickplay also offers original starters and named AI decks for practice.

For development, `godot --path . res://mods/iconic_elements/scenes/main_menu.tscn` opens the menu directly. This uses normal user data; use the isolated runners below for automated checks.

The extension loads only when this mod requests it. A missing platform binary produces a build message, with no approximate rules fallback. Linux x86_64 source and stripped production-template execution are checked. Android arm64 cross-compilation and APK packaging are checked; S25 physical-device execution remains open. Windows packaging is supported when built but has not been exercised locally; this native adapter does not support Web exports. Supported native products explicitly package the matching Original artifact and the separate selected/retained sealed S25 payload. Publishing remains a separate action. See [native build/API details](native/README.md).

## Content and rules

The import retains **478 cards** (239 base and 239 upgraded), **54 named decks**, and **12 original starters** from upstream revision `1a86d6f81e020d781ad7c203cede320cced1ca64`. Original CSV, encoded deck strings, decoded references, hashes and the manifest live in [data/vanilla](data/vanilla/manifest.json).

One named deck, **Akebono**, references unavailable card code `3042` twice. It remains listed with that error and cannot be selected. No replacement is invented. The other 53 named decks and all twelve starters are available. The pinned import remains unchanged. A sourced runtime overlay corrects Hecate to nine Obsidian Towers, one Eclipse and three Nightmares before False God duplication. The library gear opens a mod-specific editor.

Default printed costs, cost elements, activation costs, stats, upgrades, flags and skill triggers come from the source. Printed costs span **0–15 quanta**. Original cards can have multiple triggers and abilities; the dormant Icons single-ability conversion does not constrain them. Quanta cap at 75 per element, hand size at eight, creature slots at 23 and permanent slots at 16. Original openings contain seven cards with automatic redraw behavior and no Open-rules second-seat resource bonus. Pillar stacking, pendulums, Chroma, poison, combat modifiers, hand targets and triggered effects execute in the native engine, as do AI decisions and Level 4 deck generation.

Play resources, then press **DONE (spacebar)** to generate quanta and resolve automatic attacks. A three-second translucent coin banner announces the randomized opening side: two seconds spinning and one second showing the result. Click a hand card to play it; targeted cards highlight native legal targets. Click a field card to use an available activation at its own printed cost. Untargeted spells and summoning resolve immediately. Newly equipped weapons and shields are immediately ready, and neither slot accepts freeze or delay. A full hand requires selecting a discard before ending the turn. Spacebar uses the same DONE/DISCARD action and respects text entry and modal dialogs. The next player cannot act until the attack presentation queue finishes, and terminal volleys show every hit plus negative final HP before results open. The defending identity HP bar previews in yellow the raw sum of creatures able to attack that turn, intentionally before shield or other reductions. Hovering a Mark square previews its matching Mark card. Freeze uses a large blue triangle and delay an orange triangle above all other square content, without a duplicate badge, and Burrow a large brown circle marked `O`; runtime traits occupy the bottom bar left of `ATK|HP`, while counted effects sit directly above that bar. Element-associated traits use the same supplied CC0 Mark symbols as quanta costs, pools and detail descriptions, including Time for Immaterial, Air for Airborne and Darkness for Nocturnal. Purify counters appear as blue `+N` healing and restore that much HP on each native tick. Blocked actions explain the native reason, including missing quanta, exhausted activations, frozen/delayed duration and silence. Normal resignation on the inactive player's turn remains pending until that player's next turn, following Original rules.

Automatic attack tracers terminate on a present shield even when it reduces no damage; Momentum explicitly bypasses to the player square. Gravity Pull redirects ordinary creature and weapon attacks to its guard, while the existing Momentum and psionic bypasses remain. Each attacking creature flashes `MISS` for a dodge or the actual post-shield damage otherwise. Impact particles, health text, sound and presented HP advance when the tracer arrives. Shield Freeze and Delay return on offset ranged tracers, while direct HP retaliation uses an offset melee tracer; their result reaches the attacker at the return impact. A lethal return hit then plays the common smoke puff as the attacker leaves the retained board. AI, LAN turn clocks and results wait for the complete causal sequence. Local manual actions remain available while their cosmetic tails finish. The three speed indices use 0.50, 0.25 and 0.05-second delays between automatic sequences, with no added delay inside an attack/retaliation chain or between local manual activations. Full blocks report `MISS`; Fire Shield adds a green `-1` retaliation stat; damage, healing, shield retaliation and resource generation use colored floating values. Quanta gains flash both at their source and beside the matching counter, while costs show signed negative values at every elemental pool actually spent.
Phoenix-to-Ash replacements swap in the vacated slot at death impact.
Shard of Sacrifice remains visible in the permanent support area while the native Sosa
counter is active, then enters the graveyard on expiry. This display does not consume a
native permanent slot or make the spell a permanent target. Multiple active Shards
remain visible until their combined native duration expires. Deflagration repaints
surviving stack charges at impact; exhausted Dissipation shields disappear with
their owning attack impact and smoke, without waiting for the cosmetic tail.
Each presented player or creature damage event plays the normal hit sound. Spell
plays and field ability uses play the magic hit sound.

New or increased creature status pips play target-local impacts in the pip color: harmful effects such as poison use the common falling debuff, while buffs such as Adrenaline use the rising buff. Ability removal clears the entire field caption, including its activation cost. Successful self-buffs use the common rising-buff impact tinted to their elemental quanta color.
Because their tracer is intentionally hidden, that impact begins immediately.
The displayed hand, draw, quanta, turn controls and playable highlights remain on the presented
revision until the preceding opponent effects finish.

The retained match board places each identity against its outer screen edge, with numeric deck and clickable graveyard cells immediately inward. The graveyard browser records visible Original spells, discards and creature deaths for inspection only; native rules remain unchanged. Opposing plays stack down from the top-left while prior names remain visible. Compact quanta cells retain the Original half-row stagger with padded, contained orbs and paired top/bottom progress edges. Marks use the rectangular Mark-card faction crop beside contained weapon and shield tiles. Permanents scatter across the support band before backfilling into overlap as the field approaches half capacity.

The centered, card-shaped deck control shows only its count and the graveyard control shows only a skull; graveyard counts remain in its tooltip and browser title. Permanent cards use larger, slightly overlapping squares. Detail cards float their stats over the art at bottom right and show optional badges at bottom left. Their top-right quanta field always includes an orb; zero-cost cards display the orb alone. Pendulum squares show the next generated element at bottom left, and Bazaar thumbnails scale from a full 5:7 logical card so substantially more of each name remains readable.

The reviewed source patches expose desktop deck generation, instrument quanta and causal damage/death presentation, repair the empty-slot opening-redraw crash, support match-local card edits, and correct Patience, mutation readiness and Halfblood drawing. Patience gives non-Water +1/+0, Water +2/+2, or flooded Water +4/+4; surviving newly mutated creatures can activate immediately subject to their other restrictions. Flooded native slots have blue outlines and vulnerable creatures show FLOOD DANGER. The current six/eight safe-slot threshold remains unchanged because the historical five/seven wording is unresolved. [Complete patch provenance](third_party/openetg/README.md) separates these corrections from unchanged upstream rules.

## Artwork and shared presentation

All 454 non-Mark Original cards have bundled artwork. Upgrades without a distinct supplied illustration reuse their base card's art; the 24 Mark cards use the supplied CC0 Mark symbols.

Original IDs (`etg_v_<code>`) stay independent of artwork. Illustrations are loaded only from `mods/iconic_elements/assets/card_art/`; matching filenames attach to their Original cards, and resource code mappings cover names that differ from their generated element. Marks use enlarged copies of the supplied CC0 Mark symbols; resources without a supplied illustration retain solid element-colored artwork. Cards without a bundled illustration remain artless rather than borrowing a core Icons/Minions illustration. Original definitions are not registered in the shared CardDatabase.
Campaign posters prefer an illustrated card from the rolled opponent deck and use
that opponent's quanta symbol when none of its cards has bundled artwork. Their
portrait borders show the deck elements: one color for mono-element decks, a
diagonal two- or three-tone gradient, and a rainbow for decks using four or more.

The mod retains the shared profile bar, CombatLogController top bar/dropdown, IdentitySquare, and multiplayer timer/card-flash lifecycle. Its classic board places the player identity below left quanta and the opponent identity above right quanta. The player uses their ProfileMgr picture and crop; the opponent uses the shared deck portrait selection. Hands use fixed card spacing in opposite corners (player bottom right, opponent top left). Creatures follow native slot order in staggered 8/7/8 rows, beginning at the middle of the seven-card center row and expanding outward before filling the two half-column-offset outer rows. Permanent groups use compact 9/7 rows beside weapon, shield and mark; all sixteen groups fit without scrolling. Opposing fields mirror vertically. These are scaled adaptations of the pinned Original layout, retaining square cards and shared controls. [ADR 0052](../../docs/architecture/decisions/0052-elements-original-layout-and-health-events.md) supersedes the single-row permanent band. Logical sections have translucent gray borders over black, without empty cell backplates.

Cards are square with top name bars, colored ATK/HP at bottom right and abilities underneath. Quanta pools and all presented costs use the supplied CC0 Mark symbols. Each pool cell lights its border clockwise from the top-left according to its share of the 75-quanta cap, with a large orb overlapping the left edge. Hidden opponent cards have blank faces. Compact rule tooltips replace the large floating match preview; the card library still provides complete inspection. [ADR 0033](../../docs/architecture/decisions/0033-shared-card-tooling-and-element-symbols.md) owns the shared shell; [ADR 0053](../../docs/architecture/decisions/0053-elements-action-presentation.md) owns action presentation and symbols; [ADR 0034](../../docs/architecture/decisions/0034-iconic-elements-onboarding-and-readable-previews.md) owns onboarding, readable previews and current support/top-bar placement. Marks, creatures, pillars and pendulums show actual positive resource gains over their source instance in the generated element's color and emit a matching particle wipe from the square's bottom edge; stacked production can show more than `+1`.

Creature abilities and activation costs remain visible inside each square above its stats. Adjacent board panels use one consistent gap. Creature cards are larger than permanents, while weapon, shield and Mark squares fill their support panel vertically. Permanent cards overlap on both axes while preserving a targetable center for every slot. Live spells retain their complete
effect text beneath a bold `quanta cost : spell name` heading. Activated card rules use that same heading format; triggered rules use only the bold native ability name. Event labels such as Cast, Own Attack and Destroy are omitted. The compact caption below each field square uses the same native ability name. Random effects such as Chaos Seed and Pandemonium expose the selected ability on each affected creature and in attributed death log entries, distinguishing lethal damage from removal. Rules prose aligns left at the top of its section. Player HP
follows native post-effect values through one healing/damage queue; Purify's tick
precedes incoming attacks. Original Neurotoxin is an on/off condition: repeated qualifying hits still add ordinary poison, but each affected card play adds only one poison without immediate damage. The existing yellow status pip displays the active condition; Adrenaline uses a green pip. The first lethal
native result remains final even if a later committed effect heals that player.
Blocking end-turn presentation retains the prior public turn, but cards already
removed from a hand disappear immediately. The next draw, refreshed ability glows
and enabled controls appear together only after the last causal beat. Same-turn
manual actions still reconcile the local hand at once.
Native direct destruction reports exact removed UIDs, so creatures, equipment and
permanents leave the retained board at impact instead of after cosmetic tails.

## Deck, Shop and developer tools

Profile-bar **DECK** and **SHOP** use the EtG season while this mod is enabled.
Both core and mod instantiate the shared `DeckShopShell`: collapsible Filters/Controls
on the left, the virtualized `CardBrowserController` inventory in the middle, and
the expandable deck grid or card detail/Buy/Sell area on the right. The mod supplies
EtG card tiles, ownership and filters through browser callbacks, while reusing
the shared deck picker and popup components. Types are Creatures, Weapons, Shields, Spells and Permanents
(including pillars); elements replace faction filters in a three-column, four-row
grid with 60px controls and larger symbols. Chroma has a separate control. Stat filters cover printed
quanta cost, attack, health, shield block and activation cost. An **UPGRADED** toggle is available
in both Shop and Deck views.

Catalogue preparation creates metadata without decoding card art. The core browser artwork service
loads visible tiles and selected previews asynchronously; offscreen tiles cancel requests and
release nested art. The Shop defers its deck picker/grid until Deck is opened. Core and conventional
mods share the same bounded cache and request queue; see
[the browser adapter contract](../../docs/games/icons-tcg/presentation-and-input.md).

Player decks require **30–60 owned cards**, with at most six copies of each base/upgraded family; pillars and pendulums are exempt. Generated-only tokens cannot be acquired or included in player decks. Legacy invalid decks and possessions remain readable and editable, but those decks must be repaired before Campaign or LAN admission. The deck header has an element pip and
portrait: their shared popup lets you choose one of twelve marks or any card in
the deck. Identity choices save independently of pending composition changes.
**New Deck**, **Rename Deck**, **Choose Saved Deck** and **Save Deck** live on the Controls page;
new and renamed decks use the shared touch-friendly text prompt. The deck header also opens the
shared saved-deck picker. Selecting a saved deck loads it for editing. Double-click inventory/deck
cards to add/remove copies.
Shop presents the shared Buy/Sell detail area and preserves pending deck edits
when switching back to Deck. The active player deck supplies Campaign/PVP defaults.
The Shop catalogue is grouped to one tile per card identity by default and ordered by element, with
cards alphabetical within each element. Deck inventory and the current deck are always ungrouped,
so every owned or included copy occupies its own tile; Deck inventory remains alphabetical.
Quickplay additionally exposes original AI decks for practice without player copy limits or rewards. **Import Deck Code** accepts wiki/Flash space-separated card codes or compact Original codes; **Copy Deck Code** exports wiki codes. Wiki codes leave the selected mark unchanged, and imports reject unknown, unowned or illegal cards without replacing pending edits.

Ownership, player decks, identity choices and active selection live together in
per-profile `iconic_elements_collection.json`, separate from the core TCG files.
On first entry, a profile chooses one of twelve Original starters in the shared
starter-menu carousel. Confirmation grants that deck and its exact card copies;
canceling grants nothing. The choice persists per profile. Existing collections
keep all saved cards and decks and do not repeat onboarding. Version-2 collection
state records the completed choice; valid version-1 saves migrate without losing
progress. Pending menus share the same picker. Profile switches refresh local
menus and close PVP through normal session cleanup so a network loadout cannot
carry over from another profile.
Shop uses **Electrum**, currency ID `iconic_elements:electrum`, independently of shared Doubloons. Its symbol is the standard coin with a lowercase **e**. New and migrated profiles receive no implicit shared-currency conversion. The full-width green **BUY** tab groups offers by card identity; the full-width red **SELL** tab shows every owned copy separately. Selling a copy required by a saved deck requires confirmation. The preserved deck then appears under **INCOMPLETE DECKS** until its missing copies are reacquired; structurally legal target decks can also be saved before every card is owned. Base shop cards use `6 × rarity² + quanta cost`; sale value is `4 × rarity² + quanta cost`. Wiki resource prices override upstream free-pillars: pillars cost/sell for 6/4, pendulums 24/16; upgraded resources sell for 1,156. Rares, nymphs, Marks, Relic, generated tokens and upgraded cards are unavailable for purchase and omitted from SHOP offers, while owned copies remain visible in collection/deck views. After the quest chain, **UPGRADE** converts one owned base copy for 1,500 Electrum, replacing a reserved copy in each saved deck only when needed to preserve ownership legality.
With **DEV TOOLS** enabled, the Shop adds a green **ALL CARDS** filter that shows the complete
Original catalogue for inspection. Cards outside normal offers still cannot be purchased.
Malformed state is preserved and rejected; writes reload the current profile
state so rewards, console grants and Shop preserve one another's changes.

With **DEV TOOLS** enabled, the usual profile-bar console and match-log command
box use the Iconic Elements context. `/help` lists `/cardcollector`, `/deckmaxxing`,
`/opensesame`, `/ilovemoney` and the in-match `/sandbox` command. Sandbox enables
Ctrl+Click editors for both quanta tables and hands, shield/weapon/Mark slots,
permanents and creatures, live card stats/abilities, and player health/rules.
Edits are applied to the authoritative native match and sandbox-touched matches
grant no rewards or progression. Card/deck grants target collectible EtG cards only; money commands grant Electrum. `/deckmaxxing` saves only original lists satisfying player deck rules.
Commands cannot bypass either toggle. [ADR 0032](../../docs/architecture/decisions/0032-iconic-elements-season-flow.md)
owns the routing boundaries; [ADR 0046](../../docs/architecture/decisions/0046-elements-fidelity-and-mod-currencies.md) supersedes its shared-currency and unrestricted-shop policy.

Detail previews show the full source illustration with its original aspect ratio,
without the field-card focal crop. Rules, card titles and metadata use doubled
font baselines. Full detail and floating previews retain scrolling for long rules.
Tiny Bazaar cards crop overflowing rules without nested scrolling, and their quanta
cost remains on one line.
Repeated selection or surrounding collection refreshes reuse an unchanged mounted
detail presentation. The reuse boundary includes the complete native card payload,
active profile, and faction-theme document; card edits and theme/profile changes
therefore rebuild the detail instead of showing stale artwork, rules, or stats.

## Card customization

Select a card in **CARD LIBRARY** and press the gear in its details panel. A dedicated menu using the
same three-column Shop shell puts its tuning controls in the wide center panel and the card preview
on the right. It provides attack, health or shield block, quanta cost/element, card element, and
activation cost/element where applicable. The Ability Presentation section independently selects a
shared particle tracer, target-impact preset and registered sound effect. Particle choices are live
square profiles that open an animated picker grid. An unset tracer uses the card faction's matching
quanta beam, an unset impact uses the card element's signature preset, and each row has an explicit
**None** option. Electrical
cards can therefore pair a bolt/beam tracer with sparks on impact without coupling either choice to
damage rules. **EDIT CARD CROP** reuses the shared draggable focal-point and zoom editor for the
bundled illustration; the saved crop fills square board art, reward reels and reward tiles. Illustration
replacement remains unavailable. Resource cards retain their bundled illustration; cards without one
keep their flat element color, which updates when their element changes.

The card menu's **FACTION EDITOR** opens a second Shop-shell menu with a square element preview.
Each of the twelve elements has primary, alternate, highlight and lowlight colors; diagonal,
reverse-diagonal, horizontal, vertical, radial, square and diamond gradients; SVG/PNG sigil upload;
primary/alternate/highlight/lowlight/white/black quick sigil colors plus a custom override; and
independent circle-orb and rectangular Mark scale. A global switch and each element's own switch
allow unfinished themes to fall back to the bundled quanta and Mark artwork. These settings are
profile-local in `iconic_elements_factions.json`.

**SAVE TO MOD** writes validated overrides to the active profile's `iconic_elements_cards.json`.
**RESET CARD** restores that card's source stats and automatic artwork. Original resources
and the dormant converted-Icons override file stay intact. The Campaign score row identifies active custom card settings. Changes apply to newly started matches;
the native engine also uses them for later draws, summons, transformations, AI clones and card text.
The host's catalogue governs both seats in PVP; receiving it does not alter the guest's saved edits.
Uploaded art remains device-local and falls back to the validated donor illustration on peers;
filesystem paths never cross the LAN boundary.
A malformed save is preserved and must not be replaced by a subsequent editor save.
Each card save reloads and validates the current file before merging that card,
so separate open editors preserve one another's edits to other cards. A profile
switch invalidates editors opened for the previous profile.
[ADR 0031](../../docs/architecture/decisions/0031-iconic-elements-card-customization.md),
[ADR 0068](../../docs/architecture/decisions/0068-authored-ability-presentation.md), and
[ADR 0036](../../docs/architecture/decisions/0036-iconic-elements-local-art.md) own this boundary.

Hand titles turn gold when native rules permit play; printed zero cost is blank in the hand.
The combat-bar speed control uses the shared chevron control with Elements speeds 1, 2 and 3. They add 0.50, 0.25 and 0.05 seconds between automatic sequences; manual actions do not consume that pacing delay. Hand contents, quanta totals and legal-action glows advance with the presented revision instead of revealing the next turn during an unresolved automatic effect.
Available field activations have a gold border. Damage targets have red borders; buffs have green borders, and neutral targets retain gold. Casts that create creatures show an orbit around each new creature in the source card's element color. The [element palette](../../docs/architecture/decisions/0035-match-readability-and-illustrated-logs.md) distinguishes white Light, purple Death, pink Entropy, orange Gravity and cyan Aether. Elements 1–12 use the supplied full-colour CC0 Mark images for both Mark art and quanta symbols. Chroma costs use text without an orb. The [asset record](assets/marks/README.md) captures source and runtime hashes plus the alpha-conversion procedure; the shared CC0 silhouettes remain available to core Icons TCG and as generic fallbacks.
Run `python3 mods/iconic_elements/assets/build_quanta.py --runtime-only` to verify the
bundled PNG bytes. Text uses contrasting colors so dark elements remain legible. Matching permanents share
one square with a right-corner count. Native stacks retain their charges; grouped separate objects
retain individual UIDs and a shared popup for choosing targets/activations. Resource flashes resolve
to the correct shared square. Grouping does not change production, slots or other game rules.

Hover inspection uses the current creature's native ability text; left-click
plays, activates or selects a target. Desktop pointer hover and a held touch both show the same
transient detail beside the pointer or finger, flipping left or right at viewport edges. Touch
release or cancellation removes it before the play, activation or target action; battlefield taps
do not open a persistent centred card. Match previews survive board refreshes, pass gameplay
clicks through, and close on Escape or an outside click. Persistent inspection remains available
through explicit browser and reward-detail actions.
Targeted casts and attacks trace between their visible entities; hand spells use
their player's Mark square as the source. End-turn visuals show creature attacks,
then permanent generation, then Mark generation. Poison and frozen status circles
contain their exact counts; negative poison is shown as blue `+N` per-turn healing,
with actual healing flashing as green `+N` text over its recipient.
The expanded combat log shares taller illustrated rows with core Icons TCG.
Public card references show focused square artwork, with names retained in
tooltips, accessible labels and saved log text. Cloaked plays remain anonymous.

Menu titles stand alone; the repository-wide [menu standard](../../docs/systems/ui/themes.md)
prohibits title subtitles/taglines.

## Challenges and progression

| Challenge | Deck source | HP | Mark / turn | Draws / turn |
| --- | --- | ---: | ---: | --- |
| Level 0 | Random training deck | 50 | 1 | 1 |
| Level 1 | Random training deck | 100 | 1 | 1 |
| Level 2 | Original AI2: twelve named decks | 100 | 1 | 1 |
| Level 3 | Original AI3: thirteen named decks | 100 | 1 | 1 |
| Level 4 | Original AI4 generator, 64 cards | 150 | 3 | 2 with at most two cards before drawing; otherwise 1 |
| False God | 28 available named decks; doubled source deck | 200 | 3 | 2 |

Halfblood generation retains roughly 30% upgraded cards and permits mono-element pairs. Training decks use a documented local distribution of sixteen Quantum Pillars and twenty-four random base nonresource cards, including rares but excluding nymphs/tokens; the wiki does not establish the exact historical distribution. All playable tiers use the native AI. Opening seat is randomized without changing player identities; fixtures can specify it. Top 50 has no dataset and remains unavailable. Arena is deferred; online competitive services are out of scope.

Campaign posters progress from blue through cyan, green, yellow and orange to red, with the taglines
Trainer, Random, Normal, Elder, Half-Blood and False God. An illustrated card whose name matches the
rolled deck supplies its portrait when available; the final orange and red tiers otherwise prefer
upgraded illustrations before using the ordinary illustrated-card fallback. Level headers use text
without icons. Until the final quest is claimed, the False God title, tagline, deck name, portrait and
border are concealed as question marks and solid grey; the ordinary presentation returns on unlock.
The campaign action remains labelled **QUESTS** while its reward marker communicates claimability.

The seven quests require a level-0 victory, saving a deck with a starter card removed, buying and selling a card, level-1 and level-2 victories, then scores of 150 and 500. The first six award 10, 20, 30, 35, 40 and 150 Electrum. The final quest offers one of twelve elemental rare weapons and unlocks upgrades and False Gods. Claims are explicit and saved once; legacy matches are not reconstructed. Quitting a live Campaign match records an immediate loss; Quickplay, LAN, sandbox-touched and profile-mismatched matches retain their no-progression rules. The gold score button opens a full-screen time-series graph with line, candle and points views. Gains draw green and losses red. The newest 100 Campaign results retain selectable match details, including opponent/deck identity and portrait, elapsed time, turns, final HP, deck counts and exact score change. The preceding 900 results retain compact score points. Older scores enter a fixed 100-bucket open/high/low/close archive whose oldest resolution is pairwise consolidated whenever the archive fills; total match count and win/loss counts remain represented while per-match identity is discarded. Existing totals remain visible, but matches played before score history was introduced cannot be reconstructed. [ADR 0101](../../docs/architecture/decisions/0101-iconic-elements-score-history-retention.md) owns this bounded persistence contract. Exact historical score arithmetic remains unverified: this mod adds the health/mastery victory reward to score, and subtracts the entry cost (at least one point) on defeat. Entry refunds, quests and reel bonuses do not add score.

Entering the campaign starts the extended piano intro and discovers it together with the short
piano and guitar intros. A False God fight replaces it with the False God theme and discovers that
track only when the fight begins. Music discoveries persist per profile and use the shared unlock
notification with a music-note icon. The Radio page in menu and match audio popups visualizes the
live mix and can switch to any discovered track. Per-track gain trims normalize the four Elements
masters against the core music without changing the player's global Music volume.

## LAN and rewards

LAN retains the shared browser, lobby, role selection and **MOD: IconicElements** tag. The ruleset version follows the application build and rejects incompatible sessions. The host owns the native game, validated player decks and RNG. Guests receive host card definitions and eligible artwork donors; snapshots hide deck order and respect precognition/cloak. Spectators receive no private hand information or action authority. The shared timer submits one expiry action, choosing the first discard when necessary. Disconnect is an immediate administrative forfeit; normal resignation retains native timing. See the [networking contract](../../docs/games/icons-tcg/networking.md).

Campaign victories open shared **Spoils of War**. Eligible copies in the opponent's deck form a weighted pool excluding free resources, Marks and generated tokens. Four candidates are sampled; pillars are rerolled once and rarity 15/20 cards become Relic. Three faces are then sampled from those candidates. Matching first two faces pay **5 Electrum**, including triples; a triple additionally grants its Original card to the separate EtG collection. Levels 4 and 6 admit upgraded prizes. Artwork donors never grant core Icons cards.

Each shared reel spin takes four seconds: one second spinning, two seconds locking the three faces,
and one second holding the result. The three square reels remain centred and take sizing precedence
within the Spoils body. The remaining-spin and latest-prize squares shrink independently into the
side gutters rather than forcing the reels down to a five-equal-square fit. All five share one centred
axis, with the match's earned Electrum total floating above the reels. That total starts with the settled victory reward and grows
by five for each matching pair exactly when its second reel locks. Remaining spins sit in the square
to the left, opposite the latest-prize preview on the right. That same pair-lock boundary plays the
Original spell sound. Won Original cards flash beside the reels using their mapped art;
the latest card remains through misses until another card replaces it or the spin sequence finishes.

| Challenge | Entry | Base reward | HP reward | Full-health mastery | Spins |
| --- | ---: | ---: | ---: | ---: | ---: |
| Level 0 | Free | 1 | 0 | 2 | 0 |
| Level 1 | Free | 2 | 3 | 10 | 1 |
| Level 2 | 5 | 5 | 5 | 20 | 2 |
| Level 3 | 10 | 10 | 10 | 40 | 3 |
| Level 4 | 20 | 15 | 25 | 80 | 3 |
| False God | 30 | 30 | 30 | 120 | 3 |

Electrum victory reward is `floor((base + HP reward × remaining HP / 100) × mastery)`, where mastery is 2 at or above maximum health and 1 otherwise. The table's mastery column and campaign poster WIN assume100/100 player HP. How to Play explains that reference; overhealing can increase the actual win reward. The Rewards tab separates the frozen win amount, actual paid-entry refund, reel bonuses and total match credit; the summary and reel total update together when the second reel locks. Successful setup charges entry once; victory returns the amount actually paid in addition to the reward. Defeat loses that entry without another currency charge. Levels 2–4/6 follow pinned Original reward parameters; levels 0–1 use explicit local parameters. [Loot policy](scripts/loot_policy.gd) owns these values. [ADR 0046](../../docs/architecture/decisions/0046-elements-fidelity-and-mod-currencies.md) supersedes the former fixed shared-currency policy in ADR 0041.

Match receipts, score/quest events, achievements and Electrum commit together. Each reel outcome commits its card, pair payment and receipt before animation; recovery reveals an already committed outcome without paying again. Closing results preserves committed rewards and forfeits unstarted spins. Quickplay practice, LAN and spectators award no Electrum, cards, score or quest progress. CONTINUE restores the menu.

## Daily Oracle

Oracle uses an Original-inspired Aether-cyan roulette dial with the same twelve quanta symbols used by cards and the match quanta table, paired to gold zodiac signs, and a centered circular crop of the upgraded Psion artwork. A centered cyan Oracle title occupies the top band. Below it, the unframed wheel floats over the main background on the left; fortune prose and three equally sized, responsive Electrum, Card and Pet reward rectangles fill the cyan-bordered panel on the right, with their headings fixed above the floating rectangles and view-card/red-outlined Back actions along the bottom. Back and `ui_cancel` both return to the campaign menu. Electrum alone uses a gold reward border, the shared profile-bar currency symbol and gold value text; the card and visible pet artwork use their quanta colors. The pet name remains concealed as `???`, and the redundant card-name label below the card is omitted. A larger gold countdown reports the time until the next 00:00 UTC claim. A fresh claim turns the ring beneath its fixed pointer, then reveals the result; reopening aligns the wheel to the saved result. Each profile can claim once per UTC day, using the device clock; backward dates cannot reclaim an earlier fortune. The element is uniform across the twelve elements, then a 3% nymph roll selects from that element's nymphs or its other eligible base cards. Every fortune guarantees one card plus Electrum equal to its base sale value. Chroma, tokens, upgrades, Marks and free resources are excluded. The approved zodiac mapping uses Capricorn for Entropy and Gemini for Aether; other element signs follow the wiki. [ADR 0095](../../docs/architecture/decisions/0095-iconic-elements-oracle-wheel.md) records the wheel evidence and overall asset boundary, [ADR 0097](../../docs/architecture/decisions/0097-iconic-elements-oracle-psion-focus.md) owns the Psion center crop, [ADR 0098](../../docs/architecture/decisions/0098-iconic-elements-oracle-layout.md) owns the column composition, [ADR 0099](../../docs/architecture/decisions/0099-iconic-elements-oracle-aether-presentation.md) owns the base palette and reward treatment, [ADR 0100](../../docs/architecture/decisions/0100-iconic-elements-oracle-live-symbols.md) owns the current symbols and responsive layout, and [ADR 0096](../../docs/architecture/decisions/0096-iconic-elements-oracle-fortunes-and-pets.md) owns reward persistence and pet policy.

Card, Electrum, generated card-specific fortune, concealed pet and daily receipt persist atomically before reveal, preventing closing/restarting from rerolling the claim. The pet artwork is shown while its name remains `???`; it enters the final creature slot in the next three successfully started Campaign or Quickplay battles. It never applies to LAN PvP. Because surviving evidence does not establish exact pet odds, this implementation guarantees one random eligible base creature with every claim. False God prediction, Arena and account services remain out of scope.

The mod's [achievement definitions](achievements.json) add an **Iconic Elements**
game tab in the shared profile achievements panel. The first and tenth campaign
wins unlock Elemental Initiate and Elemental Adept. Only newly settled wins count;
old matches are not backfilled. Disabling the mod hides its tab and preserves
per-profile progress. [Mod achievement schema](../../docs/modding/mod_json_schema.md)
describes definitions and the shared event API.

## Verification

Run from the repository root after building the extension:

For a complete native/presentation integrity pass, use
`python3 mods/iconic_elements/tests/run_integrity.py`. It rebuilds the extension,
runs native rules fixtures and all 130 deterministic deck replays, then exercises
the extension and isolated Godot contracts. `--native-only` is the smaller engine
gate used automatically on mod pushes and pull requests. Both modes retain stage
logs and a JSON result. The normal Godot imports/class cache must already exist.
Independent fixtures cover Chroma affordability/payment, every spell's live
description, Purify/attack order, capped healing, Sosa, sticky lethal results and
Neurotoxin's card-play boundaries. Historical evidence and limitations are in
[RESEARCH.md](RESEARCH.md#card-text-costs-and-effect-order-audit).

```sh
python3 mods/iconic_elements/native/verify_vendor.py
python3 mods/iconic_elements/native/run_godot_smoke.py
python3 tools/run_tcg_contract_checks.py --checks iconic_elements_catalogue iconic_elements iconic_elements_ui iconic_elements_privacy iconic_elements_rewards iconic_elements_editing iconic_elements_collection iconic_elements_flow iconic_elements_symbols iconic_elements_onboarding iconic_elements_interactions iconic_elements_oracle
python3 mods/iconic_elements/tests/run_network_checks.py
python3 mods/iconic_elements/tests/run_transaction_checks.py
cargo run --release --locked --manifest-path mods/iconic_elements/native/Cargo.toml --example validate_decks -- /tmp/iconic-elements-deck-replays.json
```

Godot runners create disposable profiles and retain logs. Do not run profile-writing scenes against personal user data. Native `--test` runs Original fixtures and the bundled upstream tests. The replay tool runs all 65 valid decks against starters at two seeds, comparing every action and state hash with presentation effects enabled/disabled until a terminal outcome. Godot checks cover catalogue integrity, compatible/name-matched artwork, menu/library, native actions/private views, square card/hand layout, portrait framing, full-hand discard, shared controls and rewards. LAN checks use real separate processes for rejection/privacy/timeout/disconnect and browser → lobby → match → postgame cases.

Independent native fixtures cover corrected Patience/mutation interactions, Halfblood draw boundaries, starting seats and existing Flooding thresholds. Collection checks exercise deck families, tokens, legacy preservation, source price examples, quests, upgrades and deck codes. Reward and Oracle checks exercise profile guards, daily boundaries, weighted outcomes and committed-reward recovery; the transaction runner interrupts every participant replacement for purchases, sales, match rewards, spins and entry refunds across real process restarts. These checks establish their tested contracts, not exhaustive interaction fidelity or exported-platform support. [RESEARCH.md](RESEARCH.md) records evidence limits; [the reuse audit](AUDIT.md) records the shared-component boundaries.

Verify import reproducibility against an unmodified checkout at the pinned revision:

```sh
python3 mods/iconic_elements/tools/import_vanilla.py /path/to/openEtG --check
```

## Later Icons remapping

[converted_catalog.gd](scripts/converted_catalog.gd), [converted_card_editor.gd](scripts/converted_card_editor.gd), conversion rules and `user://iconic_elements/overrides.json` remain preserved but inactive. Original mode neither reads nor overwrites saved mappings.

Future conversion should use the original 0–15 cost distribution and comparable cards to calibrate stat totals plus ability value, cost element and type. Raw SP or stat totals alone are not a complete balance measure. Potions, amulets and armor are candidates for exclusion; Specials should map to implemented original spells. These changes await baseline evaluation rather than retuning hidden mappings now.

## Implementation boundaries

| Path | Responsibility |
| --- | --- |
| `native/`, `third_party/openetg/` | Original rules, AI, legality, source provenance and build |
| `scripts/backend.gd`, `scripts/match.gd` | Explicit extension loading; Godot state/action/privacy/event adapters |
| `scripts/catalog.gd`, `data/vanilla/`, `tools/import_vanilla.py` | Immutable import, per-profile overrides and temporary art assignment |
| `scripts/menu.gd`, `quickplay_select.gd`, `native_ai_turn.gd` | Challenge/Quickplay routing, deck selection and shared frame-paced native AI |
| `scripts/card_editor.gd` | Compatibility path delegating to the active shared collection browser |
| `scripts/collection_service.gd`, `collection_view.gd`, `deck_header.gd`, `dev_cheats.gd` | Profile-owned EtG collection, Shop, player decks and scoped commands |
| `scripts/battle_view.gd`, `vertical_hand.gd`, card/detail adapters | Shared presentation and native target input |
| `scripts/network_bridge.gd`, `scripts/multiplayer_controller.gd` | Host authority, private views and shared LAN flow |
| `scripts/reward_flow.gd`, `scripts/loot_policy.gd`, `scripts/progression_policy.gd`, `scripts/economy_policy.gd` | Atomic rewards, quests, Electrum and acquisition rules |
| `scripts/oracle_service.gd`, `scripts/oracle_view.gd`, `scripts/oracle_wheel.gd` | Daily persisted fortune/pet state and split zodiac/quanta wheel presentation |
| `scripts/deck_rules.gd`, `scripts/deck_code.gd` | Player legality and wiki/Original deck codes |

Build bumps automatically rebuild installed native targets via `tools/increment_build.py`. Repair stale engines for the current version with `python3 tools/increment_build.py --sync-native`; see [ADR 0106](../../docs/architecture/decisions/0106-build-bump-native-rebuilds.md).

### Keyboard, controller and touch battle actions

Directional actions/left stick move a visible gold focus frame. Focus belongs to stable visible
card UIDs; normal navigation includes playable hand cards and ready local activations. Arming a
source restricts navigation to native legal targets, including hand and player targets. Full-hand
DONE restricts it to local discard choices. Free Inspection includes the public board, Mark and
graveyard controls, preserving concealed opponent cards. Select invokes the existing play,
activation or target handler; Inspect opens details without spending an action. Cancel closes
inspection or armed target/discard before opening pause. End Turn, Log and Pause are configurable
`ie_*` actions. Spacebar retains DONE until directional navigation is engaged; Enter remains the
default End Turn action. Mouse motion returns to pointer presentation. Touch provides visible
Cancel Target while a target/discard is armed. Root dialogs and text input suppress board shortcuts;
held directions require neutral after suspension. Existing native turn/presentation barriers remain
unchanged, including manual actions overlapping cosmetic tails and LAN authoritative clocks.

The [original-client gap audit](audit/ENGINE_GAP_AUDIT.md) provides the full structural/card/ability inventory, demonstrated differences and remaining coverage limits; [opt-in diagnostics](tests/audit_1327/README.md) preserve failing parity evidence without changing the normal suite.

## Private checkout audio

This private repository includes all 33 original extracted sound/music definitions in
`private_source_audio/`. Ordinary Godot editor play automatically resolves the verified
files; no external launcher, import, or enable switch is needed. Developer jukebox and
card-editor choices keep numeric IDs alongside descriptive labels. Tentative labels
are descriptions, not assertions about original callers. Music 36 and 39 is available
for preview/selection; this does not replace base-game background music.

Reverse Time uses user-selected slow ticking **2441**. Precognition and Sundial retain
2441: original action 96403 offsets 12360 and 3930 invoke `hasten`; its placement uses
2441. Clip 2397 is labeled fast ticking without changing those original mappings.

Public/default exports exclude the private source directory. The export plugin and
artifact boundary check remain active; explicit private export injection is unchanged.
Never make this repository/assets public. The completed seventh quest is the final
campaign quest; no first-upgrade quest or changed achievement criteria were introduced.

### Application background/resume

Focus-loss and mobile pause notifications close the local AI gate immediately and
coalesce one deferred pause-menu mount. Never add the menu during propagated
notifications: Godot locks the traversed children and rejects that attachment.
Only a mounted, live modal holds the menu pause gate. Returning to the application
retains the visible Resume/Quit menu, resets the presentation watchdog clock, and
preserves pending causal events; it does not replay native actions or reset RNG.
A queued scene exit cancels the deferred mount. Existing LAN authority is unchanged.

`iconic_elements_resume` in `tools/run_tcg_contract_checks.py` propagates the actual
SceneTree notifications and checks repeated cycles, both seats, quality modes,
menu recovery and successive owner AI coroutines against uninterrupted native
state. It simulates lifecycle delivery on desktop, not Android surface recreation,
OS process death or physical touch input. Device acceptance remains separate.

### Capacity and menu transitions

Creature plays and explicit summoning casts require native destination capacity
before payment. UI legal flags/targets come from that same native guard; Nymph
uses the destination owner's board, while in-place transformations and Chimera
consolidation remain valid. Campaign portraits select from metadata and load only
the chosen illustrations. A painted-frame/quiet-release gate prevents queued
launch taps from hitting the destination menu. See [ADR 0125](../../docs/architecture/decisions/0125-elements-capacity-and-transition-admission.md).

## S25 season

Enable the **S25** tuning child inside Iconic Elements' mod list. Its campaign
region unlocks at Original `quest >= 7`, when False Gods becomes available; no
False Gods win is required. Only the level region rotates. The fixed profile,
Deck/Shop, library, PVP and result actions route through the selected season.
S26 remains a future season. Missing platform-native support fails closed.

All 197 base cards (67 Icons, 37 Minions, 45 Gear, 48 Specials) have explicit
native programs. New S25 games use Elements combat, first-free-slot creature
placement, normal mark income and native ability cost/target controls. Source
classes remain card metadata rather than separate battlefield rows. Passives
remain passives; extension choices such as Pickpocket visibility, Catapult payloads
and grave targets use the same board and exact native legality. Retained older
engines keep their recorded rules.

Choose one of six starters containing 30 faction cards and eighteen resources.
Decks require 30–60 owned cards and a mark from Chroma through the twelve
affinities. Season-specific `S25:1:` codes and recoverable incomplete drafts do
not grant cards or replace a playable deck until an owned legal save succeeds.
The campaign uses the Classic poster builder and reward table, the same edge-arrow
style as IconsTCG, and shared season board/carousel components. The six tiers are
Legend, Demi God, Younger God, Neo God, Elder God and Void Mother. Friendly LAN
pays no campaign reward.

Both seasons use **Electrum**, account `iconic_elements:electrum`, and one common
score history, quest screen, currency tracker and daily Oracle. Existing S25
schema-1 and schema-2 wallets join the common balance and score atomically and
exactly once; their transaction receipts, cards, decks and old history are retained.
The obsolete account is archived, with no second live tracker. New settlements
update common progress. Enabled S25 base cards join Oracle's normal loot table,
without another spin or separate daily state. Pets and Foresight retain their
existing rules. A saved S25 fortune remains readable after disabling the child.
Oracle reward metadata is generated by the same card compiler and does not load
a native engine that could conflict with a retained active run.

An active run binds its exact content/rules/protocol and originating artifact.
Resume can use installed matching retained content after disabling the child;
missing/incompatible bytes preserve the run instead of resetting it. New games
use current content after a restart if an older native class was already loaded.
The shared-progression and checkpoint contract is
[ADR 0186](../../docs/architecture/decisions/0186-elements-extension-and-turn-checkpoints.md).
Actual implementation provenance remains recorded; exact installed save aliases
require independent paired recovery evidence, rather than changing the fingerprint.

Build the sealed adapter using `python3 mods/iconic_elements/native/build_s25_native.py --test`.
It retains release artifacts in `native/s25-bin/`, independently of Original's
`native/bin/`. See [native packaging details](native/README.md),
[the player integration contract](../../docs/architecture/decisions/0182-elements-s25-player-integration.md)
and [dated verification/limitations](../../docs/audit/2026-11-11-elements-s25-player-integration.md).
Complete program coverage does not establish exhaustive card interactions,
balance, physical Android or two-device network acceptance.

The [code36 report](../../docs/audit/2026-11-11-elements-s25-android-acceptance.md)
records the initial package. Later release verification and remaining physical
acceptance are recorded in dated audits. Existing S25 runs keep their frozen
engine; finish or discard that run and restart to use current content. Physical
Android, hardware audio/controller and two-device LAN acceptance remain separate
from source, simulation and exported-runtime checks.


### S25 refinement

New S25 games use [the Elements identity contract](../../docs/architecture/decisions/0185-elements-s25-refined-identities.md).
The roster contains the 197 source cards plus thirteen base pillars. Each starter
has 48 cards, including eighteen resources that cover its costs, and a faction
mark. Existing resource-free starters receive a once-only resource allowance. Recognizable
untouched starters with mark 0 receive their real faction mark; explicit saved
Chroma choices remain valid. Older active S25 games retain their frozen engine
until finished.

Starter selection, Deck and Shop reuse the Classic components with S25 data.
Gourmet Guild is the Gravity faction. Ordinary attacks use Elements combat;
Momentum bypasses shields, poison/frost/stun use poison/frozen/delay, and red
Burn deals its current count before losing one stack. Recyclers Salvage,
Bonehunter Squatch and Empress Rachel use paid native summons (2 Death / 2 Earth)
for Skeleton Warriors and Legion Recruits. Healing is an explicit paid activation
(2 Gravity for Gourmets); it does not fire freely during upkeep. Resurrection costs
3 of its printed affinity. Removed defense moves, including Auto Brace, are absent
from current profiles and descriptions. Imperial Trebuchet uses Catapult for 2 Earth; Lucy Furr survives
as its Launchable payload. Elemental mages use existing Fire Bolt, Ice Bolt and
Lightning abilities. Pickpocket is a paid 4-quanta hand-theft activation in its
printed affinity, matching Classic Steal's price. It resolves immediately: an
actually visible card can be selected; hidden clicks draw randomly from the whole
hand. Visibility is checked by native authority at that activation. Precognition, partial reveals and Cloak follow the same
native authority and private recipient views. Balance and physical Android
acceptance remain separate from the focused checks.

Current integration findings and verification limits: [Elements integration audit](../../docs/audit/2026-11-11-elements-integration.md).

Current pricing and spoils follow [ADR 0187](../../docs/architecture/decisions/0187-elements-quanta-and-season-spoils.md).
The compiler records every cost and its Classic comparisons in
[data/seasons/s25_balance.json](data/seasons/s25_balance.json). New non-resource
printed prices span 2–10 for creatures, 2–4 for gear and 3–15 for Specials. Resources
stay free. These are an initial comparison-based pricing pass, not exhaustive
balance certification.

S25 campaign results use the existing Elements reel flow and Classic spin counts.
Every candidate and face comes from the frozen defeated opponent loadout, retaining
duplicate weighting. Base S25 cards remain eligible for Void Mother. Card awards,
pair Electrum and consumed-spin receipts save atomically; reopened results cannot
repay them. Original campaign reels use only their own defeated decks and never
the expanded Oracle pool. See the [quanta/spoils audit](../../docs/audit/2026-11-11-elements-quanta-and-spoils.md).

Shared ownership, mixed Classic/season play, native active abilities and the durable
result-save gate now follow [ADR 0188](../../docs/architecture/decisions/0188-elements-shared-inventory-and-native-activations.md).
The canonical inventory retains season cards when the extension is disabled.
Settled legacy receipts are normalized through the season decoder before shared
import, preserving the retained source and balances; failed imports block mutation
and can be retried after storage recovery. See [ADR 0189](../../docs/architecture/decisions/0189-inventory-upgrade-validation-and-menu-entrypoints.md).

Navigation work follows [ADR 0190](../../docs/architecture/decisions/0190-elements-navigation-work-and-spawn-timing.md): optional season pages build when selected, Oracle inspection retains its board, and loading gates show a painted veil/spinner. Navigation does not add saves; terminal rewards still commit before Continue. New refined S25 creatures have Classic spawn timing without awakening immunity. Older runs keep their exact retained engine.

# Iconic Elements

Original Elements cards and rules inside the Godot Icons & Minions interface, illustrated only with bundled Iconic Elements artwork. The mod runs the pinned openEtG **Original** Rust engine with reviewed wiki-supported corrections. Converted Icons gameplay and saved mappings remain dormant while fidelity work continues.

## Build and play

Build the mod's optional native engine from the repository root with Rust/Cargo installed:

```sh
python3 mods/iconic_elements/native/build_native.py --test
```

Enable **Icons & Minions → MODS → Iconic Elements**. While enabled, **CAMPAIGN**
opens the mod challenge menu, **QUICKPLAY** opens the same two-seat deck selection
scene with only the **EtG** catalogue, and **MULTIPLAYER** opens the shared LAN
browser/lobby with the mod selected. Mods and Exit retain their usual behavior.
Disabling the pack restores the core TCG routes. **PLAY ICONIC ELEMENTS** remains
available from Mods. Campaign uses saved player decks and exposes **QUESTS**, **ORACLE**, **VIEW SELECTED DECK** and **CARD LIBRARY**. Quickplay also offers original starters and named AI decks for practice.

For development, `godot --path . res://mods/iconic_elements/scenes/main_menu.tscn` opens the menu directly. This uses normal user data; use the isolated runners below for automated checks.

The extension loads only when this mod requests it. A missing platform binary produces a build message, with no approximate rules fallback. Linux x86_64 source execution has been tested. Windows/macOS/arm64 build targets exist but have not been exercised; this native adapter does not support Web exports. Existing export presets exclude bundled mod content. Publishing requires packaging the mod and its matching native artifact. See [native build/API details](native/README.md).

## Content and rules

The import retains **478 cards** (239 base and 239 upgraded), **54 named decks**, and **12 original starters** from upstream revision `1a86d6f81e020d781ad7c203cede320cced1ca64`. Original CSV, encoded deck strings, decoded references, hashes and the manifest live in [data/vanilla](data/vanilla/manifest.json).

One named deck, **Akebono**, references unavailable card code `3042` twice. It remains listed with that error and cannot be selected. No replacement is invented. The other 53 named decks and all twelve starters are available. The pinned import remains unchanged. A sourced runtime overlay corrects Hecate to nine Obsidian Towers, one Eclipse and three Nightmares before False God duplication. The library gear opens a mod-specific editor.

Default printed costs, cost elements, activation costs, stats, upgrades, flags and skill triggers come from the source. Printed costs span **0–15 quanta**. Original cards can have multiple triggers and abilities; the dormant Icons single-ability conversion does not constrain them. Quanta cap at 75 per element, hand size at eight, creature slots at 23 and permanent slots at 16. Original openings contain seven cards with automatic redraw behavior and no Open-rules second-seat resource bonus. Pillar stacking, pendulums, Chroma, poison, combat modifiers, hand targets and triggered effects execute in the native engine, as do AI decisions and Level 4 deck generation.

Play resources, then end your turn to generate quanta and resolve automatic attacks. Click a hand card to play it; targeted cards highlight native legal targets. Click a field card to use an available activation at its own printed cost. Untargeted spells and summoning resolve immediately. A full hand requires selecting a discard before ending the turn. Enter uses the same END TURN/DISCARD action and respects text entry and modal dialogs. Clicking a visible card also opens its detailed preview. Poison and freeze appear as large counted status pips. Purify counters appear as blue `+N` healing and restore that much HP on each native tick. Blocked actions explain the native reason, including missing quanta, exhausted activations, frozen/delayed duration and silence. Normal resignation on the inactive player's turn remains pending until that player's next turn, following Original rules.

The ten reviewed source patches expose desktop deck generation, instrument quanta and causal damage/death presentation, repair the empty-slot opening-redraw crash, support match-local card edits, and correct Patience, mutation readiness and Halfblood drawing. Patience gives non-Water +1/+0, Water +2/+2, or flooded Water +4/+4; surviving newly mutated creatures can activate immediately subject to their other restrictions. Flooded native slots have blue outlines and vulnerable creatures show FLOOD DANGER. The current six/eight safe-slot threshold remains unchanged because the historical five/seven wording is unresolved. [Complete patch provenance](third_party/openetg/README.md) separates these corrections from unchanged upstream rules.

## Artwork and shared presentation

Original IDs (`etg_v_<code>`) stay independent of artwork. Illustrations are loaded only from `mods/iconic_elements/assets/card_art/`; matching filenames attach to their Original cards, and resource code mappings cover names that differ from their generated element. Marks use enlarged copies of the supplied CC0 Mark symbols; resources without a supplied illustration retain solid element-colored artwork. Cards without a bundled illustration remain artless rather than borrowing a core Icons/Minions illustration. Original definitions are not registered in the shared CardDatabase.
Campaign posters prefer an illustrated card from the rolled opponent deck and use
that opponent's quanta symbol when none of its cards has bundled artwork. Their
portrait borders show the deck elements: one color for mono-element decks, a
diagonal two- or three-tone gradient, and a rainbow for decks using four or more.

The mod retains the shared profile bar, CombatLogController top bar/dropdown, IdentitySquare, and multiplayer timer/card-flash lifecycle. Its classic board places the player identity below left quanta and the opponent identity above right quanta. The player uses their ProfileMgr picture and crop; the opponent uses the shared deck portrait selection. Hands remain vertically stacked in opposite corners (player bottom right, opponent top left). The dynamic END/DISCARD button is centered in the unified top bar, with the log on the left. Permanents form the left part of a single support row below the player field, while weapon, shield and mark share the right part of that row, with the mark at the right edge. The opponent mirrors this support row above its field. Logical board sections have translucent gray borders. The creature panels span the space between the side panels and keep three rows of nine positions, retaining the native 23-creature limit and reserved timer/flash corners. Field squares are about two thirds of a player portrait; modest creature overlap preserves room for both support bands without overlapping their section borders. Dense permanent groups scroll horizontally while keeping their square size. The background is black with translucent gray panels; no empty cell backplates sit behind the cards.

Cards are square with top name bars, colored ATK/HP at bottom right and abilities underneath. Quanta pools and all presented costs use the supplied CC0 Mark symbols. Hidden opponent cards have blank faces. Compact rule tooltips replace the large floating match preview; the card library still provides complete inspection. [ADR 0033](../../docs/architecture/decisions/0033-shared-card-tooling-and-element-symbols.md) owns the shared shell; [ADR 0051](../../docs/architecture/decisions/0051-iconic-elements-cc0-mark-symbols.md) owns the mod's symbols; [ADR 0034](../../docs/architecture/decisions/0034-iconic-elements-onboarding-and-readable-previews.md) owns onboarding, readable previews and current support/top-bar placement. Pillars and pendulums show actual positive resource gains over their source instance in the generated element's color; stacked production can show more than `+1`.

## Deck, Shop and developer tools

Profile-bar **DECK** and **SHOP** use the EtG season while this mod is enabled.
Both core and mod instantiate the shared `DeckShopShell`: collapsible Filters/Controls
on the left, the virtualized `CardBrowserController` inventory in the middle, and
the expandable deck grid or card detail/Buy/Sell area on the right. The mod supplies
EtG card tiles, ownership and filters through browser callbacks, while reusing
the shared deck picker and popup components. Types are Creatures, Weapons, Shields, Spells and Permanents
(including pillars); elements replace faction filters in a three-column, four-row
grid with 60px controls and larger symbols. Chroma has a separate control. Stat filters cover printed
quanta cost, attack, health, shield block and activation cost.

Player decks require **30–60 owned cards**, with at most six copies of each base/upgraded family; pillars and pendulums are exempt. Generated-only tokens cannot be acquired or included in player decks. Legacy invalid decks and possessions remain readable and editable, but those decks must be repaired before Campaign or LAN admission. The deck header has an element pip and
portrait: their shared popup lets you choose one of twelve marks or any card in
the deck. Identity choices save independently of pending composition changes.
**New Deck** and **Save Deck** live on the Controls page; the deck header opens
the shared saved-deck picker. Double-click inventory/deck cards to add/remove copies.
Shop presents the shared Buy/Sell detail area and preserves pending deck edits
when switching back to Deck. The active player deck supplies Campaign/PVP defaults.
The Shop catalogue is grouped by element by default, with cards alphabetical within
each element; Deck inventory remains alphabetical.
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
Shop uses **Electrum**, currency ID `iconic_elements:electrum`, independently of shared Doubloons. Its symbol is the standard coin with a lowercase **e**. New and migrated profiles receive no implicit shared-currency conversion. Base shop cards use `6 × rarity² + quanta cost`; sale value is `4 × rarity² + quanta cost`. Wiki resource prices override upstream free-pillars: pillars cost/sell for 6/4, pendulums 24/16; upgraded resources sell for 1,156. Rares, nymphs, Marks, Relic, generated tokens and upgraded cards are unavailable for purchase. Saved-deck copies are protected from sale. After the quest chain, **UPGRADE** converts one owned base copy for 1,500 Electrum, replacing a reserved copy in each saved deck only when needed to preserve ownership legality.
Malformed state is preserved and rejected; writes reload the current profile
state so rewards, console grants and Shop preserve one another's changes.

With **DEV TOOLS** enabled, the usual profile-bar console and match-log command
box use the Iconic Elements context. `/help` lists `/cardcollector`, `/deckmaxxing`,
`/opensesame` and `/ilovemoney`. Card/deck grants target collectible EtG cards only; money commands grant Electrum. `/deckmaxxing` saves only original lists satisfying player deck rules.
Commands cannot bypass either toggle. [ADR 0032](../../docs/architecture/decisions/0032-iconic-elements-season-flow.md)
owns the routing boundaries; [ADR 0046](../../docs/architecture/decisions/0046-elements-fidelity-and-mod-currencies.md) supersedes its shared-currency and unrestricted-shop policy.

Detail previews show the full source illustration with its original aspect ratio,
without the field-card focal crop. Rules, card titles and metadata use doubled
font baselines. Long rules remain large and scroll instead of shrinking to fit.

## Card customization

Select a card in **CARD LIBRARY** and press the gear in its details panel. The shared editor shell
provides attack, health or shield block, quanta cost/element, card element, and activation cost/element
where applicable. Illustration selection is intentionally unavailable: Iconic Elements uses only its
bundled card-art pack. Resource cards retain their bundled illustration; cards without one keep their
flat element color, which updates when their element changes.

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
[ADR 0031](../../docs/architecture/decisions/0031-iconic-elements-card-customization.md) and
[ADR 0036](../../docs/architecture/decisions/0036-iconic-elements-local-art.md) own this boundary.

Hand titles turn gold when native rules permit play; printed zero cost is blank in the hand.
Available field activations have a gold border. The [element palette](../../docs/architecture/decisions/0035-match-readability-and-illustrated-logs.md) distinguishes white Light, purple Death, pink Entropy, orange Gravity and cyan Aether. Elements 1–12 use the supplied full-colour CC0 Mark images for both Mark art and quanta symbols. Chroma retains the pinned rainbow openEtG orb because Original has no Chroma Mark. The [asset record](assets/marks/README.md) captures source and runtime hashes plus the alpha-conversion procedure; the shared CC0 silhouettes remain available to core Icons TCG and as generic fallbacks. [ADR 0051](../../docs/architecture/decisions/0051-iconic-elements-cc0-mark-symbols.md) owns this split.
Run `python3 mods/iconic_elements/assets/build_quanta.py --check` to verify the
imported bytes. Text uses contrasting colors so dark elements remain legible. Matching permanents share
one square with a right-corner count. Native stacks retain their charges; grouped separate objects
retain individual UIDs and a shared popup for choosing targets/activations. Resource flashes resolve
to the correct shared square. Grouping does not change production, slots or other game rules.

Left-click inspection preserves the card's play, activation or targeting action;
right-click only inspects. Match previews survive board refreshes, pass gameplay
clicks through, and close on Escape or an outside click. Hover details pin to the
screen edge opposite the hovered card so the centre targeting field stays clear.
Targeted casts and attacks trace between their visible entities; hand spells use
their player's identity square as the source. Poison and frozen status circles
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

The seven quests require a level-0 victory, saving a deck with a starter card removed, buying and selling a card, level-1 and level-2 victories, then scores of 150 and 500. The first six award 10, 20, 30, 35, 40 and 150 Electrum. The final quest offers one of twelve elemental rare weapons and unlocks upgrades and False Gods. Claims are explicit and saved once; legacy matches are not reconstructed. Exact historical score arithmetic remains unverified: this mod adds the health/mastery victory reward to score, and subtracts the entry cost (at least one point) on defeat. Entry refunds, quests and reel bonuses do not add score.

## LAN and rewards

LAN retains the shared browser, lobby, role selection and **MOD: IconicElements** tag. Ruleset **0.6.1** rejects incompatible sessions. The host owns the native game, validated player decks and RNG. Guests receive host card definitions and eligible artwork donors; snapshots hide deck order and respect precognition/cloak. Spectators receive no private hand information or action authority. The shared timer submits one expiry action, choosing the first discard when necessary. Disconnect is an immediate administrative forfeit; normal resignation retains native timing. See the [networking contract](../../docs/games/icons-tcg/networking.md).

Campaign victories open shared **Spoils of War**. Eligible copies in the opponent's deck form a weighted pool excluding free resources, Marks and generated tokens. Four candidates are sampled; pillars are rerolled once and rarity 15/20 cards become Relic. Three faces are then sampled from those candidates. Matching first two faces pay **5 Electrum**, including triples; a triple additionally grants its Original card to the separate EtG collection. Levels 4 and 6 admit upgraded prizes. Artwork donors never grant core Icons cards.

| Challenge | Entry | Base reward | HP reward | Full-health mastery | Spins |
| --- | ---: | ---: | ---: | ---: | ---: |
| Level 0 | Free | 1 | 0 | 2 | 0 |
| Level 1 | Free | 2 | 3 | 10 | 1 |
| Level 2 | 5 | 5 | 5 | 20 | 2 |
| Level 3 | 10 | 10 | 10 | 40 | 3 |
| Level 4 | 20 | 15 | 25 | 80 | 3 |
| False God | 30 | 30 | 30 | 120 | 3 |

Electrum victory reward is `floor((base + HP reward × remaining HP / 100) × mastery)`, where mastery is 2 at maximum health and 1 otherwise. The mastery column assumes 100 maximum HP. Successful setup charges entry once; victory returns the amount actually paid in addition to the reward. Defeat loses that entry without another currency charge. Levels 2–4/6 follow pinned Original reward parameters; levels 0–1 use explicit local parameters. [Loot policy](scripts/loot_policy.gd) owns these values. [ADR 0046](../../docs/architecture/decisions/0046-elements-fidelity-and-mod-currencies.md) supersedes the former fixed shared-currency policy in ADR 0041.

Match receipts, score/quest events, achievements and Electrum commit together. Each reel outcome commits its card, pair payment and receipt before animation; recovery reveals an already committed outcome without paying again. Closing results preserves committed rewards and forfeits unstarted spins. Quickplay practice, LAN and spectators award no Electrum, cards, score or quest progress. CONTINUE restores the menu.

## Daily Oracle

Oracle reuses the Spoils of War reels: **element symbol → matching zodiac symbol → awarded card**. Each profile can claim once per UTC day, using the device clock; backward dates cannot reclaim an earlier fortune. Reopening shows the saved result. The element is uniform across the twelve elements, then a 3% nymph roll selects from that element's nymphs or its other eligible base cards. Every fortune guarantees one card plus Electrum equal to its base sale value. Chroma, tokens, upgrades, Marks and free resources are excluded. The approved zodiac mapping uses Capricorn for Entropy and Gemini for Aether; other element signs follow the wiki.

Card, Electrum and daily receipt persist atomically before reveal, preventing closing/restarting from rerolling the claim. This is an offline daily reward with the requested simplified presentation; it does not implement pets, False God prediction, Arena or account services.

The mod's [achievement definitions](achievements.json) add an **Iconic Elements**
game tab in the shared profile achievements panel. The first and tenth campaign
wins unlock Elemental Initiate and Elemental Adept. Only newly settled wins count;
old matches are not backfilled. Disabling the mod hides its tab and preserves
per-profile progress. [Mod achievement schema](../../docs/modding/mod_json_schema.md)
describes definitions and the shared event API.

## Verification

Run from the repository root after building the extension:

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
| `scripts/menu.gd`, `quickplay_select.gd` | Challenge/Quickplay routing, original deck selection and frame-paced AI |
| `scripts/card_editor.gd` | Compatibility path delegating to the active shared collection browser |
| `scripts/collection_service.gd`, `collection_view.gd`, `deck_header.gd`, `dev_cheats.gd` | Profile-owned EtG collection, Shop, player decks and scoped commands |
| `scripts/battle_view.gd`, `vertical_hand.gd`, card/detail adapters | Shared presentation and native target input |
| `scripts/network_bridge.gd`, `scripts/multiplayer_controller.gd` | Host authority, private views and shared LAN flow |
| `scripts/reward_flow.gd`, `scripts/loot_policy.gd`, `scripts/progression_policy.gd`, `scripts/economy_policy.gd` | Atomic rewards, quests, Electrum and acquisition rules |
| `scripts/oracle_service.gd`, `scripts/oracle_view.gd` | Daily persisted fortune and shared reel presentation |
| `scripts/deck_rules.gd`, `scripts/deck_code.gd` | Player legality and wiki/Original deck codes |

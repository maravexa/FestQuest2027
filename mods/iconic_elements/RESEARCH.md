# Original Elements sources and fidelity limits

The executable baseline is [serprex/openEtG at `1a86d6f81e020d781ad7c203cede320cced1ca64`](https://github.com/serprex/openEtG/tree/1a86d6f81e020d781ad7c203cede320cced1ca64), selecting `CardSet::Original` rather than Open rules. Reviewed corrections follow independently supported wiki behavior under [ADR 0046](../../docs/architecture/decisions/0046-elements-fidelity-and-mod-currencies.md). The [1.327 reconstruction specification](ENGINE_RECONSTRUCTION.md) now records bounded static findings from an identified original artifact, with a [coverage and evidence ledger](ENGINE_EVIDENCE.md). This is not a claim of complete parity with that release.

Original card/deck inputs and required engine sources include the upstream [license](third_party/openEtG-LICENSE). No upstream artwork, audio, account service or compiled WASM is bundled. Temporary S25/S26 Icons artwork and shared Godot components provide presentation without replacing Original card identities.

## Source contracts

Paths below refer to the pinned upstream tree unless a wiki link is supplied.

| Source | Adopted contract and local boundary |
| --- | --- |
| `src/vanilla/cards.csv`, `src/rs/build.rs` | 478 rows, 239 base/upgraded pairs; signed stats, cost elements, activation costs, statuses, flags and multiple triggers. Printed costs span 0–15. |
| `src/vanilla/Decks.json` | AI2/AI3/False God deck inputs and marks. Missing Akebono code `3042` remains an explicit error. A sourced [Hecate](https://elementsthegame.fandom.com/wiki/Hecate) runtime overlay corrects tower/Eclipse/Nightmare counts while preserving imported bytes and source encoding. |
| `src/rs/server/src/starters.rs`, `ORIGINAL_STARTERS` | Twelve starter decks; original acquisition pools remain metadata. Onboarding grants exactly the selected deck's card copies. |
| `src/rs/src/game.rs`, `skill.rs`, `text.rs` | Original opening redraw, seven opening cards/eight-card hand, quanta cap 75, 23 creature/16 permanent slots, stacking, combat, triggers, deck-out and resignation. Native filters and spend checks own action legality. |
| `src/views/Match.jsx` | Summoning a non-spell ignores its later activation target prompt; precognition/cloak control visibility and hidden hand targets retain opaque UIDs. |
| `src/rs/src/aisearch.rs`, `aieval.rs`, `deckgen.rs` | Native AI and seeded procedural generation. Halfblood retains the generator's 64-card output and approximate 30% upgrade rolls; it is no longer duplicated. |
| [Level 4](https://elementsthegame.fandom.com/wiki/Level_4), [Rules](https://elementsthegame.fandom.com/wiki/Rules_of_the_Game), [Shard of Patience](https://elementsthegame.fandom.com/wiki/Shard_of_Patience) | Conditional Halfblood extra draw, player six-copy rule with resources exempt, mutation activation exception and element-specific Patience bonuses. |
| `src/vanilla/views/MainMenu.jsx`, `Result.jsx` | Level 2–4/False God base and HP rewards, full-health doubling, winning entry refund and weighted opponent-deck card selection. Halfblood may award upgraded cards. |
| [`src/vanilla/views/Bazaar.jsx`](https://github.com/serprex/openEtG/blob/1a86d6f81e020d781ad7c203cede320cced1ca64/src/vanilla/views/Bazaar.jsx), [Life](https://elementsthegame.fandom.com/wiki/Life), [Rares](https://elementsthegame.fandom.com/wiki/Rares) | Rarity-squared buy/sell formulas, rarity restrictions and individual 1,500-cost upgrades. Wiki resource prices override upstream free-resource normalization. |
| [Quests](https://elementsthegame.fandom.com/wiki/Quests), [Breach guide](https://elementsthegame.fandom.com/wiki/A_Guide_to_Success_in_Elements%2C_by_Breach) | Seven tutorial/score quests, combined base/upgraded six-copy cap, rare weapon choice, upgrade/False God unlock. The seven-quest page resolves the guide's extra upgrade-quest variation locally. |
| [Getting Started](https://elementsthegame.fandom.com/wiki/Getting_Started), [Oracle](https://elementsthegame.fandom.com/wiki/Oracle) | First-two matching reels award five coins; Oracle provides daily rewards. Pair currency also applies to triples here. The approved Oracle presentation and offline reset are local choices. |

Fandom direct access can be blocked; indexed page bodies and the [Elements community wiki](https://elementscommunity.org/wiki/Main_Page) provide additional evidence. Those sources contain different eras and occasionally omit element icons. Ambiguous descriptions do not automatically override executable rules.

## Reviewed corrections and adaptations

[Source provenance](third_party/openetg/README.md) records reviewed reversible patches and immutable upstream hashes. They cover desktop deck generation; resource/damage/death observations; the empty-UID opening-redraw repair; match-local card edits/text; Patience, mutation readiness, Halfblood drawing; and equipment readiness/status immunity. Presentation observers do not consume RNG or change game hashes. The native wrapper validates requests and exposes state/targets; Godot adapters are not another ability implementation.

Opening seats are randomized while preserving seat identities and draw asymmetry. Level 0 uses 50 opponent HP; Level 1 uses 100. Their random-card decks use a local distribution because the exact historical generator is unavailable. Halfblood draws twice only with at most two cards before drawing, otherwise once; False Gods keep their doubled source deck and ordinary two-draw rule. Original Flooding now exposes five safe slots after completed placement; the former six-slot and initial-eight policies were corrected from bytecode evidence. Same-tick removal/upkeep scheduling remains unresolved. See audit/IMPLEMENTATION_1327.md.

Electrum is a namespaced mod currency with the shared coin/e symbol. Purchases, upgrades, quests, rewards and Oracle never implicitly convert shared Doubloons. Existing possessions/decks survive migration. Player deck validation aggregates base/upgraded copies, excludes generated tokens and preserves invalid legacy lists for repair. AI decks keep their separate exceptions. The shared collection editor includes ownership-aware saves, shop/upgrade controls and wiki/Original deck-code import; this is no longer a free-card sandbox.

Seven quest claims and score live in the collection file. Match progression, achievements, receipts and currency commit atomically. Card/pair spin outcomes commit before their reveal and recover without duplicate payment. Exact historical score arithmetic and tutorial reward splits remain unverified: [progression policy](scripts/progression_policy.gd) and [loot policy](scripts/loot_policy.gd) state the local formulas. Wiki-supported health/mastery rewards and actual entry refunds replace the superseded fixed economy.

Oracle provides one card per local UTC day, with a uniform element followed by a 3% nymph roll within that element. Electrum equals the awarded base card's sale value. Chroma, tokens, upgrades, Marks and free resources are excluded. A dedicated wheel shows all element/zodiac pairs; the approved mapping uses Entropy/Capricorn and Aether/Gemini. The daily receipt, generated fortune text, card, Electrum and concealed pet commit before reveal; reopening preserves the outcome and backward dates cannot reclaim it. Contemporary tutorial and patch-note evidence gives pets a three-non-PvP-battle lifetime and the last creature slot, but does not establish exact award odds. The local policy therefore guarantees a random eligible base creature, displays it as `???`, and applies it only to Campaign and Quickplay. False God prediction remains absent.

LAN remains friendly local play under the application build's ruleset version, with host-authoritative rules and private snapshots. LAN and Quickplay award no economy/progression rewards. Guest disconnect deliberately invokes immediate player death as an administrative forfeit; ordinary resignation retains native timing. Arena is deferred, Top 50 has no source dataset, and internet matchmaking/rankings/account services are out of scope. Custom stats remain supported and visibly identified; original imports are retained.

## Evidence and remaining uncertainty

### Card text, costs and effect-order audit

The [weapon table](https://elementsthegame.fandom.com/wiki/Weapon) and
[price examples](https://elementsthegame.fandom.com/wiki/Card_Price_Formula)
agree with native Chroma costs: Dagger/Dirk are free, Short Sword/Long Sword cost
one random quantum, and Hammer/Morning Star and Short Bow/Crossbow cost two.
The native payment fixtures cover all eight cards, including insufficient and
mixed-element pools. A Chroma element is not a zero-price exemption.

All live spell instances now retain their native Cast effect description, using
live/customized values. The former native instance renderer intentionally hid
spell Cast text; that choice left our hand and detail views without rules.
The [Fire card list](https://elementsthegame.fandom.com/wiki/Card_List/Fire)
specifies Fire Shield/Fire Buckler retaliation as one damage to each attacker;
the local text correction supplies that number. Card previews remove duplicate
stat/max-HP and activation/trait diagnostic headers, while keeping effects and
the separately rendered status summary.

[Purify](https://elementscommunity.org/wiki/Purify) heals at the end of the
opponent's turn. Native fixtures establish that its negative-poison tick precedes
attacks, healing is capped, and Sosa reverses damage/healing. The UI formerly
showed healing immediately but queued attack damage separately, then reconciled
to final HP; this could invent a lethal dip. One ordered health/attack queue now
uses native post-effect HP. The first native lethal event fixes the winner even
if a later committed heal increases that player's HP.

[Dune Scorpion](https://elementscommunity.org/wiki/Dune_Scorpion) starts with zero
attack and needs a damaging hit to inflict
[Neurotoxin](https://elementscommunity.org/wiki/Neurotoxin). Each subsequently
played card adds one poison counter, rather than immediate HP damage; field
activations do not count. The effect survives the source's death and Purify
removes it. Independent fixtures cover those boundaries and every card type;
the player identity now displays the ongoing neurotoxin flag. One historical
detail remains unresolved: the older Neurotoxin page says Adrenaline procs on
first/last hits, while the pinned engine uses its first two; the newer Scorpion
page only specifies one extra counter. The audit preserves the native ordering
pending stronger evidence.

The [integrity runner](tests/run_integrity.py) combines vendor provenance,
independent native fixtures, all 130 deterministic terminal deck replays,
extension smoke checks and isolated Godot contracts. The engine integrity
workflow runs native fixtures/replays for mod changes on push and pull request.
These checks guard specified behavior; they do not prove every possible card
interaction or resolve conflicting historical wiki revisions.

The [importer](tools/import_vanilla.py) checks generated content against a separate checkout at the pinned revision; [vendor validation](native/verify_vendor.py) reverses reviewed patches in memory to verify bundled hashes. Native fixtures independently check supported card interactions, targets/costs, openings, conditional drawing and randomized-seat behavior. [Deterministic replay checks](native/examples/validate_decks.rs) compare actions/state hashes with presentation enabled and disabled; they establish observer neutrality, not historical fidelity by themselves.

Isolated Godot checks exercise catalogue and editor contracts, player legality, collection migration, source-price examples, the quest chain, upgrades, health/mastery/entry payouts, daily Oracle behavior and failure recovery. The [transaction runner](tests/run_transaction_checks.py) interrupts purchases, sales, match/progression settlements, spins and entry refunds at each participant boundary across real process restarts. Multi-process LAN checks cover admission, privacy, timeout/disconnect and the shared lobby-to-postgame lifecycle. See [README verification commands](README.md#verification); these checks write disposable profiles, never personal user data.

Unresolved historical questions include Chimera consuming Aflatoxin-infected ingredients, icon-stripped Readiness wording, Serendipity ordering and the five/seven versus six/eight Flooding threshold. These were not silently changed. Hecate has a sourced correction; Akebono still lacks an authoritative card mapping. Independent wiki comparisons sampled nineteen base/upgraded card pairs, four starters (Entropy, Earth, Fire and Aether), and Eternal Phoenix, Decay and Hecate decks. Remaining printed fields and rosters still need systematic comparison; these samples and executable fixtures do not certify every authored card, deck or interaction. Cross-platform exports, Web support and physical cross-device LAN remain outside the demonstrated coverage; resumable matches are not implemented.

## Layout and later remapping

The classic mirrored fields, equipment/permanent strips and side HP/quanta were informed by this [archived match screenshot](https://3.bp.blogspot.com/-p-uzanP5dRY/VCd78F8MtpI/AAAAAAACFIo/nJl6cr7ADAQ/s1600/Screen%2BShot%2B2014-09-27%2Bat%2B11.09.11%2BPM.png), published with [Game You Should Play: Elements](https://gameyoushouldplay.blogspot.com/2014/09/elements.html). Its artwork is not bundled. Shared Icons controls and mod-specific vertical hands/square tiles follow [ADR 0029](../../docs/architecture/decisions/0029-iconic-elements-classic-presentation.md).

The dormant Icons converter and saved mappings remain intact. Future remapping should compare original cost, element/resource needs, type, stats and ability value together; no hidden conversion retuning is part of this fidelity work.

The [original-client gap audit](audit/ENGINE_GAP_AUDIT.md) provides the full structural/card/ability inventory, demonstrated differences and remaining coverage limits; [opt-in diagnostics](tests/audit_1327/README.md) preserve failing parity evidence without changing the normal suite.

# Original client rule paths and worked transitions

This extends the [reconstruction guide](../ENGINE_RECONSTRUCTION.md). Original evidence is always the SHA-256 and address convention in [ENGINE_EVIDENCE](../ENGINE_EVIDENCE.md). These are independent behavioral summaries, not recovered source. A listed slice does not settle every interaction or caller. The [gap ledger](ENGINE_GAP_AUDIT.md) maps established findings to current code and tests; the [ability inventory](ABILITY_MATRIX.md) accounts for all discovered literal ability/passive names, including unresolved entries.

## Setup, deck, opening hand and ordinary draw

At A(6463485):822–1650, initiation clears sanctuary, initializes resources, clears 23 creature positions and 19 permanent/equipment positions per side, and assigns positions to eight hand entries. Player starting resources come from `power`; opponent resources initialize to zero here. This does not establish how every game mode chose `power`.

At 1665–2037, non-PvP decks receive three passes of full-range random swaps, using `Math.random` independently for each index and each deck. This differs structurally from a seeded Fisher–Yates shuffle. It is not a reason to copy a biased shuffle into a remaster. At 2052–2840 the client initializes locks, seven-card hand counts, silence, sacrifice, poison, Neurotoxin, shield, cloak and other battle state. Default HP is 100; inspected mode overrides include opponent 50, 150, 200 or externally supplied arena HP. It does not reconstruct the historical server's chosen values.

At 2957–3062 a non-PvP eligible pet occupies creature position 23 and its usage count advances; this is a client-side condition, not proof of Oracle award odds. At 3079–3325, the mark occupies permanent position 5. Shield and weapon use positions 4 and 10; 19 positions therefore do not mean 19 freely available ordinary permanents. At 3441–3837 seven cards per side are removed from the end of each deck into hand positions 1–7.

A(6467371):178–1116 multiplies the seven printed costs. If the product is nonzero (all are paid cards), it takes the next seven deck entries, returns the prior seven to the deck, and replaces the hand. This is a single automatic redraw in this action, not repeated redraw-until-free. Current `Game::init_player` implements an analogous one-time branch; exact order of returned/taken cards and short-deck behavior are not fully equivalent merely because existing opening tests pass.

A(96403):24206–24725 (`drawcard`) checks deck exhaustion before scanning for an empty hand slot. If exhausted it requests loss even when the hand is full. If not exhausted and no hand slot is empty, it consumes no card. Ordinary root player draw A(6495612):78–274 and opponent draw A(6480633):249 onward corroborate exhaustion before capacity. Bravery's explicit loops instead require deck count >0 and skip further draws; do not impose one exhaustion policy on every effect.

Worked distinction: empty deck + eight-card hand + `drawcard` requests loss in the original helper, whereas native `drawcore` checks hand capacity first and does nothing. The isolated audit probe reproduces the current result for both seats. This is a confirmed local behavior gap; normal turn reachability and extra-draw callers must be separately tested before a fix.

## Human action transaction, targeting and cancellation

The human hand action B(2631,2,6282876):1988–2192 checks silence and three UI locks, then resources. Spell entry 3670–3729 pays before choosing a target. Targeted categories set the selection object's category/skill and suspend hand rearrangement; for Purify this occurs at 3972–4072. Successful selection entry reaches 14725–15061, stores card/cost/slot/element and applies one Neurotoxin poison immediately when the condition is one.

The target button then applies the selected effect. The inspected own-player Purify target is B(2380,0,5769773):3183–3451. Hence a human with P=-2 and Neurotoxin selecting self-Purify follows -2 → -1 at selection → -3 at resolution, clearing Neurotoxin. Native commits the fully targeted action at once, resolves Purify first and sees no remaining Neurotoxin afterward: -2 → -4. Both are stable, understandable rules; preserving the native result requires an explicit intentional-divergence decision rather than calling it original parity.

Selection cancellation A(6410436):164–546, reached from the cancel button B(2718,0,6406919), refunds the stored resource cost, subtracts one poison if Neurotoxin is still one, restores the card to the first empty hand position, then clears selected card and working state. End-turn B(2815,0,6476242):108–138 requests cancellation if selection is active before requesting discard. These facts close the main cancellation gap; neutral refunds, full-hand restoration failures and nested state changes during selection remain unresolved. Current `match.gd::play/activate` commits only after target validation, so cancellation normally has no simulation mutation to undo.

Creature target buttons first test locks; validity is also represented by which target buttons are exposed by selection timelines. A button's effect branch alone is therefore not a complete legality predicate. The human opponent-creature handler additionally contains a `neuro == 2` redirect (B payload 6330898:1536–1581); no literal assignment of two was found in the indexed scripts. Treat this as an unresolved legacy/unreachable-path candidate, not a second stacking state.

## Expanded attack and defense sequence

A(6268825):1382–11258, mirrored A(6351383), supports this creature-turn sequence locally:

1. Apply Acceleration/Overdrive changes and temporary Divine Shield countdown; clamp base/current attack and health above at 499.
2. Apply signed poison to current health, capped at maximum; save attack. Compute swarm and Singularity changes where applicable.
3. Apply Fiery/regeneration and Adrenaline arithmetic, then mark-dependent weapon bonuses for flying weapons, Sundial, Freedom and frozen/delay suppression/decrement.
4. Resolve psionic/reflection first. These branches apply HP change and set remaining attack to zero, bypassing ordinary hit abilities. Reflection checks are arranged differently between mirrored scripts, but these inspected alternatives are mutually exclusive.
5. Positive non-momentum/non-Freedom attacks may go to Gravity Pull. Vampire heals from the redirected attack; ordinary poison/Neurotoxin does not run because the remaining attack is zeroed.
6. Otherwise apply ordinary shield behavior, HP change, then nonzero hit abilities, including Vampire, venom, deadly venom, Neurotoxin and Scramble.
7. Check lethal creature health/Flooding, then late generator/infest/Devourer effects, restore saved attack, clear Dive, decay Steam, propagate Voodoo and clamp player HP.

There is no early lethal-poison return before the ordinary attack in this action. A creature with one HP, two poison and one attack can attack before death. The isolated current-engine probe agrees. This does not establish every nested callback's ordering.

### Shield conditions in the creature path

| Shield/effect | Inspected original behavior | Anchor in A(6268825) | Native comparison owner / remaining test |
| --- | --- | --- | --- |
| Phaseshift | Positive attack becomes zero | 5524–5624 | Shield skill handling; test remaining-duration boundary. |
| Solar | Gain Light up to min(attack, shield reduction), then reduce attack | 5625–5883 | `skill.rs` solar behavior; test cap and zero attack. |
| Weight | Current creature health >5 zeroes attack | 5884–5975 | `weight`; test exactly 5/6 after poison. |
| Wings | Non-airborne and non-ranged attack zeroed | 5976–6079 | `wings`; test flying weapon and Web. |
| Delay / Ice / Spines | On positive remaining attack: delay1; freeze3 with rand<=0.3; poison+1 with rand<=0.75 | 6080–6475 | `v_slow`, `v_cold`, `v_thorn`; distributions/callback ordering unverified. |
| Firewall | Attacker current health -1 | 6476–6594 | `v_firewall`; compare lethal reaction before hit callbacks. |
| Fog / Dusk | Positive attack zeroed with rand<=0.4 / <=0.5 | 6595–6858 | `evade`; previous guaranteed-dodge test proves gating only. |
| Unholy | Conditional Skeleton transformation and direct deathtrigger call | 6859–7140 | `chaos`/replacement behavior; denominator and pending death require trace. |
| Bones | Positive attack zeroed; one charge removed, shield removed when exhausted | 7141–7377 | `blockwithcharge`; test simultaneous death-generated charges. |
| Dissipation | If sufficient total resources and no Sanctuary, neutral-spend attack amount and zero attack; otherwise remove shield | 7378–7775 | Native spending algorithm differs; audit findings G04/G05. |
| Entropy Dissipation | Spend ceil(attack/3) Entropy if available, else remove shield | 7776–8051 | `dissipation`; test exact affordability. |

Weapon timelines A(6182941) and A(6213786) are separate dispatch paths, not automatically identical to creature attacks. They have different positive-hit gating and a smaller reaction set. A(6213786):2856–3029 performs Flood upkeep before its weapon branch, whereas the corresponding opponent permanent turn handles upkeep near its tail. Global effects of this asymmetry remain unresolved.

### Flooding and late statuses

The creature death predicate uses **one-based position >5** when global Flood is active, excluding Water, Chroma and invulnerable state: A(6268825):9501–9672 and A(6351383):9351–9522. Initial placement sets Flood active in A(6178626):3430–3480 and A(6209685):3241–3291. This supplies direct 1.327 evidence for five safe positions. Native established threshold5 is compared against a zero-based index, preserving six. Its initial threshold7 preserves eight. The existing native test explicitly checks six/eight; it is evidence of current behavior, not parity. The sixth-slot audit probe fails on both seats. Initial grace and upkeep interruption need further tracing before choosing the full fix.

At A(6259671):694–827, Phoenix first sets resurrection mode2; Aflatoxin (`mythosis`) subsequently overwrites it with mode1, except Cell identities. The death frame A(6149751):411–750 selects the corresponding replacement before invoking deathtrigger. Current Cell replacement before Phoenix's vacancy check agrees for the tested collision. Full simultaneous-death and replacement readiness remain unresolved.

## Ability arithmetic and transitions

The table names **verified local effect slices**, with no claim that every ability's target admission, variant or caller is complete. Current matching ability expressions and lexical test candidates are in [ABILITY_MATRIX](ABILITY_MATRIX.md). Unless a gap or diagnostic is explicitly named, full comparison status remains unresolved.

`HC` below means human own-creature target button B(2617,2,6247382); `HS` means human hand button B(2631,2,6282876); `CA` means A(96403), opponent creature-activation helper. These abbreviations retain stable addresses.

| Ability family | Independently summarized local transition | Evidence | Smallest regression |
| --- | --- | --- | --- |
| Chaos Seed / Chaos Power | Select one of 12 listed targeted effects; Power independently adds 1–5 attack and health | HC:1802–2228 | Controlled draws, each outcome, current/base stats, immunity. |
| Aflatoxin / Liquid Shadow | Aflatoxin sets replacement state and adds1, then falls into Infect for another1. Liquid Shadow replaces ability with Vampire, clears activation cost and falls into Infect | HC:2254–2411,3238–3306 | +2 poison versus +1, ability loss and replacement. |
| Butterfly / Mitosis / Acceleration / Overdrive | Replace ability/cost metadata; Mitosis activation cost derives from printed card cost; acceleration +2/-1 each turn, overdrive +3/-1 | HC:2437–2965; A(6268825):1382–1512 | Existing statuses/ability replacement and lethal tick. |
| Readiness | Activation cost zero; eligible Time creature with no freeze/delay and no exhausted readiness can activate | HC:2991–3187 | Once-per-state and already-used cases; compare native `v_readiness`. |
| Purify / Web | Purify min(P,0)-2 and clear Aflatoxin; Web removes airborne flag | HC:3332–3557 | Negative poison and Freedom eligibility. |
| Immolate / Cremation | Remove own target; except Singularity, gain1 in eleven elements and6/8 Fire | HC:3608–3994 | Singularity exclusion, caps and death-trigger timing. |
| Devour | Remove target, add1 base/current attack/health to eater; poisonous target adds1 poison to eater | HC:4020–4392; CA:7621–7978 | Strict target-size boundary and poisonous victim. |
| Endow | Add target base attack and2 health, copy skill/cost/passive and momentum where present | HC:4418–4959; CA:7992–8577 | Buffed versus printed attack, fields not copied, weapon-only variant. |
| Lightning / Sniper / Shockwave | Damage5 /3 /4; frozen Shockwave target is removed instead | HC:4985–5503 | Lethal overkill, frozen0/1, reflection on player targets. |
| Fire Bolt / Ice Bolt / Drain Life | Scale from resource pool plus remembered cost on human path: 3/2/2 times (floor(Q/10)+1). Drain Life caps drain at target current HP before healing | HC:5529–6261 | Pre-/post-payment threshold9/10, negative HP, AI cost timing. |
| Freeze / Congeal | Set frozen3 /4; overwrite rather than add at this target handler | HC:6329–6477 | Existing freeze duration and upgraded variants. |
| Lobotomize | Clear visible status/skill, readiness flag and momentum, remove activation metadata | HC:6503–6645 | Preserve unrelated poison/Adrenaline; native flags separately checked. |
| Parallel Universe | First empty creature position gets identity and copy marker/source slot, then initialization | HC:6671–6991 | Deferred copy field set, occupied/dead pending slots. |
| Holy Light | Death/Darkness creature takes10, other wounded creature heals10 up to max | HC:7017–7338 | Element versus native nocturnal flag, mutations and player targets. |
| Momentum / Adrenaline / Blessing | Momentum flag plus1/+1; Adrenaline flag; Blessing +3/+3 current/base | HC:7364–7869 | Repeat application, ability label preservation and throttle. |
| Rage / Berserk / Antimatter | +5 or +6 attack and matching current-health damage; Antimatter negates base/current attack | HC:7895–8354 | Lethal damage and double negation. |
| Heal / Armor / Heavy Armor | Heal5 capped; +3/+3 or +6/+6 current/max health | HC:8380–8830 | Undamaged/overdamaged creature, poison healing. |
| Petrify / Guard | Petrify delay6 and +20 health; Guard adds delay1 and applies guard damage to non-airborne target | HC:8856–9263 | Airborne, negative attack and source delay. |
| Reverse Time | Mummy becomes Pharaoh; undead gets random creature; ordinary target returns identity to deck and clears existence to avoid ordinary death | HC:9289–9676 | Voodoo signed poison, upgraded identity and no death triggers. |
| Immortality / Wisdom | Immortality sets invulnerable and clears freeze; Wisdom adds4 attack and changes immortal1 to2 | HC:9702–9967 | Psionic conversion and reflection. |
| Gravity Pull / Fractal | Set redirect position; Fractal empties Aether and fills vacant hand positions with target identity | HC:9993–10393 | Existing redirect, full hand, duplicate state versus fresh identity. |
| Nightmare | If no Sanctuary, fill opposing empty hand entries, deal2 per added card and heal caster accordingly | HC:10419–10975 | Zero slots, Obsession markers and sacrifice. |
| Mutation / Improve | Human mutation: <0.1 kill, [0.1,0.6) Abomination, otherwise random creature with mutation marker; Improve forces random-creature route | HC:11175–11645 | Distribution is 10/50/40; native uses different random intervals with same proportions. Not same-seed parity. |
| Catapult | Remove target; damage ceil(100H/(100+H) × (1+0.5 ceil(frozen/10))); transfer positive poison | HC:11671–12147 | H1–499 unfrozen/ordinary frozen arithmetic agrees with native integer formula; death/reflect/freeze transfer ordering unresolved. |
| Heal spell / Divinity | Heal20; maxHP and HP +16, or +24 with Light mark, base/upgraded same amount | HS:4779–5442 | Maximum cap and sacrifice inversion. |
| Soul Catch / Boneyard / Scavenger / Bones | Local death helper ordering and eligibility in reconstruction guide | A(96403):16214–18484 | Multi-death, slot vacancies, base/upgraded Soul Catch. |
| Sacrifice | Temporarily clear sacrifice, damage48/40, clear all resources except Death, then restore prior duration+2 | HS:5456–5856 | Recast while active and lethal payment before duration reset. |
| Bravery | Opponent draws up to2, or3 under Fire mark, bounded by slots/deck/Sanctuary; caster draws corresponding count | HS:5870–6882 | Exhaustion skip versus ordinary draw loss, full opposing hand. |
| Serendipity | Replace spell with up to3 random cards, first constrained to Entropy, upgraded spell upgrades generated identities; bounded retry loop | HS:6896–7666 | Full hand, first constraint, candidate list and rarity. |
| Stone Skin / Miracle | MaxHP/HP gain from Earth pool capped75; Miracle sets HP=max-1 (or1 under sacrifice) and clears Light | HS:7680–8121 | Numeric versus visible HP, max cap and quanta feedback. |
| Nova / Supernova | Add1 /2 per element, track repeated use; overflow use becomes Singularity via later card transformation | HS:8135–8570,13374–13507 | Third Nova/second Supernova, full creature board. |
| Black Hole | Drain up to3 of each opposing element absent Sanctuary; heal by amount drained | HS:8584–9099; CA:11499–12041 | Caps, sacrifice, all12 elements and protected opponent. |
| Poison / Deadly Poison / Plague | Player poison +2/+3; Plague adds1 to vulnerable opposing creatures and decloaks | HS:9507–9649,12748–12963 | Sanctuary and invisible/immaterial targets. |
| Storm / Dry / Rain of Fire | Storm2 to vulnerable enemies; Dry1 to both sides or upgraded2 to enemy, counting generated Water; Rain of Fire dispatches creature effects | HS:9663–10909,11444–11627 | Reactions between targets and actual health-loss versus nominal gain. |
| Chimera | Sum friendly current health/attack, clear their existence and place resulting identity at first slot | HS:10974–11430 | No normal death triggers, negative stats and empty field. |
| Blitz / Pandemonium / Luciferin | Blitz doubles airborne current attack and empties Air; Pandemonium marks targets and dispatches random effects; Luciferin heals10 and grants Light to eligible skill-less creatures | HS:11641–12734 | Mass iteration/death order and target side asymmetries. |
| Hasten / Duality / Precognition | Draw own card / copy opposing deck top / reveal and draw, with caller-specific deck/hand guards | CA:3833–4571,12355–12668; HS:12977–13351 | Empty opposing deck, full hand, lock/refund. |
| Burrow / Unburrow | Invulnerable marker, halve attack with Nightfall adjustment; unburrow doubles and restores skill/cost | CA:6374–6999 | Odd/negative attack, repeated transitions and mark buffs. |
| Infect / Infection / Fake Death | Human Infect removes its source before target completion; AI removes it only after successful autotarget; Infection does not; Fake Death directly calls death helper | CA:7013–7318 | Success/cancel distinction and source identity argument. |
| Photosynthesis / Deja Vu | Photosynthesis adds2 Life and can restore activation; Deja Vu removes ability and schedules a copy in first empty slot | CA:8716–9211 | Zero-cost abuse policy, copy readiness and full field. |
| Hatch / Dive / Growth / Ablaze / Steam | Hatch random creature with upgrade, possible clone path; Dive doubles current attack; Growth +2/+2; Ablaze +2 attack; Steam +5 current attack | CA:9225–10249 | Candidate list, reactivation, decay and copied modifiers. |
| Lycanthropy / Stone Form / Evolve / Rebirth | +5/+5 or +20 health and remove ability; Evolve to409, Rebirth to612, retaining upgrade offset | CA:10263–11485 | Initialization clears/preserves statuses, death replacement. |
| Queen / Scarab / Mitosis | Spawn908 /1010 /same base identity in first empty slot, with source upgrade | CA:10691–11080 | Fresh token state, full field and readiness. |
| Unstable Gas / Accretion | Place permanent910 in free slot; Accretion destroys target, adds15 health, above45 removes source and awards Black Hole if hand room | CA:12682–12858,13775–14277 | Full hand, threshold45/46, target rejection. |
| Pillar / Pendulum / Gratitude / Void / Sanctuary / Empathy / Hope | Permanent turn: per-stack resources, alternating element, 3/5 healing, maxHP reduction2/3, heal4, heal per creature, shield based on Light-generators | A(6182941):825–2690; A(6213786) | Stack counts, upkeep, ordering against creature deaths and caps. |
| Freedom / Nightfall / Eclipse / cloak and passive recalculation | Present in definition/dispatch inventory; sprite 2812 monitor and idle paths update shared state | A(6472071) and creature idle blocks | Still unresolved full recomputation cadence, stacking and interleaving; do not substitute native callbacks. |
| Shard Integrity / generated Golem | Consumes shard identities/counts and constructs dynamic stats/skills | HS:13622–14315; A(96403):22561–24205 plus creature initialization | Recipe and precedence are expanded below; mixed-copy persistence and queued placement remain unresolved. |

## Ice Bolt contradiction and probability

Raw HC:5616–5676 and opponent target B(2673,2,6330898):5427–5636 compute `round(rand + 0.05 × damage)`. At damage2, a uniform non-PvP random input gives a freeze candidate at r>=0.4 (about60%). Native `v_icebolt` uses a seven-of-twenty threshold at that tier (35%). These probabilities assume uniform RNG inputs; PvP's seed windows are a separate model.

HC:6329–6451 accepts candidate>=1 and sets frozen3, with Congeal alone changing it to4. The opponent target handler at 6052–6201 checks candidate==1 instead. At high damage, rounding can yield2, so the original target handlers disagree. This is a probable original edge bug/decision, not a mandate to preserve target-side asymmetry. Native upgraded Ice Lance sets4; the own-creature high-resource diagnostic deterministically exposes 4 versus original3 without needing an original runtime or probabilistic test.

## Terminal and presentation boundary

HP helpers request win/lose immediately, and A(6470006):1902–2023 can request both in sequence. Result entry actions A(6497727) and A(6505647) also stop a reader and interact with PvP/reporting paths. No static proof here determines which scheduled callbacks finish, whether later jumps supersede earlier ones, or which outcome wins a simultaneous terminal collision. Native `die` stores the first winner permanently. Treat this as a high-impact unresolved semantic boundary, not a confirmed equivalent.

Poison/cure and quanta dispatch are established in the reconstruction guide. Creature hits additionally choose hit sound labels from attack magnitude (A(6268825):8294–8421), with negative attacks choosing heal. Original animations can execute rules (death frame, delayed initialization), while native observations are intended to be cosmetic. Reconstruct semantic events explicitly; do not bind remastered simulation correctness to audio duration. Responsive layout and result-tail delay still need profiling, not further static guesses.

## Integrity, generated Golem and copying

The human hand transaction B(2631,2,6282876):13622–14315 clears the twelve shard counters and an upgrade counter, scans all eight hand slots for the twelve base shard identities and their upgraded variants, consumes matches, then changes the selected card into the corresponding Golem. The selected Integrity participates in this tally before conversion. Creature initialization A(6261394):2504–6035 applies the recipe; the mirrored A(6344110):2510–6041 has the same weights and assignment sequence using the opposing recipe object.

| Shard element | Attack contribution | Maximum/current health contribution |
| --- | --- | --- |
| Gravity | 0 | 6 |
| Earth (including Integrity) | 1 | 4 |
| Fire | 3 | 0 |
| Each other element | 2 | 2 |
| Each upgraded shard, additional | 1 | 1 |

The active ability is selected by **ordered overwriting**, not by the largest shard count. Evaluate the rows below in order and entries within each row left to right. Each satisfied threshold assigns the named active skill and its cost unless marked as a separate flag/passive. A later active assignment replaces an earlier one. Costs use Earth; “free” denotes a passive/hit skill with no activation cost, not an unrestricted zero-cost cast.

| Minimum count | Ordered assignments (element: skill, cost) |
| --- | --- |
| Default | Earth count >= 0: Burrow, 1 |
| 1 | Entropy: Dead/Alive, 1; Death: Infection, 1; Life: Growth, 2; Light: creature Heal, 1; Air: airborne flag; Darkness: Devourer passive |
| 2 | Earth: Stone Form, 1; Entropy: Mutation, 2; Death: Scavenger, free; Gravity: momentum flag; Life: Adrenaline flag; Fire: Ablaze, 1; Water: Steam, 2; Air: Queen, 2; Time: Scarab, 2; Darkness: Voodoo replaces Devourer passive; Aether: immortal flag |
| 3 | Entropy: Paradox, 2; Fire: Fiery, free; Light: Endow, 2; Air: Sniper, 2; Time: Deja Vu, 4; Darkness: Vampire, free; Aether: Lobotomize, 2 |
| 4 | Earth: Guard, 1; Entropy: Improve, 2; Death: Venom, free; Water: Freeze, 3; Air: Dive, 2; Time: Neurotoxin, free |
| 5 | Entropy: Scramble, free; Death: Aflatoxin, 2; Gravity: Devour, 3; Life: Adrenaline active, 2; Fire: Destroy, 3; Darkness: Liquid Shadow, 2 |
| 6 | Earth: Petrify, 2; Entropy: Antimatter, 4; Death: Deadly Venom, free; Gravity: Black Hole, 4; Life: Mitosis, 4; Fire: Rage, 2; Water: Nymph, 4; Light: Luciferin, 4; Air: Unstable Gas, 2; Time: Precognition, 2; Darkness: Steal, 3; Aether: literal `immortal`, 2 (dispatch spelling remains unresolved) |

Worked examples: base Integrity alone gives 1/4 with Burrow. Integrity plus one base Light shard gives 3/6 with creature Heal, because Light's one-shard assignment overwrites default Burrow. Creature Heal is the targeted +5 capped-health branch at HC:8380–8532; the native semantic counterpart is Original `mend`, not `v_heal` (which heals the owner by 20). These are static initialization expectations; subsequent monitor/timeline changes are not covered by the examples.

Current `v_integrity` has several distinct problems. Its shard admission uses the Open-code `etg::ShardList`, so an Original Light shard remains in hand in both-seat diagnostics. Its stored initial recipe is 4/1 rather than 1/4. Its selector uses the largest count with first-element tie priority rather than the ordered assignments above. Finally, the Original Golem catalogue row lacks the play hook that would apply the stored recipe: the placed creature is actually 0/0 with no activation. Fixing only that hook would expose the recipe and selector discrepancies; it would not establish parity. Correction: the baseline Light entry selected `mend`, but omitted its activation-cost match. The permanent implementation test verifies creature Heal5 for one Earth.

Copy initialization at A(6261394):1392–2079 copies current/base stats and many statuses. The own-copy branch includes `mythosis`; the enemy-copy branch omits that assignment and uses a different stored identity field. The continuation confirms this as an own-owner versus opposing-owner distinction in both destination timelines, with an already reset vacant slot; native both-seat copy diagnostics disagree for opposing copies. Whether it is deliberate remains a decision. Do not infer complete cloning semantics from a list of copied fields.

## Shared monitor semantics

A(6472071) scans the nineteen permanent positions on both sides for Nightfall/Eclipse and Flooding, updates the shared bonus, and removes prior Nightfall bonuses when their source disappears. Removal can invoke creature death. It also advances pending Pandemonium and Serendipity work and recomputes Freedom from per-stack contributions of 0.25. This gives a recomputation owner and important dependency edges; it does not establish exactly when each idle/timeline observer runs relative to attacks and replacements. A synchronous remaster needs explicit recomputation points and regression traces rather than relying on animation frames.

The [static continuation](STATIC_CONTINUATION.md) owns the expanded targeting/cancellation, neutral tail, mirrored copy fields, Eclipse contradiction and death/sound sequence. It supersedes earlier unresolved labels for those specific local paths, while retaining scheduling and caller limits.

See [IMPLEMENTATION_1327](IMPLEMENTATION_1327.md) for the current fixed slices and explicitly retained policy boundaries; native failures described above are pre-fix observations.

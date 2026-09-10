# Icons TCG Turns and Combat

## Turn contract

Turns follow DRAW → PLAY → END. PLAY permits spawning, attacking, equipping, specials, and paid draws in any legal order until the player ends the turn. A turn auto-ends whenever no legal combat action, affordable hand card with a legal destination, or legal paid draw remains. The same shared availability query drives Quickplay, Campaign, LAN host, and LAN guest behavior.

Every match owns a validated `TCGMatchRules` snapshot. The core preset lives at
`icons_tcg/data/match_rules/default.tres`; Campaign and new matches read that preset, Quickplay and
the LAN host can edit a copy before starting, and the simulator accepts `--rules=PATH`. LAN sends a
plain dictionary form in the host's match config, then the authoritative engine reconstructs it.
Developer Tools exposes **Save as Core Default** in the editor; ordinary players only change the
current match.

During PLAY, the hand panel offers a neutral card-shaped DRAW action immediately beside its SP/HIDE
plate (the Deck popup mirrors it). The core rule buys one card: the first extra draw each turn costs
1 SP, then 2, 3, and so on, resetting at the next turn. `cards_per_paid_draw` and
`paid_draw_sp_cost` set the card count and starting price; a zero card count disables the action. A
purchase is legal only on that side's turn while its hand has room and its deck contains a card.
LAN hosts validate both the purchase and its current progressive price authoritatively.

The standard preset draws one card per turn (up to the seven-card hand limit). Effects can queue
additional draws through `TCGMatchManager.grant_additional_draws`; no shipped keyword calls it yet.
Creature SHD restores incrementally at owner upkeep: none in ATTACK stance and 50% of effective
maximum in DEFENSE, rounded up and capped without recreating spent overshield. Base HP regeneration
is zero in both stances. All four stance/pool rates are independent match settings. Mid-turn stance
changes never recharge SHD; they preserve the pool's percentage against the new stance maximum,
rounded up (2/5 becomes 3/7), while retaining the exact pre-rounding ratio across consecutive flips.

At DRAW, the active side adds the match rule's base spawn points (3 in the core preset) plus bonuses to its indefinitely persistent bank;
SP_DRAIN reduces that turn's new base income rather than deleting previously banked points.
Spawning creatures take normal damage. The targeting rule still makes spawning Icons directly
untargetable and spawning Minions targetable.

The production match manager owns these rules in every local, AI, and host-authoritative match;
the simulator invokes that same manager without alternate economy flags. Conscription grants +1 SP
immediately and +1 at each of the caster's next two refreshes; overlapping casts stack.

Card-class price auras are also snapshotted at the owner turn boundary. Recycler Julia's DEFENSE
ability reduces Gear costs by 1 SP for that whole turn, so current 0/1-SP Gear is free; beginning
the turn in ATTACK grants no reduction. Mid-turn stance changes do not rewrite the snapshot, and
multiple carriers stack. The authoritative match-aware price is shared by UI, AI, and LAN actions.

When the undefended-player preview is open, END resolves only the attackers still toggled on and then enters END immediately, even when spawn points or deliberately banked attacks remain. Toggling a creature off is authoritative; END never adds it back to the volley.

Combat readiness, stance behavior, hand limits, direct attacks, targeting, and preview behavior are owned by the match engine and board-state contracts in `icons_tcg/`.

Direct face screening is row-aware and targetability-aware: a targetable front-row creature blocks
while spawning or awake, and a targetable back-row creature blocks only once awake. A creature
protected by UNTARGETABLE, stealth, or spawn protection cannot also protect its player square.
`TCGBoardState.has_face_blocker()` is the shared predicate for local play, AI, and multiplayer
validation/presentation.

## Combat contract

Use the shared combat documents for durable resolution rules:

- [damage matrix](../../systems/combat/damage.md)
- [elemental matrix](../../systems/combat/elements.md)

Changes to attack order, targeting, damage resolution, effects, or keyword activation require tracing the relevant match-manager and resolver code paths, then using the narrowest matching verification tool.

## Legacy bridge

The detailed current reference remains [../../ICONS_AND_MINIONS.md](../../ICONS_AND_MINIONS.md), especially its Turn Structure, Targeting, Combat Damage Pipeline, and Keyword Reference sections.

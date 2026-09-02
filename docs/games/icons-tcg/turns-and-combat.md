# Icons TCG Turns and Combat

## Turn contract

Turns follow DRAW → PLAY → END. PLAY permits spawning, attacking, equipping, and specials in any legal order until the player ends the turn. A turn only auto-ends when no attack or affordable spawn action remains.

Combat readiness, stance behavior, hand limits, direct attacks, targeting, and preview behavior are owned by the match engine and board-state contracts in `icons_tcg/`.

## Combat contract

Use the shared combat documents for durable resolution rules:

- [damage matrix](../../systems/combat/damage.md)
- [elemental matrix](../../systems/combat/elements.md)

Changes to attack order, targeting, damage resolution, effects, or keyword activation require tracing the relevant match-manager and resolver code paths, then using the narrowest matching verification tool.

## Legacy bridge

The detailed current reference remains [../../ICONS_AND_MINIONS.md](../../ICONS_AND_MINIONS.md), especially its Turn Structure, Targeting, Combat Damage Pipeline, and Keyword Reference sections.

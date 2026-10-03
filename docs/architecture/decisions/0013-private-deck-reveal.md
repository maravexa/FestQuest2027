# ADR 0013: Private deck reveal

Status: accepted

Date: 2026-10-02

Executive Rachel's authored on-play ability reveals the enemy deck's top card. Authored card descriptions define intended behavior; missing implementation must not be hidden by weakening a test or rewriting the description.

The authoritative board records the currently revealed card for the ability's controller. This is knowledge of that card, not ongoing access to every subsequent draw. Drawing or shuffling clears it; a changed top card is not exposed automatically. The effect never moves the card.

Per-recipient snapshots include this knowledge only in the controlling player's own side view. Opponents and spectators receive no private reveal. The optional field defaults to no reveal for older views/replays. Deck information UI reads this recipient-filtered state, and shared combat events do not contain the revealed identity.

Platform identity in LAN menus is separate, public, informational metadata. It does not change gameplay compatibility checks or expose device identifiers.

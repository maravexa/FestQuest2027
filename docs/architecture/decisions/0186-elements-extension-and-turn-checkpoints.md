# ADR 0186: Shared Elements progression and turn checkpoints

Status: Accepted. Date: 2026-11-11.

S25 is optional Elements content. New play uses Classic placement, ability
controls, normal one-quanta mark income, campaign posters, the common Electrum account, score history and daily
Oracle. This supersedes the separate economy and UI decisions in ADR 0182 and
0185. Retained native artifacts and exact recovery readers remain available for
existing runs; this is a compatibility boundary, not a second product UI.

Migrate existing S25 balance, transaction receipts and score into the common
Elements account exactly once in an atomic profile transaction. Preserve source
receipts, cards, decks and old history. New season rewards update common score.
Oracle uses its existing daily receipt, pet and vision rules, with enabled S25
base cards added to its card reward pool. Disabled content remains readable in
an existing fortune and owned collection. No second daily spin or wallet.

Production IconsTCG recovery records one human-play checkpoint per turn after
upkeep and opponent work, plus explicit save/exit/background and terminal
barriers. Ordinary selection/play/attack performs no synchronous journal snapshot
or detached replay. Existing journal saves remain readable; the legacy command
journal path remains opt-in for compatibility and diagnostic checks. This
supersedes the default every-command production cadence in ADR 0146. An abrupt
process loss may roll back progress since the last turn checkpoint, as requested.
Explicit save failures retain the last durable checkpoint and existing retry UI.

# ADR 0011: TCG match randomness and prediction

Status: accepted

Date: 2026-10-01

## Context

The approved TCG audit remediation covers global match randomness, duplicated UI/AI combat prediction and incorrect ward previews. Global rolls let unrelated UI or a second match change an engine's subsequent outcomes. Independently maintained preview branches had the same false-lethal defect.

## Decision

- Each authoritative `TCGBoardState` owns a `RandomNumberGenerator`. Match setup seeds it when an explicit nonzero seed is supplied; otherwise the board randomizes its own stream.
- Match coin flips, deck shuffles and committed effects use that stream. Board insertion binds cards and equipment; commit boundaries also bind their participants. Shared card/effect code keeps a global fallback only for unbound instances used by other games and standalone tools.
- AI derives independent streams from the actual match seed and seat. Prediction consumes no match or AI randomness.
- A shared pure direct-hit outcome supplies UI and AI adapters. Production resolution remains the independent source for regression expectations. Retaliation retains separate damage identities and probabilities for Parry and wards.
- The host remains authoritative; guests receive views. Display codecs, saved keys, network action names and enum values retain their compatibility contracts.

## Consequences

Seeds reproduce the current source/data/engine baseline, not a permanent cross-version match. This transition and corrected AI scoring invalidate comparisons against older balance runs; regenerate both sides of an experiment with the same implementation. Existing presentation replays remain snapshots and do not require the old random stream.

Randomness isolation does not make shared board references thread-safe. AI workers must still avoid concurrent mutations. Tests cover independent/interleaved streams, prediction purity and committed outcomes; broader statistical balance and platform exports remain separate verification tasks.

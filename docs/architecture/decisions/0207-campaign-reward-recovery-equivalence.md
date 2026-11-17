# ADR 0207: Campaign reward extraction recovery equivalence

Status: Accepted

## Decision

The extraction under [ADR 0206](0206-shared-mini-game-menus-and-rewards.md) preserves
TCG reward probabilities, deterministic seed/RNG ordering, frozen outcomes, receipt
identities and match rules. Elements changes only its timing-profile lookup; its
Electrum account, loot selection, native catalogue/build identity and settlement
remain independent.

Install exact implementation aliases through the existing recovery compatibility
policy. The source-controlled policy is the owner of the digest pairs; unknown or
changed implementations still fail closed. Add shared core reward policy,
resolver and reel timing to the TCG source fingerprint so future changes cannot
silently inherit this equivalence. Do not change the existing balance identity.

## Evidence

Five hundred seeded plans agree with the detached pre-extraction resolver. Old-code
TCG and Elements checkpoints restore under the extracted implementation and produce
the same next randomized action. New checkpoint/recovery, championship and batch
restart checks also pass. This does not permit a balance change to use the alias.

TD's new frozen plans use the existing profile document and profile transaction
journal. Historical consumed/unclaimed flags remain intact; missing opponent
context does not create new rewards. [ADR 0020](0020-td-rewards-and-content-eligibility.md)
remains historical evidence; ADR 0206 supersedes its discard-on-close provisions.

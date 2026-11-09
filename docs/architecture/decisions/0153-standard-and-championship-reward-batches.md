# ADR 0153: Standard and championship reward batches

Status: implemented; supersedes the standard/tournament exclusion in ADR 0152

Date: 2026-11-08

## Decision

Standard results that do not have an active-engine recovery session, including local tournament
results, use `tcg_postmatch_batch.gd`. Before showing results, persist a compact, profile-bound
pending reward plan with a stable identity, frozen spin outcomes and the measured result inputs.
Advance the live tournament bracket in memory for presentation; defer its profile statistics,
championship count, currency and reel acquisitions until the completion boundary.

The existing recoverable profile journal commits progression, currency, inventory, skins and the
result receipt together. Spins only advance the in-memory presentation cursor. Background and
exit flush the revealed subset; restart reads the committed cursor and reuses the same remaining
plan. Failed transactions preserve the plan and block normal dismissal. Retiring the pending
plan after settlement is idempotent: the result receipt prevents another payout even if retirement
is interrupted. The real menu exposes Finish Rewards and prevents a new match replacing a plan.

Tournament reward tables, ten spins, the advertised Exotic Icon guarantee and the Losers-bracket
coin flip retain their existing policies. Reward RNG is independent of gameplay RNG and frozen
once. Intermediate results award no championship currency/reels and commit ordinary statistics
on exit. Full active-match/bracket recovery remains a separate, paused acceptance item; this
contract protects the finished result entitlement.

`championship_rewards` exercises a real bracket result, standard results, interrupted final writes,
two-process recovery through the actual menu/results screen, partial background settlement,
exact payouts/counts, deterministic guarantees and duplicate completion. Existing campaign,
settlement, tournament and Android feedback checks remain relevant. Physical Android acceptance
remains separate from headless and packaged Linux checks.

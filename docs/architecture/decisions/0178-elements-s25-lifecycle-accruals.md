# ADR 0178: S25 lifecycle accruals and captured turn boundaries

Status: Accepted. Date: 2026-11-11. Supersedes the live Empress recruit-pricing
clause of ADR0173; all other source-profile contracts remain.

## Decision

Capture Recruit Imperial, Recruit Skeleton and later Gear discount scopes at the
start of the owner's turn, before wake/upkeep damage. Use that snapshot until
next owner start, regardless of subsequent death or stance change. Restless
quotes use that body price plus one. Gear scope is reserved, not yet admitted.

Bonus shield is an eroding buffer consumed before repeating native base armor,
never refilled at upkeep. True damage bypasses both. Real completed deaths,
after predeath veto, grant both-side Bone Armour and friendly Feral Vengeance;
hand discards and duplicate death calls do not. Feral uses the existing one-turn
buff contract. Primary kills pay only once, after retaliation and actual grave
admission, to a surviving actor. Bloodlust belongs to the card identity and
survives Recall/death/raise; transient growth, shield and action buffers do not.

Leech restores a fixed authored amount once per positive damaging hit against a
non-Undead victim, including shield hits. Fully ward-converted hits do not pay.
Reaper restores even its own Undead carrier. Only nominal healing beyond missing
printed HP becomes overheal: Fire-blocked missing-HP restoration is not reissued
as growth. This corrects a narrow source Reaper helper inconsistency.

Transmutation Ward converts incoming damage before shields/armor, for Living
carriers only, through source maximum-heal/growth behavior. It applies to ordinary
and true damage without recursion or duplicate conversion. Runtime Undead
conversion clears Poison and Sanguine pips, without editing authored definitions.

Herdstrike captures the HP term at first attack. Damage changes displayed live
speed, but cannot shrink that turn's committed HP term or grant extra actions
past the native 100-action cap. Stance changes and owner start clear the capture.
Take Root banks only available unspent actions, before stun decay; Multiply banks
a whole unacted DEF turn and pays its fixed amount once next owner upkeep.
Individual passive growth precedes team Mending. Native automatic END holds DEF
banking bodies; manual attacks remain available and consume the same ledger.
That automatic hold is an explicit adaptation of source manual combat.

## Verification

Native cases cover snapshots through death/stance/upkeep, eroding shield/true
damage, all life types, Fire suppression, primary kill ordering, permanent versus
transient reset, Herd cap/budget, partial and whole turn banking, COW and
observation/RNG parity. Source/native goldens compare actual first-hit Witch
ward HP/growth in both stances; repeated base armor differs intentionally from
the source shield pool. Preview resolves on a clone and leaves complete state
unchanged. See [evidence](../../audit/2026-11-11-elements-s25-lifecycle.md).
Original installed binaries, protected recovery inputs and saves remain intact.
The partial season remains unavailable to players.

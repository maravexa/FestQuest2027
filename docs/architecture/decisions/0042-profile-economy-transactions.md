# 0042: Recoverable profile economy transactions

Status: accepted

Currency, mod collections, reward receipts and mod achievement progress are separate
documents. Atomic replacement of each document alone cannot commit an exchange.

The shared profile JSON helper writes a journal containing complete document
after-images before replacing any participant. Recovery repeats every replacement,
then removes the journal. Currency transaction identities are persisted in the
same after-image as the balance. Retrying a committed identity is a no-op. Existing
currency fields and mod save formats remain compatible; transaction metadata is
additive. Reward receipts and achievement event progress commit with currency.

Entry fees are special: their currency-only journal includes a refund image. If
the synchronous fee commit fails or is interrupted, recovery restores the pre-fee
balance and transaction identities. The menu starts play only after a successful
fee commit. A crash after the successful commit is ordinary match abandonment;
matches are not resumable and their completed entry fee remains paid.

Participating services recover before reading or mutating and refuse malformed
documents without overwriting them. A failed replay blocks further participating
writes until storage is repaired. Transactions are synchronous in one game process;
concurrent processes sharing a profile are unsupported. Flush and atomic rename
cover process interruption, not a guarantee against power loss or filesystem damage
(Godot does not expose directory fsync here). Unplayed reward spins retain their
existing abandonment policy.

Journals checksum normalized JSON before/after images and retain replacement order.
Recovery accepts a participant only if it still equals its recorded before or after
image, so unrelated edits or damage cannot be silently overwritten by a pending
transaction. In-process recovery revisions refresh cached currency after another
participating service replays a journal.

Verification: `python3 mods/iconic_elements/tests/run_transaction_checks.py` uses
separate Godot processes and isolated XDG directories for all twelve replacement
boundaries across purchases, sales, reward/achievement settlement and entry fees.
The existing mod achievement fixture checks that malformed progress blocks writes
while valid legacy unlocks remain readable; valid legacy saves still migrate.

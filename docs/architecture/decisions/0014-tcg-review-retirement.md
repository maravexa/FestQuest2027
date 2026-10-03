# ADR 0014: Retire completed TCG review material

Status: accepted

Date: 2026-10-02

The user completed review and authorized deletion of the old TCG documentation. This supersedes the temporary archive/staging retention portions of [ADR 0010](0010-tcg-canonical-context-and-review-archive.md).

Remove the root TCG review archive, `proposed_docs/`, retired TCG-only documents in `docs/archive/`, and the completed TCG remediation report. Current guidance remains in `docs/games/icons-tcg/`, its shared contracts, and the neutral entry points. Remove links and tooling modes that require the retired copies. Other-game records, licenses, attribution, accepted decisions and release history retain their ownership.

Do not recreate historical prompt or tuning narratives as mandatory context. Current authored cards and descriptions define intended card behavior; code and tests establish whether it is implemented. Future discrepancies are concrete findings, not permission to treat obsolete test expectations as game rules.

Balance sweeps are handled independently and are not an outstanding item in this audit.

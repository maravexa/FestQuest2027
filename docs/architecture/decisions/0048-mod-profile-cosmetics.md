# ADR 0048: Mod-owned shared profile cosmetics

Status: accepted

Date: 2026-10-06

## Decision

Enabled TCG mods may register profile-picture and banner providers with `ProfileMgr`. Provider
picture ids use an `external:<provider>:<local id>` namespace and resolve through the provider;
they are not inserted into the core `CardDatabase`. Banner providers supply their display palette
and an unlock predicate while the shared manager continues to own selection, persistence and
unlock announcements.

Iconic Elements registers owned Original card art as shared profile pictures and twelve elemental
banners. Its collection service evaluates collection achievements and banner eligibility at the
same persisted mutation boundaries as purchases, grants and upgrades. Upgraded cards continue to
satisfy their base family for collector banners, so upgrading does not revoke an earned cosmetic.

## Related

- [Mod achievements](0039-mod-achievements.md)
- [Shared mod presentation APIs](0045-shared-mod-presentation-apis.md)
- [TCG presentation and input](../../games/icons-tcg/presentation-and-input.md)

# ADR 0078: TCG ruleset host providers

Status: accepted

Date: 2026-10-09

## Context

The shared TCG menu and profile chrome routed Iconic Elements by checking its mod id and loading
its files directly. This made every entry seam responsible for one alternate ruleset's paths,
currency, onboarding, theme and editor policy.

## Decision

The TCG shell resolves a small active provider. The built-in provider always owns normal Icons &
Minions identities. The Iconic Elements provider is loaded by path only when its pack is present.
Providers expose display, capability, settings, theme and preset identities and may create route,
selector and editor controls. Native rules remain in the Elements engine; core rules remain in the
TCG engine. An enabled Elements pack whose native catalogue is unavailable keeps its identity and
shows its existing availability error; it never silently falls through to core rules or currency.

`TCGModContext` remains a compatibility facade. Existing profile files, deck keys, route labels and
network identities are unchanged. A disabled pack or stripped optional provider selects core
without parsing the optional implementation.

## Consequences

Shared launch and profile code no longer names an alternate ruleset. Adding another provider still
requires deliberate host registration and product review; this is not an executable-mod framework
or a generic rules interpreter.

## Related

- [TCG architecture](../../games/icons-tcg/architecture.md)
- [Iconic Elements alternate engine](0025-iconic-elements-mod-engine.md)
- [Iconic Elements season flow](0032-iconic-elements-season-flow.md)

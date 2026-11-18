# ADR 0214: Shared LAN browser and campaign posters for Icon Brawl

- Status: Accepted
- Date: 2026-11-18

## Context

TCG already owns the game's LAN discovery and browser. CampaignBoard and bounty
visuals already serve multiple modes. Brawl needs the same browser, shared visuals
and input conventions while running different real-time rules.

## Decision

The IconsTCG browser provides the room list, refresh, discovery, selection, profile
header and action rail. Brawl extends it with its own loadout, host options and
lobby. LanDiscovery takes a ruleset port and service tag before binding. The
default TCG port, tag, deck integration and compatibility behavior remain the
TCG contract. Brawl uses its own namespace so rooms from the two games stay
separate. The stripped TCG web product has no static Brawl dependency on the
excluded LAN browser or discovery script.

Brawl owns its real-time protocol, up to four seats, physics authority and result
adjudication. Guests receive public presentation state. Per-peer stream identity
is resolved by the host. The TCG battle transport keeps its own wire contract.

Brawl and TCG share the titled bounty poster shell, portrait and rarity colors.
The shared visuals carry no selection, AI or reward policy. Brawl draws all
four tiers from one fighter pool. Tier determines difficulty.

## Verification

The [Brawl contract](../../games/icon-brawl/README.md#lan-play) describes local
loopback coverage and separate physical-device acceptance.

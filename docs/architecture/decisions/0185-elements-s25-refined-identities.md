# ADR 0185: S25 Elements identities and shared collection components

Status: Accepted. Date: 2026-11-11.

## Decision

S25 adapts the interesting identities of its source roster to Elements. It does
not promise a verbatim port of every source attack/defense/passive combination.
This supersedes that fidelity requirement in ADR 0169–0179 for newly admitted
sealed S25 games. Source identities, codes and hashes remain provenance; existing
frozen games retain their exact compiled artifacts. Original cards, artifacts,
rules and save keys remain unchanged.

Faction defaults are Trashfighters Life, Imperial Legion Earth, Mages Guild
Aether, Shadow Legion Darkness and Gourmet Guild Gravity. Bards retain Air as
their working default. Fire/flame and Fire abilities override to Fire; frost,
ice/water and Frost abilities to Water; Earth names to Earth; Hex to Entropy;
Skydancers to Air. Conjurer Michael and Bonehunter Squatch are Death, Alchemist
Cadence Entropy, Empress Rachel and Imperial Trebuchet Earth. Explicit named
identities outrank the general overrides. Preserve source factions separately.

Ordinary attacks use the Original native combat path. Momentum is its shield
bypass flag. Poison and frost use native poison and frozen counters; stun remains
native delay. Burn is a red counted effect that deals its full current count at
owner start, then loses one stack. Do not advertise both a native counter and a
second source pip for the same effect. Healers keep healing as their identity;
Gourmet healers supply Gravity healing. Remove duplicated defensive stances and
repetitive mage-count passives from the sealed profiles. Fire, frost and storm
mages use the existing Original Fire Bolt (3 Fire), Ice Bolt (2 Water) and
Lightning (2 Aether) activations with their normal costs and cooldowns.

Recycling uses native Salvage. Imperial Trebuchet uses the Original Catapult
payload formula and 2 Earth activation, carrying poison/freeze; Lucy Furr's explicit source Launchable
identity preserves the payload. Bonehunter Squatch and Empress Rachel recruit a
Skeleton Warrior and Legion Recruit respectively at owner start, rather than
discounting cards. Pickpocket steals a random actual enemy hand card on hit by default. The user
may choose an actually visible card, including a card-local reveal in an
otherwise hidden hand. Clicking a hidden position normalizes to random theft
from the entire hand. Native authority rechecks membership, incarnation and
visibility when theft resolves; lost visibility or a departed selection falls
back to random. Player Precognition reveals the hand; a card-local Precognition
flag represents a partial reveal, and Cloak suppresses both. Clients cannot
submit a visibility assertion. A full receiving hand leaves the enemy card
untouched. Only the acting seat receives target choices; spectators retain
backs and no pending choice. Preserve exact choices through replay.

The sealed roster includes 197 source cards plus exactly thirteen base resource
cards: Quantum Pillar and one pillar for each affinity. It admits no other
Original card or upgrade. Starters add eighteen resources, covering every printed
cost affinity and six Quantum Pillars, and select their faction mark. Existing
resource-free starter collections receive a once-only atomic allowance, recorded
in the season currency ledger. Frozen old-content games continue on their old
catalogue until settled; do not inject new resource definitions into them.

S25 uses the existing Classic starter carousel and collection/deck/shop view.
An adapter supplies season-owned collection, wallet, validation and picker data;
season overrides handle codes and recoverable drafts. Rule editing and upgrades
remain unavailable. Original's default service and routes retain their behavior.
Physical-device acceptance and exhaustive balance remain separate from automated
logic, simulated input, rendered source and exported-runtime checks.

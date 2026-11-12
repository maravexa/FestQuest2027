# 0188: Elements shared inventory and native activations

Status: Accepted (2026-11-12).

This supersedes the separate season inventory and sealed 210-card boundary in
[0186](0186-elements-extension-and-turn-checkpoints.md) and extends the pricing and
spoils decisions in [0187](0187-elements-quanta-and-season-spoils.md).

Both season menus use `iconic_elements_collection.json` for owned cards, saved
decks and the active deck. The S25 document retains financial/admission receipts.
A once-only atomic import sums the two formerly independent owned counts and
renames colliding deck IDs without dropping either list. A receipt records the
source hash, deck mapping and legacy inventory digest. Source bytes remain until
an explicit S25 mutation atomically updates the canonical inventory and financial
mirror. Unexpected later legacy-inventory divergence fails closed with both files
preserved. Oracle and reel awards write the canonical collection. Disabling the
extension preserves its ownership and decks while preventing unsupported play.

New extension games admit the pinned 478 Classic cards plus 197 base S25 cards.
The existing `base_only` field describes the S25 family: S25 upgrades remain
unsupported; existing Classic upgrades remain legal. Native content identity and
retained artifact bytes bind this boundary. Pure Classic games retain the Original
engine. Mixed practice/campaign games use the retained extension engine through
the existing Classic orchestration, rewards and chunked recovery owner. Pets and
Classic numeric customizations are frozen in setup. Retained older games replay
with their original binaries and catalogue; no existing replay is silently upgraded.
Known retained content identities may import deck-code/draft data after current
card-membership validation, without importing executable rules.

Only active abilities appear below field cards. Paid activations include a quanta
orb. Novice mages have printed Psionic and no active cast. Staffs replace the
wearer's active with Fire Bolt (3 Fire), Lightning Bolt (2 Aether), Ice Lance
(the existing Ice Bolt effect, 2 Water), or Mend (1 Light); removal restores the
previous activation and costs. Staffs preserve ordinary attack element/tracer
identity in Elements. IconsTCG equipment rules remain unchanged.

Arcane Barrier grants all allied creatures immaterial until two subsequent owner
upkeeps; opposing upkeeps do not consume duration. Earth Corset grants immaterial
while worn. Timed leases preserve underlying traits and identify incarnations.
Bladestorm costs 3 Earth and grants Rio adrenaline through his next attack cycle,
expiring at his next owner upkeep. Whip costs 3 Earth and applies one delay stack
to an enemy creature. Neither effect is an automatic hit rider.

Results display disabled SAVING with a progress glyph while the finish callback
runs. Failed persistence offers Retry Save. Green Continue is enabled only after
the callback confirms the durable transaction, and invokes the confirmation cue.
The existing synchronous transaction may briefly occupy the main thread; the
Saving state paints before it starts. This is not a claim of nonblocking IO.

Campaign arrows use a shared 64-unit target with a separate reserved gutter in
both games. Rendered desktop/simulated touch checks and physical Android
acceptance are separate evidence.

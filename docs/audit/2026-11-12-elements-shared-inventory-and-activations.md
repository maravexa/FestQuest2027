# Elements shared inventory and activation refinement

The owning contract is [ADR 0188](../architecture/decisions/0188-elements-shared-inventory-and-native-activations.md).

The current native extension contains 197 base source cards and all 478 pinned
Classic cards. Pure Classic matches continue to use the unchanged Original
libraries. Cross-season practice/campaign matches use the existing campaign,
reward and chunked-recovery components. Mixed LAN loadouts use the existing
extension lobby and exact native content identity; pure Classic LAN retains its
478-card boundary. This is source/transport verification, not a physical LAN test.

Ownership and saved decks now share the existing Elements collection file. The
old S25 document remains a retained financial mirror. The migration preserves both
deck lists, bounds renamed IDs, adds previously independent owned counts exactly
once, retains source bytes and checks for later divergence. An interrupted or
failed import cannot advertise completion. Oracle and reel rewards enter the same
inventory. Oracle pets retain their Classic pool. Deck portraits and metadata
survive edits through either season; repairable legacy lists remain inspectable
and unavailable for play until repaired. An extension-disabled profile keeps its cards and saved decks while
unsupported loadouts remain unavailable.

The beneath-card line now shows active abilities only, including their existing
quanta orb and price. Novices use Psionic. Arcane Barrier, Earth Corset, Rio,
Jason and the four staffs follow the ADR's native effects and timing. Staff
removal restores the previous activation/cost, and normal damage-element identity
is preserved in Elements. No IconsTCG equipment templates or combat rules changed.
Classic upgrade artwork inherits through the existing art mapper.

The shared results screen paints SAVING and a progress glyph before invoking its
finish callback. Continue stays unavailable through a delayed or failed write;
a failure offers Retry Save. Successful Continue plays the ruleset confirmation
cue, with the normal public audio fallback when private audio is absent. The
transaction itself remains synchronous; no asynchronous IO claim is made.

Verification evidence is retained outside the repository under
`/home/mara/Documents/Codex/2026-11-11/task/s25-shared-decks/` and
`/home/mara/Documents/Codex/2026-11-11/task/s25-shared-decks-release/`.
The native suites exercise 31 cases, including ordinary Classic combat/RNG parity,
paid effects, equipment restoration and timed trait overlap. The production
shared-inventory fixture covers failed writes, colliding IDs, repeat import,
legacy divergence, disabled-mod preservation, AI-first mixed play, chunk recovery,
and Save/Retry/Continue. Actual code39 Original, IconsTCG and S25 checkpoints were
prepared in the previous source and restored in the new source; S25 retains its
exact original native artifact and settles without duplicate rewards.

Whole-screen rendering covers 1024×600, 1024×768, 1280×720 and 1920×1080, plus
enlarged handheld text. The existing S25 fixture checks starter, Deck, Shop,
account and battle screens with simulated touch/controller actions. A separate
Core fixture checks every visible campaign page and requires widened arrows to
be disjoint from every challenge poster. A native Fire Bolt fixture checks the
actual floating cost/orb caption and its text bounds. Desktop rendering and
simulated input do not establish Android device acceptance or physical LAN play.

Pricing remains the comparison-based first pass from ADR 0187. The new 675-card
combination space has not been exhaustively balance-tested. Ice Lance deliberately
uses the existing Ice Bolt effect; the four staff costs follow the native Classic
activation patterns recorded in ADR 0188.

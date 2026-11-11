# Elements quanta, marks and season spoils — 2026-11-11

Current behavior follows [ADR 0187](../architecture/decisions/0187-elements-quanta-and-season-spoils.md).

## Findings and changes

The blank square was a mark-0 state: the common renderer intentionally has no
Mark artwork for Chroma, and native mark 0 generates distributed Quantum income.
New starter templates already had faction marks, while old starter saves could
retain zero. A once-only repair now recognizes unchanged starter names/card
multisets and restores Air, Darkness, Life, Earth, Gravity or Aether respectively.
It preserves card order, ownership and active frozen matches. Explicit editor
mark choices record provenance so a deliberate custom Chroma choice survives.

The source game's rarity prices were still being used as quanta prices: creatures
cost 1–3, every gear card cost 1 and active healing/recruitment could be free.
The current compiler uses the reviewed Classic engine CSV, not its older import
mirror. Those differ, including Amber Nymph's corrected price. The complete
[generated cost evidence](../../mods/iconic_elements/data/seasons/s25_balance.json)
records the Classic file hash, three nearest creature stat comparisons, old/new
prices and each active price for all 197 cards.

| Non-resource cards | Previous S25 median/range | Current S25 median/range | Classic comparison |
| --- | --- | --- | --- |
| 104 creatures | 3 / 1–3 | 5 / 2–10 | 89 non-token base creatures: median 4, range 0–13 |
| 45 gear | 1 / 1–1 | 3 / 2–4 | Base weapons median 3; shields median 5 |
| 48 Specials | 4 / 2–6 | 5 / 3–15 | Base spells median 3, range 0–15; mass effects occupy higher prices |

Creature pricing takes the median of three Classic stat neighbors plus armor and
activation premiums, with a higher floor than the old source price. Gear prices
reflect attack/HP/armor and keywords. Specials increase from provisional prices,
with a higher budget for whole-board effects. These are explicit initial pricing
rules, not a measured win-rate or exhaustive balance result.

Active abilities have positive quanta costs and turn cooldowns. Fire Bolt retains
3 Fire, Ice Bolt 2 Water and Lightning 2 Aether. Recruitment reuses native summon
at 2 Death/Earth, following Firefly Queen/Pharaoh's two-quanta activation pattern;
no free owner-start recruit remains. Healing costs 2 in its printed activation
color (Gravity for Gourmets), with no free upkeep cast. Catapult retains 2 Earth;
Raise Dead costs 3 in its affinity. Pickpocket is interpreted as an immediate paid
hand-theft activation at Classic Steal's price of 4: exact for a currently visible
card, random from the whole hand for a hidden choice. It no longer steals freely
on a hit. Ordinary attacks and passive Momentum/Salvage remain automatic.
Removed defensive abilities, including Auto Brace, are removed from current
native profiles and descriptions. Retained old engines keep old rules.

The existing daily Oracle already supported S25; the new checks establish all 197
enabled identities in its pool and exercise the packaged path. No second daily
state or Oracle is introduced. S25 results now delegate to the common Elements
reward flow and actual reel machine. Candidates and faces come exclusively from
the frozen defeated opponent deck, preserving duplicate weights; free pillars
are excluded. Original reels never use the expanded Oracle catalogue. S25's
base-only Void Mother pool remains eligible. Pair bonuses, card ownership and
spin receipts are atomic and cannot be replayed by reopening results.

## Verification and limits

Evidence root: `/home/mara/Documents/Codex/2026-11-11/task/s25-quanta*`.
All tests used disposable XDG roots; personal profiles were not copied.

- Native: 19 refinement and 6 runtime tests passed. They verify exact payment,
  cooldowns, no free recruitment/healing/theft, visible/hidden mixed hands, stale
  targets and current profile/text consistency. Vendor integrity remains enabled:
  37 pinned files and 74 reviewed patches.
- `s25-quanta-final`: nine selectors passed with no source drift: quanta/spoils,
  refinement, transport, player, restart, flow, Oracle extension, Original rewards
  and recovery compatibility. The earlier regression run additionally passed
  collection and both old account schemas.
- The quanta selector checks all printed/active prices, six starter repairs,
  actual mark income/artwork and preserved explicit Chroma choices. It runs the
  real shared reel spin and award signal, then reconstructs interruption at each
  of the four boundaries of its three-file transaction. Repeated recovery/flush
  and another results presenter cannot duplicate rewards.
- Rendered checks passed for real marks and S25 reels, plus shared starter,
  Deck/Shop/account, battle and action contexts at the supported four sizes,
  enlarged text and simulated touch/Select. These are desktop/synthetic checks.
- Actual code38 Original Elements and TCG journal saves resumed in code39 with
  exact state/next-action checks. A code38 S25 save resumed, appended its existing
  history, settled and retained exactly one receipt across further restarts using
  its retained old native artifact. Real installed fingerprints remain intact;
  only an exact reviewed Original adapter-source alias is added.
- Broad parser: 1,332 scripts, zero failures. No device installation or physical
  Android acceptance is claimed. Whole-card interactions, win-rate balance and
  physical LAN/controller/audio acceptance remain separate.

An existing active S25 run retains its old mark, costs and ability rules. Finish
or discard it and restart before starting a new run to use the current artifact.

## Published Android package

**Code39 / 0.7.12-Alpha-S25r3** is available on the existing
[private LAN download page](http://gystlab.vexa.heim/apk/).
The signed arm64 package is 325,441,651 bytes; SHA256:
`52651e4f980b589aa1b9cb86b1886a8aad0d79b16812b283470431c648531ae6`.

The stripped production Linux template passed current content, retained old content
and same-content older-rules execution, including the packaged Oracle pool and
real defeated-deck S25 reel spin/save. Android checks verified normal boot, actual
recovery provenance, packaged reward metadata, private audio, 16KiB ZIP/ELF
alignment and six verified S25 ABI/witness records. Its 1,061 compiled scripts
match the tested Linux bytecode. The established Cyberdeck certificate signed the
package; all 7,018 non-signature ZIP entries match the validated input, and the
signing key and observed personal profile files stayed unchanged on Cyberdeck.

Both complete HTTP downloads (versioned and `latest.apk`) match the signed hash.
All **20** previous APK hashes and HEAD/Range links remain valid; site links,
stylesheet and nginx configuration are unchanged. No APK was deleted. ADB found
no connected devices, so no physical Android installation/acceptance was performed.

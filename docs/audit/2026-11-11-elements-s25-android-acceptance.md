# S25 Android acceptance package — 2026-11-11

Status: published and verified on the existing LAN page; physical acceptance pending.
This follows the [S25 player integration report](2026-11-11-elements-s25-player-integration.md).
No commit or push accompanied this work.

## Download and update boundary

[Download Icons Mini 2D / Iconic Elements 0.7.12-Alpha, code36](http://gystlab.vexa.heim/apk/IconsMini2D-0.7.12-Alpha-PRIVATE-code36.apk).
The [existing LAN page](http://gystlab.vexa.heim/apk/) and `latest.apk` point to it.
All **17 older versioned APKs** remain accessible and byte-identical.

**Finish all active games on code35 before updating.** Original active checkpoints
are exact-build/native/adapter-bound and cannot resume on code36. In disposable
Linux profiles, the actual code35 source/native build created and paid for a
live match. Code36 rejected it without adopting a partial engine or changing any
of the **13 profile files**, including collection, save, currency and receipts,
across the entire new-process startup and rejection. The matching code35 build
then restored its exact match ID/journal/state and continued, without charging
entry again. No guard was relaxed and no checkpoint was rewritten or deleted.
This is verified preservation on incompatibility, not cross-build migration or
an Android installation test. Install as an update without uninstalling; Android
may restrict downgrades even when an older APK remains available.

The isolated package has application/runtime/native revision **0.7.12-Alpha**,
Android version code **36**, package `com.maravexa.iconsmini2d`, ARM64, minimum
API24 and target API36. Root source version/native slots remain unchanged under
the established separate release-snapshot workflow. Native binaries were rebuilt,
not relabeled. Prior core source compatibility bindings were retained; the new
release-stamp binding was added only after proving BUILD_VERSION is the sole
change across the reviewed core recovery implementation sources. Exact build
and Original native guards remain strict.

- Signed APK: **312,401,436 bytes**, about 298 MiB.
- SHA-256: `8f5f8babae18f0a6f5d20d9149cc4891ee487efb154d31414ba36286aa321552`.
- Certificate SHA-256: `0a4137a95af5be0107843d954f84571359c2e49efb0374006831883f9d66e7ba`, matching code35 and earlier private builds.
- The key stayed on Cyberdeck, unchanged; all 592 observed personal-profile files there remained unchanged.
- Original Android native SHA: `03c87b3303d17e1f1a41e31b0da13df94ee1968f20315335684112be2f9f3476`.
- Current S25 Android SHA: `6e8cca9006c800bbd4603eb1db06c13262ac52d4d92de0cb8c9db76afa4943f7`.

## Shop failure resolution

The reported narrow Shop failure was a stale test assumption. Its visible Buy
control fit; it also asserted the bounds of a **hidden Upgrade panel**, whose
old rectangle extended past the viewport. The separate layout fixture still
assumed two tabs after Upgrade became a third tab. No Shop, economy, layout or
persistence implementation needed changing.

Both fixtures now open and verify Buy, Sell and Upgrade separately after layout,
assert that only the selected action participates visibly, and check all three
tabs without overlap. The full collection check passes **273 checks** and the
focused layout check passes with **zero failures**. Rendered production contexts
were reviewed at 1280×720, 1920×1080, 1024×600 and 1024×768. The 600×900 probe is
explicitly supplemental portrait evidence and did not drive product geometry.
Old failing runs remain in the task evidence rather than being hidden.

## S25 rules-revision admission fix

Versioned packaging exposed a real boundary gap: campaign/LAN admission compared
only content digest after retained recovery. Two native artifacts may share a
content digest but have different rules revisions. New admission now compares
catalogue, content, source, rules revision and protocol, with integral JSON
protocol values canonicalized. Artifact origin remains independent for portable
frozen replay. An older loaded revision can finish its saved run, but new
campaign/LAN requests fail with a restart instruction before entry or ownership
writes. Frozen recovery ignores this new-game gate as before.

The real host flow covers same-content/different-rules rejection for campaign and
LAN, unchanged ownership/accounts, and subsequent normal admission. Actual
production unlock and disabled-child recovery still pass. The production template
also loaded an actual retained 0.7.4 artifact with the current content digest under
0.7.12, verified it cannot satisfy new admission, and verified its replay and
settlement remain available. No native command ordering or game rules changed.

## Verification and package evidence

Pinned Godot 4.7.2, prepared private imports, fresh absolute XDG roots per check;
no personal profile copied. Rust1.94.1 offline builds produced Original and sealed
S25 Linux/Android artifacts; sealed release tests passed. Matching prior S25
release artifacts were retained. The export has three Android S25 ABI records
(current plus two retained), each with a byte-identical separately named hash
witness. This costs duplicated packaged library bytes; APK validation does not
establish post-install ABI hashes or physical ARM execution.

All **15 versioned source selectors passed**, with no source drift:
`tcg_recovery_compatibility`, `elements_match_recovery`,
`elements_session_recovery`, `iconic_elements_collection`,
`iconic_elements_collection_layout`, `elements_s25_runtime`,
`elements_s25_flow`, `elements_s25_admission`, `elements_s25_account`,
`elements_s25_player`, `elements_s25_transport`, `elements_s25_restart`,
`mod_hierarchy`, `tcg_tournament_transactions`, `tcg_tournament_recovery`.
The S25 host flow passes27 checks, actual admission16, and current player858.
These are bounded checks, not a claim that every Testing Editor case or all card
combinations have been accepted.

The matching no3D production template passed current, old-content and
same-content/old-rules runtime boots (**30 / 31 / 31 checks**), covering sealed
catalogue/art, owned entry, typed moves, exact replay, terminal settlement and
Original account preservation. The normal Android boot was restored before
export; diagnostic boots and S25 verification fixtures are absent from the APK.
All **1,059 APK scripts** match tested Linux diagnostic bytecode; **6,901 pack
entry checksums** were checked. All **7,000 non-signature ZIP entries** remained
identical through signing. Package identity, recovery provenance117 source
fingerprints, permissions, six native ELF/ZIP16KiB alignments,33 authorized private
clips and143 placement fingerprints were checked. Existing pinned-Godot manifest/
themed-icon repair changed only its established packaging fields.

Publication verification downloaded **both full HTTP APK URLs** and matched
size/SHA. Every older APK was rehashed on web01 and its page link checked by
HTTP HEAD/range. CSS, nginx and the site link stayed unchanged; no infrastructure
repair, reload or unrelated publication occurred. The download page records the
active-game warning and pending physical acceptance.

Working evidence is under `s25-acceptance/`: `shop-rendered/`,
`version-guard-final/`, `versioned-checks/`, `active-upgrade-results.json`,
`export-results.json`, `compiled-payload.json`, `signed-android-validation.json`,
`source-integration.json` and `PUBLICATION_REPORT.json`. All21 protected Original
recovery inputs and unrelated Root baseline files were preserved; source edits
remain uncommitted. The public GitHub runs still predate this unpushed work.

## Physical acceptance next

ADB reports no connected device. No APK was installed. Source simulation,
Linux exported execution, signing and HTTP checks do not certify Android graphics,
touch/controller, audio output, background lifecycle, thermal/latency behavior
or two-device LAN.

1. Finish active games on code35. Install code36 as an update, then verify the
   existing profile, Original collection/decks/currency and settings remain.
2. In a test profile, check Original Shop Buy/Sell/Upgrade, fixed header/footer,
   sound/mute and landscape readability. Enable the S25 child and verify its
   quest7 availability unlock, owned starter, deck draft/code/shop/account views.
3. Play representative S25 stance, Regrowth/grave, Raise/Recycle, launch/Disable
   and equipment actions; check touch/controller and Effects Off. Pause,
   background and force-stop/relaunch a code36 run, checking identity and once-only
   entry/result settlement. Test child-disable frozen recovery.
4. Test actual two-device LAN, privacy/disconnect and presentation gates. Report
   device/Android version, reproducible steps and logs/captures. Broad balance,
   exhaustive interactions, Windows execution and S26 remain separate work.

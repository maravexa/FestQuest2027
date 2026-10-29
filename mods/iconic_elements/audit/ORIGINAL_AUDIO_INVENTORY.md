# Original audio inventory and correction evidence

Original 1.327 SWF SHA-256: `ed265382a655c0341d33c4995e31449c5f338e68474150424f1270659946298f`. Offsets are decompressed SWF tag offsets. This inventory accounts for all 33 extracted DefineSound IDs and all StartSound tags found by the existing static scanner. It is not exhaustive caller/control-flow coverage. Source and clips remain private.

| ID | Timeline placements (sprite:frame label @ offset) | Coverage limit |
|---|---|---|
| 15 | 16:1 (unlabelled) @165956 | Timeline verified; full caller and envelope parity not established |
| 17 | 18:1 (unlabelled) @167248 | Timeline verified; full caller and envelope parity not established |
| 33 | 41:2 lightning @767627; 41:5 lightning @767654; 2521:115 lightning @6135258; 2708:49 lightning @6399126; 2724:49 lightning @6415554 | Timeline verified; full caller and envelope parity not established |
| 34 | 41:6 hit0 @767676; 41:11 hit1 @767735; 41:16 hit2 @767794; 41:21 hit3 @767861; 41:26 hit4 @767929; 41:31 hit5 @767997; 41:36 hit6 @768065; 41:41 hit7 @768133; 41:46 hit8 @768192; 41:61 voodoo @768447; root:151 rpvpready @5755441; 2521:431 arrow @6148039; 2521:634 Shockwave @6157109; 2708:265 Shockwave @6405550; 2724:265 Shockwave @6421853; root:242 lose @6498542; root:247 win @6506319; 2895:5 (unlabelled) @6574396 | Timeline verified; full caller and envelope parity not established |
| 35 | 41:21 hit3 @767878; 41:26 hit4 @767946; 41:31 hit5 @768014; 41:36 hit6 @768082; 41:41 hit7 @768150; 41:46 hit8 @768209 | Timeline verified; full caller and envelope parity not established |
| 36 | 41:52 drama @768307 | Music, excluded from gameplay SFX routing |
| 37 | 41:56 heal @768378; 2521:219 holy light @6139701; 2521:719 mitosis @6161831; 2521:750 integrity @6165010; 2708:90 holy light @6401877; 2708:136 miracle @6402673; 2724:90 holy light @6418309; 2724:136 miracle @6419041 | Timeline verified; full caller and envelope parity not established |
| 38 | 41:61 voodoo @768473; 2333:2 cloak @5762908; 2470:2 (unlabelled) @5935358; 2521:534 poisonfx @6152757; 2521:585 plague @6155069; 2708:2 poison @6397428; 2724:2 poison @6413855; root:243 lose @6504652 | Timeline verified; full caller and envelope parity not established |
| 39 | 41:67 intro @768616 | Music, excluded from gameplay SFX routing |
| 40 | 41:71 seren @768749; 41:73 seren @768828; 2521:338 reflect @6143841; 2521:495 entropy @6149680; 2521:543 gravity pull @6152961; 2521:596 immortal @6155297; 2521:604 wisdom @6155528; 2521:733 acceleration @6163335; 2521:800 salvaging @6169431; 2700:10 (unlabelled) @6393801; 2750:12 (unlabelled) @6449657; 2750:20 (unlabelled) @6449782 | Timeline verified; full caller and envelope parity not established |
| 200 | root:45 inserted @838481; root:71 pvpveryready @5735660; root:151 rpvpready @5755450; 2521:71 hatch @6134585; 2521:774 cure @6167704; 2521:800 salvaging @6169389; 2708:21 cure @6397584; 2724:21 cure @6414011; 2757:5 (unlabelled) @6452057; 2848:2 (unlabelled) @6510321; root:248 win @6578454; 3129:3 (unlabelled) @6711571 | Timeline verified; full caller and envelope parity not established |
| 2412 | 2420:2 (unlabelled) @5888030; 2420:11 two @5888907; 2420:15 two @5889386; 2420:20 hit @5890342; 2424:2 (unlabelled) @5891556; 2424:12 two @5892362; 2424:17 two @5892554; 2424:22 hit @5893002; 2521:418 firerain @6147071; 2521:441 immolate @6148389; 2708:41 icebolt2 @6398113; 2708:62 firebolt2 @6400394; 2724:41 icebolt2 @6414541; 2724:62 firebolt2 @6416820 | Timeline verified; full caller and envelope parity not established |
| 2413 | 2420:8 (unlabelled) @5888590; 2420:17 two @5889764; 2420:21 hit @5890544; 2521:557 unfrozen @6153811; 2708:47 icebolt2 @6398680; 2724:47 icebolt2 @6415111 | Timeline verified; full caller and envelope parity not established |
| 2397 | 2521:72 hatch @6134628; 2521:432 arrow @6148157; 2521:563 delay @6154390 | Timeline verified; full caller and envelope parity not established |
| 2400 | 2521:96 dejavu @6135022; 2539:2 (unlabelled) @6178594; 2567:2 (unlabelled) @6209653; 2618:3 (unlabelled) @6261362; 2674:3 (unlabelled) @6344078; 3137:2 (unlabelled) @6712321 | Timeline verified; full caller and envelope parity not established |
| 2406 | 2521:127 dive @6136277; 2521:427 arrow @6147798; 2708:261 crit @6405348; 2724:261 crit @6421652; 2895:2 (unlabelled) @6572781 | Timeline verified; full caller and envelope parity not established |
| 2427 | 2521:205 parallel @6138607; 2521:363 lobotomize @6145542; 2521:671 duality @6158560 | Timeline verified; full caller and envelope parity not established |
| 2441 | 2521:317 hasten @6143618 | Timeline verified; full caller and envelope parity not established |
| 2475 | 2521:518 die2 @6151805; 2521:697 fakedeath @6160339; 2708:251 discard @6405064; 2724:251 discard @6421372 | Timeline verified; full caller and envelope parity not established |
| 2478 | 2521:528 burrow @6152141 | Timeline verified; full caller and envelope parity not established |
| 2479 | 2521:529 burrow @6152264; 2708:227 ignite @6404938; 2724:227 ignite @6421246; 3053:2 (unlabelled) @6635177 | Timeline verified; full caller and envelope parity not established |
| 2482 | 2521:551 freeze @6153228 | Timeline verified; full caller and envelope parity not established |
| 2489 | 2521:612 adrenaline @6155763 | Timeline verified; full caller and envelope parity not established |
| 2492 | 2521:620 butterfly @6156067; 2521:642 stoneskin @6157595; 2521:750 integrity @6165040; 2708:168 stoneskin @6404065; 2724:168 stoneskin @6420432 | Timeline verified; full caller and envelope parity not established |
| 2496 | 2521:640 moo @6157309 | Timeline verified; full caller and envelope parity not established |
| 2509 | 2521:719 mitosis @6161861; 2848:4 (unlabelled) @6510346; 2873:3 (unlabelled) @6568846 | Timeline verified; full caller and envelope parity not established |
| 2520 | 2521:789 waterg @6169213; 2573:2 (unlabelled) @6231268 | Timeline verified; full caller and envelope parity not established |
| 2699 | 2708:71 heal @6401036; 2724:71 heal @6417462 | Timeline verified; full caller and envelope parity not established |
| 2746 | 2750:3 (unlabelled) @6449523 | Timeline verified; full caller and envelope parity not established |
| 2860 | 2868:4 (unlabelled) @6559397; 2868:45 uno @6565229; 2868:53 due @6566302; 2868:61 tre @6567368 | Timeline verified; full caller and envelope parity not established |
| 2861 | 2868:11 (unlabelled) @6560959 | Timeline verified; full caller and envelope parity not established |
| 2862 | 2868:19 (unlabelled) @6562519 | Timeline verified; full caller and envelope parity not established |
| 2867 | 2868:28 (unlabelled) @6563802 | Timeline verified; full caller and envelope parity not established |

## Confirmed missing routing

Reverse Time uses the shared hatch animation, not a missing standalone extraction: action tag 39737, relative instructions 53014–53714, especially 53680–53708. Creature sprite 2521 plays sound 200 at frame 71 and 2397 at frame 72. Both ordinary return-to-deck and mummy/undead replacement converge before this animation call.

Parallel Universe invokes instantfx parallel on the copied source and newly initialized copy (39737 relative 45708–45802 / 46221–46315). Sprite 2521 frame 205 starts 2427. The current correction plays at its semantic presentation arrival; two-copy animation/restart parity remains unproven.

Adrenaline (39737 relative 50076–50277) gates on current status in its AI path, then calls instantfx adrenaline. Sprite 2521 frame 612 starts 2489. Native target notifications alone describe legal targeting; redundant-effect suppression requires outcome checks and cannot be inferred from legality.

Poison uses 38; the earlier implementation allowed authored generic overrides to win and retained generic combat paths. These are routing defects, not missing extracted bytes.

## Remaining fidelity limits

StartSound SOUNDINFO includes in/out sample points, loop counts and envelopes. Playing the full extracted MP3 is not exact equivalence to these authored segments. Nested sprite placement, reverse playback/clip interruption, attack-strength hit0–hit8 selection, multi-target overlap, and original frame scheduling remain open unless explicitly validated. The 50 ms repeat guard is retained remaster policy. No new original-runtime observations occurred in this correction.

The private match suppresses unverified generic fallback rather than labeling it original parity. This can make unmapped effects silent. Public routing and music are unchanged.

## Nested placements and settlement

The read-only placement scanner follows DefineSprite/PlaceObject/PlaceObject2/PlaceObject3 character references. It confirms nested Ice Bolt 2412/2413, Fire Bolt 2412, Drain Life 38, and mirrored avatar Nova/Black Nova 40. This graph establishes clip membership, not the dynamic lifetime of every child. The original header frame rate is 21 Hz. Hatch and burrow second clips are one frame later; avatar Ice Bolt's second clip is six frames later. Relative spacing is retained; the remastered arrival boundary is not an original-frame scheduler.

Root lose frame 242 starts 34 and frame 243 starts 38; win frame 247 starts 34 and frame 248 starts 200. Private result presentation uses that pair one frame apart. Receipt/payment logic is unchanged. Shared reward/UI generic sounds are suppressed for the private Elements screen lifetime. Unmapped slot-machine and menu sounds are silent rather than substituted. Music remains separate.

# Card-definition audit matrix

Audit baseline: original SWF SHA-256 `ed265382a655c0341d33c4995e31449c5f338e68474150424f1270659946298f`; repository baseline and working correction are recorded in [the audit](ENGINE_GAP_AUDIT.md). All references use the [address convention](../ENGINE_EVIDENCE.md).

This matrix accounts for all 531 definition-bearing action records in sprite 1763, with identical extracted literal fields in sprite 1847. Frame-to-current-code mapping is frame + 1000 for the 478 matched records. Literal extraction does not resolve dynamic expressions, inherited fields, transforms or ability execution. A definition match is **not behavioral parity**.

Columns compare literal printed cost/element and, for creatures, attack/health against the pinned catalogue. Blank current stats normalize to zero. Activation costs and ability behavior remain separately inventoried, not silently counted as matches. Spell `def` and shield `atk` fields can be effect parameters rather than printed creature stats.

| Current code/name | Original frame; tag | Literal comparison | Ability audit |
| --- | --- | --- | --- |
| 1002 Quantum Pillar | 2; A(5109996) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1011 Mark of Entropy | 11; A(5110895) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1012 Mark of Death | 12; A(5111391) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1013 Mark of Gravity | 13; A(5111849) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1014 Mark of Earth | 14; A(5112300) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1015 Mark of Life | 15; A(5112758) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1016 Mark of Fire | 16; A(5113216) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1017 Mark of Water | 17; A(5113667) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1018 Mark of Light | 18; A(5114125) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1019 Mark of Air | 19; A(5114583) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1020 Mark of Time | 20; A(5115034) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1021 Mark of Darkness | 21; A(5115485) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1022 Mark of Aether | 22; A(5115943) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1027 Dagger | 27; A(5117698) | Compared literals agree | `dagger`; see [ability inventory](ABILITY_MATRIX.md) |
| 1028 Short Sword | 28; A(5118165) | Compared literals agree | `sword`; see [ability inventory](ABILITY_MATRIX.md) |
| 1029 Hammer | 29; A(5118622) | Compared literals agree | `hammer`; see [ability inventory](ABILITY_MATRIX.md) |
| 1032 Malignant Cell | 32; A(5120249) | Compared literals agree | `infest`; see [ability inventory](ABILITY_MATRIX.md) |
| 1033 Relic | 33; A(5120717) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1035 Short Bow | 35; A(5121774) | Compared literals agree | `bow`; see [ability inventory](ABILITY_MATRIX.md) |
| 1036 Shield | 36; A(5122310) | Compared literals agree | `shield`; see [ability inventory](ABILITY_MATRIX.md) |
| 1100 Amethyst Pillar | 100; A(5128137) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1101 Maxwell's Demon | 101; A(5128641) | Compared literals agree | `paradox`; see [ability inventory](ABILITY_MATRIX.md) |
| 1102 Abomination | 102; A(5129344) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1103 Purple Dragon | 103; A(5129769) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1104 Dissipation Shield | 104; A(5130267) | Compared literals agree | `edissipation`; see [ability inventory](ABILITY_MATRIX.md) |
| 1105 Lycanthrope | 105; A(5130810) | Compared literals agree | `lycanthropy`; see [ability inventory](ABILITY_MATRIX.md) |
| 1106 Chaos Seed | 106; A(5131435) | Compared literals agree | `chaos`; see [ability inventory](ABILITY_MATRIX.md) |
| 1107 Nova | 107; A(5131912) | Compared literals agree | `nova`; see [ability inventory](ABILITY_MATRIX.md) |
| 1108 Mutation | 108; A(5132313) | Compared literals agree | `mutation`; see [ability inventory](ABILITY_MATRIX.md) |
| 1109 Discord | 109; A(5132810) | Compared literals agree | `scramble`; see [ability inventory](ABILITY_MATRIX.md) |
| 1110 Fallen Elf | 110; A(5133314) | Compared literals agree | `mutation`; see [ability inventory](ABILITY_MATRIX.md) |
| 1111 Antimatter | 111; A(5133898) | Compared literals agree | `antimatter`; see [ability inventory](ABILITY_MATRIX.md) |
| 1112 Butterfly Effect | 112; A(5134450) | Compared literals agree | `butterfly`; see [ability inventory](ABILITY_MATRIX.md) |
| 1113 Pandemonium | 113; A(5135080) | Compared literals agree | `pandemonium`; see [ability inventory](ABILITY_MATRIX.md) |
| 1114 Schrödinger's Cat | 114; A(5135521) | Compared literals agree | `dead/alive`; see [ability inventory](ABILITY_MATRIX.md) |
| 1115 Singularity | 115; A(5136112) | Compared literals agree | `singularity`; see [ability inventory](ABILITY_MATRIX.md) |
| 1120 Purple Nymph | 120; A(5136638) | Compared literals agree | `antimatter`; see [ability inventory](ABILITY_MATRIX.md) |
| 1130 Shard of Serendipity | 130; A(5137798) | Compared literals agree | `serendipity`; see [ability inventory](ABILITY_MATRIX.md) |
| 1150 Entropy Pendulum | 150; A(5138465) | Compared literals agree | `(space)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1200 Bone Pillar | 200; A(5139350) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1201 Bone Dragon | 201; A(5139814) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1202 Virus | 202; A(5140367) | Compared literals agree | `infect`; see [ability inventory](ABILITY_MATRIX.md) |
| 1203 Flesh Spider | 203; A(5140866) | Compared literals agree | `web`; see [ability inventory](ABILITY_MATRIX.md) |
| 1204 Vulture | 204; A(5141427) | Compared literals agree | `scavenger`; see [ability inventory](ABILITY_MATRIX.md) |
| 1205 Skull Shield | 205; A(5141894) | Compared literals agree | `unholy`; see [ability inventory](ABILITY_MATRIX.md) |
| 1206 Skeleton | 206; A(5142339) | Compared literals agree | `undead`; see [ability inventory](ABILITY_MATRIX.md) |
| 1207 Boneyard | 207; A(5142831) | Compared literals agree | `boneyard`; see [ability inventory](ABILITY_MATRIX.md) |
| 1208 Poison | 208; A(5143322) | Compared literals agree | `poison`; see [ability inventory](ABILITY_MATRIX.md) |
| 1209 Plague | 209; A(5143797) | Compared literals agree | `plague`; see [ability inventory](ABILITY_MATRIX.md) |
| 1210 Arsenic | 210; A(5144238) | Compared literals agree | `venom`; see [ability inventory](ABILITY_MATRIX.md) |
| 1211 Bone Wall | 211; A(5144745) | Compared literals agree | `bones`; see [ability inventory](ABILITY_MATRIX.md) |
| 1212 Aflatoxin | 212; A(5145183) | Compared literals agree | `aflatoxin`; see [ability inventory](ABILITY_MATRIX.md) |
| 1213 Mummy | 213; A(5145661) | Compared literals agree | `mummy`; see [ability inventory](ABILITY_MATRIX.md) |
| 1214 Deathstalker | 214; A(5146143) | Compared literals agree | `deadly venom`; see [ability inventory](ABILITY_MATRIX.md) |
| 1215 Soul Catcher | 215; A(5146700) | Compared literals agree | `soul catch`; see [ability inventory](ABILITY_MATRIX.md) |
| 1220 Grey Nymph | 220; A(5147258) | Compared literals agree | `aflatoxin`; see [ability inventory](ABILITY_MATRIX.md) |
| 1230 Shard of Sacrifice | 230; A(5148210) | Compared literals agree | `sacrifice`; see [ability inventory](ABILITY_MATRIX.md) |
| 1250 Death Pendulum | 250; A(5148879) | Compared literals agree | `(space)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1300 Gravity Pillar | 300; A(5149764) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1301 Sapphire Charger | 301; A(5150272) | Compared literals agree | `momentum`; see [ability inventory](ABILITY_MATRIX.md) |
| 1302 Armagio | 302; A(5150794) | Compared literals agree | `gravity pull`; see [ability inventory](ABILITY_MATRIX.md) |
| 1303 Graviton Mercenary | 303; A(5151323) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1304 Colossal Dragon | 304; A(5151777) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1305 Gravity Shield | 305; A(5152267) | Compared literals agree | `weight`; see [ability inventory](ABILITY_MATRIX.md) |
| 1306 Momentum | 306; A(5152753) | Compared literals agree | `momentum`; see [ability inventory](ABILITY_MATRIX.md) |
| 1307 Otyugh | 307; A(5153230) | Compared literals agree | `devour`; see [ability inventory](ABILITY_MATRIX.md) |
| 1308 Titan | 308; A(5153807) | Compared literals agree | `momentum`; see [ability inventory](ABILITY_MATRIX.md) |
| 1309 Gravity Pull | 309; A(5154311) | Compared literals agree | `gravity pull`; see [ability inventory](ABILITY_MATRIX.md) |
| 1310 Graviton Fire Eater | 310; A(5154797) | Compared literals agree | `ablaze`; see [ability inventory](ABILITY_MATRIX.md) |
| 1311 Black Hole | 311; A(5155333) | Compared literals agree | `black hole`; see [ability inventory](ABILITY_MATRIX.md) |
| 1312 Chimera | 312; A(5155812) | Compared literals agree | `chimera`; see [ability inventory](ABILITY_MATRIX.md) |
| 1313 Catapult | 313; A(5156310) | Compared literals agree | `catapult`; see [ability inventory](ABILITY_MATRIX.md) |
| 1314 Acceleration | 314; A(5156905) | Compared literals agree | `acceleration`; see [ability inventory](ABILITY_MATRIX.md) |
| 1315 Graviton Salvager | 315; A(5157349) | Compared literals agree | `salvaging`; see [ability inventory](ABILITY_MATRIX.md) |
| 1320 Amber Nymph | 320; A(5157852) | cost 9 → 8 at +215 | `black hole`; see [ability inventory](ABILITY_MATRIX.md) |
| 1330 Shard of Focus | 330; A(5158913) | Compared literals agree | `accretion`; see [ability inventory](ABILITY_MATRIX.md) |
| 1350 Gravity Pendulum | 350; A(5160148) | Compared literals agree | `(space)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1400 Stone Pillar | 400; A(5161054) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1401 Antlion | 401; A(5161510) | Compared literals agree | `burrow`; see [ability inventory](ABILITY_MATRIX.md) |
| 1402 Hematite Golem | 402; A(5162133) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1403 Stone Dragon | 403; A(5162587) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1404 Titanium Shield | 404; A(5163035) | Compared literals agree | `shield`; see [ability inventory](ABILITY_MATRIX.md) |
| 1405 Plate Armor | 405; A(5163510) | Compared literals agree | `armor`; see [ability inventory](ABILITY_MATRIX.md) |
| 1406 Gnome Rider | 406; A(5163988) | Compared literals agree | `earth`; see [ability inventory](ABILITY_MATRIX.md) |
| 1407 Pulverizer | 407; A(5164470) | Compared literals agree | `destroy`; see [ability inventory](ABILITY_MATRIX.md) |
| 1408 Graboid | 408; A(5165174) | Compared literals agree | `evolve`; see [ability inventory](ABILITY_MATRIX.md) |
| 1409 Shrieker | 409; A(5165765) | Compared literals agree | `burrow`; see [ability inventory](ABILITY_MATRIX.md) |
| 1410 Enchant Artifact | 410; A(5166319) | Compared literals agree | `enchant`; see [ability inventory](ABILITY_MATRIX.md) |
| 1411 Earthquake | 411; A(5166790) | Compared literals agree | `earthquake`; see [ability inventory](ABILITY_MATRIX.md) |
| 1412 Stone Skin | 412; A(5167227) | Compared literals agree | `stoneskin`; see [ability inventory](ABILITY_MATRIX.md) |
| 1413 Basilisk Blood | 413; A(5167714) | Compared literals agree | `petrify`; see [ability inventory](ABILITY_MATRIX.md) |
| 1414 Iridium Warden | 414; A(5168115) | Compared literals agree | `guard`; see [ability inventory](ABILITY_MATRIX.md) |
| 1415 Shard Golem | 415; A(5168694) | atk 1 → 0 at +129; def 1 → 0 at +146 | `golem`; see [ability inventory](ABILITY_MATRIX.md) |
| 1420 Auburn Nymph | 420; A(5169253) | Compared literals agree | `petrify`; see [ability inventory](ABILITY_MATRIX.md) |
| 1430 Shard of Integrity | 430; A(5170366) | atk 1 → 0 at +133; def 1 → 0 at +150 | `integrity`; see [ability inventory](ABILITY_MATRIX.md) |
| 1450 Earth Pendulum | 450; A(5170979) | Compared literals agree | `(space)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1500 Emerald Pillar | 500; A(5171864) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1501 Emerald Dragon | 501; A(5172328) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1502 Horned Frog | 502; A(5172877) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1503 Rustler | 503; A(5173302) | Compared literals agree | `photosynthesis`; see [ability inventory](ABILITY_MATRIX.md) |
| 1504 Cockatrice | 504; A(5174008) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1505 Forest Spirit | 505; A(5174466) | Compared literals agree | `growth`; see [ability inventory](ABILITY_MATRIX.md) |
| 1506 Heal | 506; A(5175062) | Compared literals agree | `healp`; see [ability inventory](ABILITY_MATRIX.md) |
| 1507 Thorn Carapace | 507; A(5175535) | Compared literals agree | `spines`; see [ability inventory](ABILITY_MATRIX.md) |
| 1508 Emerald Shield | 508; A(5176017) | Compared literals agree | `reflect`; see [ability inventory](ABILITY_MATRIX.md) |
| 1509 Druidic Staff | 509; A(5176452) | Compared literals agree | `regenerate`; see [ability inventory](ABILITY_MATRIX.md) |
| 1510 Empathic Bond | 510; A(5176897) | Compared literals agree | `empathy`; see [ability inventory](ABILITY_MATRIX.md) |
| 1511 Adrenaline | 511; A(5177340) | Compared literals agree | `adrenaline`; see [ability inventory](ABILITY_MATRIX.md) |
| 1512 Forest Scorpion | 512; A(5177819) | Compared literals agree | `venom`; see [ability inventory](ABILITY_MATRIX.md) |
| 1513 Mitosis | 513; A(5178357) | Compared literals agree | `mitosis`; see [ability inventory](ABILITY_MATRIX.md) |
| 1520 Green Nymph | 520; A(5178844) | Compared literals agree | `adrenaline`; see [ability inventory](ABILITY_MATRIX.md) |
| 1530 Shard of Gratitude | 530; A(5179850) | Compared literals agree | `gratitude`; see [ability inventory](ABILITY_MATRIX.md) |
| 1550 Life Pendulum | 550; A(5180516) | Compared literals agree | `(space)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1600 Burning Pillar | 600; A(5181404) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1601 Ash Eater | 601; A(5181868) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1602 Crimson Dragon | 602; A(5182381) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1603 Fire Spirit | 603; A(5182829) | Compared literals agree | `ablaze`; see [ability inventory](ABILITY_MATRIX.md) |
| 1604 Fire Bolt | 604; A(5183429) | Compared literals agree | `fire bolt`; see [ability inventory](ABILITY_MATRIX.md) |
| 1605 Fire Shield | 605; A(5183906) | Compared literals agree | `firewall`; see [ability inventory](ABILITY_MATRIX.md) |
| 1606 Deflagration | 606; A(5184390) | Compared literals agree | `destroy`; see [ability inventory](ABILITY_MATRIX.md) |
| 1607 Fahrenheit | 607; A(5184874) | Compared literals agree | `fiery`; see [ability inventory](ABILITY_MATRIX.md) |
| 1608 Rain of Fire | 608; A(5185388) | Compared literals agree | `rain of fire`; see [ability inventory](ABILITY_MATRIX.md) |
| 1609 Immolation | 609; A(5185886) | Compared literals agree | `immolate`; see [ability inventory](ABILITY_MATRIX.md) |
| 1610 Lava Golem | 610; A(5186398) | Compared literals agree | `growth`; see [ability inventory](ABILITY_MATRIX.md) |
| 1611 Rage Potion | 611; A(5187028) | Compared literals agree | `rage`; see [ability inventory](ABILITY_MATRIX.md) |
| 1612 Phoenix | 612; A(5187582) | Compared literals agree | `phoenix`; see [ability inventory](ABILITY_MATRIX.md) |
| 1613 Ash | 613; A(5188134) | Compared literals agree | `rebirth`; see [ability inventory](ABILITY_MATRIX.md) |
| 1614 Seraph | 614; A(5188658) | Compared literals agree | `divineshield`; see [ability inventory](ABILITY_MATRIX.md) |
| 1620 Red Nymph | 620; A(5189262) | Compared literals agree | `rage`; see [ability inventory](ABILITY_MATRIX.md) |
| 1630 Shard of Bravery | 630; A(5190313) | Compared literals agree | `bravery`; see [ability inventory](ABILITY_MATRIX.md) |
| 1650 Fire Pendulum | 650; A(5190971) | Compared literals agree | `(space)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1700 Water Pillar | 700; A(5191859) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1701 Chrysaora | 701; A(5192323) | Compared literals agree | `poison`; see [ability inventory](ABILITY_MATRIX.md) |
| 1702 Blue Crawler | 702; A(5192982) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1703 Freeze | 703; A(5193436) | Compared literals agree | `freeze`; see [ability inventory](ABILITY_MATRIX.md) |
| 1704 Ice Bolt | 704; A(5193906) | Compared literals agree | `icebolt`; see [ability inventory](ABILITY_MATRIX.md) |
| 1705 Ice Shield | 705; A(5194344) | Compared literals agree | `ice`; see [ability inventory](ABILITY_MATRIX.md) |
| 1706 Purify | 706; A(5194823) | Compared literals agree | `purify`; see [ability inventory](ABILITY_MATRIX.md) |
| 1707 Arctic Squid | 707; A(5195298) | Compared literals agree | `freeze`; see [ability inventory](ABILITY_MATRIX.md) |
| 1708 Trident | 708; A(5195917) | Compared literals agree | `tsunami`; see [ability inventory](ABILITY_MATRIX.md) |
| 1709 Ice Dragon | 709; A(5196583) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1710 Toadfish | 710; A(5197078) | Compared literals agree | `infection`; see [ability inventory](ABILITY_MATRIX.md) |
| 1711 Mind Flayer | 711; A(5197669) | Compared literals agree | `lobotomize`; see [ability inventory](ABILITY_MATRIX.md) |
| 1712 Nymph's Tears | 712; A(5198232) | Compared literals agree | `nymph`; see [ability inventory](ABILITY_MATRIX.md) |
| 1713 Flooding | 713; A(5198709) | Compared literals agree | `flood`; see [ability inventory](ABILITY_MATRIX.md) |
| 1714 Steam Machine | 714; A(5199253) | Compared literals agree | `steam`; see [ability inventory](ABILITY_MATRIX.md) |
| 1715 Dry Spell | 715; A(5199876) | Compared literals agree | `dry`; see [ability inventory](ABILITY_MATRIX.md) |
| 1720 Nymph Queen | 720; A(5200402) | Compared literals agree | `nymph`; see [ability inventory](ABILITY_MATRIX.md) |
| 1730 Shard of Patience | 730; A(5201501) | Compared literals agree | `patience`; see [ability inventory](ABILITY_MATRIX.md) |
| 1750 Water Pendulum | 750; A(5202181) | Compared literals agree | `(space)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1800 Light Pillar | 800; A(5203062) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1801 Photon | 801; A(5203526) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1802 Golden Dragon | 802; A(5203950) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1803 Pegasus | 803; A(5204503) | Compared literals agree | `dive`; see [ability inventory](ABILITY_MATRIX.md) |
| 1804 Holy Light | 804; A(5205102) | Compared literals agree | `holy light`; see [ability inventory](ABILITY_MATRIX.md) |
| 1805 Solar Shield | 805; A(5205585) | Compared literals agree | `solar`; see [ability inventory](ABILITY_MATRIX.md) |
| 1806 Guardian Angel | 806; A(5206113) | Compared literals agree | `heal`; see [ability inventory](ABILITY_MATRIX.md) |
| 1807 Blessing | 807; A(5206671) | Compared literals agree | `blessing`; see [ability inventory](ABILITY_MATRIX.md) |
| 1808 Reflective Shield | 808; A(5207115) | Compared literals agree | `reflect`; see [ability inventory](ABILITY_MATRIX.md) |
| 1809 Morning Star | 809; A(5207598) | Compared literals agree | `immaterial`; see [ability inventory](ABILITY_MATRIX.md) |
| 1810 Miracle | 810; A(5208059) | Compared literals agree | `miracle`; see [ability inventory](ABILITY_MATRIX.md) |
| 1811 Luciferin | 811; A(5208547) | Compared literals agree | `luciferin`; see [ability inventory](ABILITY_MATRIX.md) |
| 1812 Hope | 812; A(5208993) | Compared literals agree | `hope`; see [ability inventory](ABILITY_MATRIX.md) |
| 1813 Crusader | 813; A(5209527) | Compared literals agree | `endow`; see [ability inventory](ABILITY_MATRIX.md) |
| 1814 Sanctuary | 814; A(5210197) | Compared literals agree | `sanctuary`; see [ability inventory](ABILITY_MATRIX.md) |
| 1820 Light Nymph | 820; A(5210703) | Compared literals agree | `luciferin`; see [ability inventory](ABILITY_MATRIX.md) |
| 1830 Shard of Divinity | 830; A(5212275) | Compared literals agree | `shard`; see [ability inventory](ABILITY_MATRIX.md) |
| 1850 Light Pendulum | 850; A(5212935) | Compared literals agree | `(space)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1900 Wind Pillar | 900; A(5213823) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1901 Dragonfly | 901; A(5214279) | Compared literals agree | `air`; see [ability inventory](ABILITY_MATRIX.md) |
| 1902 Wyrm | 902; A(5214873) | Compared literals agree | `dive`; see [ability inventory](ABILITY_MATRIX.md) |
| 1903 Azure Dragon | 903; A(5215514) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 1904 Fog Shield | 904; A(5216008) | Compared literals agree | `fog`; see [ability inventory](ABILITY_MATRIX.md) |
| 1905 Thunderstorm | 905; A(5216491) | Compared literals agree | `thunderstorm`; see [ability inventory](ABILITY_MATRIX.md) |
| 1906 Flying Weapon | 906; A(5216972) | Compared literals agree | `flying`; see [ability inventory](ABILITY_MATRIX.md) |
| 1907 Firefly Queen | 907; A(5217404) | Compared literals agree | `queen`; see [ability inventory](ABILITY_MATRIX.md) |
| 1908 Firefly | 908; A(5218046) | Compared literals agree | `light`; see [ability inventory](ABILITY_MATRIX.md) |
| 1909 Owl's Eye | 909; A(5218640) | Compared literals agree | `sniper`; see [ability inventory](ABILITY_MATRIX.md) |
| 1910 Unstable Gas | 910; A(5219302) | Compared literals agree | `ignite`; see [ability inventory](ABILITY_MATRIX.md) |
| 1911 Shockwave | 911; A(5219843) | Compared literals agree | `shockwave`; see [ability inventory](ABILITY_MATRIX.md) |
| 1912 Wings | 912; A(5220325) | Compared literals agree | `wings`; see [ability inventory](ABILITY_MATRIX.md) |
| 1913 Sky Blitz | 913; A(5220810) | Compared literals agree | `blitz`; see [ability inventory](ABILITY_MATRIX.md) |
| 1920 Blue Nymph | 920; A(5221300) | Compared literals agree | `unstable gas`; see [ability inventory](ABILITY_MATRIX.md) |
| 1930 Shard of Freedom | 930; A(5222010) | Compared literals agree | `freedom`; see [ability inventory](ABILITY_MATRIX.md) |
| 1950 Air Pendulum | 950; A(5222670) | Compared literals agree | `(space)`; see [ability inventory](ABILITY_MATRIX.md) |
| 2000 Time Factory | 1000; A(5223550) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 2001 Déjà Vu | 1001; A(5224001) | Compared literals agree | `deja vu`; see [ability inventory](ABILITY_MATRIX.md) |
| 2002 Fate Egg | 1002; A(5224641) | Compared literals agree | `hatch`; see [ability inventory](ABILITY_MATRIX.md) |
| 2003 Procrastination | 1003; A(5225208) | Compared literals agree | `delay`; see [ability inventory](ABILITY_MATRIX.md) |
| 2004 Reverse Time | 1004; A(5225693) | Compared literals agree | `reverse time`; see [ability inventory](ABILITY_MATRIX.md) |
| 2005 Golden Hourglass | 1005; A(5226182) | Compared literals agree | `hasten`; see [ability inventory](ABILITY_MATRIX.md) |
| 2006 Devonian Dragon | 1006; A(5226825) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 2007 Anubis | 1007; A(5227320) | Compared literals agree | `immortality`; see [ability inventory](ABILITY_MATRIX.md) |
| 2008 Eternity | 1008; A(5227944) | Compared literals agree | `reverse time`; see [ability inventory](ABILITY_MATRIX.md) |
| 2009 Sundial | 1009; A(5228653) | Compared literals agree | `hasten`; see [ability inventory](ABILITY_MATRIX.md) |
| 2010 Scarab | 1010; A(5229392) | Compared literals agree | `devour`; see [ability inventory](ABILITY_MATRIX.md) |
| 2011 Precognition | 1011; A(5230094) | Compared literals agree | `precognition`; see [ability inventory](ABILITY_MATRIX.md) |
| 2012 Pharaoh | 1012; A(5230541) | Compared literals agree | `scarab`; see [ability inventory](ABILITY_MATRIX.md) |
| 2013 Dune Scorpion | 1013; A(5231161) | Compared literals agree | `neurotoxin`; see [ability inventory](ABILITY_MATRIX.md) |
| 2014 Ghost of the Past | 1014; A(5231663) | Compared literals agree | `obsession`; see [ability inventory](ABILITY_MATRIX.md) |
| 2020 Golden Nymph | 1020; A(5232163) | Compared literals agree | `precognition`; see [ability inventory](ABILITY_MATRIX.md) |
| 2030 Shard of Readiness | 1030; A(5233171) | Compared literals agree | `readiness`; see [ability inventory](ABILITY_MATRIX.md) |
| 2050 Time Pendulum | 1050; A(5233831) | Compared literals agree | `(space)`; see [ability inventory](ABILITY_MATRIX.md) |
| 2100 Obsidian Pillar | 1100; A(5234719) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 2101 Black Dragon | 1101; A(5235183) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 2102 Devourer | 1102; A(5235690) | Compared literals agree | `burrow`; see [ability inventory](ABILITY_MATRIX.md) |
| 2103 Parasite | 1103; A(5236332) | Compared literals agree | `infection`; see [ability inventory](ABILITY_MATRIX.md) |
| 2104 Dusk Mantle | 1104; A(5236866) | Compared literals agree | `dusk`; see [ability inventory](ABILITY_MATRIX.md) |
| 2105 Steal | 1105; A(5237350) | Compared literals agree | `steal`; see [ability inventory](ABILITY_MATRIX.md) |
| 2106 Nightfall | 1106; A(5237828) | Compared literals agree | `nightfall`; see [ability inventory](ABILITY_MATRIX.md) |
| 2107 Vampire Stiletto | 1107; A(5238320) | Compared literals agree | `vampire`; see [ability inventory](ABILITY_MATRIX.md) |
| 2108 Drain Life | 1108; A(5238822) | Compared literals agree | `drain life`; see [ability inventory](ABILITY_MATRIX.md) |
| 2109 Minor Vampire | 1109; A(5239302) | Compared literals agree | `vampire`; see [ability inventory](ABILITY_MATRIX.md) |
| 2110 Liquid Shadow | 1110; A(5239805) | Compared literals agree | `liquid shadow`; see [ability inventory](ABILITY_MATRIX.md) |
| 2111 Gargoyle | 1111; A(5240286) | Compared literals agree | `stone form`; see [ability inventory](ABILITY_MATRIX.md) |
| 2112 Voodoo Doll | 1112; A(5240886) | Compared literals agree | `voodoo`; see [ability inventory](ABILITY_MATRIX.md) |
| 2113 Nightmare | 1113; A(5241373) | Compared literals agree | `nightmare`; see [ability inventory](ABILITY_MATRIX.md) |
| 2114 Cloak | 1114; A(5241813) | Compared literals agree | `cloak`; see [ability inventory](ABILITY_MATRIX.md) |
| 2120 Black Nymph | 1120; A(5242315) | Compared literals agree | `liquid shadow`; see [ability inventory](ABILITY_MATRIX.md) |
| 2130 Shard of Void | 1130; A(5243330) | Compared literals agree | `void`; see [ability inventory](ABILITY_MATRIX.md) |
| 2150 Dark Pendulum | 1150; A(5244000) | Compared literals agree | `(space)`; see [ability inventory](ABILITY_MATRIX.md) |
| 2200 Aether Pillar | 1200; A(5244885) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 2201 Spark | 1201; A(5245349) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 2202 Lightning | 1202; A(5245777) | Compared literals agree | `lightning`; see [ability inventory](ABILITY_MATRIX.md) |
| 2203 Parallel Universe | 1203; A(5246304) | Compared literals agree | `parallel universe`; see [ability inventory](ABILITY_MATRIX.md) |
| 2204 Immortal | 1204; A(5246743) | Compared literals agree | `immaterial`; see [ability inventory](ABILITY_MATRIX.md) |
| 2205 Dimensional Shield | 1205; A(5247258) | Compared literals agree | `phaseshift`; see [ability inventory](ABILITY_MATRIX.md) |
| 2206 Lobotomizer | 1206; A(5247711) | Compared literals agree | `lobotomize`; see [ability inventory](ABILITY_MATRIX.md) |
| 2207 Phase Dragon | 1207; A(5248319) | Compared literals agree | `immaterial`; see [ability inventory](ABILITY_MATRIX.md) |
| 2208 Phase Spider | 1208; A(5248868) | Compared literals agree | `web`; see [ability inventory](ABILITY_MATRIX.md) |
| 2209 Quintessence | 1209; A(5249425) | Compared literals agree | `immortality`; see [ability inventory](ABILITY_MATRIX.md) |
| 2210 Fractal | 1210; A(5249900) | Compared literals agree | `fractal`; see [ability inventory](ABILITY_MATRIX.md) |
| 2211 Mindgate | 1211; A(5250342) | Compared literals agree | `duality`; see [ability inventory](ABILITY_MATRIX.md) |
| 2212 Silence | 1212; A(5250986) | Compared literals agree | `silence`; see [ability inventory](ABILITY_MATRIX.md) |
| 2213 Psion | 1213; A(5251462) | Compared literals agree | `psion`; see [ability inventory](ABILITY_MATRIX.md) |
| 2214 Phase Salvager | 1214; A(5251954) | Compared literals agree | `salvaging`; see [ability inventory](ABILITY_MATRIX.md) |
| 2220 Turquoise Nymph | 1220; A(5252458) | Compared literals agree | `immortality`; see [ability inventory](ABILITY_MATRIX.md) |
| 2230 Shard of Wisdom | 1230; A(5253171) | Compared literals agree | `wisdom`; see [ability inventory](ABILITY_MATRIX.md) |
| 2250 Aether Pendulum | 1250; A(5253781) | Compared literals agree | `(space)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3002 Quantum Tower | 2002; A(5256077) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3011 Mark of Entropy | 2011; A(5256868) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3012 Mark of Death | 2012; A(5257390) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3013 Mark of Gravity | 2013; A(5257902) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3014 Mark of Earth | 2014; A(5258414) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3015 Mark of Life | 2015; A(5258926) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3016 Mark of Fire | 2016; A(5259438) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3017 Mark of Water | 2017; A(5259954) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3018 Mark of Light | 2018; A(5260472) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3019 Mark of Air | 2019; A(5260986) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3020 Mark of Time | 2020; A(5261458) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3021 Mark of Darkness | 2021; A(5261970) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3022 Mark of Aether | 2022; A(5262482) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3027 Dirk | 2027; A(5264366) | Compared literals agree | `dagger`; see [ability inventory](ABILITY_MATRIX.md) |
| 3028 Long Sword | 2028; A(5264805) | Compared literals agree | `sword`; see [ability inventory](ABILITY_MATRIX.md) |
| 3029 Gavel | 2029; A(5265232) | Compared literals agree | `hammer`; see [ability inventory](ABILITY_MATRIX.md) |
| 3032 Malignant Cell | 2032; A(5266746) | atk 0 → 1 at +130 | `infest`; see [ability inventory](ABILITY_MATRIX.md) |
| 3033 Relic | 2033; A(5267190) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3035 Long Bow | 2035; A(5268171) | Compared literals agree | `bow`; see [ability inventory](ABILITY_MATRIX.md) |
| 3036 Tower Shield | 2036; A(5268637) | Compared literals agree | `shield`; see [ability inventory](ABILITY_MATRIX.md) |
| 3100 Amethyst Tower | 2100; A(5274274) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3101 Maxwell's Demon | 2101; A(5274797) | Compared literals agree | `paradox`; see [ability inventory](ABILITY_MATRIX.md) |
| 3102 Micro Abomination | 2102; A(5275466) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3103 Amethyst Dragon | 2103; A(5275898) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3104 Dissipation Field | 2104; A(5276366) | Compared literals agree | `dissipation`; see [ability inventory](ABILITY_MATRIX.md) |
| 3105 Werewolf | 2105; A(5276827) | Compared literals agree | `lycanthropy`; see [ability inventory](ABILITY_MATRIX.md) |
| 3106 Chaos Power | 2106; A(5277379) | Compared literals agree | `chaos power`; see [ability inventory](ABILITY_MATRIX.md) |
| 3107 Supernova | 2107; A(5277864) | Compared literals agree | `supernova`; see [ability inventory](ABILITY_MATRIX.md) |
| 3108 Improved Mutation | 2108; A(5278389) | Compared literals agree | `improve`; see [ability inventory](ABILITY_MATRIX.md) |
| 3109 Discord | 2109; A(5278855) | Compared literals agree | `scramble`; see [ability inventory](ABILITY_MATRIX.md) |
| 3110 Fallen Druid | 2110; A(5279292) | Compared literals agree | `improve`; see [ability inventory](ABILITY_MATRIX.md) |
| 3111 Improved Antimatter | 2111; A(5279845) | Compared literals agree | `antimatter`; see [ability inventory](ABILITY_MATRIX.md) |
| 3112 Butterfly Effect | 2112; A(5280369) | Compared literals agree | `butterfly`; see [ability inventory](ABILITY_MATRIX.md) |
| 3113 Pandemonium | 2113; A(5280969) | Compared literals agree | `pandemonium`; see [ability inventory](ABILITY_MATRIX.md) |
| 3114 Schrödinger's Cat | 2114; A(5281380) | Compared literals agree | `dead/alive`; see [ability inventory](ABILITY_MATRIX.md) |
| 3115 Singularity | 2115; A(5281941) | Compared literals agree | `singularity`; see [ability inventory](ABILITY_MATRIX.md) |
| 3120 Entropy Nymph | 2120; A(5282437) | Compared literals agree | `antimatter`; see [ability inventory](ABILITY_MATRIX.md) |
| 3130 Shard of Serendipity | 2130; A(5283567) | Compared literals agree | `serendipity`; see [ability inventory](ABILITY_MATRIX.md) |
| 3150 Entropy Pendulum | 2150; A(5284253) | Compared literals agree | `(space)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3200 Bone Tower | 2200; A(5285151) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3201 Ivory Dragon | 2201; A(5285636) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3202 Retrovirus | 2202; A(5286159) | Compared literals agree | `plague`; see [ability inventory](ABILITY_MATRIX.md) |
| 3203 Flesh Recluse | 2203; A(5286628) | Compared literals agree | `web`; see [ability inventory](ABILITY_MATRIX.md) |
| 3204 Condor | 2204; A(5287159) | Compared literals agree | `scavenger`; see [ability inventory](ABILITY_MATRIX.md) |
| 3205 Skull Shield | 2205; A(5287592) | Compared literals agree | `unholy`; see [ability inventory](ABILITY_MATRIX.md) |
| 3206 Elite Skeleton | 2206; A(5288044) | Compared literals agree | `undead`; see [ability inventory](ABILITY_MATRIX.md) |
| 3207 Graveyard | 2207; A(5288506) | Compared literals agree | `boneyard`; see [ability inventory](ABILITY_MATRIX.md) |
| 3208 Deadly Poison | 2208; A(5288967) | Compared literals agree | `deadly poison`; see [ability inventory](ABILITY_MATRIX.md) |
| 3209 Improved Plague | 2209; A(5289419) | Compared literals agree | `plague`; see [ability inventory](ABILITY_MATRIX.md) |
| 3210 Arsenic | 2210; A(5289793) | Compared literals agree | `venom`; see [ability inventory](ABILITY_MATRIX.md) |
| 3211 Bone Wall | 2211; A(5290233) | Compared literals agree | `bones`; see [ability inventory](ABILITY_MATRIX.md) |
| 3212 Aflatoxin | 2212; A(5290641) | Compared literals agree | `aflatoxin`; see [ability inventory](ABILITY_MATRIX.md) |
| 3213 Elite Mummy | 2213; A(5291052) | Compared literals agree | `mummy`; see [ability inventory](ABILITY_MATRIX.md) |
| 3214 Deathstalker | 2214; A(5291504) | Compared literals agree | `deadly venom`; see [ability inventory](ABILITY_MATRIX.md) |
| 3215 Soul Catcher | 2215; A(5292031) | Compared literals agree | `soul catch`; see [ability inventory](ABILITY_MATRIX.md) |
| 3220 Death Nymph | 2220; A(5292610) | Compared literals agree | `aflatoxin`; see [ability inventory](ABILITY_MATRIX.md) |
| 3230 Shard of Sacrifice | 2230; A(5293187) | Compared literals agree | `sacrifice`; see [ability inventory](ABILITY_MATRIX.md) |
| 3250 Death Pendulum | 2250; A(5293824) | Compared literals agree | `(space)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3300 Gravity Tower | 2300; A(5294722) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3301 Elite Charger | 2301; A(5295251) | Compared literals agree | `momentum`; see [ability inventory](ABILITY_MATRIX.md) |
| 3302 Elite Armagio | 2302; A(5295860) | Compared literals agree | `gravity pull`; see [ability inventory](ABILITY_MATRIX.md) |
| 3303 Graviton Guard | 2303; A(5296359) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3304 Massive Dragon | 2304; A(5296783) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3305 Gravity Shield | 2305; A(5297243) | Compared literals agree | `weight`; see [ability inventory](ABILITY_MATRIX.md) |
| 3306 Unstoppable | 2306; A(5297699) | Compared literals agree | `momentum`; see [ability inventory](ABILITY_MATRIX.md) |
| 3307 Elite Otyugh | 2307; A(5298146) | Compared literals agree | `devour`; see [ability inventory](ABILITY_MATRIX.md) |
| 3308 Titan | 2308; A(5298693) | Compared literals agree | `momentum`; see [ability inventory](ABILITY_MATRIX.md) |
| 3309 Gravity Force | 2309; A(5299130) | Compared literals agree | `gravity pull`; see [ability inventory](ABILITY_MATRIX.md) |
| 3310 Graviton Firemaster | 2310; A(5299586) | Compared literals agree | `ablaze`; see [ability inventory](ABILITY_MATRIX.md) |
| 3311 Black Hole | 2311; A(5300092) | Compared literals agree | `black hole`; see [ability inventory](ABILITY_MATRIX.md) |
| 3312 Chimera | 2312; A(5300541) | Compared literals agree | `chimera`; see [ability inventory](ABILITY_MATRIX.md) |
| 3313 Trebuchet | 2313; A(5301009) | Compared literals agree | `catapult`; see [ability inventory](ABILITY_MATRIX.md) |
| 3314 Overdrive | 2314; A(5301523) | Compared literals agree | `overdrive`; see [ability inventory](ABILITY_MATRIX.md) |
| 3315 Graviton Salvager | 2315; A(5301971) | Compared literals agree | `salvaging`; see [ability inventory](ABILITY_MATRIX.md) |
| 3320 Gravity Nymph | 2320; A(5302444) | cost 9 → 8 at +215 | `black hole`; see [ability inventory](ABILITY_MATRIX.md) |
| 3330 Shard of Focus | 2330; A(5303126) | Compared literals agree | `accretion`; see [ability inventory](ABILITY_MATRIX.md) |
| 3350 Gravity Pendulum | 2350; A(5304303) | Compared literals agree | `(space)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3400 Stone Tower | 2400; A(5305228) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3401 Elite Antlion | 2401; A(5305705) | Compared literals agree | `burrow`; see [ability inventory](ABILITY_MATRIX.md) |
| 3402 Steel Golem | 2402; A(5306298) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3403 Basalt Dragon | 2403; A(5306722) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3404 Diamond Shield | 2404; A(5307145) | Compared literals agree | `shield`; see [ability inventory](ABILITY_MATRIX.md) |
| 3405 Heavy Armor | 2405; A(5307590) | Compared literals agree | `heavy armor`; see [ability inventory](ABILITY_MATRIX.md) |
| 3406 Gnome Gemfinder | 2406; A(5308052) | Compared literals agree | `earth`; see [ability inventory](ABILITY_MATRIX.md) |
| 3407 Pulverizer | 2407; A(5308532) | Compared literals agree | `destroy`; see [ability inventory](ABILITY_MATRIX.md) |
| 3408 Elite Graboid | 2408; A(5309209) | Compared literals agree | `evolve`; see [ability inventory](ABILITY_MATRIX.md) |
| 3409 Elite Shrieker | 2409; A(5309770) | Compared literals agree | `burrow`; see [ability inventory](ABILITY_MATRIX.md) |
| 3410 Protect Artifact | 2410; A(5310294) | Compared literals agree | `enchant`; see [ability inventory](ABILITY_MATRIX.md) |
| 3411 Quicksand | 2411; A(5310735) | Compared literals agree | `earthquake`; see [ability inventory](ABILITY_MATRIX.md) |
| 3412 Granite Skin | 2412; A(5311142) | Compared literals agree | `stoneskin`; see [ability inventory](ABILITY_MATRIX.md) |
| 3413 Basilisk Blood | 2413; A(5311599) | Compared literals agree | `petrify`; see [ability inventory](ABILITY_MATRIX.md) |
| 3414 Vanadium Warden | 2414; A(5311970) | Compared literals agree | `guard`; see [ability inventory](ABILITY_MATRIX.md) |
| 3415 Shard Golem | 2415; A(5312482) | atk 1 → 0 at +129; def 1 → 0 at +146 | `golem`; see [ability inventory](ABILITY_MATRIX.md) |
| 3420 Earth Nymph | 2420; A(5313013) | Compared literals agree | `petrify`; see [ability inventory](ABILITY_MATRIX.md) |
| 3430 Shard of Integrity | 2430; A(5314096) | atk 1 → 0 at +133; def 1 → 0 at +150 | `integrity`; see [ability inventory](ABILITY_MATRIX.md) |
| 3450 Earth Pendulum | 2450; A(5314681) | Compared literals agree | `(space)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3500 Emerald Tower | 2500; A(5315587) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3501 Jade Dragon | 2501; A(5316072) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3502 Giant Frog | 2502; A(5316591) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3503 Leaf Dragon | 2503; A(5316986) | Compared literals agree | `photosynthesis`; see [ability inventory](ABILITY_MATRIX.md) |
| 3504 Elite Cockatrice | 2504; A(5317662) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3505 Forest Spectre | 2505; A(5318090) | Compared literals agree | `growth`; see [ability inventory](ABILITY_MATRIX.md) |
| 3506 Improved Heal | 2506; A(5318619) | Compared literals agree | `healp`; see [ability inventory](ABILITY_MATRIX.md) |
| 3507 Spine Carapace | 2507; A(5319062) | Compared literals agree | `spines`; see [ability inventory](ABILITY_MATRIX.md) |
| 3508 Jade Shield | 2508; A(5319510) | Compared literals agree | `reflect`; see [ability inventory](ABILITY_MATRIX.md) |
| 3509 Jade Staff | 2509; A(5319878) | Compared literals agree | `regenerate`; see [ability inventory](ABILITY_MATRIX.md) |
| 3510 Feral Bond | 2510; A(5320293) | Compared literals agree | `empathy`; see [ability inventory](ABILITY_MATRIX.md) |
| 3511 Epinephrine | 2511; A(5320706) | Compared literals agree | `adrenaline`; see [ability inventory](ABILITY_MATRIX.md) |
| 3512 Scorpion | 2512; A(5321155) | Compared literals agree | `venom`; see [ability inventory](ABILITY_MATRIX.md) |
| 3513 Mitosis | 2513; A(5321626) | Compared literals agree | `mitosis`; see [ability inventory](ABILITY_MATRIX.md) |
| 3520 Life Nymph | 2520; A(5322083) | Compared literals agree | `adrenaline`; see [ability inventory](ABILITY_MATRIX.md) |
| 3530 Shard of Gratitude | 2530; A(5322710) | Compared literals agree | `gratitude`; see [ability inventory](ABILITY_MATRIX.md) |
| 3550 Life Pendulum | 2550; A(5323338) | Compared literals agree | `(space)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3600 Burning Tower | 2600; A(5324241) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3601 Brimstone Eater | 2601; A(5324748) | Compared literals agree | `fire`; see [ability inventory](ABILITY_MATRIX.md) |
| 3602 Ruby Dragon | 2602; A(5325287) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3603 Fire Spectre | 2603; A(5325747) | Compared literals agree | `ablaze`; see [ability inventory](ABILITY_MATRIX.md) |
| 3604 Fire Lance | 2604; A(5326313) | Compared literals agree | `fire bolt`; see [ability inventory](ABILITY_MATRIX.md) |
| 3605 Fire Buckler | 2605; A(5326760) | Compared literals agree | `firewall`; see [ability inventory](ABILITY_MATRIX.md) |
| 3606 Explosion | 2606; A(5327214) | Compared literals agree | `destroy`; see [ability inventory](ABILITY_MATRIX.md) |
| 3607 Fahrenheit | 2607; A(5327668) | Compared literals agree | `fiery`; see [ability inventory](ABILITY_MATRIX.md) |
| 3608 Fire Storm | 2608; A(5328189) | Compared literals agree | `rain of fire`; see [ability inventory](ABILITY_MATRIX.md) |
| 3609 Cremation | 2609; A(5328657) | Compared literals agree | `cremation`; see [ability inventory](ABILITY_MATRIX.md) |
| 3610 Lava Destroyer | 2610; A(5329146) | Compared literals agree | `growth`; see [ability inventory](ABILITY_MATRIX.md) |
| 3611 Rage Elixir | 2611; A(5329700) | Compared literals agree | `berserk`; see [ability inventory](ABILITY_MATRIX.md) |
| 3612 Minor Phoenix | 2612; A(5330229) | Compared literals agree | `phoenix`; see [ability inventory](ABILITY_MATRIX.md) |
| 3613 Ash | 2613; A(5330751) | Compared literals agree | `rebirth`; see [ability inventory](ABILITY_MATRIX.md) |
| 3614 Seraph | 2614; A(5331245) | Compared literals agree | `divineshield`; see [ability inventory](ABILITY_MATRIX.md) |
| 3620 Fire Nymph | 2620; A(5331823) | Compared literals agree | `berserk`; see [ability inventory](ABILITY_MATRIX.md) |
| 3630 Shard of Bravery | 2630; A(5332498) | Compared literals agree | `bravery`; see [ability inventory](ABILITY_MATRIX.md) |
| 3650 Fire Pendulum | 2650; A(5333122) | Compared literals agree | `(space)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3700 Water Tower | 2700; A(5334029) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3701 Physalia | 2701; A(5334514) | Compared literals agree | `poison`; see [ability inventory](ABILITY_MATRIX.md) |
| 3702 Abyss Crawler | 2702; A(5335139) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3703 Congeal | 2703; A(5335563) | Compared literals agree | `congeal`; see [ability inventory](ABILITY_MATRIX.md) |
| 3704 Ice Lance | 2704; A(5336004) | Compared literals agree | `icebolt`; see [ability inventory](ABILITY_MATRIX.md) |
| 3705 Permafrost Shield | 2705; A(5336375) | Compared literals agree | `ice`; see [ability inventory](ABILITY_MATRIX.md) |
| 3706 Purify | 2706; A(5336836) | Compared literals agree | `purify`; see [ability inventory](ABILITY_MATRIX.md) |
| 3707 Arctic Octopus | 2707; A(5337349) | Compared literals agree | `congeal`; see [ability inventory](ABILITY_MATRIX.md) |
| 3708 Poseidon | 2708; A(5337993) | Compared literals agree | `tsunami`; see [ability inventory](ABILITY_MATRIX.md) |
| 3709 Arctic Dragon | 2709; A(5338582) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3710 Puffer Fish | 2710; A(5339051) | Compared literals agree | `venom`; see [ability inventory](ABILITY_MATRIX.md) |
| 3711 Ulitharid | 2711; A(5339581) | Compared literals agree | `lobotomize`; see [ability inventory](ABILITY_MATRIX.md) |
| 3712 Nymph's Tears | 2712; A(5340124) | Compared literals agree | `nymph`; see [ability inventory](ABILITY_MATRIX.md) |
| 3713 Flooding | 2713; A(5340571) | Compared literals agree | `flood`; see [ability inventory](ABILITY_MATRIX.md) |
| 3714 Steam Machine | 2714; A(5341085) | Compared literals agree | `steam`; see [ability inventory](ABILITY_MATRIX.md) |
| 3715 Dessication | 2715; A(5341678) | Compared literals agree | `dry`; see [ability inventory](ABILITY_MATRIX.md) |
| 3720 Water Nymph | 2720; A(5342221) | Compared literals agree | `nymph`; see [ability inventory](ABILITY_MATRIX.md) |
| 3730 Shard of Patience | 2730; A(5343282) | Compared literals agree | `patience`; see [ability inventory](ABILITY_MATRIX.md) |
| 3750 Water Pendulum | 2750; A(5343926) | Compared literals agree | `(space)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3800 Light Tower | 2800; A(5344824) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3801 Ray of Light | 2801; A(5345305) | Compared literals agree | `light`; see [ability inventory](ABILITY_MATRIX.md) |
| 3802 Light Dragon | 2802; A(5345798) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3803 Elite Pegasus | 2803; A(5346321) | Compared literals agree | `dive`; see [ability inventory](ABILITY_MATRIX.md) |
| 3804 Holy Flash | 2804; A(5346898) | Compared literals agree | `holy light`; see [ability inventory](ABILITY_MATRIX.md) |
| 3805 Solar Buckler | 2805; A(5347323) | Compared literals agree | `solar`; see [ability inventory](ABILITY_MATRIX.md) |
| 3806 Archangel | 2806; A(5347875) | Compared literals agree | `heal`; see [ability inventory](ABILITY_MATRIX.md) |
| 3807 Improved Blessing | 2807; A(5348440) | Compared literals agree | `blessing`; see [ability inventory](ABILITY_MATRIX.md) |
| 3808 Mirror Shield | 2808; A(5348891) | Compared literals agree | `reflect`; see [ability inventory](ABILITY_MATRIX.md) |
| 3809 Morning Glory | 2809; A(5349303) | Compared literals agree | `immaterial`; see [ability inventory](ABILITY_MATRIX.md) |
| 3810 Improved Miracle | 2810; A(5349734) | Compared literals agree | `miracle`; see [ability inventory](ABILITY_MATRIX.md) |
| 3811 Luciferase | 2811; A(5350192) | Compared literals agree | `luciferin`; see [ability inventory](ABILITY_MATRIX.md) |
| 3812 Hope | 2812; A(5350619) | Compared literals agree | `hope`; see [ability inventory](ABILITY_MATRIX.md) |
| 3813 Crusader | 2813; A(5351123) | Compared literals agree | `endow`; see [ability inventory](ABILITY_MATRIX.md) |
| 3814 Sanctuary | 2814; A(5351712) | Compared literals agree | `sanctuary`; see [ability inventory](ABILITY_MATRIX.md) |
| 3820 Light Nymph | 2820; A(5352184) | Compared literals agree | `luciferin`; see [ability inventory](ABILITY_MATRIX.md) |
| 3830 Shard of Divinity | 2830; A(5353215) | Compared literals agree | `shard`; see [ability inventory](ABILITY_MATRIX.md) |
| 3850 Light Pendulum | 2850; A(5353837) | Compared literals agree | `(space)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3900 Wind Tower | 2900; A(5354744) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3901 Damselfly | 2901; A(5355225) | Compared literals agree | `air`; see [ability inventory](ABILITY_MATRIX.md) |
| 3902 Elite Wyrm | 2902; A(5355704) | Compared literals agree | `dive`; see [ability inventory](ABILITY_MATRIX.md) |
| 3903 Sky Dragon | 2903; A(5356369) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 3904 Improved Fog | 2904; A(5356833) | Compared literals agree | `fog`; see [ability inventory](ABILITY_MATRIX.md) |
| 3905 Lightning Storm | 2905; A(5357286) | Compared literals agree | `thunderstorm`; see [ability inventory](ABILITY_MATRIX.md) |
| 3906 Animate Weapon | 2906; A(5357745) | Compared literals agree | `flying`; see [ability inventory](ABILITY_MATRIX.md) |
| 3907 Elite Firefly Queen | 2907; A(5358158) | Compared literals agree | `queen`; see [ability inventory](ABILITY_MATRIX.md) |
| 3908 Elite Firefly | 2908; A(5358820) | Compared literals agree | `fire`; see [ability inventory](ABILITY_MATRIX.md) |
| 3909 Eagle's Eye | 2909; A(5359383) | Compared literals agree | `sniper`; see [ability inventory](ABILITY_MATRIX.md) |
| 3910 Unstable Gas | 2910; A(5360015) | Compared literals agree | `ignite`; see [ability inventory](ABILITY_MATRIX.md) |
| 3911 Shockwave | 2911; A(5360489) | Compared literals agree | `shockwave`; see [ability inventory](ABILITY_MATRIX.md) |
| 3912 Wings | 2912; A(5360941) | Compared literals agree | `wings`; see [ability inventory](ABILITY_MATRIX.md) |
| 3913 Sky Blitz | 2913; A(5361396) | Compared literals agree | `blitz`; see [ability inventory](ABILITY_MATRIX.md) |
| 3920 Air Nymph | 2920; A(5361856) | Compared literals agree | `unstable gas`; see [ability inventory](ABILITY_MATRIX.md) |
| 3930 Shard of Freedom | 2930; A(5362499) | Compared literals agree | `freedom`; see [ability inventory](ABILITY_MATRIX.md) |
| 3950 Air Pendulum | 2950; A(5363125) | Compared literals agree | `(space)`; see [ability inventory](ABILITY_MATRIX.md) |
| 4000 Time Tower | 3000; A(5364028) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 4001 Elite Déjà Vu | 3001; A(5364505) | Compared literals agree | `deja vu`; see [ability inventory](ABILITY_MATRIX.md) |
| 4002 Fate Egg | 3002; A(5365115) | Compared literals agree | `hatch`; see [ability inventory](ABILITY_MATRIX.md) |
| 4003 Turtle Shield | 3003; A(5365689) | Compared literals agree | `delay`; see [ability inventory](ABILITY_MATRIX.md) |
| 4004 Rewind | 3004; A(5366144) | Compared literals agree | `reverse time`; see [ability inventory](ABILITY_MATRIX.md) |
| 4005 Electrum Hourglass | 3005; A(5366603) | Compared literals agree | `hasten`; see [ability inventory](ABILITY_MATRIX.md) |
| 4006 Silurian Dragon | 3006; A(5367165) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 4007 Elite Anubis | 3007; A(5367626) | Compared literals agree | `immortality`; see [ability inventory](ABILITY_MATRIX.md) |
| 4008 Eternity | 3008; A(5368169) | Compared literals agree | `reverse time`; see [ability inventory](ABILITY_MATRIX.md) |
| 4009 Sundial | 3009; A(5368856) | Compared literals agree | `hasten`; see [ability inventory](ABILITY_MATRIX.md) |
| 4010 Elite Scarab | 3010; A(5369419) | Compared literals agree | `devour`; see [ability inventory](ABILITY_MATRIX.md) |
| 4011 Precognition | 3011; A(5370072) | Compared literals agree | `precognition`; see [ability inventory](ABILITY_MATRIX.md) |
| 4012 Pharaoh | 3012; A(5370526) | Compared literals agree | `scarab`; see [ability inventory](ABILITY_MATRIX.md) |
| 4013 Dune Scorpion | 3013; A(5371116) | Compared literals agree | `neurotoxin`; see [ability inventory](ABILITY_MATRIX.md) |
| 4014 Ghost of the Past | 3014; A(5371588) | Compared literals agree | `obsession`; see [ability inventory](ABILITY_MATRIX.md) |
| 4020 Golden Nymph | 3020; A(5372058) | Compared literals agree | `precognition`; see [ability inventory](ABILITY_MATRIX.md) |
| 4030 Shard of Readiness | 3030; A(5373036) | Compared literals agree | `readiness`; see [ability inventory](ABILITY_MATRIX.md) |
| 4050 Time Pendulum | 3050; A(5373657) | Compared literals agree | `(space)`; see [ability inventory](ABILITY_MATRIX.md) |
| 4100 Obsidian Tower | 3100; A(5374564) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 4101 Obsidian Dragon | 3101; A(5375049) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 4102 Pest | 3102; A(5375572) | Compared literals agree | `burrow`; see [ability inventory](ABILITY_MATRIX.md) |
| 4103 Bloodsucker | 3103; A(5376184) | Compared literals agree | `infection`; see [ability inventory](ABILITY_MATRIX.md) |
| 4104 Improved Dusk | 3104; A(5376688) | Compared literals agree | `dusk`; see [ability inventory](ABILITY_MATRIX.md) |
| 4105 Improved Steal | 3105; A(5377142) | Compared literals agree | `steal`; see [ability inventory](ABILITY_MATRIX.md) |
| 4106 Eclipse | 3106; A(5377590) | Compared literals agree | `eclipse`; see [ability inventory](ABILITY_MATRIX.md) |
| 4107 Vampire Dagger | 3107; A(5378050) | Compared literals agree | `vampire`; see [ability inventory](ABILITY_MATRIX.md) |
| 4108 Siphon Life | 3108; A(5378522) | Compared literals agree | `drain life`; see [ability inventory](ABILITY_MATRIX.md) |
| 4109 Vampire | 3109; A(5378972) | Compared literals agree | `vampire`; see [ability inventory](ABILITY_MATRIX.md) |
| 4110 Liquid Shadow | 3110; A(5379482) | Compared literals agree | `liquid shadow`; see [ability inventory](ABILITY_MATRIX.md) |
| 4111 Gargoyle | 3111; A(5379933) | Compared literals agree | `stone form`; see [ability inventory](ABILITY_MATRIX.md) |
| 4112 Voodoo Doll | 3112; A(5380503) | Compared literals agree | `voodoo`; see [ability inventory](ABILITY_MATRIX.md) |
| 4113 Nightmare | 3113; A(5380965) | Compared literals agree | `nightmare`; see [ability inventory](ABILITY_MATRIX.md) |
| 4114 Cloak | 3114; A(5381417) | Compared literals agree | `cloak`; see [ability inventory](ABILITY_MATRIX.md) |
| 4120 Dark Nymph | 3120; A(5381889) | Compared literals agree | `liquid shadow`; see [ability inventory](ABILITY_MATRIX.md) |
| 4130 Shard of Void | 3130; A(5382874) | Compared literals agree | `void`; see [ability inventory](ABILITY_MATRIX.md) |
| 4150 Dark Pendulum | 3150; A(5383512) | Compared literals agree | `(space)`; see [ability inventory](ABILITY_MATRIX.md) |
| 4200 Aether Tower | 3200; A(5384414) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 4201 Ball Lightning | 3201; A(5384899) | Compared literals agree | `(none)`; see [ability inventory](ABILITY_MATRIX.md) |
| 4202 Thunderbolt | 3202; A(5385297) | Compared literals agree | `lightning`; see [ability inventory](ABILITY_MATRIX.md) |
| 4203 Twin Universe | 3203; A(5385794) | Compared literals agree | `parallel universe`; see [ability inventory](ABILITY_MATRIX.md) |
| 4204 Elite Immortal | 3204; A(5386203) | Compared literals agree | `immaterial`; see [ability inventory](ABILITY_MATRIX.md) |
| 4205 Phase Shield | 3205; A(5386688) | Compared literals agree | `phaseshift`; see [ability inventory](ABILITY_MATRIX.md) |
| 4206 Electrocutor | 3206; A(5387148) | Compared literals agree | `lobotomize`; see [ability inventory](ABILITY_MATRIX.md) |
| 4207 Elite Phase Dragon | 3207; A(5387675) | Compared literals agree | `immaterial`; see [ability inventory](ABILITY_MATRIX.md) |
| 4208 Phase Recluse | 3208; A(5388194) | Compared literals agree | `web`; see [ability inventory](ABILITY_MATRIX.md) |
| 4209 Quintessence | 3209; A(5388721) | Compared literals agree | `immortality`; see [ability inventory](ABILITY_MATRIX.md) |
| 4210 Fractal | 3210; A(5389166) | Compared literals agree | `fractal`; see [ability inventory](ABILITY_MATRIX.md) |
| 4211 Mindgate | 3211; A(5389578) | Compared literals agree | `duality`; see [ability inventory](ABILITY_MATRIX.md) |
| 4212 Silence | 3212; A(5390192) | Compared literals agree | `silence`; see [ability inventory](ABILITY_MATRIX.md) |
| 4213 Psion | 3213; A(5390638) | Compared literals agree | `psion`; see [ability inventory](ABILITY_MATRIX.md) |
| 4214 Phase Salvager | 3214; A(5391100) | Compared literals agree | `salvaging`; see [ability inventory](ABILITY_MATRIX.md) |
| 4220 Aether Nymph | 3220; A(5391574) | Compared literals agree | `immortality`; see [ability inventory](ABILITY_MATRIX.md) |
| 4230 Shard of Wisdom | 3230; A(5392606) | Compared literals agree | `wisdom`; see [ability inventory](ABILITY_MATRIX.md) |
| 4250 Aether Pendulum | 3250; A(5393186) | Compared literals agree | `(space)`; see [ability inventory](ABILITY_MATRIX.md) |

## Unmapped original frames

These are accounted for separately; absence of an ID in the modern catalogue is not proof of missing reachable content. Alias candidates below have equal extracted literal fields after excluding position and rarity. That does not prove every caller treats the IDs alike.

| Frame; tag | Definition / classification |
| --- | --- |
| 1; A(5109955) | Empty definition |
| 3; A(5110526) | Empty definition |
| 23; A(5116397) | Empty definition |
| 25; A(5116786) | Empty equipment sentinel candidate (`none`); confirm every caller |
| 26; A(5117274) | Empty equipment sentinel candidate (`none`); confirm every caller |
| 30; A(5119082) | Literal alias candidate of current 1830 |
| 31; A(5119686) | Literal alias candidate of current 1530 |
| 34; A(5121208) | Literal alias candidate of current 2030 |
| 37; A(5122757) | Literal alias candidate of current 1230 |
| 38; A(5123374) | Literal alias candidate of current 2130 |
| 39; A(5123984) | Literal alias candidate of current 1730 |
| 41; A(5124556) | Literal alias candidate of current 1130, 3130 |
| 42; A(5125117) | Literal alias candidate of current 1330 |
| 43; A(5125714) | Literal alias candidate of current 1630 |
| 44; A(5126315) | Literal alias candidate of current 1430 |
| 45; A(5126859) | Literal alias candidate of current 2230 |
| 46; A(5127416) | Literal alias candidate of current 1930 |
| 121; A(5137403) | Empty definition |
| 221; A(5147831) | Empty definition |
| 321; A(5158514) | Empty definition |
| 340; A(5159554) | Literal alias candidate of current 1312 |
| 421; A(5169967) | Empty definition |
| 521; A(5179459) | Empty definition |
| 621; A(5189918) | Empty definition |
| 721; A(5201102) | Empty definition |
| 821; A(5211433) | Unmapped creature, skill `moo`; reachability/catalogue policy unresolved |
| 822; A(5211898) | Empty definition |
| 1021; A(5232780) | Empty definition |
| 1121; A(5242939) | Empty definition |
| 2003; A(5256495) | Empty definition |
| 2023; A(5262986) | Empty definition |
| 2025; A(5263383) | Empty equipment sentinel candidate (`none`); confirm every caller |
| 2026; A(5263876) | Empty equipment sentinel candidate (`none`); confirm every caller |
| 2030; A(5265662) | Literal alias candidate of current 3830 |
| 2031; A(5266199) | Literal alias candidate of current 3530 |
| 2034; A(5267647) | Literal alias candidate of current 4030 |
| 2037; A(5269050) | Literal alias candidate of current 3230 |
| 2038; A(5269638) | Literal alias candidate of current 4130 |
| 2039; A(5270214) | Literal alias candidate of current 3730 |
| 2041; A(5270753) | Literal alias candidate of current 1130, 3130 |
| 2042; A(5271372) | Literal alias candidate of current 3330 |
| 2043; A(5271939) | Literal alias candidate of current 3630 |
| 2044; A(5272508) | Literal alias candidate of current 3430 |
| 2045; A(5273024) | Literal alias candidate of current 4230 |
| 2046; A(5273549) | Literal alias candidate of current 3930 |
| 2121; A(5283172) | Empty definition |
| 2340; A(5303739) | Literal alias candidate of current 3312 |
| 2421; A(5313697) | Empty definition |
| 2721; A(5342887) | Empty definition |
| 2821; A(5352820) | Empty definition |
| 3021; A(5372645) | Empty definition |
| 3121; A(5382483) | Empty definition |
| 3221; A(5392207) | Empty definition |

## Limits and next checks

All current catalogue rows have a frame match. Cost differences for 1320/3320 are confirmed literal/runtime differences. Shard Golem 1415/3415 has dynamic initialization; the literal difference alone is not proof of a defect, but separate initialization and native diagnostics now establish the placement/recipe gaps G31–G33. Integrity 1430/3430 also has dynamic original creature fields and current spell representation; its literal 1/1 is not a printed-stat parity requirement. Upgraded Cell 3032 has literal attack 0 versus current 1; ordinary Aflatoxin creates the base Cell, so reachability of the upgraded row must be established before changing it. Base/upgrade and alias behavior need tests rather than assuming a uniform +2000 rule.

# Client dispatch inventory

Structural denominator: 1,749 DoAction blocks + 289 button-action blocks, containing 145,944 decoded action records, 4,087 If/Jump records and 68 function definitions. Functions include non-engine account/UI helpers. These counts are not a semantic completion percentage. An independently implemented raw record-length walker matched every decoded instruction boundary and branch destination; it does not validate all AVM1 semantics.

The sole PlaceObject3 with the ClipActions flag (tag 5409103, character 1763, instance `card1`) has zero all-event flags and an empty handler list. The remaining unresolved ordering is frame/button scheduling and dynamic calls, not a hidden handler in this placement.

The convenience expression renderer has unsupported operations in 139 blocks; its output is a navigation aid only. Raw action records remain authoritative. Unnamed opcodes in the initial decoder include DefineLocal (0x3c), StringLength (0x14), GetURL (0x83), GetTime (0x34) and CloneSprite (0x24). No Try/With action records were found by the walker. The [Adobe format specification](https://open-flash.github.io/mirrors/swf-spec-19.pdf) corroborates record layouts and function-body boundaries; no second full AVM1 engine has validated execution.

The portable [action coverage CSV](ACTION_COVERAGE.csv) accounts for every one of the 2,038 blocks, with owner/frame or button extraction index, decompressed payload location, payload fingerprint and coverage status. A status of “contains reviewed slices” does not validate every instruction in that block. Unreviewed blocks are explicitly retained. The CSV contains metadata only, not recovered action instructions.

## All function definitions

Each function is accounted for here; a location is not a completed semantic audit.

| Function | Tag : instruction | Treatment / remaining boundary |
| --- | --- | --- |
| `template` | A(39737):3789 | Account/catalogue/UI boundary indexed; not evidence of historical server behavior |
| `adjfo` | A(39737):3892 | Account/catalogue/UI boundary indexed; not evidence of historical server behavior |
| `retfo` | A(39737):3967 | Account/catalogue/UI boundary indexed; not evidence of historical server behavior |
| `addwon` | A(39737):4005 | Account/catalogue/UI boundary indexed; not evidence of historical server behavior |
| `adjwon` | A(39737):4106 | Account/catalogue/UI boundary indexed; not evidence of historical server behavior |
| `retwon` | A(39737):4182 | Account/catalogue/UI boundary indexed; not evidence of historical server behavior |
| `addele` | A(39737):4221 | Account/catalogue/UI boundary indexed; not evidence of historical server behavior |
| `adjele` | A(39737):4322 | Account/catalogue/UI boundary indexed; not evidence of historical server behavior |
| `retele` | A(39737):4398 | Account/catalogue/UI boundary indexed; not evidence of historical server behavior |
| `addcod` | A(39737):4437 | Account/catalogue/UI boundary indexed; not evidence of historical server behavior |
| `adjcod` | A(39737):4511 | Account/catalogue/UI boundary indexed; not evidence of historical server behavior |
| `retcod` | A(39737):4563 | Account/catalogue/UI boundary indexed; not evidence of historical server behavior |
| `addsco` | A(39737):4602 | Account/catalogue/UI boundary indexed; not evidence of historical server behavior |
| `adjsco` | A(39737):4703 | Account/catalogue/UI boundary indexed; not evidence of historical server behavior |
| `retsco` | A(39737):4779 | Account/catalogue/UI boundary indexed; not evidence of historical server behavior |
| `addcha` | A(39737):4818 | Account/catalogue/UI boundary indexed; not evidence of historical server behavior |
| `adjcha` | A(39737):4945 | Account/catalogue/UI boundary indexed; not evidence of historical server behavior |
| `retcha` | A(39737):5047 | Account/catalogue/UI boundary indexed; not evidence of historical server behavior |
| `addhp` | A(39737):5086 | Reviewed helper slice; caller/global coverage remains bounded |
| `adjhp` | A(39737):5383 | Reviewed helper slice; caller/global coverage remains bounded |
| `rethp` | A(39737):5537 | Reviewed helper slice; caller/global coverage remains bounded |
| `addhpe` | A(39737):5575 | Reviewed helper slice; caller/global coverage remains bounded |
| `adjhpe` | A(39737):5873 | Reviewed helper slice; caller/global coverage remains bounded |
| `rethpe` | A(39737):6028 | Reviewed helper slice; caller/global coverage remains bounded |
| `addpoe` | A(39737):6067 | Reviewed helper slice; caller/global coverage remains bounded |
| `adjpoe` | A(39737):6472 | Reviewed helper slice; caller/global coverage remains bounded |
| `retpoe` | A(39737):6852 | Reviewed helper slice; caller/global coverage remains bounded |
| `addpo` | A(39737):6891 | Reviewed helper slice; caller/global coverage remains bounded |
| `adjpo` | A(39737):7295 | Reviewed helper slice; caller/global coverage remains bounded |
| `retpo` | A(39737):7674 | Reviewed helper slice; caller/global coverage remains bounded |
| `deshield` | A(39737):7712 | Engine dispatch indexed; selected paths reviewed, full caller/interaction semantics unresolved |
| `disarm` | A(39737):7890 | Engine dispatch indexed; selected paths reviewed, full caller/interaction semantics unresolved |
| `deshielde` | A(39737):8114 | Engine dispatch indexed; selected paths reviewed, full caller/interaction semantics unresolved |
| `disarme` | A(39737):8293 | Engine dispatch indexed; selected paths reviewed, full caller/interaction semantics unresolved |
| `dbupdate` | A(39737):8518 | Account/catalogue/UI boundary indexed; not evidence of historical server behavior |
| `newseed` | A(39737):11114 | Reviewed helper slice; caller/global coverage remains bounded |
| `rand` | A(39737):11261 | Reviewed helper slice; caller/global coverage remains bounded |
| `rearrangee` | A(39737):11447 | Reviewed helper slice; caller/global coverage remains bounded |
| `rearrange` | A(39737):11705 | Reviewed helper slice; caller/global coverage remains bounded |
| `addq` | A(39737):11962 | Reviewed helper slice; caller/global coverage remains bounded |
| `adjq` | A(39737):12161 | Reviewed helper slice; caller/global coverage remains bounded |
| `retq` | A(39737):12328 | Reviewed helper slice; caller/global coverage remains bounded |
| `qadjust` | A(39737):12525 | Reviewed helper slice; caller/global coverage remains bounded |
| `addqe` | A(39737):13302 | Reviewed helper slice; caller/global coverage remains bounded |
| `adjqe` | A(39737):13502 | Reviewed helper slice; caller/global coverage remains bounded |
| `retqe` | A(39737):13670 | Reviewed helper slice; caller/global coverage remains bounded |
| `qadjuste` | A(39737):13868 | Reviewed helper slice; caller/global coverage remains bounded |
| `displaydeck` | A(39737):14627 | Account/catalogue/UI boundary indexed; not evidence of historical server behavior |
| `displaybazaar` | A(39737):15392 | Account/catalogue/UI boundary indexed; not evidence of historical server behavior |
| `displaycards` | A(39737):15989 | Account/catalogue/UI boundary indexed; not evidence of historical server behavior |
| `autotarget` | A(39737):17057 | Engine dispatch indexed; selected paths reviewed, full caller/interaction semantics unresolved |
| `onScoresReceived` | A(39737):54929 | Account/catalogue/UI boundary indexed; not evidence of historical server behavior |
| `sync` | A(96403):2434 | Engine dispatch indexed; selected paths reviewed, full caller/interaction semantics unresolved |
| `permanentskills` | A(96403):3833 | Engine dispatch indexed; selected paths reviewed, full caller/interaction semantics unresolved |
| `creatureskills` | A(96403):6175 | Engine dispatch indexed; selected paths reviewed, full caller/interaction semantics unresolved |
| `voodoo` | A(96403):14695 | Engine dispatch indexed; selected paths reviewed, full caller/interaction semantics unresolved |
| `deathtrigger` | A(96403):16214 | Reviewed helper slice; caller/global coverage remains bounded |
| `pseudodeath` | A(96403):18485 | Engine dispatch indexed; selected paths reviewed, full caller/interaction semantics unresolved |
| `forcedecloake` | A(96403):19110 | Engine dispatch indexed; selected paths reviewed, full caller/interaction semantics unresolved |
| `forcedecloak` | A(96403):19595 | Engine dispatch indexed; selected paths reviewed, full caller/interaction semantics unresolved |
| `decloak` | A(96403):19829 | Engine dispatch indexed; selected paths reviewed, full caller/interaction semantics unresolved |
| `hpcorrect` | A(96403):20481 | Engine dispatch indexed; selected paths reviewed, full caller/interaction semantics unresolved |
| `mylevel` | A(96403):20727 | Account/catalogue/UI boundary indexed; not evidence of historical server behavior |
| `patience` | A(96403):20972 | Reviewed helper slice; caller/global coverage remains bounded |
| `patiencee` | A(96403):21766 | Reviewed helper slice; caller/global coverage remains bounded |
| `reshard` | A(96403):22561 | Engine dispatch indexed; selected paths reviewed, full caller/interaction semantics unresolved |
| `drawcard` | A(96403):24206 | Reviewed helper slice; caller/global coverage remains bounded |
| `mindgate` | A(96403):24726 | Reviewed helper slice; caller/global coverage remains bounded |

## Root actions

Includes all 109 root DoAction blocks. Frames 152–249 contain setup/battle/results; earlier network setup and later economy screens have client logic but cannot authenticate historical server decisions.

| Frame / label | DoAction tag | Domain |
| --- | --- | --- |
| 1 / cardsdata | A(71) | Shared definitions |
| 1 / cardsdata | A(493) | Shared definitions |
| 2 / elements2scripts | A(39737) | Shared definitions |
| 2 / elements2scripts | A(96403) | Shared definitions |
| 3 / elements2scripts | A(792630) | Menu/network/economy boundary |
| 4 / load | A(793460) | Menu/network/economy boundary |
| 5 / load | A(794767) | Menu/network/economy boundary |
| 6 / startkong | A(794805) | Menu/network/economy boundary |
| 7 / start | A(799817) | Menu/network/economy boundary |
| 9 / autologin | A(801896) | Menu/network/economy boundary |
| 13 / autoloop | A(802318) | Menu/network/economy boundary |
| 14 / linklogin | A(805330) | Menu/network/economy boundary |
| 18 / linkloop | A(806394) | Menu/network/economy boundary |
| 30 / linkloop | A(809820) | Menu/network/economy boundary |
| 31 / login | A(809922) | Menu/network/economy boundary |
| 35 / loginloop | A(810909) | Menu/network/economy boundary |
| 36 / loginloop | A(813279) | Menu/network/economy boundary |
| 37 / insertform | A(813349) | Menu/network/economy boundary |
| 38 / insertformk | A(828806) | Menu/network/economy boundary |
| 39 / insert | A(829745) | Menu/network/economy boundary |
| 43 / insertloop | A(831420) | Menu/network/economy boundary |
| 44 / insertloop | A(832051) | Menu/network/economy boundary |
| 45 / inserted | A(832093) | Menu/network/economy boundary |
| 48 / select | A(838588) | Menu/network/economy boundary |
| 49 / morph | A(5413896) | Menu/network/economy boundary |
| 50 / morph | A(5628833) | Menu/network/economy boundary |
| 55 / codeloop | A(5629298) | Menu/network/economy boundary |
| 56 / codeok | A(5629935) | Menu/network/economy boundary |
| 57 / codedone | A(5632050) | Menu/network/economy boundary |
| 61 / menu | A(5632505) | Menu/network/economy boundary |
| 62 / quests | A(5676048) | Menu/network/economy boundary |
| 63 / t500 | A(5695054) | Menu/network/economy boundary |
| 69 / pvploop | A(5711411) | Menu/network/economy boundary |
| 70 / pvpready | A(5712564) | Menu/network/economy boundary |
| 71 / pvpveryready | A(5724750) | Menu/network/economy boundary |
| 72 / duelpvp | A(5736043) | Menu/network/economy boundary |
| 76 / rpvp | A(5742197) | Menu/network/economy boundary |
| 80 / killloop | A(5744365) | Menu/network/economy boundary |
| 81 / findgame | A(5745141) | Menu/network/economy boundary |
| 85 / slaverpvp | A(5746537) | Menu/network/economy boundary |
| 86 / slave | A(5747462) | Menu/network/economy boundary |
| 91 / negotiating | A(5747651) | Menu/network/economy boundary |
| 92 / slaveload | A(5748056) | Menu/network/economy boundary |
| 111 / slaveloop | A(5748261) | Menu/network/economy boundary |
| 112 / masterrpvp | A(5749127) | Menu/network/economy boundary |
| 116 / insertrpvp | A(5749687) | Menu/network/economy boundary |
| 117 / masterload | A(5750107) | Menu/network/economy boundary |
| 150 / rpvploop | A(5750340) | Menu/network/economy boundary |
| 151 / rpvpready | A(5751258) | Menu/network/economy boundary |
| 152 / game | A(5755589) | Battle/setup/result dispatch |
| 153 / initiate | A(6463485) | Battle/setup/result dispatch |
| 154 / automulligan | A(6467371) | Battle/setup/result dispatch |
| 155 / automulligan | A(6468616) | Battle/setup/result dispatch |
| 156 / discard | A(6476722) | Battle/setup/result dispatch |
| 157 / discard | A(6477201) | Battle/setup/result dispatch |
| 158 / maintain | A(6477249) | Battle/setup/result dispatch |
| 159 / dloop | A(6478869) | Battle/setup/result dispatch |
| 160 / dloop | A(6479178) | Battle/setup/result dispatch |
| 161 / dloop | A(6479305) | Battle/setup/result dispatch |
| 162 / dloop | A(6479368) | Battle/setup/result dispatch |
| 163 / dloop | A(6479414) | Battle/setup/result dispatch |
| 164 / mloop | A(6479444) | Battle/setup/result dispatch |
| 167 / mloop | A(6479757) | Battle/setup/result dispatch |
| 169 / pvpstandby | A(6479822) | Battle/setup/result dispatch |
| 170 / edraw | A(6480633) | Battle/setup/result dispatch |
| 171 / edraw | A(6482073) | Battle/setup/result dispatch |
| 173 / eAI | A(6482256) | Battle/setup/result dispatch |
| 185 / notyet | A(6487438) | Battle/setup/result dispatch |
| 186 / notyet | A(6487710) | Battle/setup/result dispatch |
| 188 / notyet | A(6489852) | Battle/setup/result dispatch |
| 189 / discarde | A(6491713) | Battle/setup/result dispatch |
| 191 / maintaine | A(6492614) | Battle/setup/result dispatch |
| 192 / dloope | A(6493847) | Battle/setup/result dispatch |
| 193 / dloope | A(6494158) | Battle/setup/result dispatch |
| 194 / dloope | A(6494286) | Battle/setup/result dispatch |
| 195 / dloope | A(6494351) | Battle/setup/result dispatch |
| 196 / dloope | A(6494398) | Battle/setup/result dispatch |
| 197 / mloope | A(6494428) | Battle/setup/result dispatch |
| 200 / mloope | A(6494743) | Battle/setup/result dispatch |
| 201 / mloope | A(6494790) | Battle/setup/result dispatch |
| 202 / draw | A(6495394) | Battle/setup/result dispatch |
| 203 / draw2 | A(6495612) | Battle/setup/result dispatch |
| 239 / standby | A(6496026) | Battle/setup/result dispatch |
| 240 / standby | A(6497067) | Battle/setup/result dispatch |
| 241 / standby | A(6497628) | Battle/setup/result dispatch |
| 242 / lose | A(6497727) | Battle/setup/result dispatch |
| 243 / lose | A(6498561) | Battle/setup/result dispatch |
| 244 / lose | A(6504667) | Battle/setup/result dispatch |
| 246 / tomenu | A(6505555) | Battle/setup/result dispatch |
| 247 / win | A(6505647) | Battle/setup/result dispatch |
| 248 / win | A(6506330) | Battle/setup/result dispatch |
| 249 / win | A(6578577) | Battle/setup/result dispatch |
| 250 / t500build | A(6578681) | Menu/network/economy boundary |
| 252 / manage | A(6592423) | Menu/network/economy boundary |
| 253 / manage | A(6598063) | Menu/network/economy boundary |
| 254 / manage | A(6633337) | Menu/network/economy boundary |
| 255 / bazaar | A(6633369) | Menu/network/economy boundary |
| 256 / bazaar | A(6636446) | Menu/network/economy boundary |
| 257 / bazaar | A(6655447) | Menu/network/economy boundary |
| 258 / upgrade | A(6655498) | Menu/network/economy boundary |
| 259 / upgrade | A(6656128) | Menu/network/economy boundary |
| 260 / upgrade | A(6669386) | Menu/network/economy boundary |
| 261 / scan | A(6669410) | Menu/network/economy boundary |
| 262 / scanloop | A(6669547) | Menu/network/economy boundary |
| 263 / scanloop | A(6669637) | Menu/network/economy boundary |
| 265 / oracle | A(6670934) | Menu/network/economy boundary |
| 266 / oracle | A(6719918) | Menu/network/economy boundary |
| 269 / zodiacloop | A(6721505) | Menu/network/economy boundary |
| 271 / oracleloop | A(6721608) | Menu/network/economy boundary |

## Sprite and button responsibility map

| Owner | Role / current coverage |
| --- | --- |
| 1763 / 1847 | 531 definition actions each; literal comparison complete, dynamic/inherited semantics partial. |
| 2618 / 2674 | Mirrored creature initialization, idle and turn paths; ordinary attack trace reviewed. |
| 2539 / 2567 | Permanent/equipment turn paths; generation, upkeep and ordinary weapon slices reviewed. |
| 2521 | 121 effect/death actions; death entry/replacement reviewed locally, frame timing unresolved. |
| 2708 / 2724 | Avatar effect dispatch; poison/cure/heal sound associations reviewed. |
| 2631 button | Human hand action and target-selection entry; payment, Neurotoxin and cancellation connection reviewed. |
| 2617 / 2673 buttons | Creature target handlers; effect slices indexed and selected formulas reviewed. |
| 2380 / 2644 buttons | Player target handlers; reflection exceptions, damage and Purify reviewed locally. |
| 2538 / 2543 and counterparts | Permanent targeting/activation; inventory anchors, incomplete interaction proof. |
| 2719 / 2718 button | Selection/cancel continuation; cancellation refund/poison rollback reviewed. |

Other sprites and buttons remain in the private structural inventory. Their existence has been counted, not silently treated as decorative or semantically verified. Cross-instance placement and dynamic target identity are still required to close global ordering.

# Combat Damage Matrix

Authoritative reference for the four-type damage system, the layered defense model, the per-hit resolution pipeline, and the harvest-tool mapping. Read this before changing a combat or defense sub-phase. All numbers are **starting values** — tunable handles, not laws.

Related docs: `docs/FESTQUEST_2027.md` (overworld melee, harvest), [elements.md](elements.md) (TCG element system — distinct from this physical sub-type system), `docs/CORE_DATA_SPINE.md` (resource/schema rules).

---

## 1. Design philosophy

The four physical sub-types are not "more or less damage." They are **four different answers to the problem of a defended enemy**:

- **Slash** — *exploit* the undefended. Weak against any guard, devastating against exposed flesh. The finisher; carries bleed.
- **Chop** — *destroy* the defense. Splits shields, grinds armor integrity down. Attrition.
- **Pierce** — *circumvent* the defense. High-variance bypass roll vs shields; finds the gaps in armor. The gambler.
- **Blunt** — *ignore* the defense. Transmits force through it reliably, and controls the fight via stagger. Reliable + crowd control.

This yields rock-paper-scissors rather than a stat check, and maps onto the pirate fiction (low-armor sailors, the occasional armored officer/marine, bucklers and boarding shields). It also completes the harvest mapping: chop→wood, blunt→stone/ore.

Two stats dormant since the single-blade work go live here: **`weight`** drives stagger, and the **damage profile** stops being decorative.

---

## 2. Layered defense model

A target (`Damageable`) has up to three nested layers, resolved outer→inner. The earlier "unarmored / armored / shielded" classes are NOT a separate enum — they **emerge** from which layers a target has, keeping enemy authoring trivial.

| Layer | Nature | Key fields |
|---|---|---|
| **Shield** | Directional (front-arc only), destructible | `shield_integrity`, `shield_max`, `shield_arc_deg`, `shield_facing` |
| **Armor** | Non-directional reduction, destructible; reduction scales with remaining integrity | `armor_value`, `armor_integrity`, `armor_max` |
| **Flesh (HP)** | Life total + bleed accumulator | `hp`, `poise`, `poise_max`, `bleed_stacks` |

Authoring shorthand:
- Unarmored sailor → no shield, no armor.
- Boarding shieldman → shield only.
- Officer → armor only.
- Elite/boss → both (must be sequenced: break shield → deal with armor).

### Integrity regeneration (locked decision)

- **Shield integrity regenerates** after `SHIELD_REGEN_DELAY = 4.0s` disengaged, at `SHIELD_REGEN_RATE`/s. A dented board recovers — shield-break is a momentary opening to exploit *now*.
- **Armor integrity is permanent** for the encounter. Deforming plate is a real commitment; chop-grinding an elite sticks.
- **Poise regenerates** continuously at `POISE_REGEN_RATE`/s after `POISE_REGEN_DELAY = 1.5s`.

---

## 3. The four types at a glance

| Type | Role | Flesh mult | Stagger weight | Harvest |
|---|---|---|---|---|
| Slash | Finisher vs exposed flesh (+ bleed) | ×1.30 | 0.3 | — |
| Pierce | Gap-finder / shield-gambler | ×0.95 | 0.2 | — |
| Chop | Defense-breaker | ×1.15 | 0.6 | Wood |
| Blunt | Force-through + control | ×1.05 | 1.0 | Stone / ore |

Slash hits hardest on bare flesh but is worst at *reaching* flesh. Blunt hits softest but always transmits *something* and dominates stagger. That tension is the core balance.

---

## 4. vs Shield (front-arc hits only; flank/rear skips this layer entirely)

| Type | Mechanic | Starting values |
|---|---|---|
| Slash | Blocked; chips integrity slightly; no leak. | `shield_dmg ×0.25`, `flesh_leak 0.0` |
| Chop | Destroys integrity fast; small leak through. | `shield_dmg ×2.0`, `flesh_leak ×0.25` |
| Pierce | **Bypass roll**: on success the portion ignores the shield and proceeds to armor/flesh; on fail, blocked. | `bypass_chance 0.35`, blocked `shield_dmg ×0.2` |
| Blunt | **Always transmits** a fraction (concussion through the board); applies **full stagger even when blocked**. | `transmit ×0.40`, `shield_dmg ×0.3`, full stagger |

Pierce vs blunt distinction: **pierce is all-or-nothing** (high-variance slip-through, great when it lands); **blunt is reliable partial transmit + stun** (low-variance, always does something). **Chop doesn't try to get through** — it removes the shield so the next hit lands clean.

When a portion bypasses or transmits past the shield, it continues to the armor step with its leftover magnitude.

---

## 5. vs Armor

Effective reduction = `armor_value × (armor_integrity / armor_max) × type_effectiveness`.

| Type | Mechanic | Starting values |
|---|---|---|
| Slash | Armor extra-effective (designed to stop cuts). | `effectiveness ×1.30` |
| Pierce | Finds gaps/maille; armor less effective. | `effectiveness ×0.60` |
| Chop | Grinds armor integrity down. | `effectiveness ×1.0`, `integrity_dmg ×1.5` |
| Blunt | Force through plate; armor partly ignored + degrades it. | `effectiveness ×0.50`, `integrity_dmg ×0.8` |

Against an armored officer: pierce slips gaps now, blunt shocks through now, chop is the slow sure grind, slash bounces until he's opened up.

---

## 6. Bleed (slash signature — locked decision)

Bleed is a flesh-only damage-over-time that gives slash a role beyond its flesh multiplier.

- **Source-gated:** accrues ONLY from the **slash portion that actually reaches flesh** (after shield + armor). Worthless vs a defended target; blooms the instant they are exposed.
- **Per application:** `bleed_per_tick += slash_to_flesh × BLEED_FRACTION` where `BLEED_FRACTION = 0.15`.
- **Ticks:** `BLEED_TICK_INTERVAL = 1.0s`, `BLEED_DURATION = 5` ticks, refreshed on reapply.
- **Stacks:** `BLEED_MAX_STACKS = 5` (cap prevents runaway from a fast slasher).
- **Targets:** flesh-bearing enemies only. **Harvestables do not bleed.**

---

## 7. Stagger / poise (weighted — locked decision)

Stagger is driven by `weight` and the per-type stagger weights, so a maul controls the fight and a smallsword does not.

- Per hit: `stagger_applied = Σ_type(portion_to_target[type] × stagger_weight[type]) × (1 + weapon.weight × POISE_WEIGHT_K)`.
  - `POISE_WEIGHT_K = 0.02` (starting).
  - Blunt's `transmit`-through-shield portion still applies **full** stagger.
- Accumulate into `poise`. When `poise ≥ poise_max`: **stagger** (interrupt current action + brief vulnerability window `STAGGER_WINDOW = 1.2s`), then reset `poise = 0` and grant `RESTAGGER_IMMUNITY = 2.0s` (prevents stun-lock).
- Tanky/boss variants set `poise_max` high enough that effectively only blunt-heavy builds stagger them — a clean difficulty knob.

---

## 8. Per-hit resolution pipeline (hybrid / per-portion — locked decision)

Damage resolves **per portion, not by dominant type** — the only way hybrid component builds feel hybrid. This is the whole payoff of mix-and-match.

```
INPUT: packet { slash, pierce, chop, blunt, stagger_power, source, hit_dir }
       (the four values are offense split by profile %, after charge/finisher mults)

1. SPLIT     portion[t] = packet[t]                          # already split by caller

2. SHIELD    if shield up AND hit_dir within shield_arc of facing:
               for each portion t:
                 apply §4 mechanic → reduce shield_integrity, compute survivor[t]
               if shield_integrity <= 0: shield breaks (drops layer)
             else: survivor[t] = portion[t]                  # flank/rear/no-shield

3. ARMOR     if armor present:
               reduction = armor_value × (armor_integrity/armor_max) × effectiveness[t]
               survivor[t] = max(0, survivor[t] − reduction)
               armor_integrity −= Σ(integrity_dmg[t])        # chop/blunt degrade
               clamp armor_integrity ≥ 0

4. FLESH     flesh_dmg = Σ_t( survivor[t] × flesh_mult[t] )
             hp −= flesh_dmg
             bleed += survivor[slash]_to_flesh × BLEED_FRACTION   # §6, slash only

5. STAGGER   poise += weighted stagger (§7); check threshold

OUTPUT: {flesh_dmg, shield_broke, armor_remaining, staggered, bleed_applied}
```

Logging: `[COMBAT] packet s/p/c/b=… → shield(brk?) → armor(int) → flesh=… stagger=… bleed=…`.

---

## 9. Harvest completion

Symmetric to the existing chop→wood hook (`FESTQUEST_2027.md`):

- `chop_power = head.offense × chop_pct/100` → wood-source harvest, normalized by `CHOP_REFERENCE`.
- `blunt_power = head.offense × blunt_pct/100` → **stone/ore**-source harvest, normalized by `BLUNT_REFERENCE`.
- Harvest targets carry a material tag (`wood` / `stone` / `ore`). Wood routes off chop_power; stone/ore route off blunt_power; everything else stays on the flat fallback.
- Result: axe mines wood well / stone poorly; maul/pick the reverse; blades and thrusters do neither. **The resource tools live on the chop/blunt axis** — this is the quiet cross-family balancer that justifies carrying a hafted weapon even when a sword out-DPSes it in pure combat.

Routing reuses the three-bucket discriminator already built for the overworld melee phase (enemy / wood / other-material), extended to split other-material into stone-or-ore (blunt) vs the flat fallback.

---

## 10. Schema + interface deltas (the build cost)

**`WeaponComponent`** (`shared/types/weapon_component.gd`)
- Add `blunt_pct: int = 0`. Profile is now 4-wide: `slash_pct + pierce_pct + chop_pct + blunt_pct = 100`.
- Bump `SCHEMA_VERSION → 3`; `migrate()` defaults `blunt_pct` to 0.
- Re-author single_blade blades to include blunt and renormalize to 100 (most swords 0–5% blunt; heavy pommel-forward or backsword builds a little more).

**`WeaponBlueprint.get_stats()`**
- Profile dict becomes 4-wide; derive both `chop_power` and `blunt_power`.

**`Damageable` (new defensive block on targets)** — the meaty, isolatable system; its own sub-phase.
- Fields per §2. Defense logic lives on the **defender** (ownership rule): the target resolves the packet against its own layers.

**Interface change**
- `apply_damage(amount: int, source)` → `apply_damage(packet: DamagePacket, source)` where `DamagePacket = {slash, pierce, chop, blunt, stagger_power, source, hit_dir}`.
- Migrate all current `apply_damage` callers and implementers (enemies, `HarvestableStructure`, `TreeHarvestable`). Flag-gate the cutover so flat-int behavior remains available during migration.

---

## 11. Constants block (starting values)

```gdscript
# Flesh multipliers
const FLESH_MULT := { "slash": 1.30, "pierce": 0.95, "chop": 1.15, "blunt": 1.05 }
# Stagger weights
const STAGGER_WEIGHT := { "slash": 0.3, "pierce": 0.2, "chop": 0.6, "blunt": 1.0 }
# vs Shield
const SHIELD_DMG := { "slash": 0.25, "pierce": 0.20, "chop": 2.0, "blunt": 0.30 }
const FLESH_LEAK := { "slash": 0.0, "pierce": 0.0, "chop": 0.25, "blunt": 0.40 }
const PIERCE_BYPASS_CHANCE := 0.35
# vs Armor
const ARMOR_EFFECT := { "slash": 1.30, "pierce": 0.60, "chop": 1.0, "blunt": 0.50 }
const ARMOR_INTEGRITY_DMG := { "slash": 0.0, "pierce": 0.0, "chop": 1.5, "blunt": 0.8 }
# Bleed
const BLEED_FRACTION := 0.15
const BLEED_TICK_INTERVAL := 1.0
const BLEED_DURATION := 5
const BLEED_MAX_STACKS := 5
# Stagger / poise
const POISE_WEIGHT_K := 0.02
const STAGGER_WINDOW := 1.2
const RESTAGGER_IMMUNITY := 2.0
const POISE_REGEN_DELAY := 1.5
# Integrity regen
const SHIELD_REGEN_DELAY := 4.0
# Harvest
const CHOP_REFERENCE := 11.2     # from single-blade phase; cutlass ≈ 1.0x
const BLUNT_REFERENCE := 11.2    # tune so a baseline maul ≈ 1.0x
```

---

## 12. Open / deferred

- Alt-attack movesets for double-sided weapons (side1 primary / side2 alt) — deferred; additive profile blend ships first.
- Per-type hit VFX / SFX and the stagger-window visual tell — cosmetic, post-mechanics.
- Crit as the light-weapon identity lever — optional, not yet wired.
- Actual per-enemy `Damageable` authoring (armor/shield/poise values) — separate balancing pass against the effective-damage table.

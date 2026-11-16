# IconsTD tower stances

TD owns these conversions; shared card resources, TCG stats and element rules remain unchanged.
Both stances fire, and towers start in ATTACK. [TDTower](../../../icons_td/scripts/sim/td_tower.gd)
owns the resolved profile used by combat and inspection. Numeric tuning is exposed through
`Constants.TD_*` from [tower_defense_constants.gd](../../../autoloads/constants/tower_defense_constants.gd).

## Coverage and switching

ATTACK covers the path; DEFENSE specializes in nearby threats. Attack radii are 2.1 / 3.675 / 5.25
cells for melee / ranged / spell. Defense uses 65% of those radii. Acquisition and splash include
the creep's 0.32-cell body radius. The most advanced eligible creep is targeted in both stances.
Placement shows both circles; healing placement indicates whether its healing range reaches the base.

Switching is free and immediate, followed by a two-simulation-second switch lock. Remaining firing
cooldown scales by the new/old interval, preserving recharge progress and fixed-step overshoot.
It does not create a shot or restart recharge. Pause freezes both timers. The visible Stance action,
keyboard/controller actions and touch long-press use the same engine boundary; terminal matches reject
switches. Recall and Regrowth preserve the tower's runtime state, including its switch timer.

## Damage and cadence

Let `A` be shared attack-stance damage and `D` shared defense-stance damage, before temporary buffs or
TD level scaling. Both retain the shared minimum of one. The offensive reference `R` is `A`, except
that a HEAL attack uses `D` as the reference for its opposite damaging stance.

For a non-HEAL defense shot, the TD conversion is:

| Attack ability's weapon type | Defense damage before buffs and levels | Local benefit |
| --- | --- | --- |
| Melee | `max(D, ceil(0.65 × R))` | Reliable interruption |
| Ranged | `max(D, ceil(0.85 × R))` | Execution against wounded, shieldless primary targets |
| Spell | `max(D, ceil(1.25 × R))` | Single-target focus instead of splash |

Only then add the current stance element's applicable attack buffs, apply the existing 15%-per-level
multiplier, round, and clamp to one. A buff for the attack element cannot leak into a different defense
element through `R`. Integer breakpoints matter: a one-point spell focuses for two at level one.

The ordinary interval is `1.3 × weapon multiplier / active speed`; weapon multipliers are 0.8 / 1.0 /
1.55. Defense takes the smaller of its ordinary interval and 1.25 times the current attack interval.
This preserves fast melee identities without rewriting shared speed stats.

## Local benefits and counters

Melee triangle interruption lasts 0.25 seconds at 50% chance in attack, or 0.60 seconds at 100% chance
in defense. On expiry the creep has 0.40 seconds of triangle-stun recovery, shared across all towers.
Hits during interruption/recovery cannot extend it. Mech cannot be interrupted. These timers are
independent of the one-second element tick and Special stun timers. This limits melee locking alone;
Frost and Special combinations remain separate sources of control.

Ranged retains 25% / 50% critical chance and ×1.5 critical damage. Defense adds ×1.5 to a primary hit
when the target is alive, has neither current shield nor overshield, and has at most 35% of its live
maximum HP. Eligibility is sampled before damage. Execution rounds before crit; ordinary dodge,
typed resistance and immunity still apply. Splash uses the ordinary critical-adjusted shot damage,
without execution. Sanguine can open the execution threshold; restored shields close it.

Damaging spell defense has no splash, including authored splash. Attack keeps the minimum two-cell
splash and larger authored radii, with 50% secondary damage and per-recipient defenses/procs. Focus
therefore trades crowd damage and secondary elemental applications for stronger single-target damage.

## Healing, elements and card abilities

HEAL retains the existing damage/heal magnitude and DOUBLE_HEALING rule; offensive conversion never
inflates it. An injured base in range takes priority, otherwise the tower targets Undead. Living creeps
are excluded, Mech cannot receive healing, and Undead damage retains its shield/type interaction.
HEAL shots have no triangle stun, crit or execution; healing spells keep their existing splash.

Weapon type always comes from the attack ability. A non-Physical defense element replaces the attack
element in defense; a Physical ward retains the attack element. Proc chance remains card-derived.
Active-slot/passive Lifesteal retains its existing ownership and heals normal base HP after qualifying
hits against non-Undead. Feeding Frenzy retains its existing multiplier and duration.

Towers have no personal HP damage loop. Their shield does not protect the base; defensive Specials
still own base protection. TD does not execute every printed card keyword. In particular, tower
INSPIRE, PARRY, REPAIR and HP-based attack keywords are not enabled by this stance conversion.
Inspection shows the resolved TD effects rather than listing unsupported printed keywords.

TD creeps move at the wave's `speed_cells`; Frost's shared effective-speed reduction does not directly
slow that movement, though freeze stops it. Hex does not reduce fixed leak damage. Storm uses the
shared legacy damage tick, not a shock stun. Shred drains current shields, while Sanguine limits
healing/current HP through the shared instance helper.

## Progression and acceptance

Damage/killing-blow XP is unchanged; healing and control do not receive new XP. Healing cannot recover
three stars after a leak. Temporary Necromancy supports use these same stance rules with their existing
lifetime and cap.

The [stance fixture](../../../tools/verify_td_stances.gd) checks loaded eligible Icons at levels 1–4,
actual attack coverage, and local defense outcomes. Those controlled fixtures are not campaign wins.
The [balance probe](../../../tools/probe_td_campaign_balance.gd) compares explicit stance policies with
normal starting resources. See [verification](verification.md) for invocation, evidence and limits.

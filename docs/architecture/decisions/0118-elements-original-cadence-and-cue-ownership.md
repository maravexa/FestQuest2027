# 0118: Elements original cadence and cue ownership

Status: Accepted

## Contract

Elements automatic presentation follows causal native event order. Resource, status and death consequences do not introduce a second attack pause. At normal speed, successive creature phases use three original 21 Hz frames; repeated Adrenaline attacks use two. The creature-to-weapon transition includes the original empty-tail scan (omitted when the last creature occupied slot 23), two fixed player controllers and occupied pre-weapon permanent slots. It is eleven or fourteen frames plus three per applicable permanent. User animation-speed scaling applies to these presentation intervals, never the rules engine's RNG or mutations. Native effect tails may continue after the impact boundary. Distinct causal health groups yield a presentation frame so healing-before-damage remains observable; this time counts toward the next phase deadline.

Thunderstorm and Rain of Fire share an engine skill but differ in original audio. The actual eligible target route identifies them by the source card's element. Thunderstorm and Lightning restart a shared root lightning controller, producing two original sound33 placements three frames apart, not one pair per affected creature. Rain of Fire gives each eligible target its own sound2412 placement after a cosmetic two-to-eleven-frame delay. This randomness is separate from gameplay RNG. Empty/ineligible storm targets do not receive a spell-play fallback cue. Board cancellation invalidates pending cues; root-controller restarts and target clip replacements cancel their own pending schedules.

Successful field-card placement uses the original trimmed2400 creature/permanent placement for the appropriate seat. It does not imply that drawing a card has that sound. Opening initializes three fixed field controllers per seat alongside the first coin cue; the coin retains all three timeline placements. Failed plays emit neither state nor placement audio.

Private audio remains automatically available only in the private bundle. This decision adds no feedback for originally silent abilities and changes no reward, first-winner, live-derived-stat or side-effect rules. Native Godot visual art remains the intended presentation.

## Evidence and limits

Matched original runtime traces cover ordinary/last-slot attacks, frozen/skipped/dead slots, Adrenaline, no weapon and a live Bond permanent for both seats. Mounted checks compare phase and sound onset within one original frame, including animation speeds. Natural cast/field checks assert exact original placement identities, cue counts and bounded onset; lifecycle tests distinguish shared controller replacement from independent overlapping clips.

These are representative scenarios, not proof of all board combinations or sample-exact waveform fidelity. Particle-emitter observations are not a substitute for per-event pixel onset. Ordinary draw audio, unexecuted registry variants and rare replacement paths remain separately tracked audit gaps.

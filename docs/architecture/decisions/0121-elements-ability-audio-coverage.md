# 0121: Private Elements ability audio enhancement

Accepted. The private remaster borrows extracted original sound segments for successful
ability resolutions lacking an authored cue. This is an enhancement, not evidence of
original-game sound parity. Existing authored sequences, guards, trims and timing win.

The native presentation observer records completion and observation ranges at mutable
Skill.proc boundaries. Pure stat queries never emit audio. The presenter suppresses a
borrowed cue when a related event already supplies authored audio. Accepted no-op casts
may acknowledge activation; rejected commands and inactive passive guards stay silent.
Original empty/immune storm guards remain silent. Static derived abilities use existing
field-entry feedback, not repeated stat-refresh audio.

The policy enumerates the pinned catalog's 143 skill IDs and selects one exact original
placement by source element and attack/control/support role. Shared clips are deliberate
fallbacks where the original vocabulary is limited. This does not imply every possible
conditional branch has been heard in natural play. Each resolution preserves immutable
source identity. Enhancement voices use the existing SFX bus, owner cancellation and a
separate 16-voice bound; they never await playback or truncate authored voices. Private
assets and routes remain gated; public builds do not use these borrowed cues.

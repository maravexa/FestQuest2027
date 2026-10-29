# ADR 0115: Original-only private match effects

Accepted for the explicitly authorized private audio correction. Supersedes ADR 0114's
retention of generic card sound overrides inside private Elements matches. Public
builds retain their current audio. Music is outside this SFX policy.

A bundled private match automatically selects fingerprint-verified original effects
on both fresh and existing profiles. No saved enable marker is consulted. Authored
replacement SFX must not win over original semantic mappings. Deliberate card silence
and mixer mute/volume remain respected. Unmapped events stay silent, rather than
claiming parity through a generic fallback. A lifetime-scoped AudioMgr guard prevents
shared controls/presenters from leaking generic effects into that match.

Semantic dispatch follows actual native observations and presentation arrival, not
jukebox selection. Shared original animation cues may contain multiple clips.
Evidence and timing limitations belong to the audiovisual ledger; this does not
assert exhaustive original audio parity. No original bytes enter Git or public
exports. The private exporter boundary is unchanged.

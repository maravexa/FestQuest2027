# 0117 — Private reference PCM for a decoder discrepancy

Status: Accepted

Sound 2475's four original death/discard placements exhibited a stereo waveform discrepancy in Godot's MP3 decode. The independently decoded original source agrees more closely with retained original-player captures. Private bundles may therefore carry a fingerprint-verified, stereo 44.1 kHz float reference decode of this definition, alongside all unchanged fingerprint-verified original MP3s. Placement trims, loops and envelopes still apply at playback. Legacy bundles retain their existing MP3 behavior.

The reference bytes stay outside source control and enter only through the explicit private exporter. Public resource enumeration excludes both original and reference fingerprints. Public builds never load either private payload. This correction does not certify sample-exact original output: retained original-player capture/resampler residuals remain explicit in verification evidence.

Private exports also inject 143 fingerprint-verified prepared placement WAVs outside source. Runtime reads canonical PCM without decoding MP3 or constructing envelopes on an action frame. The fingerprints retain placement/source identity; the original MP3 bundle remains available and unchanged. Legacy bundles retain runtime preparation. Public exports and the source/artifact guard reject prepared-PCM fingerprints as well as original MP3s.

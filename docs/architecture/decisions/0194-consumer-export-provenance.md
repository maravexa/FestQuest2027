# 0194: Consumer export provenance

Status: Accepted (2026-11-13).

Empire's authoritative recovery binds installed rules source bytes through the
existing `RecoveryBuildIdentity.source_identity` contract. Stripped products need
those pre-strip hashes in the existing checksummed recovery manifest.

Register additional consumers at build time, through the Python manifest builder
and an exporter-side augmentation helper. When Empire's codec exists in staged
source, its declared `RULES_SOURCES` must all be readable regular source inputs;
missing or malformed declarations fail generation. Products without that consumer
source retain the base manifest. The exporter and Python staging must agree.

Keep the shared runtime identity implementation unchanged for this registration.
Its self-hash participates in retained TCG and Elements identities; changing it
just to add a consumer would reject existing saves despite unchanged rules.
Adding manifest entries preserves every existing source/native hash. Runtime
validation still checks the complete envelope and resolves each consumer's exact
required subset. No compatibility bypass or acceptance of stale source is added.

This extends the provenance implementation without changing its schema, native
artifact verification or runtime trust boundary. Empire's own codec/version,
source set and installed-content binding remain game-owned. Package simulation
and actual export execution are separate evidence from physical-device acceptance.

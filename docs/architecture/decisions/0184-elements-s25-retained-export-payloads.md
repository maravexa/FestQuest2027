# ADR 0184: Retained S25 release payloads and Android ABI names

Status: Accepted. Date: 2026-11-11.

## Decision

Extend ADR0180's separate S25 artifact slot through release staging and export.
Copy only the selected platform's verified release records, retaining older
content/rules revisions and their original checksums. Never install S25 or a
source-development fixture in Original's native slot. Clean source staging must
include the separate sealed payload explicitly; `.gdignore` deliberately prevents
ordinary resource enumeration from discovering it. Missing current release bytes,
changed manifests/checksums or a current pointer to a development artifact fail
staging. The headless production check set excludes the explicitly selected native
development fixture and rendering-only checks; CI still runs the development
fixture separately alongside the sealed adapter.

Desktop libraries retain their checksum-directory paths beside the pack. Android
release libraries additionally use checksum-qualified ABI basenames: its ABI
library directory cannot distinguish two retained files with the same basename.
Keep legacy desktop records readable without rewriting their immutable descriptors.
An export index includes selected release artifacts only; it must not promise
foreign or debug bytes that the pack does not carry.

For Android, include a byte-identical asset copy of each S25 library under `library-hash-input.bin` for the
existing pre-load hash check. Keeping the witness separate from the `.so` path
preserves Android ABI loading instead of activating Godot's resource-library
copy-to-cache path. Validate that asset against the APK ABI copy during
packaging. Loaded native metadata must still match class, full content/source,
protocol and rules revision. This costs one extra packaged copy of each retained
S25 Android library. It verifies packaged inputs and loaded content metadata; it
is not a post-install ABI-file hash check or physical Android execution evidence.
A retained Linux run can move to Android only when matching old content/rules
bytes have also been retained for Android. Missing matching content fails closed;
never substitute current rules or reset the run.

Source artwork resolves by the compiled source ID to existing S25 images and
local cosmetic focus metadata. Giant Skeleton uses its existing
`sl_giant_skeleton.png` image. Stripped resource bytes cannot satisfy the authored
`.tres` byte hashes, so they do not gate cosmetics. No mutable source resource
stat, cost, ability or ownership value enters the sealed native catalogue.

Private validation boots and fixtures stay out of normal products. Keep exported
runtime, APK structure/alignment, simulated input/rendering and physical-device/LAN
acceptance evidence distinct. No automatic publication follows a passing check.

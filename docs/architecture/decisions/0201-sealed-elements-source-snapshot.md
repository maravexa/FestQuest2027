# ADR 0201: Sealed Elements S25 source snapshot

Status: Accepted (end-to-end balance continuation authorized 2026-11-16).

Iconic Elements S25 keeps its published explicit native programs and source identity. Core Icons TCG resources continue to evolve for shared authoring and balance. Exact original source bytes are retained as content-addressed text witnesses under `mods/iconic_elements/data/seasons/s25_source/`; their manifest records the verified originating revision and source digest. They are provenance inputs, never loaded as Godot resources.

The S25 generator validates every witness against the unchanged sealed identity dependency hash. Missing, changed, unsafe or symlinked witnesses fail closed; there is no fallback to mutable core resources. New source adaptations require an explicit new mapping/identity decision. Editor/mod authoring for core TCG remains independent.

Changing the generator changes native content identity. Rebuild supported current artifacts rather than relabeling existing binaries; retain old checksummed artifacts and their index entries for recovery. Packaging still checks the current generator/kernel contract, native artifact metadata and exact library/descriptor bytes.

This separates published provenance from live source authoring without importing core SP prices, stat tuning or faction changes into the separate Elements ruleset.

Mara authorizes original Elements asset packaging for this open-source hobby project
without commercial motive or profit. Preserve copyright, attribution and other
existing requirements; this is not permission for commercial use. Private audio
export boundaries remain in force and remastered sounds remain future work.

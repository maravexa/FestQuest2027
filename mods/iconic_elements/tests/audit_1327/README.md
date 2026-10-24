# Opt-in Elements 1.327 audit diagnostics

These eleven probes are deliberately outside `native/tests`: they document parity findings without turning the normal suite red or changing production behavior. Original expectations are independently summarized in [the gap audit](../../audit/ENGINE_GAP_AUDIT.md) and [rule paths](../../audit/RULE_PATHS.md), with the artifact hash and offsets in each fixture. They do not execute Flash or publish recovered code.

Run with existing Rust dependencies and toolchain:

```sh
python3 mods/iconic_elements/tests/audit_1327/run_audit.py
```

If needed, select an already installed toolchain through `PATH` and/or `--cargo /absolute/path/to/cargo`. The runner makes a temporary private copy, retains its path and log, and uses `--locked --offline`; it never installs or fetches dependencies. A missing cache/toolchain is an infrastructure block, not a parity failure. The repository source and lockfile are not edited. The copy may be deleted after reviewing the printed results.

Audited baseline: eleven compiled tests, two passes and nine parity assertion failures. All seat-dependent probes inspect both seats before asserting. The Adrenaline test isolates Hit dispatch, not a full attack. Ice Bolt targets an own creature with enough Water to guarantee the inspected original freeze predicate. Purify covers the human selection path; historical AI timing differs. Nymph checks catalogue costs for both variants, not play legality. Integrity separately checks placement/stats, activation and shard consumption; missing initialization can mask further recipe errors.

The two passes establish only ordinary lethal-poison attack order and the base Phoenix/Aflatoxin replacement collision. These are diagnostic expectations, not approval to copy apparent original bugs or silently change intentional local policies. Keep a failed assertion separate from compilation failures and from the previously validated Neurotoxin suite.

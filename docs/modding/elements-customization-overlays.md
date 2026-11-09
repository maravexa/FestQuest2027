# Elements customization overlays and provider templates

In the existing Elements Card Settings editor, save the current card and open
**Mod Overlay**. Export copies committed profile edits into portable JSON; Copy
and Paste transfer that JSON without opening a native window. Import previews
the number of listed cards and requires confirmation. An import replaces edits
for those cards only; unlisted cards retain the latest saved edits. An empty
`changes` object restores a listed card's defaults. Live matches keep their
detached rules/configuration.

[The example overlay](../../plugin_api/templates/iconic_elements_customizations.json)
uses stable Original card IDs. The contract is owned by
[`customization_overlay.gd`](../../mods/iconic_elements/scripts/customization_overlay.gd):
`format`, version 1, the Original ruleset identity, the pinned catalogue revision
and an array of `{id, changes}` entries. Existing card customization validation
owns numeric ranges, per-ability presentation and crop fields. Import rejects
duplicate/unknown IDs, unknown fields, incompatible versions or catalogue revisions,
invalid values and data above 1 MiB or 478 cards before writing anything.

This is a data-only customization format. It cannot add cards, replace the native
engine, register executable providers or load script/resource paths. It does not
package artwork, private audio or profile-local particle assets. References retain
their existing availability checks and renderer fallbacks. Keep unsupported input
files unchanged; neither a rejected import nor an unreadable/future profile file
is rewritten. Import is bound to the profile that opened the editor.

## Reviewed provider scaffold

[`reviewed_ruleset_provider.gd`](../../plugin_api/templates/reviewed_ruleset_provider.gd)
is a developer scaffold for the existing `TCGRulesetProvider` contract, not a
playable additional ruleset. It starts disabled, advertises no unsupported routes,
and is never registered by ModLoader. Copy it into a reviewed adapter, assign stable
identities and implement each advertised route/editor before enabling it.

Provider `create_route` and `create_editor` factories must return a fresh,
parentless `Control` that is not queued for deletion and exposes a zero-argument
`closed` signal. The host validates this before hiding its existing screen or
mounting the result, and owns the mounted screen's lifetime. Emit `closed` to
request return to the host; even an emission during `_ready` is handled by a
deferred, instance-ID-bound callback. A stale close cannot close a replacement.
Malformed results are rejected without hiding the current UI; the host never
frees a returned node that is already parented elsewhere. See the
[mounted provider screen contract](../architecture/decisions/0151-mounted-provider-screen-contract.md)
for validation and lifecycle details.

Register reviewed code explicitly through `TCGRulesetHost.register_trusted_provider`
or `register_trusted_path`, with its allowed game contexts. Registration is the
product review boundary, not a JSON capability. Unregister through the host when
the adapter is removed. Keep rules, replay/persistence and schema validation in
their owning game; share the host shell, editor workspace, artwork and presentation
services. The existing Elements provider remains the concrete native-engine example.

`tools/verify_elements_customization_overlay.tscn` checks data round trips, atomic
rejection, profile isolation, editor integration and explicit template registration.

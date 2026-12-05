# FestQuest World Packs

World packs are a separate, data-only Overworld contract. The normal mod
loader and mini-game packs are unchanged. A world pack never mounts a PCK,
loads a scene or script, or writes Core or a player profile. V1 supports
road-graph features and parking lot records only; custom meshes, map creation,
and a Mods screen are not in this contract.

An installed world pack is inert. A consumer can load ordered pack IDs from
`user://world_packs/enabled.json`, for example:

```json
{"schema":1,"maps":{"fq_rochester":["my_streets"]}}
```

Each folder has a single interpreted file, `world_pack.json`:

```json
{
  "schema": 1,
  "pack_id": "my_streets",
  "map_id": "fq_rochester",
  "base_sha256": "<64 lowercase hex characters from the base import>",
  "operations": [
    {"table":"nodes","id":"my_streets_end","op":"add","value":{"position":[358,156,271],"grade":0}}
  ]
}
```

Use the existing road document's node, profile and segment shapes. Coordinates
are local XYZ meters. A parking record is
`{"segment":"road_id","polygon":[[x,y,z],...],"access":[x,y,z]}`.
Share a node to make a junction; coincident nodes alone do not connect.
Use pack-prefixed IDs for new features. A replace or remove must include the
existing feature's `expected` checksum from the store's canonical
`content_hash()`. Two packs may modify different features. To modify a
feature previously touched by another pack, explicitly set `supersedes` to that
pack ID and supply the current feature checksum when replacing or removing.
The engine never silently rebases an edit. Limits: 16 enabled packs per map,
256 operations and 256 KiB per manifest, and existing road document limits.

The store stages a detached graph and parking candidate. Consumers can use
`world_pack_runtime.gd` to prepare that data through the production road cook.
It verifies the snapshot and supplies pavement, paint, junction turns and parking
links from one revision. The map calls `publish(revision)` only when its scene
and collision cells can adopt that exact snapshot. A failed read, stale revision
or rejected cook retains the prior publication. For cold boot, the consumer may
explicitly prepare Core only. Core, player saves and enabled selection remain
unchanged. This contract does not override the bundled Rochester streets by
itself: a map still needs a supported authoring and publication adapter.

See `tools/verify_festquest_world_packs.tscn` for the disposable data-contract
fixture. This is not a rendered-drive or exported-build acceptance test.

## Game entry and release verification

In an exported Overworld, an explicitly enabled `fq_road_lab` pack
makes the read-only Road Lab available. Entry still requires a validated
nonempty cooked pack and checks that its geometry fits the playable map.
Authoring requires the Godot editor plus DEV TOOLS. Road Lab never writes
player saves; a malformed pack cannot remove the outgoing world.

The integration scene `tools/verify_world_road_export.tscn` must run from
a Linux release executable with disposable user storage. Use a scratch
copy of the project, temporarily set this scene as the main scene in
that copy, export with the normal Linux preset, then run headless with
`XDG_DATA_HOME` and `FQ_CONTRACT_USER_ROOT` pointing to the same new
directory. The fixture deliberately refuses the editor and normal user
storage. It checks an unselected pack, rejection before swapping worlds,
successful real map entry and collision at the road seam, junction and
apron, plus disable behavior. The separate native Road Lab scene tests
driving. This does not enable packs on the bundled Rochester map.

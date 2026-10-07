# ADR 0036: Iconic Elements local art

Status: accepted

Date: 2026-10-04

Supersede ADR 0031's read-only art-picker clause. Iconic Elements keeps the shared searchable asset
grid and adds an Upload action to its pinned filter row. The engine-owned filesystem browser keeps
native OS presentation disabled. Imports accept PNG, JPEG and WebP, preserve the source aspect ratio,
and write PNG files beneath the active profile's `mods/iconic_elements/art/` directory. They are
indexed only by the Iconic Elements picker and do not enter the shared `AssetCatalog`.

The per-card customization record stores a validated filename rather than an arbitrary path. Runtime
presentation resolves that name inside the active profile. Uploaded files and resolved filesystem
paths are local presentation data: LAN catalogues strip both and retain the eligible S25/S26 donor ID
as the remote fallback. Gameplay overrides remain host-authoritative under ADR 0031.

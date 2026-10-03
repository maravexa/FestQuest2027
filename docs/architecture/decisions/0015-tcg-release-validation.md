# ADR 0015: Reproducible TCG release validation

Status: accepted

Date: 2026-10-02

The full project includes 3D assets outside the TCG product. Some cannot be imported from a fresh checkout because referenced textures are absent. A successful cached full-project run does not establish a reproducible TCG export.

`.godot-version` pins the editor and custom native/Web templates to the same release. Builders record engine revision, build-script hashes and template hashes. Validation rejects mismatched inputs and import/export errors, even when Godot exits zero.

Prepare a separate source tree from Git-visible files. Omit only the 3D asset roots explicitly excluded by all TCG presets. Remove `CardDefinition.model_scene` references and unused matching external-resource declarations from copies before import, preserving authored source files and gameplay fields. Export-time model stripping remains the normal editor path. The preparation manifest records original and staged hashes.

Start with no import cache and disposable profiles, run the focused contracts and documentation check, then export the selected TCG artifacts. Record artifact hashes and runtime checks separately. The CI workflow uploads candidate packages and evidence for review; it does not publish a release or deploy a site.

Android device validation, Windows execution and platform-specific interactions require their actual runtimes. They are not established by exporting on Linux. See [build instructions](../../systems/build/icons-tcg.md).

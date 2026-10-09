#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
version="$(tr -d '[:space:]' < "$repo_root/.godot-version")"
expected_sha256="cadd3204e728a35d3f13adb7fd0d7902636b79f6b95c40c265eb73b6c35329e4"

if [[ "$version" != "4.7.2" ]]; then
  echo "No reviewed editor checksum for .godot-version $version" >&2
  exit 1
fi

destination="${1:?usage: install_pinned_godot.sh DESTINATION}"
asset="Godot_v${version}-stable_linux.x86_64.zip"
mkdir -p "$destination"
curl --fail --location --retry 3 \
  "https://github.com/godotengine/godot-builds/releases/download/${version}-stable/$asset" \
  --output "$destination/$asset"
printf '%s  %s\n' "$expected_sha256" "$destination/$asset" | sha256sum --check --strict
unzip -q "$destination/$asset" -d "$destination"
mv "$destination/Godot_v${version}-stable_linux.x86_64" "$destination/godot"
chmod +x "$destination/godot"
"$destination/godot" --version

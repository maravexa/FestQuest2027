# Icons Mini local testing and Android releases

Use Godot 4.7.2. The tracked Linux x86_64 native library supports immediate Xena source testing; native sources and build_native.py remain authoritative for rebuilding on other hosts. The Android arm64 library is the verified code26 payload. No APK, signing key, normal profile, import cache or original Flash audio is stored here.

## Xena particle testing

Open this checkout in Godot, allow its first import to finish, then run Icons Mini and select Iconic Elements. In the Shop, select a card and use its green gear. Under Ability Presentation choose Apply to, Projectile family, Tracer particles, Impact particles and Impact sound. Save to Mod persists the selection; Reset Card restores defaults. PARTICLE EDITOR previews effects against a real card.

For private original audio, use the existing external 33-clip directory with the isolated development launcher:

```sh
python3 tools/run_private_elements_audio.py --godot /home/mara/.local/opt/godot-4.7.2/godot --bundle /home/mara/Documents/Codex/2026-10-23/task/analysis/original/sounds
```

This creates a disposable profile and directly opens Iconic Elements. Normal saves are not changed. The original audio remains external even though this repository is private. Private packaged builds use an explicit bundle/export gate; public exports retain the audio exclusion boundary.

## Android release contract

Follow the existing versioned private release workflow: rebuild the native target when source changes, verify embedded runtime/native/audio hashes and 16KB alignment, sign using the existing key on Cyberdeck, and retain earlier versions on the existing LAN page. Do not copy signing credentials into this repository. No build is implied by checking out this source.

## Verification limits

Code26 source passed 17 aggregate suites and 12 focused groups; packaged validation passed eight functional groups. Retained limits include dense frame-budget misses, intermittent audio-onset misses, 18 waveform discrepancies, incomplete exhaustive passive coverage, portrait layout limitations and an unreproduced Android opponent-turn stall. Source/desktop checks do not establish phone acceptance.

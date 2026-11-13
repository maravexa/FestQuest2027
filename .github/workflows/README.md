# GitHub Actions disabled

Mara requested local-only checks for this private repository on 2026-11-13.
All former workflows are retained as `.yml.disabled` reference templates. GitHub
loads only `.yml`/`.yaml` files here, so these cannot trigger jobs. Do not rename
or add workflows without explicit authorization. Run all applicable tests locally
before committing; see `docs/systems/verification.md`.

Old branches retain their own file trees. These source changes do not cancel
already queued jobs or change repository-wide Actions/branch-protection settings.

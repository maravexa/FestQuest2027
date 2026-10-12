# ADR 0097: Iconic Elements Oracle Psion focus

Status: accepted

Date: 2026-10-11

## Context

ADR 0095 established a project-drawn figure at the center of the Iconic Elements Oracle wheel
because the historical screenshot was evidence rather than a licensed asset. The mod now bundles
its own upgraded Psion illustration, which better identifies the Oracle while staying inside the
same reviewed artwork boundary.

## Decision

Replace the drawn central figure with the bundled upgraded Psion card art. Present it as a centered
square focal crop clipped to the wheel's inner circle. The wheel, element/zodiac mapping, fixed
pointer, reward selection and persistence decisions from ADR 0095 remain unchanged.

This supersedes only ADR 0095's choice of a project-drawn central figure; it does not authorize use
of the historical Oracle screenshot or any external character asset.

## Consequences

- The Oracle center and the upgraded Psion card share one bundled source illustration.
- A centered crop is deterministic and does not add profile or card-focus state.
- Oracle checks must retain the upgraded Psion resource; rendered inspection remains the crop-quality check.

## Related implementation and knowledge

- Code/configuration: `mods/iconic_elements/scripts/oracle_wheel.gd`
- Documentation: `mods/iconic_elements/README.md`
- Supersedes: the central-figure asset choice in ADR 0095

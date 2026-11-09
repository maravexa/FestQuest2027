# ADR 0156: Shared responsive card inspection

Status: accepted

Date: 2026-11-08

## Decision

TCG and Iconic Elements reuse CardPreviewController, AuraSlotDisplay and the equipment row renderer. Ruleset adapters supply already-redacted status rows and portrait contents. The shared controller bounds the inspection to the viewport, keeps the portrait at 5:7, and places status/equipment beside it in wide windows or below it in narrow windows. Lists scroll rather than truncate information or reduce all UI fonts to fit beside a pointer. Hover previews remain click-through; wheel and pan gestures route to an inspected list. Deliberate menu inspection enables touch scrolling.

Equipment illustrations use aspect-preserving contain fit with a width-derived minimum art height. Runtime TCG equipment retains its existing ownership and modifiers. Original Elements creatures have no equivalent equipment slots: player weapons and shields are inspected as their own cards, never fabricated as creature attachments.

Elements ability classification comes from the native engine: Cast is active, skills retained by Skill::passive are passive, and other automatic skills are triggered. Voodoo remains an innate passive. Triggered does not imply immunity to Lobotomize. Additive native observation metadata exposes current, full (before Adrenaline strike attenuation), base and printed attack, plus printed HP. It changes no card rules or saved state. Older payloads omit unavailable values rather than infer them from zero-eliding status maps.

## Verification

The focused `card_inspection` check exercises both adapters, runtime metadata, all-row retention, wrapping, equipment art fit, narrow/wide containment and hidden rebind cleanup. Native inspection fixtures verify Devourer's Burrow/Siphon classification, Lobotomize retention and current/full attack values. Rendered and physical-device acceptance remain distinct.

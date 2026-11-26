# PriceCheck — Project Instructions

PriceCheck helps buyers evaluate the asking price of a secondhand iPhone listing they already found. The prototype uses Philippine pesos and opens directly to Check a listing.

## Read before coding

- `DESIGN.md` defines the visual direction and shared components.
- `FRONTEND_SPEC.md` defines the screens, interactions, demo data, and build order.
- Use the two refined PriceCheck mockup boards as visual references when provided. Follow the written specs for behavior and states that the mockups do not show.

## Implementation scope

- Build a working mobile UI prototype using bundled fixtures and local state.
- Use the existing app framework and project conventions. If the repository is already a Flutter project, implement the screens as Flutter widgets.
- Keep the screenshot picker and preview local. Simulate extraction and chat with deterministic fixture responses.
- Keep fixture data and price calculations outside screen widgets. Use the same listing and evaluation state across review, results, and chat.
- Backend, network requests, authentication, storage services, live OCR, AI integrations, and marketplace integrations are outside this phase.

## Working rules

- Use the shared typography, spacing, colors, buttons, rows, and sheets before introducing a new component.
- Every visible action must work. Every label, icon, and container must help the buyer understand or complete a task.
- Preserve the buyer's edits when navigating within an evaluation. Chat updates change the evaluation only after the buyer applies them.
- Finish each implementation stage by walking through its acceptance checks on a narrow mobile viewport.


## Avoid AI slop

- Before adding any UI element, identify the buyer decision or action it supports. Remove repeated labels, decorative badges, filler copy, and icons that duplicate adjacent text.
- Follow the refined PriceCheck mockups for typography, spacing, and component shapes. Reuse the shared UI before adding another visual treatment.
- Use one obvious focal point per screen. On the evaluation screen, the asking price comes first, the verdict comes second, and comparison evidence follows.
- Use typography, spacing, and dividers to group content. Reserve rounded surfaces for buttons, previews, messages, and sheets. Keep detail rows flat.
- Write short labels that say what an action does. Use “Compare price” and “Apply update”. Remove promo copy, generic AI language, and instructions that repeat the button label.
- Preserve everything the buyer needs to verify the result, including asking-price labels, unknown fields, comparable listings, and the source of a proposed update.

- Read `MOCKUP_GUIDE.md` alongside the two refined reference boards before implementing the screens.
# PriceCheck — Mobile UI Design

## Direction

Make PriceCheck feel like a focused mobile utility. Use bold price typography, near-black pill buttons, circular controls, rounded sheets, and flat rows with subtle dividers. Let spacing establish the hierarchy.

The two refined PriceCheck mockup boards show the intended flow and proportions. Adapt them to the actual device width, safe areas, and text scaling. Build the screens from UI components. Use the boards as references only.

## Visual tokens

Sizes below use logical pixels.

| Token | Value |
| --- | --- |
| Canvas | `#F3F4F4` |
| Surface | `#FFFFFF` |
| Primary text | `#171919` |
| Secondary text | `#555C5B` |
| Divider | `#DDE1E0` |
| Primary action | `#202322` with white text |
| Accent | `#C8F35A` for the asking-price marker |
| Font | Inter, with the platform sans-serif as a fallback |
| Screen title | 28–30 px, semibold |
| Asking price | 40 px, bold, tabular numerals |
| Section heading | 20 px, semibold |
| Body and row values | 16 px |
| Supporting labels | 14 px |
| Horizontal padding | 20 px |
| Section spacing | 24–32 px |
| Preview corners | 24 px |
| Sheet top corners | 28–32 px |
| Primary button height | 52 px minimum, fully rounded |
| Icon control | 44 × 44 px minimum touch target, circular |

## Shared components

- **Screen header** — Use a left-aligned title. Add a circular back control on screens reached from another screen. Keep navigation focused on the current listing.
- **Primary action** — Use one prominent dark pill per screen or active sheet. Anchor it near the bottom when the task benefits from a persistent action. Keep scrolling content clear of the action and device safe area.
- **Secondary action** — Use a text button for actions like View screenshot, Edit details, and See compared listings. Give text controls enough padding for comfortable tapping.
- **Detail row** — Put the label on the left and the value on the right. Use thin dividers between rows. Add a chevron only when tapping the row opens an editor. Let long values wrap.
- **Price comparison** — Give the seller's asking price the most visual weight. Under it, show the verdict in plain text, followed by the asking-price range and the link to the listings used. Explain the result in text so the meaning does not depend on color.
- **Chat** — Use restrained message surfaces. A proposed change doubles as the reply when the buyer provides new information. Show the field, the previous and proposed values, and Review update together.
- **Review sheet** — Use a rounded top edge, a visible close control, and a simple before-and-after layout. Show the source under the values. Keep Apply update within reach.
- **Empty and error states** — Use one short explanation and a relevant recovery action. Keep the buyer's existing details available.

## Screen composition

| Screen | Layout priority |
| --- | --- |
| Check a listing | Short title and instruction, one example screenshot, Upload screenshot, then Enter details manually |
| Check the details | Compact screenshot preview, then editable fields with a clear path to Compare price |
| Evaluation | Asking price, verdict, comparison evidence, Details used, then Ask about this listing |
| Compared listings | Simple rows with asking price and the available details that help explain the comparison |
| Chat | Listing context in the header, conversation, and a pill composer above the keyboard |
| Review update | Field being changed, current and proposed values, source, and Apply update |
| Updated evaluation | Same evaluation layout, with What changed directly below the comparison |

## Visual review

- Omit gradients, glows, decorative badges, nested cards, and repeated headings. Reserve rounded surfaces for controls, previews, messages, and sheets.
- Keep emphasis on the asking price and the next action. Use lime sparingly and pair it with readable labels.
- Avoid a dashboard or onboarding carousel. The app opens into its main task on Home. Use a flat canvas-colored Home / Profile bar with a subtle top divider, outline icons, and visible labels. Use near-black with a semibold label for the active tab and readable muted gray for the inactive tab. Hide the bar on focused review, evidence, and chat screens.
- Check at 320 and 390 logical pixels wide and with larger system text. Let content wrap or scroll. Check keyboard visibility, safe areas, and the bottom action on each screen.


## Final visual review

Before calling a screen complete, check it at phone width.

- **Typography.** Use the shared type scale. Keep supporting text readable and give the asking price the strongest emphasis on the result screen. Use tabular numerals for prices.
- **Shape.** Fully round primary buttons and the chat composer. Use circular icon controls and generous corners on sheets. Review screenshots for unnecessary cards, nested containers, and pill-shaped labels.
- **Content.** Read the screen from top to bottom. Cut repeated model names, prices, or explanations within the same screen when they serve the same purpose. On Check the details, the screenshot preview links to the source and the editable rows show the values.
- **Color.** Use near-black for primary actions and lime for the asking-price marker. Remove gradients, glows, and decorative accent blocks.
- **Next action.** A buyer should quickly see what to do next. Keep one primary action per screen or active sheet and use text actions for secondary tasks.
- **Chat.** When a seller statement produces a proposed update, show the proposed change and “Review update” in the same reply. Skip a separate reply that repeats the proposal.

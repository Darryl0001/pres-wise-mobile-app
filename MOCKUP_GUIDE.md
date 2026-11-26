# PriceCheck — Mockup Guide

This guide explains the six screens on the two refined PriceCheck mockup boards. Use `DESIGN.md` for visual rules and `FRONTEND_SPEC.md` for interactions, validation, and states outside the mockups.

## Reference images

| Board | Screens, left to right |
| --- | --- |
| `PriceCheck mobile listing check flow.png` | Upload → Check the details → Evaluation |
| `iPhone listing review and adjusted price.png` | Chat → Review update → Updated evaluation |

Both boards follow the same sample listing, an iPhone 13 with 128 GB of storage and a ₱22,000 asking price.

## Board 1 — Checking a listing

### 1. Check a listing

The buyer should know what to upload and where to start. The example screenshot shows what kind of image to choose. Keep **Upload screenshot** close to the preview and **Enter details manually** immediately below it. The wordmark, title, and instruction are enough to orient the buyer.

### 2. Check the details

The buyer checks what the app read before running the comparison. Keep the screenshot thumbnail compact and make **View screenshot** easy to find. Show extracted values once in flat, editable rows. Put model, storage, and asking price first. For a missing detail, show **Unknown** and let the buyer tap the row to add it.

### 3. Evaluation

The buyer should be able to read the result in this order.

1. **₱22,000** — The seller's asking price.
2. **In line with similar listings** — The verdict.
3. **₱20,000–₱24,000** — The typical asking-price range in the sample data.
4. **See 12 compared listings** — The evidence behind the comparison.

Use lime for the asking-price marker on the range. Render the verdict as text, even though the reference image shows it in a lime pill. Keep **Details used** available for checking inputs and **Ask about this listing** as the primary next action.

## Board 2 — Updating an evaluation

### 4. Ask about this listing

Keep the model and storage visible so the buyer knows which listing the chat refers to. When the buyer says, “The seller says battery health is 76%,” show one reply with **Battery health**, **Unknown → 76%**, and **Review update**. The proposed change is the reply. Keep the composer accessible above the keyboard.

### 5. Review update

The rounded bottom sheet shows three things the buyer needs to check before applying the change.

| What to check | What the sheet shows |
| --- | --- |
| Which detail is changing? | Battery health |
| What is changing? | Unknown → 76% |
| Where did it come from? | Seller, via chat |

Place the current and proposed values side by side at typical phone widths. Let them stack if larger text needs more room. Use simple text actions for **Edit** and **Remove**, with **Apply update** as the dark pill button. Closing the sheet keeps the proposal pending.

### 6. Updated evaluation

Reuse the evaluation layout so the buyer can see the effect of the update in the same place. The asking price is still **₱22,000**. The comparison now uses a **₱20,500 adjusted median**, and the verdict changes to **Higher than the adjusted median**.

Use **What changed** to connect the new battery detail to the **−₱1,500** illustrative adjustment. Keep the original asking-price range and the adjusted median clearly labeled when both are visible. Preserve access to the compared listings and the chat.

## How to use the mockups during implementation

- Match the visual hierarchy, rounded controls, and spacing. Let rows wrap and screens scroll for smaller devices and larger text.
- Use the device's actual system bars and safe areas. Treat the status bars in the boards as presentation details.
- Build the additional states in `FRONTEND_SPEC.md`, including manual entry, price confirmation, compared listings, and insufficient data.
- Keep the sample figures tied to their demo fixture. Calculate results from local data and applied edits.
- Review each screen at phone width. Remove any extra card, badge, label, or icon that repeats what the buyer can already see.
# PriceCheck — Mobile UI Prototype

## Goal

Build a tappable prototype for evaluating a secondhand iPhone listing in the Philippines. A buyer can select a screenshot or enter details manually, review the listing, compare asking prices, and apply a seller-provided update after reviewing it.

Use bundled example data and local state throughout. Clearly identify sample results so buyers in a usability test understand what the prototype is showing.

## Screen flow

### 1. Check a listing

- Open here on launch.
- `Upload screenshot` opens the device image picker. Preview the selected image locally. Canceling the picker leaves the current screen and any existing image intact.
- Offer a bundled sample image so the demo works on a device without photos.
- Selecting an image previews it and prefills a local demo listing: iPhone 13, 128 GB, ₱24,500, 87% battery health, Good condition, and Factory unlocked. Label simulated values `Demo data`; leave unspecified fields Unknown. No OCR or image-based inference is performed. Replacing the screenshot preserves existing edits.
- `Enter details manually` opens the same review screen with blank required fields and no screenshot preview.

### 2. Check the details

- Require model, storage, and asking price to compare. Show a clear inline error for a missing field or invalid asking price. The price must be greater than zero.
- Include editable fields for battery health, network lock, listed condition, screen condition, warranty, repairs, known defects, inclusions, and location. Mark absent optional details as `Unknown`. Battery health, when supplied, must be a whole percentage from 1 to 100.
- Show `View screenshot` when an image is available. The buyer can inspect or replace the image from this step.
- For a fixture with shorthand pricing such as `PHP22`, show `Confirm ₱22,000` and allow the buyer to edit the proposed amount. Require confirmation before comparing.
- `Compare price` validates the draft and opens the evaluation. Optional unknowns do not block it.

### 3. Evaluation

- Show the model and storage, the seller's asking price, and the verdict.
- Label the reference figures `Typical asking prices`. Show the middle half of matched prices as the typical range. If the asking price is outside the range, show which side it falls on.
- `See 12 compared listings` opens the evidence screen. Derive the number from the actual set of matched fixture rows.
- `Details used` shows the values supplied for the comparison and their sources, such as sample screenshot, buyer entry, or seller via chat. Make it clear which details affected the calculation and which still need verification.
- `Edit details` opens the current listing as a draft. Applying valid edits recalculates the evaluation. Back or cancel preserves the last applied version.
- `Ask about this listing` opens chat for the current listing.
- With fewer than eight matched listings, show `Not enough comparable listings` and the number available. Keep the asking price and editable details visible. Omit the range and verdict.

### 4. Compared listings

- List the same fixture rows used to calculate the result. Each row shows the asking price, model, storage, and available metadata such as listing age, location, or battery health.
- Identify the rows as demo data. Returning to the evaluation preserves the result and the buyer's edits.

### 5. Ask about this listing

- Keep the model and storage visible in the header. Keep the composer reachable when the keyboard opens. Prevent sending a blank message.
- Use a few deterministic demo responses. A question such as `Does battery health matter?` returns a short explanation. The hypothetical `What if the battery is 76%?` can explain the effect without creating an update.
- A seller statement such as `The seller says battery health is 76%.` creates a pending proposal for battery health with source `Seller, via chat`.
- Show `Review update` on the proposal. Keep the current result visible when the buyer returns to it before applying a change.
- For inputs outside the scripted scenarios, say what the prototype can respond to and give a relevant example. Keep the conversation during the current listing session.

### 6. Review update

- Present the changed field, its current and proposed values, and its source. The demo shows `Battery health` changing from `Unknown` to `76%`.
- `Edit` changes the pending value. `Remove` discards the proposal and returns to the chat. Closing the sheet leaves the proposal pending.
- `Apply update` validates the proposal, commits it once, clears its pending state, and opens the recalculated evaluation. The new battery value appears in Details used.

### 7. Updated evaluation

- Reuse the evaluation screen. Keep the asking price visible and show the adjusted median separately.
- In `What changed`, show the old and new battery values and the peso adjustment used. If an applied edit does not affect the price, make that clear in this section.
- Preserve the chat so the buyer can continue asking about the listing.

## Local data and calculations

| Item | Rule or sample value |
| --- | --- |
| Main demo listing | iPhone 13, 128 GB, ₱22,000, factory unlocked, battery health unknown |
| Main demo comparables | 12 recent sample listings for iPhone 13, 128 GB. Choose prices that yield a ₱22,000 median and a typical range of ₱20,000–₱24,000. |
| Thin-data fixture | Include one selectable model and storage combination with fewer than eight matches. |
| Matching | Match the selected model and storage within the fixture's recent listings. Use the same matched set for the calculations and evidence screen. |
| Typical range | Compute the 25th and 75th percentiles from the matched asking prices. Use a consistent percentile method. |
| Comparison baseline | Use the median asking price. For the main demo, a known battery health below 80% subtracts the fixture's ₱1,500 battery replacement estimate from the median. Keep the original asking-price range labeled and show the adjusted median separately. |
| Verdict | Compare the asking price against the applicable median. Within ±5% is `In line`, above 5% is `Higher`, above 15% is `Much higher`, and below −5% is `Lower`. |
| Expected update | Applying 76% battery health changes the median used for comparison from ₱22,000 to ₱20,500. The ₱22,000 asking price is about 7.3% higher. |
| Formatting | Format every amount in Philippine pesos, such as `₱22,000`. Comparison prices represent asking prices. Repair figures are illustrative. |

## Build order and acceptance checks

1. **Shared UI and first comparison.** Build Check a listing, Check the details, and Evaluation. Walk through both the bundled screenshot and manual-entry paths. Verify that required fields are enforced and optional unknowns are accepted.
2. **Evidence and recovery.** Add the compared listings screen, screenshot preview, editing, shorthand confirmation, and the thin-data state. Verify that comparable counts match the displayed rows and that canceling an edit preserves the previous evaluation.
3. **Chat and review.** Add scripted responses, the review sheet, and recalculation. Verify that a hypothetical creates no proposal, closing the sheet leaves the result unchanged, and applying 76% updates it once.
4. **Mobile polish.** Walk through the demo with the keyboard open, on a narrow phone viewport, and with larger text. Check that labels wrap, sheets scroll when needed, and each visible control responds.

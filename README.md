# Second Look

A Flutter mobile UI prototype for checking a secondhand iPhone listing in the Philippines. The offline demo uses bundled comparisons, simulated extraction, and scripted chat. With `SECOND_LOOK_API_URL` configured, the [FastAPI and SQLite backend](backend/README.md) evaluates reviewed listing details and can use Groq for screenshot extraction and chat.

## Run

```sh
flutter pub get
flutter run -d chrome
```

You can also run on Android or iOS. Windows desktop plugin builds require Windows Developer Mode for Flutter plugin symlinks.

## Offline demo walkthrough

1. Choose **Upload screenshots** and select up to three local images. In offline mode, **Check the details** previews them and prefills iPhone 13, 128 GB, ₱24,500, 87% battery health, Good condition, and Factory unlocked. Each simulated value is labeled **Demo data**. Unspecified fields stay Unknown. **Compare price** shows **Priced High**, with usual asking prices of ₱20,000–₱24,000. **Enter details manually** starts blank.
2. Open **See 12 compared listings** for the chart, median, peso difference, match count, minimum, and the exact evidence rows. The headline on Evaluation follows the displayed asking-price range, including both endpoints. Median calculations and condition adjustments remain available in the breakdown. Fewer than eight matches shows **Not enough listings to compare** and omits the range. Tap **Details used** to expand the editable fields. Tap it again to collapse them. Save applies a validated edit. Cancel preserves the listing, scroll, and expansion.
3. The demo is **₱500 above the usual range**. Change the asking price to ₱24,000 to see **Fair Price** at the upper endpoint. Open **Ask Second Look** to ask about the battery adjustment. “What if the battery is 76%?” explains the adjustment without proposing a change.
4. With the asking price at ₱22,000, send “The seller says battery health is 76%.” Review and apply the proposal. What changed shows the battery adjustment; the comparison breakdown uses a ₱20,500 adjusted median. The usual asking-price range stays ₱20,000–₱24,000.
5. **New check** appears on the right of the shared header while an evaluation is open and restores the Upload state with fresh entry flows. **History** is available in both states and lists completed checks, newest first. Selecting a row closes the drawer and restores that evaluation in the same content area, including applied details and chat. Field editors close back to the same evaluation, as do Compared listings and Chat. History stays in memory for the app session and clears on restart.
6. Select **iPhone 14 / 128 GB** for the insufficient-data state (three matches). Bundled sample and shorthand fixtures remain available to the automated flow tests; Home has no sample shortcuts.
7. Use the bottom **Home / Profile** bar to switch to the local **Guest** profile and back. Home keeps its upload or evaluation state and scroll position. The bar stays off Edit details, Compared listings, and Chat; the evaluation’s chat action sits above it.

Image selection simulates extraction with the same local fixture every time a new check starts; the fixture is not read from the image. Replacing a screenshot preserves existing edits. Manual entry stays blank. Missing optional details remain Unknown. Chat supports battery questions, hypotheticals, and seller battery statements; other inputs show an example of the supported scenarios.

## Structure

- `lib/domain/evaluation.dart`: listing/session state, fixtures, percentile calculations, comparison thresholds, scripted chat.
- `lib/domain/check_history.dart`: completed checks retained in local session history.
- `lib/ui/app.dart`: shared components, screens, field editors, local picker, review sheet.
- `assets/`: bundled example screenshots and open-license Inter font. `draw_sample.ps1` regenerates the illustrated example screenshots.
- `test/`: domain checks and mobile flow acceptance tests at 320 and 390 logical pixels, including large text and a simulated keyboard.

## Verify

```sh
flutter analyze
flutter test
flutter build web
```

Widget tests save rendered screen previews to `build/previews/`. The optional backend stores sample asking prices and the Flutter session retains buyer history. The API tests use a simulated Groq provider.

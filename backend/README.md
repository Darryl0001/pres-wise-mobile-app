# Second Look evaluation API

This FastAPI service evaluates secondhand iPhone asking prices against listings stored in SQLite. It also sends screenshot extraction and chat requests to Groq when configured. Evaluations and chat history stay in the Flutter session.

## Run locally

From `backend/`, with Python 3.11 or newer:

```sh
python -m venv .venv
```

Activate the environment with `.\.venv\Scripts\Activate.ps1` in PowerShell or `source .venv/bin/activate` on macOS or Linux. Then run:

```sh
python -m pip install -r requirements.txt
python -m uvicorn app.main:app --reload
```

The Uvicorn terminal shows the method, path, HTTP status, and elapsed time for each request. On failure it includes the API error text or the field and validation message. Groq diagnostics also include provider error codes when available and the type of timeout. Add `--no-access-log` to hide Uvicorn's separate access lines.

Open [API docs](http://127.0.0.1:8000/docs) to try `POST /v1/evaluations`. A basic request body is:

```json
{
  "model": "iPhone 13",
  "storage": "128 GB",
  "asking_price": 24500,
  "battery_health": 87,
  "listed_condition": "Good condition"
}
```

In sample mode, this returns 12 matches and a ₱14,725–₱16,874 range. To see how battery health changes a comparison in that mode, try an iPhone 13 with 256 GB in good condition at ₱16,700. A 94% battery places the asking price below its matched range, and a 76% battery places it above. The iPhone 13 Pro with 1 TB is the five-listing example.

From the Flutter project's root, start the app with the API address:

```sh
flutter run -d chrome --dart-define=SECOND_LOOK_API_URL=http://127.0.0.1:8000
```

For an Android emulator use a debug build with `http://10.0.2.2:8000` as the API address. Without `SECOND_LOOK_API_URL`, Flutter runs its bundled offline demo. With the URL set, Flutter keeps the current evaluation, screenshot, or draft available if a request is interrupted.

## Enable Groq

Put your key after `GROQ_API_KEY=` in `backend/.env`. Copy `.env.example` to `.env` if the file is missing. Keep the key in `.env`, which Git ignores. Environment variables set outside the file take precedence.

From the `backend/` folder, activate your virtual environment and restart Uvicorn after saving the file.

```cmd
python -m pip install -r requirements.txt
python -m uvicorn app.main:app --reload
```

In a separate terminal at the Flutter project root, run the Windows app with the API URL:

```cmd
flutter run -d windows --dart-define=SECOND_LOOK_API_URL=http://127.0.0.1:8000

```

- `POST /v1/extractions` accepts one `image_base64` string or `images_base64` with up to three PNG, JPEG, or WebP screenshots of the same listing, each up to 3 MB. The default vision model is `qwen/qwen3.8-27b`. A batch is read in one request. The API combines matching values and returns conflicting values with their screenshot numbers for the buyer to review. Inferred shorthand such as `PHP22` still requires confirmation. Use a model that supports the batch size when overriding `GROQ_VISION_MODEL`.
- Flutter keeps up to 32 successful extraction results in memory for the current app session. Uploading the same file can reuse those details without sending it again. FastAPI reuses its Groq HTTP connections and logs elapsed time, the timeout type, and any provider timing figures Groq returns.
- On an extraction timeout or invalid provider reply, FastAPI makes one shorter attempt using the first screenshot. A partial result asks the buyer to check the remaining screenshots. If reading still cannot complete, Flutter keeps the screenshots available for manual entry.
- `POST /v1/chat` uses `openai/gpt-oss-20b` to answer with the current listing, its computed evaluation, and the recent conversation. The backend can retry a Groq `tool_use_failed` response once at a lower temperature. The buyer can review, edit, and remove suggested updates before applying them. Use `GROQ_CHAT_MODEL` to override the model.
- If Groq fails, the chat endpoint replies from the computed range and buyer checks. If FastAPI cannot be reached, Flutter answers from the open evaluation. Provider error details stay in backend logs.
- Keep the server on localhost during development. The Groq key belongs in the backend environment. The backend forwards the selected screenshot or the chat and listing context to Groq when the buyer uses those actions. Sample comparison and manual entry remain usable when Groq is unavailable.

[Groq vision documentation](https://console.groq.com/docs/vision) · [Structured Outputs](https://console.groq.com/docs/structured-outputs) · [Free-tier limits](https://console.groq.com/docs/rate-limits)

## Data and calculation

Each evaluation returns a single `verdict` with optional buying guidance. For reported defects, the result shows the asking price, price verdict, and the faults covered by the comparison. Setup restrictions take priority over price. Reported Activation Lock stops the comparison.

- [Collected CSV](data/collected_comparables.csv) is the default. It has 120 cleaned workbook rows and 638 generated examples, for 758 total. Rows use the original sample columns plus source metadata and the reported issues and inclusions. Unknown listing ages stay blank. For recency, listings with unknown ages use the date they were observed. Listings reported as new stay in the file and are excluded from used-phone comparisons.
- The backend uses collected prices first. When a group has too few eligible rows, generated examples can bring the group up to eight matches for the same model and storage. The app labels them and gives a mixed result low confidence. Groups without eligible collected or generated prices can use the original demo dataset, with a source label.
- [Sample CSV](data/comparable_listings.csv) contains 758 synthetic listings across 19 model and storage combinations and 21 Philippine locations. Prices vary with capacity, condition, battery health, repair history, and seller-to-seller variation. Some details are unreported. The seed includes 109 listings excluded for age, defects, or both.
- Set `SECOND_LOOK_DATASET=sample` in `backend/.env` and restart to run the original demo CSV and 20 synthetic [listings with specific defects](data/defective_listings.json). SQLite tracks the sources separately and refreshes the affected source when its fixture changes. Set `SECOND_LOOK_DATABASE` to use another SQLite file. The sample clock is fixed to November 21, 2026 for reproducible results.
- The API starts with same-model and same-storage comparisons within a 90-day window. It tries repair history, condition, then battery band in order. Each filter narrows the pool only when at least eight matches remain.
- The result includes the exact evidence, applied and skipped filters, minimum, maximum, median, confidence, and the middle-half asking-price range. Quartile boundaries are linearly interpolated and rounded to whole pesos. The signed peso difference is measured from the nearest boundary when outside the range.
- Activation Lock and unsupported devices return a stopped result. Stated defects and network locks return warnings. Thin data returns the matches and an explanation. SQLite stores comparison fixtures. The API does not persist buyer requests.

The original sample price anchors use public Philippine asking prices as a plausibility check. Less common capacities use estimated storage premiums. [Apple storage specifications](https://support.apple.com/en-us/108044), [Carousell iPhone 11](https://www.carousell.ph/iphone-11-64gb/q/), [iPhone 12](https://www.carousell.ph/mobile-phones-gadgets/iphone-12-series/iphone-12/q-5285/), [iPhone 13](https://www.carousell.ph/mobile-phones-gadgets/iphone-13-series/iphone-13/q-2236/), [iPhone 13 Pro](https://www.carousell.ph/mobile-phones-gadgets/iphone-13-series/iphone-13-pro-256-gb/q-2236/), [iPhone 14](https://www.carousell.ph/iphone-14-128/q/), [iPhone 15](https://www.carousell.ph/mobile-phones-gadgets/iphone-15-series/iphone-128/q-6367/).

To refresh the collected data, run the importer from `backend/` using Python with `openpyxl` installed and the workbook's observation date. The workbook is read-only during import. Restart the backend after generating the CSV.

```sh
python scripts/import_collected_listings.py "path/to/real_listings.xlsx" --observed-on 2026-11-26
```

### Defect pricing samples

The [defect catalog](data/defects.json) maps reported symptoms to defect codes and seller checks. A listing or [matched price cohort](data/price_adjustments.json) can carry several codes. The backend uses at least eight recent listings with the same reported faults and matching condition, battery band, and supplied repair history when available.

When direct matches are sparse, the backend finds the largest supported set of faults for the same model, storage, and compatible reference profile. It subtracts the difference between the working and faulty groups’ median asking prices from both ends of the base range. A single cohort supplies the deduction. The card labels the estimate partial when other faults remain unpriced. Minor scratches can be covered by the matched condition grade.

In sample mode, try an **iPhone 13 · 128 GB** in **Good** condition at **80%** battery health and a **₱10,000** asking price, with repairs left Unknown. **No Face ID, Broken Screen** gives a **₱3,400** deduction and a **₱11,325–₱13,474** estimate. Add **restarts during calls** to see a partial estimate. Enter **charging port not working** on its own for a **₱1,800** deduction, or **basag screen, gumagana pa yung touch** for eight direct matches. All these prices come from synthetic samples.

The API returns `defect_impacts` with each fault’s pricing status. The optional `defect_comparison` gives the method and, for a deduction, the original range, amount, dates, and pair count. The listing rows keep their original asking prices. Restart the backend after editing the fixtures.

### Mixed-language notes

Extraction keeps the seller's wording for defects, screen condition and repairs and can return short English interpretations for the same clauses. Evaluations use those interpretations, or interpret mixed Cebuano and Tagalog notes entered manually or through an applied chat update. An unclear clause gets a seller question and stays out of pricing. A reported replacement and any claimed part authenticity remain seller reports.

### Automatic AI deductions

**Compare price** uses exact defect matches first, then compatible paired asking prices. If those sources provide no deduction and the reported fault can be estimated, the configured Groq model receives the device profile, base range, and reported faults. Its estimates are whole-peso reductions in asking-price value. A line can cover multiple related symptoms.

The API checks that the estimates cover each submitted fault once and leave a positive adjusted range. Expanding a deduction shows its basis, including the sample count and dates for paired asking prices. If no estimate is available, the app shows the base range and the faults with unknown price impact. The card offers **Retry AI estimate** when the estimate failed and faults remain unpriced.

Selected checks in [the defect catalog](data/defects.json) draw on [Apple’s preowned iPhone guide](https://support.apple.com/en-us/104999) and [Parts and Service History guide](https://support.apple.com/en-us/102658). Explicit Activation Lock stops evaluation. An Unknown part or an unspecified screen issue remains unpriced until clarified. Groq receives inspection rules only for the faults in the request. **Before you buy** shows the relevant seller checks.

SQLite reuses valid model outputs for 30 days for the same device, faults, and reference-price profile. The AI response uses `defect_comparison.method = "ai_adjusted"` and `adjustment.lines`. The local API also exposes the previously saved repair quotes through its repair-quote endpoints.

### Accessory values

The optional `inclusions` field records accessories and any explicitly quoted value or extra charge. **Price breakdown** labels seller-stated values and optional add-ons separately. Basic accessories show as included. An exact accessory model can get a standalone estimate using at least three used listings from the past 90 days. If those listings are unavailable, Groq can suggest a rough used range with an assumption about condition. Vague reports, unavailable AI responses, and declined estimates keep the item unpriced. Accessory amounts stay separate from the phone range and verdict.

[The accessory catalog](data/accessory_prices.json) starts empty. To add evidence, create one entry per exact `model_name`, with optional `aliases` and an `observations` array. Each observation needs a `listed_on` date (`YYYY-MM-DD`), an `asking_price` in whole Philippine pesos, and a `source_url` for the listing. Use standalone Philippine listings for comparable working accessories, and record each listing once. Restart the backend after editing the file.

## Tests

```sh
python -m pip install -r requirements-dev.txt
python -m unittest discover -s tests -v
```

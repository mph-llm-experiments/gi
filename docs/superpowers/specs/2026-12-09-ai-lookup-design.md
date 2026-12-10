# AI lookup and storage (GI Bowl)

Issue: https://github.com/mph-llm-experiments/gi/issues/1 ("Look things up and then save them for later. Our data is limited.")
Plan approved by Mike 2026-12-09 ("Go and phone": storage means saving into his foods on the phone).

## What it does

When search doesn't have a food, GI Bowl can look it up. The answer is shown for review, and **Save** keeps it as one of your foods, so it's searchable offline from then on.

## Pieces

### Worker: `POST /api/lookup` on `gi.puddingtime.net`

- The `gi` Worker gains a script (`src/worker.js`) in front of its static assets. Only `/api/*` runs the script (`run_worker_first`); everything else is served from `public/` as before.
- Auth: `Authorization: Bearer <LOOKUP_TOKEN>` (Worker secret), compared in constant time. No token configured or no `ANTHROPIC_API_KEY`: `503 {error: "not_configured"}`. Wrong token: `401`.
- Body `{name}`: trimmed, 1–80 characters, else `400`.
- Calls Claude (`claude-sonnet-5-5`, effort `low`, `web_search_20260209` with `max_uses: 5`, server-side `fallbacks: "default"`) with a JSON-schema output format. Resumes `pause_turn` up to 3 times.
- The model is told: GI only from a published measured value (study, university table, GI database), never estimated; net carbs per household portion from a nutrition database or label; cite the page for each.
- **The Worker checks the answer, not the model:**
  - a source URL must be one the web search actually returned in this response; otherwise its numbers are dropped (GI → null, portions → empty);
  - GI must be an integer 1–150; portion carbs 0–300 g, rounded to whole grams; at most 4 portions, labels ≤ 40 characters;
  - URLs must be http(s).
- Response `200`:
  ```json
  {"name": "...", "gi": 55 | null, "giSource": {"title","url"} | null,
   "portions": [{"label","carbs"}], "carbSource": {"title","url"} | null,
   "note": "..." | null}
  ```
  Refusal or unparseable model output: `502 {error: "lookup_failed"}`.

### App

- `GIBowlCore`
  - `LookupResult` (Decodable, matches the response) and `LookupResult.customFoodFields` mapping to name / gi / portions / source note / source URL.
  - `CustomFood` gains `sourceNote: String?` and `sourceURL: String?` → `GIBowlSchemaV2`, a lightweight migration from V1 (adds optional fields only).
  - `SearchableFood` for a custom food: provenance "Added by you", or "Looked up · <source title>" with a link when it has a source.
- `LookupClient` (app target): POSTs to the endpoint with the token from Info.plist key `GILookupToken`, which comes from the gitignored `ios/Secrets.xcconfig` (the repo is public). No token in the build: the Look it up row is hidden.
- UI
  - "Look it up" row under "Add from a label" when the search field has text.
  - Sheet: progress while it runs; then the result (GI with its band, portions, sources as links, note) with **Save** and **Edit before saving** (the existing `OwnFoodForm`, prefilled). Errors say what happened: no connection, nothing found, lookup failed.
  - Saved lookups show "Looked up" in the result row instead of "Yours".

## Left out

The PWA; any server-side cache or shared store; looking up from a photo; the on-device model (it doesn't know GI values).

The design's "no server, no data leaving the device" line no longer holds for this one feature: the typed food name goes to the Worker and Anthropic. Mike named it in the plan and approved.

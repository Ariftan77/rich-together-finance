# Receipt Scan + Item Price History — Design

Date: 2026-12-15 · Branch: `feat/receipt-scan-items` · Status: draft, builder-checked, awaiting approval

## 1. Intent

Premium users photograph a receipt (nota/invoice). AI reads it into line items and pre-fills a
transaction (title, category, date, total). The user only picks the wallet and saves. Every line
item is kept, tied to that transaction, so later they can search an item ("telur") and see what
they paid each time, and chart up to 5 items together to see whether prices are going up.

Why: on a supermarket trip with dozens of items, people can't tell if prices are creeping up.
Typing items by hand is something nobody will do (the owner included), so the scan **is** the
input method. Items only exist because a scan produced them.

## 2. Goals / non-goals / anti-goals

**Goals**
- One-photo → reviewed transaction with line items, in one AI call.
- Item price history per item name, searchable, chartable (≤5 lines).
- Users know an AI service reads their photo, before the first scan.
- AI cost bounded: 60 scans per user per calendar month, enforced server-side.
- AI provider/model swappable from Supabase without an app release.

**Non-goals (this release)**
- Typing items into a transaction that has none (no manual item entry).
- Receipt photos in Google Drive backup (photos are device-only; see §7).
- Per-store price breakdown, % change chart mode, unit conversion (10S vs 1kg).
- Scanning for free users.
- Syncing items to Supabase. Items are local, like all other user data.

**Anti-goals (would be a failure even if it "works")**
- AI silently creating categories or item names. Nothing is written until the user taps Save on
  the review screen.
- AI merging different products into one generic name ("Susu" for Indomilk and Ultra Milk).
- A misread price stuck in someone's history forever with no way to fix it.
- One user (or a leaked id) running up an unbounded AI bill.
- Receipt contents being stored on the server or used to train a model.

## 3. Decisions made in conversation

| Topic | Decision | Who |
|---|---|---|
| Item matching | AI **expands** abbreviations and keeps brand/variant/size (`TLR AYM NGR 10S` → `Telur Ayam Negeri 10S`, `SSU UHT IDML 1L` → `Susu UHT Indomilk 1L`). Each distinct name is its own item. Raw receipt text is kept alongside. | User |
| Grouping | Done by the user at compare time, not by AI. | User |
| Name consistency | (a) Local alias memory: (store, raw line) → approved item name, applied on-device before/after AI. (b) AI receives similar existing item names and must reuse one verbatim when clearly the same product. New names marked **(new)** on review. | User accepted Claude's proposal |
| Title/category | One AI call does extraction + title + category suggestion. No 95% threshold: suggestions are pre-filled on the review screen; new category/title is created only on Save. | User accepted Claude's proposal |
| Wallet | User picks on review screen. | User |
| Photo | Toggle "Save receipt photo" on the scan screen. Default on, remembers last choice. | User (toggle); Claude (default) |
| Limit | 60 scans/month, all premium types incl. lifetime. Failed scans don't count. | User (limit exists); Claude (60) |
| Auth for scan | No forced sign-in. Server accepts signed-in `user_id` or `temporary_user_id`. Premium is proven only by server-written records (purchase tables, voucher redemptions), never `users.premium_type`. | User (no sign-in, trust server records) |
| Spend safety | Global monthly scan ceiling (secret `SCAN_GLOBAL_MONTHLY_CAP`, e.g. 3000) stops all scanning when reached. Failed provider calls don't use the 60 but have their own cap of 20/month per identity. | User accepted Claude's proposal |
| Currency mismatch | Blocked. Wallet picker only lists wallets in the receipt's currency; the user can correct the detected currency. No conversion this release. | User |
| AI host | Supabase Edge Function (purchase tables already there). | User chose Supabase/Cloudflare; Claude picked Supabase |
| Provider | OpenRouter (owner already has a key and credits), with a Gemini Flash-Lite model. Direct Gemini and any OpenAI-compatible API remain alternatives via config. Changed 2026-12-17 from direct Gemini. Owner will test on real receipts. | User |
| Chart | X = date, Y = price (Rp). Up to 5 items, one line each, points only on purchase dates. Change summary under the chart (first → latest, %). Comparisons remembered per item. | User (chart, 5 max); Claude (summary, remembered) |
| Post-save fixes | User can rename an item line, change qty/price, or delete a line on a transaction that already has items. | Claude's reading of the user's answers; confirm |
| Data model | Approach A: separate tables. | User |
| Phasing | Single release: tables + item screens + scan pipeline together. | User |

## 4. Approaches considered

**Data storage**
- **A. Separate tables (chosen).** Items, item names, aliases, comparisons as their own tables. Search
  and charts are indexed lookups. Cost: 4 tables, schema 26→27 migration.
- B. JSON column on `transactions`. One column, but every search/chart decodes every transaction;
  alias memory gets awkward. Rejected: slow after a year of scans.
- C. Items as child transactions. Rejected: double counts in budgets, reports, account balances.

**Delivery**
- Items first, scan second (Claude's recommendation). Rejected by the user: without the scanner,
  nobody enters items, so phase 1 alone has no users.
- **Both at once (chosen).**

**AI calls**
- Two calls (extract, then classify). Rejected: double latency and cost, no accuracy gain.
- **One call (chosen)** with the image plus category list, recent titles and candidate item names.

## 5. User flow

1. Transaction entry screen (`transaction_entry_screen.dart`) gets a **Scan receipt** action.
   - Free user → `showPremiumGateModal`.
   - Premium, first time → **AI consent sheet** (§9). Must accept to continue; stored locally.
2. **Scan screen:** camera or gallery, plus the **Save receipt photo** toggle. Shows "N of 60 scans
   left this month". Before the consent sheet and the scan screen, the app calls the status
   endpoint (§8) for `provider_label`, `scans_left`, and whether scanning is available.
3. Image is compressed on-device (long side ≤1600px, JPEG ~80%) and sent with context to
   `scan-receipt`. Loading state with cancel.
4. **Review screen** (sketch):
   ```
   ┌ Review receipt ──────────────────┐
   │ [thumb]  Superindo                │
   │ Date      15 Dec 2026        ✎    │
   │ Title     Belanja Superindo  ✎    │
   │ Category  Groceries (new)    ✎    │
   │ Wallet    [ Choose wallet ▾ ]     │
   │ Total     Rp 287.500         ✎    │
   │ ─ Items (14) ──────────────────── │
   │ TLR AYM NGR 10S                   │
   │   → Telur Ayam Negeri 10S    ✎    │
   │   1 × Rp 28.900                   │
   │ SSU UHT IDML 1L                   │
   │   → Susu UHT Indomilk 1L (new) ✎  │
   │   2 × Rp 18.500 = Rp 37.000       │
   │ ...                               │
   │ ⚠ Items total Rp 285.000 ≠ Rp 287.500 │
   │            [ Save transaction ]   │
   └──────────────────────────────────┘
   ```
   - Save is disabled until a wallet is chosen.
   - Transaction amount = receipt grand total (after discounts/tax), editable.
   - Mismatch between line sum and total shows a warning, never blocks.
   - Wallet picker lists only wallets whose currency equals the receipt currency. Currency is an
     editable field (AI-detected, defaults to the default wallet's currency if not detected). No
     matching wallet → message suggesting to create one; save stays disabled.
   - Lines can be edited (name, qty, unit, unit price) or removed before save.
5. **Save** (one DB transaction): create missing category/title → insert expense transaction →
   insert items → upsert item names → upsert aliases (store + raw line → approved name) → save
   photo file if toggle on. Any failure rolls back everything, including the photo file.

**Failure paths**
- Offline / timeout / provider error: message + Retry; photo kept in memory; "Enter manually"
  falls back to the normal entry screen with nothing filled. Not counted toward the limit.
- Not a receipt / unreadable: server returns `unreadable`; same options; not counted.
- Limit reached: message with reset date; no AI call made.
- Premium not verified server-side: message pointing to Restore purchases / sign in.

## 6. Data model (Drift, schema 26 → 27)

All tables carry `profileId` and follow existing conventions (`createdAt`, `updatedAt`,
`deletedAt` soft delete, `remoteId`, `isSynced`) so they match the rest of the schema.

**`item_names`**: the catalogue of distinct items per profile.
- `id`, `profileId`, `name` (display, as approved), `normalizedName` (lowercase, collapsed
  whitespace, used for uniqueness and search), `defaultUnit` (nullable).
- Unique (`profileId`, `normalizedName`) among non-deleted rows.

**`transaction_items`**: one row per receipt line.
- `id`, `profileId`, `transactionId` → transactions, `itemNameId` → item_names,
  `rawText`, `quantity` (real), `unit` (nullable text: pcs, kg, g, L, ml, pack…),
  `unitPrice` (real, after line discount), `lineTotal` (real), `sortOrder`.
- Discount lines are folded into the item above (`unitPrice`/`lineTotal` reflect what was paid);
  `rawText` keeps the original including the discount text.
- Index on (`itemNameId`, transaction date via join) for history queries.

**`item_aliases`**: memory of what a receipt line became.
- `id`, `profileId`, `storeKey` (normalized store name), `rawKey` (normalized raw line, quantity
  and price stripped), `itemNameId`.
- Unique (`profileId`, `storeKey`, `rawKey`). Upserted on every save with the user's final choice.

**`item_comparisons`**: remembered compare sets.
- `id`, `profileId`, `anchorItemNameId`, `comparedItemNameId`, `sortOrder`.
- Max 4 compared per anchor (anchor + 4 = 5 lines), enforced in the DAO.

**`transactions`**: add `receiptPhotoPath` (nullable text, relative to the app documents dir) and
`storeName` (nullable text).

Store name and date live on the transaction; items take them via join, so editing the transaction
date moves its items in history.

**Deletes:** soft-deleting a transaction soft-deletes its items and deletes the photo file. An
`item_names` row with no remaining live items stays (harmless) but is hidden from search.

**Backup:** Drive backup copies the whole database file (`backup_service.dart`), so the new tables
are included automatically. Photos are not (separate files). Restore on a new phone shows items
without photos; the transaction detail shows "Photo not on this device".

## 7. Photos

- Stored at `<app documents>/receipts/<uuid>.jpg`, the compressed upload copy (≈150–300 KB).
- Not encrypted at rest beyond OS file protection (the DB uses SQLCipher; photo files don't).
  iOS: the app's default data protection is kept (no explicit `NSFileProtectionComplete` on
  photo files). Accepted risk, noted on the consent sheet.
- Shown full screen from transaction detail, pinch to zoom.
- Not in Drive backup this release. Backup screen gets a one-line note.

## 8. Server: `supabase/functions/scan-receipt`

**Status request** (`action: "status"`, no image, no AI call): returns `provider_label`,
`scans_left`, `failed_left`, `available` (false if premium unverified, limit hit, or global cap
hit) and `resets_at`. Used for the consent sheet and the scan screen counter. Counts toward the
per-minute rate limit only.

**Scan request** (`action: "scan"`, JSON): `user_id` | `temporary_user_id`, `image` (base64 JPEG, ≤1.5 MB),
`locale` (`id`/`en`), `categories` (expense categories: id, name, parent name), `recent_titles`
(≤50 most used), `candidate_items` (≤200 item names, see below), `currency_hint` (default wallet
currency).

Candidate items: the app can't know what's on the receipt before the call, so it sends the
profile's ≤200 most recently purchased item names. Alias hits are resolved on-device after the
response (the alias wins over the AI's name).

**Steps**
1. Validate body size and shape. Reject >1.5 MB image.
2. Premium check, **server-written records only**: a valid row in `app_store_receipts` /
   `google_play_purchases` for the id (status valid/purchased, `expires_at` null or future;
   signed-in ids matched via `user_id`), or a `voucher_redemptions` row for the signed-in id
   joined to an existing, active voucher. `users.premium_type` is **not** trusted (anon role can
   write it; see §14). The id itself is still unverified; the global ceiling bounds total spend.
3. Limits, from `scan_usage` for this identity this calendar month (UTC+7): successful ≥ 60 →
   `limit_reached`; failed provider calls ≥ 20 → `limit_reached`. All identities this month ≥
   `SCAN_GLOBAL_MONTHLY_CAP` → `temporarily_unavailable` (and log an error for alerting).
   Optional `SCAN_GLOBAL_DAILY_CAP`: all identities since 00:00 UTC+7 today ≥ cap → the same
   `temporarily_unavailable` and alert log.
4. Rate limit: ≤5 requests per identity per minute.
5. Call provider (`AI_PROVIDER` = `openrouter` | `gemini` | `openai_compatible`, `AI_MODEL`, matching API key secret) with
   a JSON-schema-constrained response. Timeout 30 s.
6. Validate the AI JSON against the schema; drop malformed lines; reject if no total and no lines
   → `unreadable`.
7. Every provider call inserts a `scan_usage` row with `outcome` = `success` | `failed`
   (identity, timestamp, provider, model, token counts). Requests rejected before the provider
   call (validation, premium, limits) are not recorded. The image and receipt contents are never
   stored or logged.
8. Return `{ success, data, scans_left, failed_left }`.

**AI output schema**
```
store_name, date (YYYY-MM-DD), currency (ISO), total, subtotal?, tax?, discount_total?,
title_suggestion, title_is_existing (bool),
category: { existing_id? , new_name?, new_parent_id? },
items: [ { raw_text, name, name_is_existing (bool), quantity, unit?, unit_price, line_total } ]
```
Prompt rules: expand abbreviations, keep brand/variant/size; reuse a `candidate_items` name
verbatim only when clearly the same product; fold discount lines into the item above; prefer an
existing category; Indonesian number formats (`28.900` = 28900).

**New Supabase migration:** `scan_usage` (id, user_id null, temporary_user_id null, created_at,
outcome, provider, model, input_tokens, output_tokens), index on (identity, created_at). RLS on, no public
policies (service role only).

## 9. Consent and disclosure

Consent sheet (ID/EN) before the first scan, re-shown if the provider changes in a way that changes
the disclosure (server returns `provider_label`; app compares to the accepted one):
- Your receipt photo is sent to **<provider label, e.g. OpenRouter (Google Gemini)>** to read the items.
- It is used only to read this receipt and isn't kept on our server.
- Item names and prices are saved on your phone only.
- 60 scans per month.
Help/FAQ gets the same text. Privacy policy update is the owner's task (not code).

## 10. Item screens

**Entry point:** Transactions history screen → "Items / Harga Barang" button. Premium only;
expired premium can still view (scan is the only thing gated).

**Items list:** search box (matches `normalizedName`, contains), each row shows name, last price,
last date, count of purchases. Sorted by last purchased.

**Item detail:**
- Chart (`fl_chart`, already a dependency): X = date, Y = Rp, one line per item (anchor + up to 4
  compared), points only on purchase dates, single purchase = dot. Tap point → price, date, store.
- Y uses `unitPrice`. Items with different units are plotted as-is; the legend shows each unit.
  No conversion.
- Summary rows under chart: name, % change, first price → latest price.
- "+ Compare with…" opens item search (multi-select up to the 5 limit). Saved to
  `item_comparisons`. Remove via chip ×.
- Purchase list below: date, store, qty × unit price, tap → opens the transaction.
- Currency: compared items shown in their own currency; mixing currencies on one chart shows a
  notice (rare; no conversion).

**Transaction detail:** if items exist, an "Items (N)" section and the photo thumbnail. Edit
items (rename: pick existing or create new name; qty/unit/price; delete line). Editing items does
not change the transaction amount.

## 11. App changes summary

- New dependency for camera/gallery (`image_picker`) and image compression; iOS
  `NSCameraUsageDescription` / `NSPhotoLibraryUsageDescription` (ID/EN), Android permissions as
  required by the plugin.
- New feature folder `lib/features/receipt_items/` (scan, review, items list, item detail),
  following the existing feature layout (`presentation/{providers,screens,widgets}`).
- DAO `item_dao.dart` + migration 26→27 in `database.dart`.
- `ReceiptScanService` (calls the function, maps errors to typed results).
- Translations in `translations_en.dart` / `translations_id.dart`.
- Analytics events: scan_started, scan_succeeded, scan_failed(reason), scan_saved,
  item_compare_added. No receipt content in analytics.

## 11a. Project rules that apply (from repo CLAUDE.md)

- **Kill switch:** scanning is gated by a new Remote Config flag `receipt_scan_enabled`
  (default false, read through `remote_config_service.dart`), on top of premium. Lets the owner
  turn scanning off without a release if the provider misbehaves. Item screens are not flagged.
- **Migration 26→27** is additive only: new tables + two nullable columns on `transactions`, in a
  new `if (from < 27)` block, each step wrapped in `try/catch`. Tested from an old-version DB.
- **Downgrade note (release-blocking to mention):** a Drive backup made on v27 can't be restored
  into an older app build (Drift refuses newer schema). Same as every previous schema bump.
- **Supabase mirror migration** for the four new tables + two new `transactions` columns
  (`supabase/migrations/20261215_receipt_items.sql`, idempotent, RLS, follows
  `20260824_debt_transaction_link.sql`), plus the separate `scan_usage` table. Sync is dormant, so
  this only keeps Postgres in step; `scan_usage` must be applied before deploying `scan-receipt`.
- **Excel export** (`export_service.dart`) is unchanged this release (items not exported).
- **Every screen** checked in EN + ID and all four themes (Default, Dark, Light, System).
- New tables keep `remoteId`, `updatedAt`, `deletedAt`, `isSynced`.

## 12. Testing

- DAO unit tests: insert/save rollback, alias upsert, uniqueness by normalized name, compare limit
  of 5, soft delete cascade, history query ordering, migration 26→27 on a v26 DB copy.
- Pure logic tests: alias key normalization, Indonesian number parsing, discount folding,
  total-mismatch detection, AI response → review model mapping (incl. malformed JSON).
- Edge function tests (Deno): premium paths (purchase row, voucher, expired, `users`-only row
  rejected), limit 59/60/61, failed cap 19/20/21, global cap, status action makes no AI call,
  schema rejection, oversize image.
- Widget tests: consent gate, review screen (save disabled without wallet, mismatch warning,
  new-name marker, currency warning), item detail with 1 and 5 lines.
- Integration test on simulator: scan with a stubbed service → review → save → item appears in
  search and chart; EN/ID × 4 themes screenshots, same as the debt feature.
- Real receipt accuracy: owner tests after release (no fixed receipt set).

## 13. Owner setup: OpenRouter key in Supabase (step by step)

Order matters: database table first, then secrets, then deploy, then the flag.

### 13.1 OpenRouter

1. openrouter.ai → **Keys** → **Create key**. Name it e.g. `scan-receipt`, and set a **credit
   limit** on the key (e.g. $10). That limit is the hard spend ceiling if everything else fails.
2. openrouter.ai → **Settings → Privacy**: leave training on prompts **off**. The function also
   sends `provider.data_collection = "deny"` on every call, so OpenRouter only routes to upstream
   providers that do not store or train on the request. If no such route exists for the chosen
   model, the call fails (the user sees "try again later") instead of sending the receipt elsewhere.
3. Pick the model on openrouter.ai/models: filter by **image input** and **structured outputs**,
   and copy the id exactly (Gemini Flash-Lite looks like `google/gemini-…-flash-lite`).

### 13.2 Supabase

4. Run **only** `supabase/migrations/20261215_scan_usage.sql` in Supabase Dashboard → **SQL
   Editor**. Do **not** use `supabase db push`: migrations in this repo are applied by hand, and
   `db push` could also apply `20261215_receipt_items.sql`, which is for the sync feature that is
   not live yet.
5. Set the secrets (Dashboard → Edge Functions → Secrets, or from the project folder):
   ```
   supabase secrets set AI_PROVIDER=openrouter
   supabase secrets set OPENROUTER_API_KEY=<key from step 1>
   supabase secrets set AI_MODEL=<model id from step 3>
   supabase secrets set AI_PROVIDER_LABEL="OpenRouter (Google Gemini)"
   supabase secrets set SCAN_GLOBAL_MONTHLY_CAP=3000
   # Optional: cap successful scans per UTC+7 day across all users. Unset, blank or not a
   # positive integer = no daily cap.
   supabase secrets set SCAN_GLOBAL_DAILY_CAP=300
   ```
   The label is what users agree to in the consent sheet, so it must name who sees the photo.
   Changing it later makes every user see the consent sheet again.
6. Deploy: `supabase functions deploy scan-receipt`.

### 13.3 Before you test

7. Firebase Console → Remote Config → set `receipt_scan_enabled` to `true` and publish. The app has
   no debug override; with the flag off the scan button is hidden. Turning it on is safe **only
   while no store build contains this feature**. After this version is released, test with a
   Remote Config condition that matches only your device instead.
8. Use a test account that is premium **on the server**: a real store purchase (sandbox/test
   track) or a redeemed voucher. Setting `premium_type` by hand does not count; the server ignores
   it.
9. Smoke test on a real phone, including one cheap Android phone:
   - a short receipt and a long supermarket receipt (30+ lines);
   - a blurry photo (expect the "couldn't read" path, not a crash);
   - a receipt in a different currency from the wallet (saving must be blocked);
   - scan the same item twice on different days and check the price chart;
   - in Supabase → Table editor → `scan_usage`, check each scan wrote one row with outcome
     `success` and non-zero tokens; on openrouter.ai → Activity, check the cost per scan.
10. Check both languages and all four themes on the consent sheet, review screen and items screen.

### 13.4 Before public release

11. Count paying users the server cannot verify (premium only on the `users` row, with no store
    receipt or voucher row). They would see an upsell instead of the scan.
12. Update the privacy policy, App Store privacy labels and Play Data safety form: receipt photos
    are sent to OpenRouter and the model provider (UU PDP).
13. Release the build with `receipt_scan_enabled` **off**, then turn it on.

### 13.5 Switching provider later

No app release needed. Change `AI_MODEL` to another OpenRouter model, or set `AI_PROVIDER=gemini`
with `GEMINI_API_KEY`, or `AI_PROVIDER=openai_compatible` with `AI_BASE_URL` and `AI_API_KEY`. Update
`AI_PROVIDER_LABEL` to match; users see the consent sheet again.

## 14. Risks and open items for the builder

- Trust model: ids in the request body aren't verified (same as existing functions). Premium is
  checked only against server-written rows; total spend is bounded by the global monthly cap.
- **Pre-existing, out of scope:** `users` table RLS allows the anon role to insert/update any row
  (`schema.sql` policies `users_upsert_own` / `users_update_own`, `WITH CHECK (true)`), so anyone
  holding the shipped anon key can grant themselves premium for other premium features. Needs its
  own fix (Supabase Auth or service-role-only writes) without breaking installed builds.
- Name drift despite aliases (new receipts, new stores) → near-duplicate items. Mitigated by the
  (new) marker and post-save rename; a merge tool is a possible follow-up.
- Model accuracy on Indonesian thermal receipts is untested. With OpenRouter, the upstream route
  that passes `data_collection: deny` for the chosen model is also unverified until the first real call.
- Cost estimate ≈ $0.004–0.006 per scan (≈ $0.20/user/month at 30 scans); verify on first bills.

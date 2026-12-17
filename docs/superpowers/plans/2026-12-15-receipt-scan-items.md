# Receipt Scan + Item Price History Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Premium users scan a receipt, review an AI-filled expense with its line items, pick a wallet and save; later they search items and chart up to 5 items' price history.

**Architecture:** Four new Drift tables (schema 26→27) behind one `ItemDao`. Pure-Dart domain code turns the AI response into a `ReceiptDraft` and applies on-device alias memory. A Supabase Edge Function `scan-receipt` checks premium (server-written rows only), enforces per-user and global caps, and calls a swappable AI provider. Flutter screens live in a new `lib/features/receipt_items/` feature.

**Tech Stack:** Flutter, Riverpod, Drift (SQLCipher), fl_chart, image_picker, flutter_image_compress, Supabase Edge Functions (Deno/TypeScript), Gemini REST API.

**Spec:** `docs/superpowers/specs/2026-12-15-receipt-scan-items-design.md`

## Global Constraints

- Schema goes 26 → 27 in exactly one new `if (from < 27)` block, every step in `try { } catch (_) { }`. Additive only. Never edit earlier blocks.
- New tables carry `profileId`, `createdAt`, `updatedAt` (nullable), `deletedAt` (nullable), `remoteId` (nullable), `isSynced` (default false).
- Every query scoped by `profileId`; screens get it from `activeProfileIdProvider`.
- Screens read via providers only; never construct a DAO or `AppDatabase` in a widget.
- No user-visible literals: each new string goes in `AppTranslations` + `translations_en.dart` + `translations_id.dart`.
- No hardcoded colours: `AppColors.themed3`, `AppColors.adaptiveText`, `AppThemeProvider.isLightMode`. Reuse `GlassCard`/`GlassInput`/`GlassButton`/`MoneyInput`.
- Money formatted only via `shared/utils/formatters.dart`.
- Scan entry visible only when premium **and** Remote Config `receipt_scan_enabled == true` (default `false`). Item screens: premium gate for first entry; once items exist, viewing works even if premium expired.
- Limits: 60 successful scans / month / identity; 20 failed provider calls / month / identity; global `SCAN_GLOBAL_MONTHLY_CAP` successful scans / month; 5 requests / minute / identity. Month = calendar month in UTC+7.
- Image sent: long side ≤ 1600 px, JPEG quality 80, ≤ 1.5 MB base64-decoded.
- Max 5 lines per chart (anchor + 4 compared).
- Transactions are **hard-deleted** in this codebase (`TransactionDao.deleteTransaction`); their items are hard-deleted in the same DB transaction and the photo file removed. (The spec says soft delete; this follows the code.)
- `flutter analyze lib/` clean; `flutter test` green; every screen checked in EN + ID × Default/Dark/Light/System.
- Edge function tests need Deno (`brew install deno`; ask the user before installing).

## Review Focus

1. **Store-updated install with years of data** opening v27: all existing transactions, balances and backups intact. Test `v26 database upgrades to v27 without touching existing rows` (Task 1).
2. **Restoring an old (v26) Drive backup into the v27 app** re-runs the upgrade on a DB that may already be partly upgraded. Test `upgrade block is idempotent when tables already exist` (Task 1).
3. **Deleting a scanned transaction from any screen** (transactions list, debt screens) leaves no orphan items in history. Test `deleteTransaction removes its items` (Task 2).
4. **AI returns odd numbers**: strings like `"28.900"`, `"28,900.00"`, nulls, negative discount lines, zero quantity. Expected: parsed per Indonesian/English rules, discounts folded, zero qty treated as 1, unparseable lines dropped, not a crash. Tests in Task 3 (`parseAmount`, `foldDiscounts`, `fromAiJson drops malformed lines`).
5. **Receipt currency with no matching wallet** (SGD receipt, only IDR wallets): save stays disabled with a create-wallet hint, never saves into the wrong currency. Test `save disabled when no wallet matches receipt currency` (Task 6).

---

### Task 1: Schema v27 — item tables + migration + Supabase mirror

**Files:**
- Create: `lib/core/database/tables/item_names.dart`, `transaction_items.dart`, `item_aliases.dart`, `item_comparisons.dart`
- Modify: `lib/core/database/tables/transactions.dart`, `lib/core/database/database.dart`
- Create: `supabase/migrations/20261215_receipt_items.sql`
- Test: `test/core/database/migration_v26_to_v27_test.dart` (copy the file-backed seeding pattern from `migration_v23_to_v24_test.dart`)

**Interfaces:**
- Produces (Drift data classes / companions generated from):
  - `ItemNames`: `id`, `profileId`, `name` (1–150), `normalizedName`, `defaultUnit?` + sync columns. Unique index `idx_item_names_profile_norm` on (`profile_id`, `normalized_name`).
  - `TransactionItems`: `id`, `profileId`, `transactionId` → Transactions, `itemNameId` → ItemNames, `rawText`, `quantity` real, `unit?`, `unitPrice` real, `lineTotal` real, `sortOrder` int default 0 + sync columns. Indexes on `transaction_id`, `item_name_id`.
  - `ItemAliases`: `id`, `profileId`, `storeKey`, `rawKey`, `itemNameId` + sync columns. Unique (`profile_id`, `store_key`, `raw_key`).
  - `ItemComparisons`: `id`, `profileId`, `anchorItemNameId`, `comparedItemNameId`, `sortOrder` + sync columns. Unique (`anchor_item_name_id`, `compared_item_name_id`).
  - `Transactions` gains `receiptPhotoPath` text nullable, `storeName` text nullable.
  - Indexes created with `customStatement('CREATE [UNIQUE] INDEX IF NOT EXISTS …')` in both `onCreate` (after `createAll`) and the v27 block.

- [ ] **Step 1: Write the failing tests**
  - `v26 database upgrades to v27 without touching existing rows`: seed a file DB with the v27 schema minus the 4 tables and 2 columns (drop them via raw SQL), `PRAGMA user_version = 26`, a profile, account, 3 transactions. Reopen with `AppDatabase.forTesting`. Expect: 3 transactions unchanged (amount, title, date), `receipt_photo_path` null, the 4 tables exist and are empty, `user_version` 27.
  - `upgrade block is idempotent when tables already exist`: seed with the full v27 schema but `user_version = 26`; reopen; no exception; data intact.
  - `fresh install creates unique index on item names`: inserting two `item_names` rows with the same profile + normalizedName throws.
- [ ] **Step 2: Run and see them fail** — `flutter test test/core/database/migration_v26_to_v27_test.dart` → FAIL (tables don't exist).
- [ ] **Step 3: Implement** the tables, register them in `@DriftDatabase(tables: …)`, `schemaVersion => 27`, `if (from < 27)` block (`createTable` ×4, `addColumn` ×2, index statements), indexes in `onCreate`. Run `flutter pub run build_runner build --delete-conflicting-outputs`.
- [ ] **Step 4: Write the Supabase mirror** `20261215_receipt_items.sql`: header "mirrors local schema v27", run order "after 20260915_investment_snapshot_wallet_link.sql", `BEGIN; … COMMIT;`, idempotent `CREATE TABLE IF NOT EXISTS item_names / transaction_items / item_aliases / item_comparisons` (UUID ids, `profile_id` UUID, snake_case, `updated_at` trigger, indexes on `profile_id`, RLS + profile-scoped policies guarded by `pg_policies` check, copying `20260824_debt_transaction_link.sql`), `ALTER TABLE transactions ADD COLUMN IF NOT EXISTS receipt_photo_path TEXT, store_name TEXT`.
- [ ] **Step 5: Run tests and analyzer** — the migration test file PASS; `flutter test test/core/database/` all PASS; `flutter analyze lib/` no new issues.
- [ ] **Step 6: Commit** — `feat(db): schema v27 item tables for receipt scanning`.

---

### Task 2: ItemDao — save, history, search, aliases, comparisons, cascade delete

**Files:**
- Create: `lib/core/database/daos/item_dao.dart`
- Modify: `lib/core/database/daos/transaction_dao.dart` (`deleteTransaction`), `lib/core/providers/database_providers.dart` (`itemDaoProvider`)
- Create: `lib/features/receipt_items/domain/receipt_draft.dart` (data classes only here; logic in Task 3)
- Test: `test/core/database/item_dao_test.dart` (in-memory, setUp like `debt_transaction_link_test.dart`)

**Interfaces:**
- Consumes: Task 1 tables.
- Produces:
  - `receipt_draft.dart`:
    - `class DraftItem { String rawText; String name; bool nameIsExisting; double quantity; String? unit; double unitPrice; double lineTotal; }` (immutable, `copyWith`)
    - `class ReceiptDraft { String? storeName; DateTime date; Currency currency; double total; String title; bool titleIsExisting; int? categoryId; String? newCategoryName; int? newCategoryParentId; List<DraftItem> items; }` (immutable, `copyWith`)
  - `ItemDao`:
    - `Future<int> saveScannedReceipt({required int profileId, required int accountId, required ReceiptDraft draft, String? receiptPhotoPath})`: one `db.transaction`: create category if `newCategoryName != null` (type expense, icon `'ph:receipt'`, `profileId`), insert expense via `TransactionDao.insertTransaction` (amount `draft.total`, title, categoryId, date, storeName, receiptPhotoPath), upsert each `ItemNames` by `normalizeItemName(name)`, insert `TransactionItems` with `sortOrder` = index, upsert `ItemAliases` (`storeKeyOf(storeName)`, `rawKeyOf(rawText)`) → itemNameId. Returns the transaction id. Any throw rolls back all.
    - `Future<Map<String, int>> aliasLookup(int profileId, String storeKey, List<String> rawKeys)` → rawKey → itemNameId.
    - `Future<List<ItemName>> recentItemNames(int profileId, {int limit = 200})`, ordered by latest purchase date.
    - `Stream<List<ItemSummary>> watchItemSummaries(int profileId, String query)`: `class ItemSummary { ItemName item; double lastUnitPrice; String? lastUnit; DateTime lastDate; int purchaseCount; }`; only items with ≥1 line; `query` matched case-insensitively on `normalizedName` contains; ordered by `lastDate` desc.
    - `Future<List<PricePoint>> priceHistory(int profileId, int itemNameId)`: `class PricePoint { DateTime date; double unitPrice; String? unit; String? storeName; int transactionId; double quantity; Currency currency; }`, ascending by date (date + currency via join to transactions + accounts).
    - `Future<List<TransactionItem>> itemsForTransaction(int transactionId)`, ordered by `sortOrder`.
    - `Future<void> updateItemLine(int lineId, {String? newName, double? quantity, String? unit, double? unitPrice})`: renaming upserts the `ItemNames` row and repoints the line; `lineTotal = quantity * unitPrice`; also updates that line's alias to the new name.
    - `Future<void> deleteItemLine(int lineId)`.
    - `Future<List<int>> comparedItemIds(int anchorId)`; `Future<void> setComparisons(int profileId, int anchorId, List<int> comparedIds)`: throws `ArgumentError` if `comparedIds.length > 4` or contains `anchorId`.
  - `TransactionDao.deleteTransaction(int id)` now deletes `transaction_items` for `id`, then the transaction, inside one `transaction`. Return type unchanged.
  - `final itemDaoProvider = Provider<ItemDao>`.
  - Uses `normalizeItemName`, `storeKeyOf`, `rawKeyOf` from Task 3. **Do Task 3 Step 1–4 for those three functions first**, or stub them in `lib/features/receipt_items/domain/item_keys.dart` with the Task 3 signatures.

- [ ] **Step 1: Write the failing tests**
  - `saveScannedReceipt creates transaction, items, names, aliases`: draft with 2 items (`Telur Ayam Negeri 10S` 28900×1, `Susu UHT Indomilk 1L` 18500×2), total 66900 → one expense of 66900 on the account; 2 lines; 2 names; 2 aliases.
  - `same name twice reuses one ItemName` (`'Telur Ayam  negeri 10s'` vs `'Telur Ayam Negeri 10S'`).
  - `new category created only on save, scoped to profile`.
  - `failure rolls back everything`: force a failure (accountId that doesn't exist) → 0 transactions, 0 items, 0 names.
  - `priceHistory is ascending and scoped by profile` (a second profile's rows are excluded).
  - `watchItemSummaries filters by query and hides names with no lines`.
  - `updateItemLine rename repoints line and alias`.
  - `setComparisons rejects more than 4 and self`.
  - `deleteTransaction removes its items` (Review Focus 3).
- [ ] **Step 2: Run and see them fail** — `flutter test test/core/database/item_dao_test.dart`.
- [ ] **Step 3: Implement** `ItemDao`, the DTO classes, the provider and the `deleteTransaction` change; run build_runner.
- [ ] **Step 4: Run** `flutter test test/core/database/` → all PASS (existing debt tests still pass with the new delete).
- [ ] **Step 5: Commit** — `feat(items): ItemDao with atomic receipt save and price history`.

---

### Task 3: Domain logic — keys, number parsing, AI JSON → draft, alias application

**Files:**
- Create: `lib/features/receipt_items/domain/item_keys.dart`, `receipt_parsing.dart`
- Test: `test/features/receipt_items/domain/item_keys_test.dart`, `receipt_parsing_test.dart`

**Interfaces:**
- Produces:
  - `String normalizeItemName(String s)`: trim, lowercase, collapse internal whitespace.
  - `String storeKeyOf(String? store)`: `normalizeItemName`, strip punctuation; null/blank → `''`.
  - `String rawKeyOf(String raw)`: normalize, then strip trailing price/qty tokens (`/\s+[\d.,x×@]+$/` repeatedly).
  - `double? parseAmount(Object? v)`: num → double; string: `"28.900"` → 28900, `"28,900"` → 28900, `"28.900,50"` → 28900.5, `"28,900.50"` → 28900.5, `"Rp 28.900"` → 28900; other → null. Rule: if both `.` and `,` appear, the last one is the decimal separator; if only one kind appears and the group after it is exactly 3 digits, it's a thousands separator.
  - `List<DraftItem> foldDiscounts(List<DraftItem> items)`: a line with negative `lineTotal` (or raw text starting `DISC`/`DISKON`/`POT`) is subtracted from the previous item's `lineTotal`; that item's `unitPrice = lineTotal / quantity`; the discount line is removed. A leading discount with no previous item is dropped.
  - `ReceiptDraft? draftFromAiJson(Map<String, dynamic> json, {required Currency fallbackCurrency, required DateTime today})`: maps the spec §8 schema; missing/invalid date → `today`; unknown currency code → `fallbackCurrency`; quantity ≤ 0 or null → 1; drops lines where both price fields are unparseable; `lineTotal` missing → `quantity * unitPrice`; returns null when no total and no items. Applies `foldDiscounts`.
  - `ReceiptDraft applyAliases(ReceiptDraft d, Map<String, String> rawKeyToName)`: replaces `name` (and sets `nameIsExisting = true`) for lines whose `rawKeyOf(rawText)` is in the map.
  - `double itemsSum(ReceiptDraft d)`; `bool totalMismatch(ReceiptDraft d)`: `|itemsSum - total| > 1.0` and items non-empty.

- [ ] **Step 1: Write the failing tests** — a table test for each example value above for `parseAmount`; `rawKeyOf('TLR AYM NGR 10S 1 28.900') == 'tlr aym ngr 10s'`; `foldDiscounts` (discount after item, leading discount dropped); `fromAiJson drops malformed lines`; `missing date falls back to today`; `zero quantity becomes 1`; `alias overrides AI name`; `totalMismatch` true at 285000 vs 287500, false within Rp 1.
- [ ] **Step 2: Run and see them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `flutter test test/features/receipt_items/domain/` → PASS.
- [ ] **Step 5: Commit** — `feat(items): receipt parsing and alias keys`.

---

### Task 4: Edge Function `scan-receipt` + `scan_usage` migration

**Files:**
- Create: `supabase/migrations/20261215_scan_usage.sql`
- Create: `supabase/functions/scan-receipt/index.ts` (thin `Deno.serve` wrapper), `handler.ts`, `premium.ts`, `limits.ts`, `providers.ts`, `schema.ts`, `prompt.ts`
- Test: `supabase/functions/scan-receipt/__tests__/handler.test.ts`

**Interfaces:**
- `scan_usage`: `id UUID PK default gen_random_uuid()`, `user_id TEXT NULL`, `temporary_user_id TEXT NULL`, `created_at TIMESTAMPTZ default now()`, `outcome TEXT CHECK (outcome IN ('success','failed'))`, `provider TEXT`, `model TEXT`, `input_tokens INT`, `output_tokens INT`. Indexes on (`user_id`, `created_at`), (`temporary_user_id`, `created_at`), (`created_at`). RLS enabled, no policies. Idempotent, `BEGIN/COMMIT`. Rate limiting (5/min) also uses an in-table count of `scan_requests` rows: add `scan_requests (id, identity TEXT, created_at)` with an index on (`identity`, `created_at`), rows older than 1 day deleted by the function opportunistically.
- `handler.ts`: `export function makeHandler(deps: Deps): (req: Request) => Promise<Response>` with `interface Deps { db: Db; provider: AiProvider; env: { providerLabel: string; globalCap: number }; now: () => Date }`. `Db` is a small interface over the queries the function runs (so tests stub it, as in `validate-purchase/__tests__`).
- `premium.ts`: `isPremium(db, ident: { userId?: string; tempId?: string }, now): Promise<boolean>`. True if: a row in `app_store_receipts` where (`user_id` matches the `users.id` for `google_id = userId`, or `temporary_user_id = tempId`) and `status = 'valid'` and (`expires_at` null or > now); or the same in `google_play_purchases` with `status = 'purchased'`; or (`userId` set) a `voucher_redemptions` row with `google_id = userId` joined to `vouchers` (`lifetime`, or `sync_yearly` with `redeemed_at + 1 year > now`). Never reads `users.premium_type`.
- `limits.ts`: `monthStartUtc7(now): Date`; `checkLimits(db, ident, now, globalCap): Promise<{ ok: true; scansLeft: number; failedLeft: number } | { ok: false; reason: 'limit_reached' | 'temporarily_unavailable' | 'rate_limited'; resetsAt?: string }>` (60 success, 20 failed, global cap, 5/min).
- `providers.ts`: `interface AiProvider { name: string; model: string; extract(input: { imageB64: string; prompt: string; schema: object }): Promise<{ json: unknown; inputTokens: number; outputTokens: number }> }`; `geminiProvider(apiKey, model)` → `POST https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent`, header `x-goog-api-key`, parts `[{ inline_data: { mime_type: 'image/jpeg', data } }, { text: prompt }]`, `generationConfig: { responseMimeType: 'application/json', responseSchema: schema }`, tokens from `usageMetadata.promptTokenCount` / `candidatesTokenCount`, 30 s `AbortSignal.timeout`. `openAiCompatibleProvider(baseUrl, apiKey, model)` for DeepSeek and others: `POST {baseUrl}/chat/completions`, `response_format: { type: 'json_object' }`, image as `image_url` data URL, tokens from `usage`. `providerFromEnv()` selects by `AI_PROVIDER` (`gemini` | `openai_compatible`) using `GEMINI_API_KEY` / `AI_BASE_URL` + `AI_API_KEY`, and `AI_MODEL`.
- `schema.ts`: `RESPONSE_SCHEMA` (spec §8 output, Gemini `OBJECT/ARRAY/STRING/NUMBER/BOOLEAN` form) and `validateAiOutput(x: unknown): AiOutput | null` (requires `items` array or numeric `total`).
- `prompt.ts`: `buildPrompt(ctx: { locale: 'id' | 'en'; categories: {id:number; name:string; parent?:string}[]; recentTitles: string[]; candidateItems: string[]; currencyHint: string }): string`, with the rules in spec §8 (expand abbreviations keeping brand/variant/size; reuse a candidate name verbatim only if clearly the same product; fold discounts; prefer existing category; Indonesian number format).
- HTTP contract: `POST`, body `{ action: 'status' | 'scan', user_id?, temporary_user_id?, image?, locale, categories, recent_titles, candidate_items, currency_hint }`. Responses: `200 { success: true, provider_label, scans_left, failed_left, available, resets_at }` (status); `200 { success: true, data: AiOutput, scans_left, failed_left }` (scan); `4xx { success: false, error: 'bad_request' | 'image_too_large' | 'not_premium' | 'limit_reached' | 'rate_limited' | 'temporarily_unavailable' | 'unreadable' | 'provider_error', resets_at? }`. Image and receipt content are never logged.

- [ ] **Step 1: Install Deno if missing** (ask first): `brew install deno`; `deno --version` prints a version.
- [ ] **Step 2: Write the failing tests** (stub `Db` and `AiProvider`):
  - `rejects missing identity` → 400 `bad_request`; `rejects image over 1.5 MB` → 413 `image_too_large`.
  - `users.premium_type-only identity is not premium` → 403 `not_premium`.
  - `valid iOS receipt by temporary id is premium`; `expired sync_yearly is not premium`; `lifetime voucher redemption is premium`.
  - `59 successes allows, 60 blocks` → 429 `limit_reached` with `resets_at` = first day of next month 00:00 UTC+7.
  - `20 failed blocks scanning`; `global cap reached` → 503 `temporarily_unavailable`; `6th request in a minute` → 429 `rate_limited`.
  - `status action never calls provider` (provider stub throws if called) and returns `provider_label`.
  - `provider success records outcome success`; `invalid AI JSON records failed and returns unreadable`; `provider throws records failed and returns provider_error`; `rejected-before-provider records nothing`.
- [ ] **Step 3: Run and see them fail** — `deno test --allow-env --allow-net supabase/functions/scan-receipt/__tests__/`.
- [ ] **Step 4: Implement** the modules and both SQL files.
- [ ] **Step 5: Run tests** → all PASS; `deno check supabase/functions/scan-receipt/index.ts` clean.
- [ ] **Step 6: Commit** — `feat(supabase): scan-receipt edge function with premium and spend caps`.

---

### Task 5: App service layer — scan client, photo store, consent, flag, image prep

**Files:**
- Modify: `pubspec.yaml` (`image_picker`, `flutter_image_compress`; look up current versions and APIs with Context7 before writing code), `ios/Runner/Info.plist` (`NSCameraUsageDescription`; confirm `NSPhotoLibraryUsageDescription` text covers receipts), Android manifest only if the plugin docs require it.
- Modify: `lib/core/services/remote_config_service.dart` (`'receipt_scan_enabled': false` default; `bool get receiptScanEnabled`)
- Create: `lib/features/receipt_items/data/receipt_scan_service.dart`, `receipt_photo_store.dart`, `scan_consent_store.dart`
- Create: `lib/features/receipt_items/presentation/providers/receipt_providers.dart`
- Test: `test/features/receipt_items/data/receipt_scan_service_test.dart`, `receipt_photo_store_test.dart`

**Interfaces:**
- Consumes: `ReceiptDraft`, `draftFromAiJson` (Task 3); `ItemDao.recentItemNames` (Task 2).
- Produces:
  - `sealed class ScanFailure` with subclasses `Offline`, `NotPremium`, `LimitReached(DateTime resetsAt)`, `RateLimited`, `TemporarilyUnavailable`, `Unreadable`, `ProviderError`, `BadRequest`.
  - `class ScanStatus { String providerLabel; int scansLeft; int failedLeft; bool available; DateTime? resetsAt; }`
  - `ReceiptScanService({required Future<Map<String, dynamic>> Function(Map<String, dynamic> body) invoke})`: production `invoke` wraps `Supabase.instance.client.functions.invoke('scan-receipt', body: …)`, mapping `FunctionException` status/body and socket errors to the maps the tests use.
    - `Future<({ScanStatus? status, ScanFailure? failure})> status({required Map<String, dynamic> identity})`
    - `Future<({ReceiptDraft? draft, int? scansLeft, ScanFailure? failure})> scan({required Map<String, dynamic> identity, required Uint8List jpeg, required String locale, required List<Map<String, dynamic>> categories, required List<String> recentTitles, required List<String> candidateItems, required Currency currencyHint, required DateTime today})`
  - `Map<String, dynamic> scanIdentity()` in `receipt_providers.dart`: `{'user_id': auth.userId}` when signed in, else `{'temporary_user_id': <iap_temporary_user_id from SharedPreferences>}`, the same id `IapService` sends.
  - `Future<Uint8List> prepareImage(XFile f)`: long side ≤ 1600, JPEG 80.
  - Photos use the app's default iOS Data Protection class; no per-file protection change (spec §7 mentions `NSFileProtectionComplete`; dropped as it needs native code; record it in the Task 5 commit message).
  - `ReceiptPhotoStore({required Future<Directory> Function() docsDir})`: `Future<String> save(Uint8List jpeg)` → relative path `receipts/<uuid>.jpg`; `Future<File?> resolve(String relPath)` (null if missing); `Future<void> delete(String? relPath)` (missing file is fine).
  - `ScanConsentStore` (SharedPreferences): `Future<String?> acceptedProviderLabel()`, `Future<void> accept(String label)`; `Future<bool> savePhotoDefault()` (default true), `Future<void> setSavePhotoDefault(bool)`.
  - Providers: `receiptScanServiceProvider`, `receiptPhotoStoreProvider`, `scanConsentStoreProvider`, `receiptScanEnabledProvider` (premium && `RemoteConfigService().receiptScanEnabled`).

- [ ] **Step 1: Write the failing tests**: each error code maps to the right `ScanFailure`; a socket exception becomes `Offline`; a success body maps to a draft and `scansLeft`; the scan request body carries identity, `action: 'scan'`, base64 image and `candidate_items` capped at 200; photo store save → resolve → delete round trip in a temp dir; deleting a missing file doesn't throw.
- [ ] **Step 2: Run and see them fail.**
- [ ] **Step 3: Add the dependencies** (`flutter pub get`), then **implement**.
- [ ] **Step 4: Run** `flutter test test/features/receipt_items/` → PASS; `flutter analyze lib/` clean.
- [ ] **Step 5: Commit** (include `pubspec.lock`) — `feat(items): receipt scan service, photo store, consent and flag`.

---

### Task 6: Scan flow UI — entry, consent, scan screen, review & save

**Files:**
- Modify: `lib/features/transactions/presentation/screens/transaction_entry_screen.dart` (a "Scan receipt" action in new-expense mode, shown when `receiptScanEnabledProvider`; free users get `showPremiumGateModal`). In `_deleteTransaction`, also delete the photo via `ReceiptPhotoStore.delete(tx.receiptPhotoPath)` after the DAO delete.
- Create in `lib/features/receipt_items/presentation/`: `screens/scan_receipt_screen.dart`, `screens/receipt_review_screen.dart`, `widgets/scan_consent_sheet.dart`, `widgets/review_item_tile.dart`, `providers/receipt_review_controller.dart`
- Modify: `lib/core/localization/app_translations.dart`, `translations_en.dart`, `translations_id.dart`; `lib/core/services/analytics_service.dart` (events `scan_started`, `scan_succeeded`, `scan_failed{reason}`, `scan_saved{item_count}`, with no receipt content)
- Test: `test/features/receipt_items/presentation/receipt_review_screen_test.dart`, `scan_flow_test.dart`

**Interfaces:**
- Consumes: Tasks 2, 3, 5.
- Produces:
  - `ReceiptReviewController extends AutoDisposeNotifier<ReceiptReviewState>`: holds `ReceiptDraft draft`, `int? accountId`, `Uint8List? photo`, `bool savePhoto`; methods `setAccount`, `setCurrency`, `updateItem(int index, DraftItem)`, `removeItem(int index)`, `setTitle`, `setCategory`, `setDate`, `setTotal`, and `Future<int?> save()` (photo saved first if `savePhoto`; `ItemDao.saveScannedReceipt`; if the DAO throws, delete the saved photo and rethrow).
  - `bool canSave(state, accounts)`: account chosen **and** that account's currency == `draft.currency` **and** `total > 0`.
  - Flow: entry → `status()` → (consent sheet if `acceptedProviderLabel != status.providerLabel`) → scan screen (camera/gallery, save-photo toggle from `savePhotoDefault`, "N of 60 left") → `scan()` (aliases applied via `aliasLookup` + `applyAliases`) → review screen → save → pop to the list with a success snackbar. Failures show a typed message with Retry and "Enter manually" (opens the normal entry screen empty). `LimitReached` shows the reset date.
  - Review screen layout as spec §5: wallet picker filtered to `account.currency == draft.currency`, an empty-filter hint to create a wallet, a "(new)" chip when `!nameIsExisting` / `newCategoryName != null`, and a mismatch banner when `totalMismatch`.
- [ ] **Step 1: Write the failing widget tests** (fake service, in-memory DB, `pumpApp`-style harness as in `test/features/debts`):
  - `save disabled until wallet chosen`.
  - `save disabled when no wallet matches receipt currency` (only IDR wallets, SGD draft) and the create-wallet hint shows (Review Focus 5).
  - `wallet list only shows matching currency`.
  - `mismatch banner shows when items don't add up`.
  - `new category chip shows and category exists only after save`.
  - `consent sheet shown first time and when provider label changes; not when same`.
  - `LimitReached shows reset date and no scan call made after`.
  - `savePhoto off stores no file`; `save failure deletes saved photo`.
  - `Indonesian strings render without overflow at 360 px width` (locale `id`).
- [ ] **Step 2: Run and see them fail.**
- [ ] **Step 3: Implement** the screens, controller, translations (EN + ID) and analytics.
- [ ] **Step 4: Run** `flutter test` → all PASS; `flutter analyze lib/` clean.
- [ ] **Step 5: Commit** — `feat(items): scan receipt flow with review and save`.

---

### Task 7: Item screens — list/search, detail chart + compare, transaction items section

**Files:**
- Create in `lib/features/receipt_items/presentation/`: `screens/items_screen.dart`, `screens/item_detail_screen.dart`, `widgets/item_price_chart.dart`, `widgets/compare_picker_sheet.dart`, `widgets/transaction_items_section.dart`, `widgets/edit_item_line_sheet.dart`, `providers/item_providers.dart`
- Modify: `lib/features/transactions/presentation/screens/transactions_history_screen.dart` (an "Items" action: premium gate if not premium and no items yet), `transaction_entry_screen.dart` (edit mode: `TransactionItemsSection` + photo thumbnail when present; full-screen `InteractiveViewer`; "Photo not on this device" when `resolve` returns null), `lib/features/settings/presentation/screens/backup_screen.dart` (one-line note: receipt photos aren't included in backups), translations ×3 files.
- Test: `test/features/receipt_items/presentation/items_screen_test.dart`, `item_detail_screen_test.dart`, `item_price_chart_test.dart`

**Interfaces:**
- Consumes: `ItemDao.watchItemSummaries`, `priceHistory`, `comparedItemIds`, `setComparisons`, `itemsForTransaction`, `updateItemLine`, `deleteItemLine` (Task 2).
- Produces:
  - `itemSummariesProvider = StreamProvider.autoDispose.family<List<ItemSummary>, String>` (query).
  - `comparisonSeriesProvider = FutureProvider.autoDispose.family<List<ItemSeries>, int>` (anchorId): `class ItemSeries { ItemName item; List<PricePoint> points; double? changePct; }` where `changePct = (last - first) / first * 100` when ≥2 points, else null.
  - `ItemPriceChart({required List<ItemSeries> series})`: `fl_chart` `LineChart`, X = date (ms since epoch), Y = `unitPrice`, one colour per series from a fixed 5-colour list resolved through `AppColors` per theme, dots at points, a single point drawn as a dot; tap tooltip shows price (formatter), date and store; legend shows name + unit. A mixed-currency series list shows a notice line.
  - Summary rows under the chart: name, `+9%`, `Rp 75.000 → Rp 82.000`.
  - Compare picker: multi-select search; disables selection once 4 are chosen; saves via `setComparisons`; logs analytics `item_compare_added{count}`.
  - Purchase list under the summary (anchor item only): date, store, `qty × unitPrice`; tap opens that transaction in `TransactionEntryScreen` edit mode.
- [ ] **Step 1: Write the failing tests**:
  - `search filters items and shows last price` (EN and ID).
  - `detail shows anchor + compared series, max 5`; `picker disables after 4 selections`.
  - `single purchase renders a dot and no % change`.
  - `changePct is computed first-to-last` (75000 → 82000 = 9.33 → shown `+9%`).
  - `edit line rename updates history` (via the section widget and DAO).
  - `tapping a purchase row opens its transaction`.
  - `chart renders in Default, Dark, Light, System` (no exceptions; colours from `AppColors`).
- [ ] **Step 2: Run and see them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `flutter test` → PASS; `flutter analyze lib/` clean.
- [ ] **Step 5: Commit** — `feat(items): item search, price chart, compare and line edits`.

---

### Task 8: End-to-end verification on simulator (upgrade path)

**Files:**
- Create: `integration_test/receipt_scan_flow_test.dart` (follow `integration_test/debt_purchase_flow_test.dart`: `initializeDateFormatting`, Firebase init guard, warm-up test)

**Interfaces:**
- Consumes everything above; overrides `receiptScanServiceProvider` with a fake that returns a fixed 3-item draft, and sets the flag provider to true.

- [ ] **Step 1: Write the integration test**: seed an account (IDR), scan with the fake → review → choose wallet → save → the transaction shows in history with "Items (3)" → open Items, search "telur" → detail chart shows 1 dot → scan a second fake receipt with a higher price → chart shows 2 points and a positive %. Screenshots for EN/ID × 4 themes of the review screen and item detail.
- [ ] **Step 2: Run** `flutter test integration_test/receipt_scan_flow_test.dart -d <iPhone simulator id>` → PASS.
- [ ] **Step 3: Upgrade-path check by hand**: install the current `main` build on the simulator, add data (several transactions), then install this branch over it. The app opens, balances are unchanged, Items is empty, and a Drive backup + restore round trip works. Record what was run and seen.
- [ ] **Step 4: Run the full suite**: `flutter analyze lib/` clean, `flutter test` all PASS.
- [ ] **Step 5: Commit** — `test(items): receipt scan integration flow`.

**Release notes for the summary (not code):** apply `20261215_scan_usage.sql` (and `20261215_receipt_items.sql`) in Supabase **before** `supabase functions deploy scan-receipt`; set secrets per spec §13; set Remote Config `receipt_scan_enabled = true` only after the function is live; v27 backups can't be restored into older builds.

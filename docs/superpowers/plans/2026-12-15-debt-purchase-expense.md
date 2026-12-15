# Debt "What did you buy?" Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** When an "I owe" debt with an account has a purchase title, also record an expense (same amount, account and date) so borrowed purchases count in category reports and budgets.

**Architecture:** Two new `TransactionDao` methods own the linked expense row (find it, then upsert or delete it). The debt entry screen gets a collapsible section widget and calls the DAO inside one `AppDatabase.transaction` together with the debt and `debtIn` writes. No schema change: the existing `transactions.debtId` link plus `type = expense` identifies the row.

**Tech Stack:** Flutter, Riverpod, Drift (SQLCipher), flutter_test with in-memory Drift.

**Spec:** `docs/superpowers/specs/2026-12-15-debt-purchase-expense-design.md`

## Global Constraints
- No schema or enum changes. `schemaVersion` stays at 25.
- Every new query is scoped by `debtId` (which is profile-scoped). Inserts set `profileId`.
- No user-visible literals: new getters go in `AppTranslations` + `translations_en.dart` + `translations_id.dart`.
- No hardcoded colours: use `AppColors.themed3` / `AppColors.adaptiveText` / `AppThemeProvider.isLightMode`.
- Section visible only when `_selectedType == DebtType.payable` **and** an account is in effect (create: `_selectedAccountId != null`; edit: a `debtIn` creation row exists).
- Expense amount always equals the debt amount.
- `flutter analyze lib/` clean and `flutter test` green before done.

## Review Focus
1. **Editing the debt amount** must update the expense too, or the balance drifts. Test: `updates expense amount when debt amount changes` (Task 1).
2. **Switching an edited debt from "I owe" to "Owed to me"** must delete the expense. Screen logic passes `title: null`, covered by the DAO test `deletes expense when title is null` (Task 1) and a manual check (Task 4).
3. **Deleting the expense row alone** from the transaction list must not reverse a payment or delete the debt. `transaction_entry_screen.dart:642` only branches on creation/payment types. Test: `expense row is ignored by getDebtCreationTransaction` (Task 1), plus a manual check (Task 4).
4. **Whitespace-only title** is treated as empty, so no expense is created. Test: `whitespace title creates nothing` (Task 1).
5. **Deleting the debt** must remove the expense. Existing `deleteTransactionsByDebt` handles it. Test: `deleteTransactionsByDebt removes purchase expense` (Task 1).

---

### Task 1: DAO — linked purchase expense

**Files:**
- Modify: `lib/core/database/daos/transaction_dao.dart`
- Test: `test/core/database/debt_purchase_expense_test.dart` (copy the setUp from `debt_transaction_link_test.dart`)

**Interfaces:**
- Produces:
  - `Future<Transaction?> getDebtPurchaseExpense(int debtId)` returns the row with `debtId == debtId && type == TransactionType.expense`, or null.
  - `Future<void> saveDebtPurchaseExpense({required int debtId, required int profileId, required int accountId, required double amount, required DateTime date, required String? title, required int? categoryId, String? note})`
    - `title?.trim()` empty or null → delete the existing row, if any.
    - Otherwise update the existing row (`accountId, amount, date, title, categoryId, note, updatedAt: now`) or insert via `insertTransaction` (`createdAt: date`).

- [ ] **Step 1: Write the failing tests**
  - `creates expense linked to debt`: insert debt 50000 plus `debtIn` row, then save with title `'Nasi Padang'` and categoryId X. `getDebtPurchaseExpense` returns type `expense`, amount 50000, title `'Nasi Padang'`, categoryId X, and the same accountId and profileId.
  - `whitespace title creates nothing`: title `'   '`, then `getDebtPurchaseExpense` is null.
  - `updates expense amount when debt amount changes`: save at 50000, then again at 75000 with the same title. Exactly one expense row, with amount 75000.
  - `deletes expense when title is null`: save, then save with `title: null`. Result is null and the `debtIn` row is untouched.
  - `expense row is ignored by getDebtCreationTransaction`: after saving, `getDebtCreationTransaction(debtId)` returns the `debtIn` row (its type is `debtIn`).
  - `deleteTransactionsByDebt removes purchase expense`: after saving, `deleteTransactionsByDebt(debtId)` leaves `getTransactionsByDebt(debtId)` empty.
  - `account balance nets to zero`: with initialBalance 0, `debtIn` 50000 plus a saved expense gives `calculateAccountBalance(accountId) == 0`.

- [ ] **Step 2: Run** `flutter test test/core/database/debt_purchase_expense_test.dart`. Expected: FAIL (methods undefined).

- [ ] **Step 3: Implement** both methods in `transaction_dao.dart`, next to `getDebtCreationTransaction`. Use `updateTransaction` / `insertTransaction` so account-activity bookkeeping runs.

- [ ] **Step 4: Run** the same command. Expected: all 7 PASS. Then run `flutter test test/core/database/` and expect no regressions.

- [ ] **Step 5: Commit** `feat(debts): DAO for debt-linked purchase expense`

### Task 2: Translations

**Files:**
- Modify: `lib/core/localization/app_translations.dart`, `translations_en.dart`, `translations_id.dart`

**Interfaces:**
- Produces getters:

| Getter | EN | ID |
|---|---|---|
| `debtPurchaseSection` | `What did you buy? (optional)` | `Beli apa? (opsional)` |
| `debtPurchaseTitleHint` | `e.g. Dinner, Groceries` | `mis. Makan malam, Belanja` |
| `debtPurchaseHelper` | `Recorded as an expense from this account, so your balance stays the same.` | `Dicatat sebagai pengeluaran dari akun ini, jadi saldo tetap sama.` |

- [ ] **Step 1:** Add the abstract getters next to `debtTitle`, plus both implementations.
- [ ] **Step 2: Run** `flutter analyze lib/`. Expected: no new issues.
- [ ] **Step 3: Commit** `feat(debts): i18n for purchase section`

### Task 3: Purchase section UI + save wiring

**Files:**
- Create: `lib/features/debts/presentation/widgets/debt_purchase_section.dart`
- Modify: `lib/features/debts/presentation/screens/debt_entry_screen.dart`
- Test: `test/features/debts/debt_purchase_section_test.dart`

**Interfaces:**
- Consumes: Task 1 methods, Task 2 getters, `CategorySelector` (`lib/features/transactions/presentation/widgets/category_selector.dart`), `categoriesStreamProvider`, `TransactionDao.getMostUsedCategoryForTitle(title, TransactionType.expense, profileId:)`, `getMostFrequentTitlesByType(TransactionType.expense, 8, profileId:)`.
- Produces: `DebtPurchaseSection({required TextEditingController titleController, required int? categoryId, required ValueChanged<int?> onCategoryChanged, bool initiallyExpanded = false})`, a `ConsumerStatefulWidget`.
  - The header row with a chevron toggles expansion.
  - When expanded: a `GlassInput` title field with a hint, expense-title chips (tap fills the title), and a category tile that opens `CategorySelector` with expense categories only.
  - On title focus loss: if `categoryId == null`, look up `getMostUsedCategoryForTitle` and call `onCategoryChanged`.
  - Helper text below.

- [ ] **Step 1: Write failing widget tests** (use the existing pump helper pattern under `test/shared/widgets`, override `transactionDaoProvider`/`categoriesStreamProvider`):
  - `collapsed by default shows only header`: finds `debtPurchaseSection` text and no `TextField`.
  - `tap header expands title field`: tap, pumpAndSettle, then find one `TextField`.
  - `initiallyExpanded true shows field` (edit mode with an existing expense).
- [ ] **Step 2: Run** `flutter test test/features/debts/`. Expected: FAIL.
- [ ] **Step 3: Implement the widget.** Then wire it into `debt_entry_screen.dart`:
  - State: `_purchaseTitleController`, `int? _purchaseCategoryId`, `int? _purchaseAccountId` (edit mode: the `debtIn` row's `accountId`).
  - Edit-mode init: after load, `getDebtCreationTransaction(...)` gives `_purchaseAccountId`, and `getDebtPurchaseExpense(debt.id)` prefills the title and category, with `initiallyExpanded: existing != null`.
  - Render the section under the account picker only when `_selectedType == DebtType.payable && (_selectedAccountId ?? _purchaseAccountId) != null`.
  - Save: wrap the whole create/edit body in `ref.read(databaseProvider).transaction(() async { ... })`. After the `debtIn` write, call `saveDebtPurchaseExpense(debtId, profileId, accountId: <debtIn row's account>, amount, date: _creationDate (create) / oldTx.date (edit), title: payable ? _purchaseTitleController.text : null, categoryId: _purchaseCategoryId, note)`. If there's no `debtIn` row (no account), skip the call.
  - Dispose the controller.
- [ ] **Step 4: Run** `flutter test test/features/debts/ test/core/database/` and `flutter analyze lib/`. Expected: PASS, no new issues.
- [ ] **Step 5: Commit** `feat(debts): optional purchase title/category on I-owe debts`

### Task 4: Device verification (manual, report results honestly)

- [ ] Run `flutter test` (full suite). Expected: green.
- [ ] On a simulator **with existing data** (upgrade path, not a fresh install):
  1. Create I owe with account + title "Makan" → the Food category auto-picks, the balance is unchanged, and the expense appears in Food reports and budget.
  2. Edit the amount → both rows update. Clear the title → the expense disappears. Switch to "Owed to me" → the section hides and the expense is deleted.
  3. Delete the expense row from the transaction list → the debt and its paid amount are untouched.
  4. Delete the debt → both rows are gone.
  5. Create I owe without an account → the section is hidden.
- [ ] Check the section in EN + ID (no overflow) × Default / Dark / Light / System themes.
- [ ] Summary must state: no schema change, no Supabase SQL needed, backups unaffected (no new columns). Also note that there's a pre-existing quirk: changing the account while editing a debt does not move the `debtIn` row. The expense follows the `debtIn` row's account to stay consistent.

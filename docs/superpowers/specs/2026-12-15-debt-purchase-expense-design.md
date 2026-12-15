# Debt "What did you buy?" — Design (short)

**Date:** 2026-12-15 · **Status:** Approved by Arif

## Intent
When "I owe" is recorded with an account, the purchase is usually the reason for the debt
(a friend paid for dinner). Today only a `debtIn` row is written, so the balance rises and
nothing shows as spending. The goal: borrowed purchases count in category reports and budgets.

## Goals
- Optional collapsible "What did you buy?" section on the debt entry screen with **Title** and **Category**.
- Title auto-selects category (same logic as transaction entry: `getMostUsedCategoryForTitle`), plus frequent-title chips.
- Only shown when type = **I owe** (payable) **and** an account is selected.
- On save with a title: write the existing `debtIn` row **plus** an `expense` row (same amount, account, date, `debtId`). Net balance impact is zero.

## Non-goals / anti-goals
- No partial purchase amount (expense always equals the debt amount).
- No change for "Owed to me" or debts without an account.
- Must not let the expense row be mistaken for a creation or payment row.

## Approaches
1. **Separate expense row linked by `debtId`** (chosen). This is accounting-correct and reuses the cascade delete (`deleteTransactionsByDebt`). `getDebtCreationTransaction` already filters to `debtIn/debtOut`, and the transaction-delete path treats non-creation, non-payment rows as plain deletes.
2. Put the category on the `debtIn` row. Rejected: it is still money coming in, so reports and budgets ignore it.
3. Expense row with no link. Rejected: it gets orphaned when the debt is edited or deleted.

## Behaviour
- **Create:** a title is entered → insert the expense row. An empty title means no expense row.
- **Edit:** load the existing linked expense (`debtId` + type `expense`) to prefill the section. When saving:
  - title present + row exists → update amount, title, category, date and account
  - title present + no row → insert one (only if payable + account)
  - title cleared, or type switched to receivable → delete the row
- **Delete debt:** already covered by `deleteTransactionsByDebt`.
- Saving the debt and its expense happens in one DB transaction.

## Left to the builder
- Widget reuse for the category picker (match the transaction entry picker).
- i18n keys in EN and ID.
- Tests: DAO-level create, edit, clear and delete, plus the guard that `getDebtCreationTransaction` ignores the expense row.

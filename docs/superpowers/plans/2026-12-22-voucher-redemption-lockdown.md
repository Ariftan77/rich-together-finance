# Voucher redemption lockdown: plan

Date: 2026-12-22 · Status: **proposal, nothing applied**

## Problem

`supabase/schema.sql` gives the `anon` role (the key shipped inside the app):

- `vouchers_select` `USING (true)`: list every voucher code.
- `redemptions_insert` `WITH CHECK (true)`: insert a redemption for any `google_id`.
- `redemptions_select_own` `USING (true)`: list every redemption, including `google_id`s.

So anyone with the key can take an unused code without the app. `scan-receipt/premium.ts` counts a
redemption row as proof of premium, so the taker also gets AI scans (bounded by the global caps).

Two related bugs, read from the code and not tested against the live database:

- Redeeming while signed out inserts no `google_id`, but that column is `NOT NULL`, so it should fail.
- There is no `anon` UPDATE policy on `vouchers`, so the app's `used = true` update changes no rows.
  `UNIQUE(voucher_code)` is what prevents reuse.

## Constraint

Installed builds read and write these tables directly. Removing the policies stops redemption on
those builds: the voucher lookup returns nothing and they show "invalid voucher". Premium that is
already active is not affected.

## Step 0: check and contain (now, no app release)

1. Compare the live policies with the file:

   ```sql
   SELECT tablename, policyname, cmd, roles, qual, with_check
   FROM pg_policies
   WHERE tablename IN ('vouchers', 'voucher_redemptions', 'users');
   ```

2. Look for redemptions you don't recognise:

   ```sql
   SELECT r.voucher_code, v.type, r.google_id, r.redeemed_at
   FROM voucher_redemptions r JOIN vouchers v ON v.code = r.voucher_code
   ORDER BY r.redeemed_at DESC;
   ```

3. Keep codes you haven't handed out **out of the table**. Save them elsewhere and insert each one
   only when you give it to someone. A code that isn't there can't be taken, and no build breaks.

## Step 1: `redeem-voucher` Edge Function

- Input: code + identity token. Verify the Google / Apple token on the server; don't trust a raw id.
- Using the service role, in one Postgres function: lock the voucher row, reject if missing, used or
  already redeemed, insert the redemption, set `used = true`, set premium on `users`.
- Rate limit per identity and IP so codes can't be guessed.
- Signed-out users: require sign-in, or store a temporary id in a new nullable column. **Owner decides.**
- Tests: success, unknown code, used code, two requests at once, bad token, rate limit.

## Step 2: app release

`VoucherService.redeem` calls the function. Same `VoucherResult` values, so the UI doesn't change.

## Step 3: close the hole (after most users have updated)

Drop `vouchers_select`, `redemptions_select_own` and `redemptions_insert`. Older builds can no longer
redeem. **Owner decides** the cut-off. Set `voucher_enabled` to false for older versions in Remote
Config first, so they show "disabled" instead of "invalid".

## Related, separate work

`users_update_own`, `users_upsert_own` and `users_delete_own` are also `true` for `anon`, so premium on
the `users` row can be set, or a user row deleted, by anyone with the key. `scan-receipt` ignores that
column, but other premium features don't.

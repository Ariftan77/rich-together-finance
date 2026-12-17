// =============================================================================
// Premium check for scan-receipt — server-written entitlement rows only.
// =============================================================================
// `users.premium_type` is deliberately never read: the anon role can write it
// (schema.sql users_upsert_own / users_update_own), so it proves nothing.
//
// Signed-in ids (google_id or apple_id string, as the app sends to
// validate-purchase) resolve to users.id, which app_store_receipts /
// google_play_purchases reference. Voucher redemptions are keyed by the raw
// platform id in voucher_redemptions.google_id.
// =============================================================================

import type { Db, EntitlementRow } from './handler.ts';

export interface Ident {
  userId?: string;
  tempId?: string;
}

const YEAR_MS = 365 * 24 * 60 * 60 * 1000;

function notExpired(row: EntitlementRow, now: Date): boolean {
  if (row.expires_at === null) return true;
  const t = Date.parse(row.expires_at);
  return Number.isFinite(t) && t > now.getTime();
}

function anyActive(rows: EntitlementRow[], okStatus: string, now: Date): boolean {
  return rows.some((r) => r.status === okStatus && notExpired(r, now));
}

/**
 * True only when a server-written entitlement exists for exactly the identity
 * passed. Database errors propagate so the caller fails closed.
 */
export async function isPremium(db: Db, ident: Ident, now: Date): Promise<boolean> {
  if (ident.userId) {
    const userUuid = await db.resolveUserUuid(ident.userId);
    if (userUuid) {
      const by = { column: 'user_id' as const, value: userUuid };
      if (anyActive(await db.appStoreReceipts(by), 'valid', now)) return true;
      if (anyActive(await db.googlePlayPurchases(by), 'purchased', now)) return true;
    }
    const redemptions = await db.voucherRedemptions(ident.userId);
    for (const r of redemptions) {
      if (r.type === 'lifetime') return true;
      if (r.type === 'sync_yearly' && r.redeemed_at) {
        const redeemed = Date.parse(r.redeemed_at);
        if (Number.isFinite(redeemed) && redeemed + YEAR_MS > now.getTime()) return true;
      }
    }
  }

  if (ident.tempId) {
    const by = { column: 'temporary_user_id' as const, value: ident.tempId };
    if (anyActive(await db.appStoreReceipts(by), 'valid', now)) return true;
    if (anyActive(await db.googlePlayPurchases(by), 'purchased', now)) return true;
  }

  return false;
}

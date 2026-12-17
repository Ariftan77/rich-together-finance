// =============================================================================
// Spend caps and rate limit for scan-receipt.
// =============================================================================
// Month/day = calendar month/day in UTC+7 (WIB). Counts come from scan_usage; the
// per-minute rate limit comes from scan_requests.
//
// checkLimits records the current request in scan_requests *before* counting,
// so concurrent requests from one identity see each other (count includes
// self). Rejected requests are recorded too: a client hammering the endpoint
// stays rate-limited instead of getting a fresh slot every minute.
// =============================================================================

import type { Db, IdentityFilter } from './handler.ts';
import type { Ident } from './premium.ts';

export const MONTHLY_SUCCESS_LIMIT = 60;
export const MONTHLY_FAILED_LIMIT = 20;
export const REQUESTS_PER_MINUTE = 5;

const UTC7_MS = 7 * 60 * 60 * 1000;
const MINUTE_MS = 60 * 1000;
const DAY_MS = 24 * 60 * 60 * 1000;
const PRUNE_PROBABILITY = 0.05;

export type LimitResult =
  | { ok: true; scansLeft: number; failedLeft: number }
  | {
    ok: false;
    reason: 'limit_reached' | 'temporarily_unavailable' | 'rate_limited';
    resetsAt?: string;
    // Present when the monthly counts were read (not for rate_limited).
    scansLeft?: number;
    failedLeft?: number;
  };

/** Start of the UTC+7 calendar month containing `now`, as an absolute instant. */
export function monthStartUtc7(now: Date): Date {
  const shifted = new Date(now.getTime() + UTC7_MS);
  return new Date(Date.UTC(shifted.getUTCFullYear(), shifted.getUTCMonth(), 1) - UTC7_MS);
}

/** 00:00 today in UTC+7, as an absolute instant. */
export function dayStartUtc7(now: Date): Date {
  const shifted = new Date(now.getTime() + UTC7_MS);
  return new Date(
    Date.UTC(shifted.getUTCFullYear(), shifted.getUTCMonth(), shifted.getUTCDate()) - UTC7_MS,
  );
}

/**
 * SCAN_GLOBAL_DAILY_CAP is optional: unset, blank or anything but a positive
 * integer means no daily cap (unlike the monthly cap, which fails closed).
 */
export function parseDailyCap(raw: string | undefined): number | null {
  const trimmed = raw?.trim() ?? '';
  if (!/^\d+$/.test(trimmed)) return null;
  const cap = Number(trimmed);
  return Number.isSafeInteger(cap) && cap > 0 ? cap : null;
}

/** Start of the next UTC+7 calendar month. */
export function nextMonthStartUtc7(now: Date): Date {
  const shifted = new Date(now.getTime() + UTC7_MS);
  return new Date(Date.UTC(shifted.getUTCFullYear(), shifted.getUTCMonth() + 1, 1) - UTC7_MS);
}

/** Exactly one identity is used for limits: user_id when present, else temp id. */
export function identityFilter(ident: Ident): IdentityFilter {
  if (ident.userId) return { column: 'user_id', value: ident.userId };
  return { column: 'temporary_user_id', value: ident.tempId! };
}

export function rateKey(ident: Ident): string {
  return ident.userId ? `u:${ident.userId}` : `t:${ident.tempId}`;
}

export async function checkLimits(
  db: Db,
  ident: Ident,
  now: Date,
  globalCap: number,
  dailyCap: number | null = null,
): Promise<LimitResult> {
  const key = rateKey(ident);
  await db.recordRequest(key, now);
  if (Math.random() < PRUNE_PROBABILITY) {
    try {
      await db.pruneRequests(new Date(now.getTime() - DAY_MS));
    } catch (err) {
      console.warn('[scan-receipt] scan_requests prune failed:', (err as Error).message);
    }
  }
  const recent = await db.requestCount(key, new Date(now.getTime() - MINUTE_MS));
  if (recent > REQUESTS_PER_MINUTE) {
    return {
      ok: false,
      reason: 'rate_limited',
      resetsAt: new Date(now.getTime() + MINUTE_MS).toISOString(),
    };
  }

  const monthStart = monthStartUtc7(now);
  const resetsAt = nextMonthStartUtc7(now).toISOString();
  const counts = await db.usageCounts(identityFilter(ident), monthStart);
  const scansLeft = Math.max(0, MONTHLY_SUCCESS_LIMIT - counts.success);
  const failedLeft = Math.max(0, MONTHLY_FAILED_LIMIT - counts.failed);
  if (scansLeft === 0 || failedLeft === 0) {
    return { ok: false, reason: 'limit_reached', resetsAt, scansLeft, failedLeft };
  }

  const globalUsed = await db.globalSuccessCount(monthStart);
  if (globalUsed >= globalCap) {
    console.error(
      `[scan-receipt] ALERT global monthly cap reached: ${globalUsed}/${globalCap} successful scans`,
    );
    return { ok: false, reason: 'temporarily_unavailable', resetsAt, scansLeft, failedLeft };
  }

  if (dailyCap !== null) {
    const dayStart = dayStartUtc7(now);
    const dailyUsed = await db.globalSuccessCount(dayStart);
    if (dailyUsed >= dailyCap) {
      console.error(
        `[scan-receipt] ALERT global daily cap reached: ${dailyUsed}/${dailyCap} successful scans`,
      );
      return {
        ok: false,
        reason: 'temporarily_unavailable',
        resetsAt: new Date(dayStart.getTime() + DAY_MS).toISOString(),
        scansLeft,
        failedLeft,
      };
    }
  }

  return { ok: true, scansLeft, failedLeft };
}

// =============================================================================
// Supabase Edge Function: scan-receipt
// =============================================================================
// Reads a receipt photo with an AI provider for premium users, bounded by
// per-identity and global monthly caps. Logic lives in handler.ts; this file
// only wires secrets and the Supabase service-role client.
//
// Deploy: supabase functions deploy scan-receipt
// Requires migration 20261215_scan_usage.sql to be applied first.
//
// Required secrets (Supabase dashboard > Edge Functions > Secrets):
//   AI_PROVIDER              — openrouter | gemini | openai_compatible
//   AI_MODEL                 — provider model id (never hardcoded)
//   OPENROUTER_API_KEY       — when AI_PROVIDER=openrouter
//   GEMINI_API_KEY           — when AI_PROVIDER=gemini
//   AI_BASE_URL, AI_API_KEY  — when AI_PROVIDER=openai_compatible
//   AI_PROVIDER_LABEL        — consent-sheet label (required for openai_compatible)
//   SCAN_GLOBAL_MONTHLY_CAP  — max successful scans per UTC+7 month, all users
//
// Optional secrets:
//   AI_REASONING_EFFORT      — openrouter only: none (default) | low | medium | high,
//                              or omit for models without reasoning support
//   SCAN_GLOBAL_DAILY_CAP    — max successful scans per UTC+7 day, all users;
//                              unset/blank/invalid = no daily cap
//   SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY — injected by the Supabase runtime
//
// Misconfiguration fails closed: every request gets 503 temporarily_unavailable.
// =============================================================================

import { createClient, type SupabaseClient } from 'https://esm.sh/@supabase/supabase-js@2';

import { type Db, makeHandler } from './handler.ts';
import { parseDailyCap } from './limits.ts';
import { providerFromEnv } from './providers.ts';

// No generated DB types in this repo; queries are typed by the casts below.
// deno-lint-ignore no-explicit-any
type Client = SupabaseClient<any, 'public', any>;

interface VoucherEmbed {
  type: string;
}

function check<T>(res: { data: T; error: { message: string } | null }, what: string): T {
  if (res.error) throw new Error(`${what}: ${res.error.message}`);
  return res.data;
}

function checkCount(
  res: { count: number | null; error: { message: string } | null },
  what: string,
): number {
  if (res.error) throw new Error(`${what}: ${res.error.message}`);
  if (res.count === null) throw new Error(`${what}: no count returned`);
  return res.count;
}

/** Service-role implementation of Db. Every error throws (caller fails closed). */
function supabaseDb(db: Client): Db {
  return {
    // Same resolution as validate-purchase: google_id first, then apple_id.
    async resolveUserUuid(platformId) {
      const byGoogle = check(
        await db.from('users').select('id').eq('google_id', platformId).maybeSingle(),
        'users by google_id',
      ) as { id: string } | null;
      if (byGoogle?.id) return byGoogle.id;
      const byApple = check(
        await db.from('users').select('id').eq('apple_id', platformId).maybeSingle(),
        'users by apple_id',
      ) as { id: string } | null;
      return byApple?.id ?? null;
    },

    async appStoreReceipts(by) {
      return check(
        await db.from('app_store_receipts').select('status, expires_at').eq(by.column, by.value),
        'app_store_receipts',
      ) as { status: string; expires_at: string | null }[];
    },

    async googlePlayPurchases(by) {
      return check(
        await db.from('google_play_purchases').select('status, expires_at').eq(by.column, by.value),
        'google_play_purchases',
      ) as { status: string; expires_at: string | null }[];
    },

    async voucherRedemptions(googleId) {
      // voucher_code -> vouchers(code) FK lets PostgREST embed the voucher.
      const rows = check(
        await db.from('voucher_redemptions').select('redeemed_at, vouchers(type)').eq(
          'google_id',
          googleId,
        ),
        'voucher_redemptions',
      ) as unknown as {
        redeemed_at: string | null;
        vouchers: VoucherEmbed | VoucherEmbed[] | null;
      }[];
      const out: { redeemed_at: string | null; type: string }[] = [];
      for (const r of rows) {
        // Many-to-one embeds come back as an object; accept an array defensively.
        const v = Array.isArray(r.vouchers) ? r.vouchers[0] : r.vouchers;
        if (v && typeof v.type === 'string') out.push({ redeemed_at: r.redeemed_at, type: v.type });
      }
      return out;
    },

    async usageCounts(by, since) {
      const base = () =>
        db.from('scan_usage').select('id', { count: 'exact', head: true })
          .eq(by.column, by.value).gte('created_at', since.toISOString());
      const [success, failed] = await Promise.all([
        base().eq('outcome', 'success'),
        base().eq('outcome', 'failed'),
      ]);
      return {
        success: checkCount(success, 'scan_usage success count'),
        failed: checkCount(failed, 'scan_usage failed count'),
      };
    },

    async globalSuccessCount(since) {
      return checkCount(
        await db.from('scan_usage').select('id', { count: 'exact', head: true })
          .eq('outcome', 'success').gte('created_at', since.toISOString()),
        'scan_usage global count',
      );
    },

    async recordRequest(identity, at) {
      check(
        await db.from('scan_requests').insert({ identity, created_at: at.toISOString() }),
        'scan_requests insert',
      );
    },

    async requestCount(identity, since) {
      return checkCount(
        await db.from('scan_requests').select('id', { count: 'exact', head: true })
          .eq('identity', identity).gte('created_at', since.toISOString()),
        'scan_requests count',
      );
    },

    async pruneRequests(before) {
      check(
        await db.from('scan_requests').delete().lt('created_at', before.toISOString()),
        'scan_requests prune',
      );
    },

    async insertUsage(row) {
      const inserted = check(
        await db.from('scan_usage')
          .insert({ ...row, created_at: row.created_at.toISOString() })
          .select('id')
          .single(),
        'scan_usage insert',
      ) as { id: string };
      return inserted.id;
    },

    async updateUsage(id, patch) {
      const { created_at, ...rest } = patch;
      check(
        await db.from('scan_usage')
          .update({ ...rest, ...(created_at ? { created_at: created_at.toISOString() } : {}) })
          .eq('id', id),
        'scan_usage update',
      );
    },
  };
}

function buildHandler(): (req: Request) => Promise<Response> {
  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!supabaseUrl || !serviceRoleKey) {
    throw new Error('SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY missing');
  }

  const globalCap = Number(Deno.env.get('SCAN_GLOBAL_MONTHLY_CAP'));
  if (!Number.isInteger(globalCap) || globalCap <= 0) {
    throw new Error('SCAN_GLOBAL_MONTHLY_CAP must be a positive integer');
  }

  const rawDailyCap = Deno.env.get('SCAN_GLOBAL_DAILY_CAP');
  const dailyCap = parseDailyCap(rawDailyCap);
  if (dailyCap === null && rawDailyCap?.trim()) {
    console.warn('[scan-receipt] SCAN_GLOBAL_DAILY_CAP is not a positive integer; no daily cap');
  }

  const { provider, label } = providerFromEnv();
  const client = createClient(supabaseUrl, serviceRoleKey, { auth: { persistSession: false } });

  return makeHandler({
    db: supabaseDb(client),
    provider,
    env: { providerLabel: label, globalCap, dailyCap },
    now: () => new Date(),
  });
}

let handler: ((req: Request) => Promise<Response>) | null = null;
try {
  handler = buildHandler();
} catch (err) {
  console.error(`[scan-receipt] misconfigured: ${(err as Error).message}`);
}

Deno.serve((req: Request) => {
  if (!handler) {
    return new Response(JSON.stringify({ success: false, error: 'temporarily_unavailable' }), {
      status: 503,
      headers: { 'Content-Type': 'application/json' },
    });
  }
  return handler(req);
});

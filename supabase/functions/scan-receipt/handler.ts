// =============================================================================
// scan-receipt request handler (pure: all I/O comes in through Deps).
// =============================================================================
// Order for every request: shape/size validation -> premium (server-written
// rows only) -> rate limit + monthly caps -> (scan only) reserve a usage row ->
// provider call -> validate output -> finalise usage row.
//
// Identity: exactly one is used. `user_id` (google_id / apple_id string, as
// sent to validate-purchase) wins; `temporary_user_id` is ignored when
// `user_id` is present, so a premium temp id can't be paired with fresh
// user_ids to multiply the per-identity caps.
//
// Spend safety: the scan_usage row is inserted as 'failed' BEFORE the provider
// is called and flipped to 'success' afterwards. If the insert fails we never
// call the provider; if the update fails the call still counts against the
// failed cap. Either way a broken DB cannot make the caps fail open.
//
// The image and receipt contents are never logged.
// =============================================================================

import { type Ident, isPremium } from './premium.ts';
import { checkLimits, identityFilter, nextMonthStartUtc7 } from './limits.ts';
import type { AiProvider } from './providers.ts';
import { buildPrompt, type PromptContext } from './prompt.ts';
import { RESPONSE_SCHEMA, validateAiOutput } from './schema.ts';

// ---------------------------------------------------------------------------
// Types
// ---------------------------------------------------------------------------

export interface IdentityFilter {
  column: 'user_id' | 'temporary_user_id';
  value: string;
}

export interface EntitlementRow {
  status: string;
  expires_at: string | null;
}

export interface UsageRow {
  user_id: string | null;
  temporary_user_id: string | null;
  created_at: Date;
  outcome: 'success' | 'failed';
  provider: string;
  model: string;
  input_tokens: number;
  output_tokens: number;
}

/** Every query the function runs. Implementations must throw on DB errors. */
export interface Db {
  resolveUserUuid(platformId: string): Promise<string | null>;
  appStoreReceipts(by: IdentityFilter): Promise<EntitlementRow[]>;
  googlePlayPurchases(by: IdentityFilter): Promise<EntitlementRow[]>;
  voucherRedemptions(googleId: string): Promise<{ redeemed_at: string | null; type: string }[]>;
  usageCounts(by: IdentityFilter, since: Date): Promise<{ success: number; failed: number }>;
  globalSuccessCount(since: Date): Promise<number>;
  recordRequest(identity: string, at: Date): Promise<void>;
  requestCount(identity: string, since: Date): Promise<number>;
  pruneRequests(before: Date): Promise<void>;
  insertUsage(row: UsageRow): Promise<string>;
  updateUsage(id: string, patch: Partial<UsageRow>): Promise<void>;
}

export interface Deps {
  db: Db;
  provider: AiProvider;
  /** dailyCap: optional global cap per UTC+7 day; null/absent = none. */
  env: { providerLabel: string; globalCap: number; dailyCap?: number | null };
  now: () => Date;
}

type ErrorCode =
  | 'bad_request'
  | 'image_too_large'
  | 'not_premium'
  | 'limit_reached'
  | 'rate_limited'
  | 'temporarily_unavailable'
  | 'unreadable'
  | 'provider_error';

// ---------------------------------------------------------------------------
// Limits on input
// ---------------------------------------------------------------------------

export const MAX_IMAGE_BYTES = 1.5 * 1024 * 1024; // base64-decoded
// Largest image in base64 plus generous room for the context lists.
const MAX_BODY_BYTES = 2_400_000;
const MAX_ID_LEN = 128;
const MAX_CATEGORIES = 300;
const MAX_RECENT_TITLES = 50;
const MAX_CANDIDATE_ITEMS = 200;
const MAX_LABEL_LEN = 150;

// ---------------------------------------------------------------------------
// Responses
// ---------------------------------------------------------------------------

function json(status: number, body: Record<string, unknown>): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

function fail(status: number, error: ErrorCode, resetsAt?: string): Response {
  return json(status, { success: false, error, ...(resetsAt ? { resets_at: resetsAt } : {}) });
}

// ---------------------------------------------------------------------------
// Parsing
// ---------------------------------------------------------------------------

function optId(x: unknown): string | undefined | null {
  if (x === undefined || x === null) return undefined;
  if (typeof x !== 'string') return null;
  const t = x.trim();
  if (t.length === 0) return undefined;
  return t.length > MAX_ID_LEN ? null : t;
}

function shortStr(x: unknown): string | null {
  if (typeof x !== 'string') return null;
  const t = x.trim();
  return t.length === 0 ? null : t.slice(0, MAX_LABEL_LEN);
}

function strList(x: unknown, max: number): string[] | null {
  if (x === undefined || x === null) return [];
  if (!Array.isArray(x)) return null;
  return x.slice(0, max).map(shortStr).filter((s): s is string => s !== null);
}

function categoryList(x: unknown): PromptContext['categories'] | null {
  if (x === undefined || x === null) return [];
  if (!Array.isArray(x)) return null;
  const out: PromptContext['categories'] = [];
  for (const c of x.slice(0, MAX_CATEGORIES)) {
    if (typeof c !== 'object' || c === null) continue;
    const r = c as Record<string, unknown>;
    const name = shortStr(r.name);
    if (typeof r.id !== 'number' || !Number.isInteger(r.id) || !name) continue;
    const parent = shortStr(r.parent);
    out.push(parent ? { id: r.id, name, parent } : { id: r.id, name });
  }
  return out;
}

function base64DecodedLength(b64: string): number {
  const padding = b64.endsWith('==') ? 2 : b64.endsWith('=') ? 1 : 0;
  return Math.floor((b64.length * 3) / 4) - padding;
}

const BASE64_RE = /^[A-Za-z0-9+/]+={0,2}$/;

// ---------------------------------------------------------------------------
// Handler
// ---------------------------------------------------------------------------

export function makeHandler(deps: Deps): (req: Request) => Promise<Response> {
  const { db, provider, env } = deps;

  return async (req: Request): Promise<Response> => {
    if (req.method !== 'POST') return fail(405, 'bad_request');

    const declared = Number(req.headers.get('content-length') ?? '0');
    if (declared > MAX_BODY_BYTES) return fail(413, 'image_too_large');

    let body: Record<string, unknown>;
    try {
      const text = await req.text();
      if (text.length > MAX_BODY_BYTES) return fail(413, 'image_too_large');
      const parsed = JSON.parse(text);
      if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) {
        return fail(400, 'bad_request');
      }
      body = parsed as Record<string, unknown>;
    } catch {
      return fail(400, 'bad_request');
    }

    const action = body.action;
    if (action !== 'status' && action !== 'scan') return fail(400, 'bad_request');

    const userId = optId(body.user_id);
    const tempId = optId(body.temporary_user_id);
    if (userId === null || tempId === null) return fail(400, 'bad_request');
    if (!userId && !tempId) return fail(400, 'bad_request');
    const ident: Ident = userId ? { userId } : { tempId };

    // Scan-only input. Validated before any DB work so bad requests cost nothing.
    let image = '';
    let promptCtx: PromptContext | null = null;
    if (action === 'scan') {
      if (typeof body.image !== 'string' || body.image.length === 0) {
        return fail(400, 'bad_request');
      }
      image = body.image;
      if (base64DecodedLength(image) > MAX_IMAGE_BYTES) return fail(413, 'image_too_large');
      // JPEG only (base64 of FF D8 FF starts with "/9j/").
      if (image.length % 4 !== 0 || !image.startsWith('/9j/') || !BASE64_RE.test(image)) {
        return fail(400, 'bad_request');
      }
      const locale = body.locale === 'id' || body.locale === 'en' ? body.locale : null;
      const categories = categoryList(body.categories);
      const recentTitles = strList(body.recent_titles, MAX_RECENT_TITLES);
      const candidateItems = strList(body.candidate_items, MAX_CANDIDATE_ITEMS);
      const currencyHint = typeof body.currency_hint === 'string' &&
          /^[A-Z]{3}$/.test(body.currency_hint)
        ? body.currency_hint
        : null;
      if (!locale || !categories || !recentTitles || !candidateItems || !currencyHint) {
        return fail(400, 'bad_request');
      }
      promptCtx = { locale, categories, recentTitles, candidateItems, currencyHint };
    }

    const now = deps.now();
    const resetsAt = nextMonthStartUtc7(now).toISOString();

    try {
      // ---- Premium -------------------------------------------------------
      if (!(await isPremium(db, ident, now))) {
        if (action === 'status') {
          return json(200, {
            success: true,
            provider_label: env.providerLabel,
            scans_left: 0,
            failed_left: 0,
            available: false,
            resets_at: resetsAt,
            reason: 'not_premium',
          });
        }
        return fail(403, 'not_premium');
      }

      // ---- Rate limit + caps --------------------------------------------
      const limits = await checkLimits(db, ident, now, env.globalCap, env.dailyCap ?? null);
      if (!limits.ok && limits.reason === 'rate_limited') {
        return fail(429, 'rate_limited', limits.resetsAt);
      }

      if (action === 'status') {
        return json(200, {
          success: true,
          provider_label: env.providerLabel,
          scans_left: limits.ok ? limits.scansLeft : limits.scansLeft ?? 0,
          failed_left: limits.ok ? limits.failedLeft : limits.failedLeft ?? 0,
          available: limits.ok,
          resets_at: resetsAt,
          reason: limits.ok ? null : limits.reason,
        });
      }

      if (!limits.ok) {
        return limits.reason === 'limit_reached'
          ? fail(429, 'limit_reached', limits.resetsAt)
          : fail(503, 'temporarily_unavailable', limits.resetsAt);
      }

      // ---- Reserve usage, then call the provider ------------------------
      const filter = identityFilter(ident);
      const usageId = await db.insertUsage({
        user_id: filter.column === 'user_id' ? filter.value : null,
        temporary_user_id: filter.column === 'temporary_user_id' ? filter.value : null,
        created_at: now,
        outcome: 'failed',
        provider: provider.name,
        model: provider.model,
        input_tokens: 0,
        output_tokens: 0,
      });

      let result: Awaited<ReturnType<AiProvider['extract']>>;
      try {
        result = await provider.extract({
          imageB64: image,
          prompt: buildPrompt(promptCtx!),
          schema: RESPONSE_SCHEMA,
        });
      } catch (err) {
        console.error(
          `[scan-receipt] provider call failed: ${(err as Error).name}: ${(err as Error).message}`,
        );
        return fail(502, 'provider_error');
      }

      const tokens = { input_tokens: result.inputTokens, output_tokens: result.outputTokens };
      const data = validateAiOutput(result.json);
      if (!data) {
        await safeUpdate(db, usageId, tokens);
        console.warn('[scan-receipt] provider output failed validation');
        return fail(422, 'unreadable', undefined);
      }

      await safeUpdate(db, usageId, { ...tokens, outcome: 'success' });
      return json(200, {
        success: true,
        data,
        scans_left: Math.max(0, limits.scansLeft - 1),
        failed_left: limits.failedLeft,
      });
    } catch (err) {
      console.error(`[scan-receipt] internal error: ${(err as Error).message}`);
      return fail(503, 'temporarily_unavailable');
    }
  };
}

/** A failed finalise leaves the row as 'failed', which still counts against a cap. */
async function safeUpdate(db: Db, id: string, patch: Partial<UsageRow>): Promise<void> {
  try {
    await db.updateUsage(id, patch);
  } catch (err) {
    console.error(`[scan-receipt] failed to finalise scan_usage ${id}: ${(err as Error).message}`);
  }
}

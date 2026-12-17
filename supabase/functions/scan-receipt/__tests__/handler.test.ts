// =============================================================================
// Tests: scan-receipt Edge Function
// =============================================================================
// Run with: deno test --allow-env --allow-net supabase/functions/scan-receipt/__tests__/
//
// The handler is exercised through makeHandler() with an in-memory Db stub and
// a stub AiProvider, so no Supabase project or AI API is ever contacted.
// =============================================================================

import { assert, assertEquals } from 'https://deno.land/std@0.208.0/assert/mod.ts';

import { type Db, makeHandler, type UsageRow } from '../handler.ts';
import { isPremium } from '../premium.ts';
import { dayStartUtc7, monthStartUtc7, parseDailyCap } from '../limits.ts';
import type { AiProvider } from '../providers.ts';
import { geminiProvider, openAiCompatibleProvider } from '../providers.ts';
import { validateAiOutput } from '../schema.ts';
import { buildPrompt } from '../prompt.ts';

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

// 2026-12-15 10:00 in UTC+7.
const NOW = new Date('2026-12-15T03:00:00.000Z');
const MONTH_START = new Date('2026-11-30T17:00:00.000Z'); // 2026-12-01 00:00 UTC+7
const NEXT_MONTH = '2026-12-31T17:00:00.000Z'; // 2027-01-01 00:00 UTC+7

const GOOGLE_ID = 'google-123';
const USER_UUID = '11111111-1111-1111-1111-111111111111';
const TEMP_ID = 'temp-abc';

// Smallest base64 that looks like a JPEG (starts with FF D8 FF).
const JPEG_B64 = '/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAA==';

const GOOD_AI_JSON = {
  store_name: 'Indomaret',
  date: '2026-12-14',
  currency: 'IDR',
  total: 28900,
  title_suggestion: 'Belanja Indomaret',
  title_is_existing: false,
  category: { existing_id: 3 },
  items: [
    {
      raw_text: 'INDOMIE GRG',
      name: 'Indomie Goreng',
      name_is_existing: true,
      quantity: 1,
      unit_price: 3500,
      line_total: 3500,
    },
  ],
};

interface EntRow {
  user_id: string | null;
  temporary_user_id: string | null;
  status: string;
  expires_at: string | null;
}

interface StubState {
  users: { id: string; google_id: string | null; apple_id: string | null; premium_type?: string }[];
  appStore: EntRow[];
  googlePlay: EntRow[];
  redemptions: { google_id: string; redeemed_at: string; type: string }[];
  usage: (UsageRow & { id: string })[];
  requests: { identity: string; created_at: Date }[];
}

function emptyState(): StubState {
  return { users: [], appStore: [], googlePlay: [], redemptions: [], usage: [], requests: [] };
}

function buildDb(state: StubState): Db {
  let nextId = 1;
  return {
    resolveUserUuid(platformId) {
      const u = state.users.find((r) => r.google_id === platformId) ??
        state.users.find((r) => r.apple_id === platformId);
      return Promise.resolve(u?.id ?? null);
    },
    appStoreReceipts(by) {
      return Promise.resolve(state.appStore.filter((r) => r[by.column] === by.value));
    },
    googlePlayPurchases(by) {
      return Promise.resolve(state.googlePlay.filter((r) => r[by.column] === by.value));
    },
    voucherRedemptions(googleId) {
      return Promise.resolve(state.redemptions.filter((r) => r.google_id === googleId));
    },
    usageCounts(by, since) {
      const rows = state.usage.filter((r) => r[by.column] === by.value && r.created_at >= since);
      return Promise.resolve({
        success: rows.filter((r) => r.outcome === 'success').length,
        failed: rows.filter((r) => r.outcome === 'failed').length,
      });
    },
    globalSuccessCount(since) {
      return Promise.resolve(
        state.usage.filter((r) => r.outcome === 'success' && r.created_at >= since).length,
      );
    },
    recordRequest(identity, at) {
      state.requests.push({ identity, created_at: at });
      return Promise.resolve();
    },
    requestCount(identity, since) {
      return Promise.resolve(
        state.requests.filter((r) => r.identity === identity && r.created_at >= since).length,
      );
    },
    pruneRequests(before) {
      state.requests = state.requests.filter((r) => r.created_at >= before);
      return Promise.resolve();
    },
    insertUsage(row) {
      const id = `usage-${nextId++}`;
      state.usage.push({ ...row, id });
      return Promise.resolve(id);
    },
    updateUsage(id, patch) {
      const row = state.usage.find((r) => r.id === id);
      if (row) Object.assign(row, patch);
      return Promise.resolve();
    },
  };
}

function okProvider(json: unknown = GOOD_AI_JSON): AiProvider & { calls: number } {
  const p = {
    name: 'gemini',
    model: 'test-model',
    calls: 0,
    extract() {
      p.calls++;
      return Promise.resolve({ json, inputTokens: 1200, outputTokens: 300 });
    },
  };
  return p;
}

function throwingProvider(): AiProvider {
  return {
    name: 'gemini',
    model: 'test-model',
    extract() {
      return Promise.reject(new Error('upstream 500'));
    },
  };
}

function premiumTempState(): StubState {
  const s = emptyState();
  s.appStore.push({ user_id: null, temporary_user_id: TEMP_ID, status: 'valid', expires_at: null });
  return s;
}

function handlerFor(
  state: StubState,
  provider: AiProvider = okProvider(),
  globalCap = 10000,
  dailyCap: number | null = null,
) {
  return makeHandler({
    db: buildDb(state),
    provider,
    env: { providerLabel: 'Google Gemini', globalCap, dailyCap },
    now: () => NOW,
  });
}

function scanBody(overrides: Record<string, unknown> = {}): Record<string, unknown> {
  return {
    action: 'scan',
    temporary_user_id: TEMP_ID,
    image: JPEG_B64,
    locale: 'id',
    categories: [{ id: 3, name: 'Groceries', parent: 'Food' }],
    recent_titles: ['Belanja Indomaret'],
    candidate_items: ['Indomie Goreng'],
    currency_hint: 'IDR',
    ...overrides,
  };
}

function post(body: Record<string, unknown>): Request {
  return new Request('http://localhost/scan-receipt', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
}

function seedUsage(state: StubState, outcome: 'success' | 'failed', n: number, at = NOW) {
  for (let i = 0; i < n; i++) {
    state.usage.push({
      id: `seed-${outcome}-${i}-${state.usage.length}`,
      user_id: null,
      temporary_user_id: TEMP_ID,
      created_at: at,
      outcome,
      provider: 'gemini',
      model: 'test-model',
      input_tokens: 0,
      output_tokens: 0,
    });
  }
}

// ---------------------------------------------------------------------------
// Input validation
// ---------------------------------------------------------------------------

Deno.test('rejects missing identity', async () => {
  const state = premiumTempState();
  const res = await handlerFor(state)(post(scanBody({ temporary_user_id: undefined })));
  assertEquals(res.status, 400);
  assertEquals((await res.json()).error, 'bad_request');
  assertEquals(state.usage.length, 0);
});

Deno.test('rejects unknown action', async () => {
  const res = await handlerFor(premiumTempState())(post(scanBody({ action: 'delete' })));
  assertEquals(res.status, 400);
  assertEquals((await res.json()).error, 'bad_request');
});

Deno.test('rejects non-POST', async () => {
  const res = await handlerFor(premiumTempState())(
    new Request('http://localhost/scan-receipt', { method: 'GET' }),
  );
  assertEquals(res.status, 405);
});

Deno.test('rejects invalid JSON body', async () => {
  const res = await handlerFor(premiumTempState())(
    new Request('http://localhost/scan-receipt', { method: 'POST', body: '{not json' }),
  );
  assertEquals(res.status, 400);
  assertEquals((await res.json()).error, 'bad_request');
});

Deno.test('rejects image over 1.5 MB', async () => {
  const state = premiumTempState();
  const provider = okProvider();
  // 2,100,000 base64 chars decode to 1,575,000 bytes > 1.5 MiB (1,572,864).
  const big = '/9j/' + 'A'.repeat(2_100_000 - 4);
  const res = await handlerFor(state, provider)(post(scanBody({ image: big })));
  assertEquals(res.status, 413);
  assertEquals((await res.json()).error, 'image_too_large');
  assertEquals(provider.calls, 0);
  assertEquals(state.usage.length, 0);
});

Deno.test('accepts image just under 1.5 MB', async () => {
  const state = premiumTempState();
  const image = '/9j/' + 'A'.repeat(2_097_152 - 4); // decodes to exactly 1,572,864 bytes
  const res = await handlerFor(state)(post(scanBody({ image })));
  assertEquals(res.status, 200);
});

Deno.test('rejects scan with non-JPEG image', async () => {
  const res = await handlerFor(premiumTempState())(post(scanBody({ image: 'iVBORw0KGgo=' })));
  assertEquals(res.status, 400);
  assertEquals((await res.json()).error, 'bad_request');
});

Deno.test('rejects scan with missing image', async () => {
  const res = await handlerFor(premiumTempState())(post(scanBody({ image: undefined })));
  assertEquals(res.status, 400);
});

// ---------------------------------------------------------------------------
// Premium
// ---------------------------------------------------------------------------

Deno.test('users.premium_type-only identity is not premium', async () => {
  const state = emptyState();
  state.users.push({
    id: USER_UUID,
    google_id: GOOGLE_ID,
    apple_id: null,
    premium_type: 'lifetime',
  });
  const provider = okProvider();
  const res = await handlerFor(state, provider)(
    post(scanBody({ temporary_user_id: undefined, user_id: GOOGLE_ID })),
  );
  assertEquals(res.status, 403);
  assertEquals((await res.json()).error, 'not_premium');
  assertEquals(provider.calls, 0);
  assertEquals(state.usage.length, 0);
});

Deno.test('valid iOS receipt by temporary id is premium', async () => {
  const state = premiumTempState();
  assertEquals(await isPremium(buildDb(state), { tempId: TEMP_ID }, NOW), true);
  const res = await handlerFor(state)(post(scanBody()));
  assertEquals(res.status, 200);
});

Deno.test('revoked iOS receipt is not premium', async () => {
  const state = emptyState();
  state.appStore.push({
    user_id: null,
    temporary_user_id: TEMP_ID,
    status: 'revoked',
    expires_at: null,
  });
  assertEquals(await isPremium(buildDb(state), { tempId: TEMP_ID }, NOW), false);
});

Deno.test('expired iOS sync_yearly receipt is not premium', async () => {
  const state = emptyState();
  state.appStore.push({
    user_id: null,
    temporary_user_id: TEMP_ID,
    status: 'valid',
    expires_at: '2026-12-01T00:00:00.000Z',
  });
  assertEquals(await isPremium(buildDb(state), { tempId: TEMP_ID }, NOW), false);
});

Deno.test('signed-in Google Play purchase resolves via users.id', async () => {
  const state = emptyState();
  state.users.push({ id: USER_UUID, google_id: GOOGLE_ID, apple_id: null });
  state.googlePlay.push({
    user_id: USER_UUID,
    temporary_user_id: null,
    status: 'purchased',
    expires_at: null,
  });
  assertEquals(await isPremium(buildDb(state), { userId: GOOGLE_ID }, NOW), true);
});

Deno.test('signed-in Apple id resolves via users.apple_id', async () => {
  const state = emptyState();
  state.users.push({ id: USER_UUID, google_id: null, apple_id: 'apple-xyz' });
  state.appStore.push({
    user_id: USER_UUID,
    temporary_user_id: null,
    status: 'valid',
    expires_at: '2027-06-01T00:00:00.000Z',
  });
  assertEquals(await isPremium(buildDb(state), { userId: 'apple-xyz' }, NOW), true);
});

Deno.test('cancelled Google Play purchase is not premium', async () => {
  const state = emptyState();
  state.googlePlay.push({
    user_id: null,
    temporary_user_id: TEMP_ID,
    status: 'cancelled',
    expires_at: null,
  });
  assertEquals(await isPremium(buildDb(state), { tempId: TEMP_ID }, NOW), false);
});

Deno.test('expired sync_yearly is not premium', async () => {
  const state = emptyState();
  state.redemptions.push({
    google_id: GOOGLE_ID,
    redeemed_at: '2025-12-14T00:00:00.000Z',
    type: 'sync_yearly',
  });
  assertEquals(await isPremium(buildDb(state), { userId: GOOGLE_ID }, NOW), false);
});

Deno.test('active sync_yearly voucher is premium', async () => {
  const state = emptyState();
  state.redemptions.push({
    google_id: GOOGLE_ID,
    redeemed_at: '2026-01-01T00:00:00.000Z',
    type: 'sync_yearly',
  });
  assertEquals(await isPremium(buildDb(state), { userId: GOOGLE_ID }, NOW), true);
});

Deno.test('lifetime voucher redemption is premium', async () => {
  const state = emptyState();
  state.redemptions.push({
    google_id: GOOGLE_ID,
    redeemed_at: '2020-01-01T00:00:00.000Z',
    type: 'lifetime',
  });
  assertEquals(await isPremium(buildDb(state), { userId: GOOGLE_ID }, NOW), true);
  const res = await handlerFor(state)(
    post(scanBody({ temporary_user_id: undefined, user_id: GOOGLE_ID })),
  );
  assertEquals(res.status, 200);
});

Deno.test('user_id wins over temporary_user_id: a premium temp id cannot lend premium to another user_id', async () => {
  const state = premiumTempState();
  const provider = okProvider();
  const res = await handlerFor(state, provider)(post(scanBody({ user_id: 'someone-else' })));
  assertEquals(res.status, 403);
  assertEquals(provider.calls, 0);
});

// ---------------------------------------------------------------------------
// Limits
// ---------------------------------------------------------------------------

Deno.test('monthStartUtc7 uses the UTC+7 calendar month', () => {
  assertEquals(monthStartUtc7(NOW).toISOString(), MONTH_START.toISOString());
  // 2026-11-30 18:00 UTC is already 2026-12-01 01:00 in UTC+7.
  assertEquals(
    monthStartUtc7(new Date('2026-11-30T18:00:00.000Z')).toISOString(),
    MONTH_START.toISOString(),
  );
  // 2026-11-30 16:59 UTC is still November in UTC+7.
  assertEquals(
    monthStartUtc7(new Date('2026-11-30T16:59:00.000Z')).toISOString(),
    '2026-10-31T17:00:00.000Z',
  );
});

Deno.test('59 successes allows, 60 blocks', async () => {
  const state = premiumTempState();
  seedUsage(state, 'success', 59);
  const first = await handlerFor(state)(post(scanBody()));
  assertEquals(first.status, 200);
  const firstBody = await first.json();
  assertEquals(firstBody.scans_left, 0);

  const provider = okProvider();
  const second = await handlerFor(state, provider)(post(scanBody()));
  assertEquals(second.status, 429);
  const body = await second.json();
  assertEquals(body.error, 'limit_reached');
  assertEquals(body.resets_at, NEXT_MONTH);
  assertEquals(provider.calls, 0);
});

Deno.test('last month usage does not count', async () => {
  const state = premiumTempState();
  seedUsage(state, 'success', 60, new Date('2026-11-30T16:00:00.000Z'));
  const res = await handlerFor(state)(post(scanBody()));
  assertEquals(res.status, 200);
});

Deno.test('20 failed blocks scanning', async () => {
  const state = premiumTempState();
  seedUsage(state, 'failed', 20);
  const provider = okProvider();
  const res = await handlerFor(state, provider)(post(scanBody()));
  assertEquals(res.status, 429);
  assertEquals((await res.json()).error, 'limit_reached');
  assertEquals(provider.calls, 0);
});

Deno.test('global cap reached', async () => {
  const state = premiumTempState();
  // Other identities consumed the global budget.
  for (let i = 0; i < 3; i++) {
    state.usage.push({
      id: `other-${i}`,
      user_id: `other-${i}`,
      temporary_user_id: null,
      created_at: NOW,
      outcome: 'success',
      provider: 'gemini',
      model: 'test-model',
      input_tokens: 0,
      output_tokens: 0,
    });
  }
  const provider = okProvider();
  const res = await handlerFor(state, provider, 3)(post(scanBody()));
  assertEquals(res.status, 503);
  assertEquals((await res.json()).error, 'temporarily_unavailable');
  assertEquals(provider.calls, 0);
});

Deno.test('6th request in a minute', async () => {
  const state = premiumTempState();
  const handler = handlerFor(state);
  for (let i = 0; i < 5; i++) {
    const ok = await handler(post({ action: 'status', temporary_user_id: TEMP_ID }));
    assertEquals(ok.status, 200);
  }
  const provider = okProvider();
  const res = await handlerFor(state, provider)(post(scanBody()));
  assertEquals(res.status, 429);
  assertEquals((await res.json()).error, 'rate_limited');
  assertEquals(provider.calls, 0);
});

Deno.test('requests older than a minute do not count toward the rate limit', async () => {
  const state = premiumTempState();
  for (let i = 0; i < 5; i++) {
    state.requests.push({ identity: `t:${TEMP_ID}`, created_at: new Date(NOW.getTime() - 61_000) });
  }
  const res = await handlerFor(state)(post(scanBody()));
  assertEquals(res.status, 200);
});

// ---------------------------------------------------------------------------
// Status action
// ---------------------------------------------------------------------------

Deno.test('status action never calls provider', async () => {
  const state = premiumTempState();
  seedUsage(state, 'success', 10);
  seedUsage(state, 'failed', 2);
  const provider: AiProvider = {
    name: 'gemini',
    model: 'test-model',
    extract() {
      throw new Error('provider must not be called for status');
    },
  };
  const res = await handlerFor(state, provider)(
    post({ action: 'status', temporary_user_id: TEMP_ID }),
  );
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.success, true);
  assertEquals(body.provider_label, 'Google Gemini');
  assertEquals(body.available, true);
  assertEquals(body.scans_left, 50);
  assertEquals(body.failed_left, 18);
  assertEquals(body.resets_at, NEXT_MONTH);
  assertEquals(body.reason, null);
  assertEquals(state.usage.length, 12);
});

Deno.test('status for non-premium identity reports unavailable', async () => {
  const res = await handlerFor(emptyState())(
    post({ action: 'status', temporary_user_id: TEMP_ID }),
  );
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.available, false);
  assertEquals(body.scans_left, 0);
  assertEquals(body.reason, 'not_premium');
});

Deno.test('status at the monthly limit reports unavailable with counts', async () => {
  const state = premiumTempState();
  seedUsage(state, 'success', 60);
  const res = await handlerFor(state)(post({ action: 'status', temporary_user_id: TEMP_ID }));
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.available, false);
  assertEquals(body.scans_left, 0);
  assertEquals(body.failed_left, 20);
  assertEquals(body.resets_at, NEXT_MONTH);
  assertEquals(body.reason, 'limit_reached');
});

Deno.test('status at the failed-call limit reports limit_reached', async () => {
  const state = premiumTempState();
  seedUsage(state, 'failed', 20);
  const res = await handlerFor(state)(post({ action: 'status', temporary_user_id: TEMP_ID }));
  const body = await res.json();
  assertEquals(body.available, false);
  assertEquals(body.failed_left, 0);
  assertEquals(body.reason, 'limit_reached');
});

Deno.test('status when global cap is reached reports temporarily_unavailable', async () => {
  const state = premiumTempState();
  for (let i = 0; i < 3; i++) {
    state.usage.push({
      id: `other-${i}`,
      user_id: `other-${i}`,
      temporary_user_id: null,
      created_at: NOW,
      outcome: 'success',
      provider: 'gemini',
      model: 'test-model',
      input_tokens: 0,
      output_tokens: 0,
    });
  }
  const res = await handlerFor(state, okProvider(), 3)(
    post({ action: 'status', temporary_user_id: TEMP_ID }),
  );
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.available, false);
  assertEquals(body.reason, 'temporarily_unavailable');
});

// ---------------------------------------------------------------------------
// Optional global daily cap (SCAN_GLOBAL_DAILY_CAP)
// ---------------------------------------------------------------------------

function seedOthers(state: StubState, n: number, at = NOW) {
  for (let i = 0; i < n; i++) {
    state.usage.push({
      id: `other-day-${i}-${state.usage.length}`,
      user_id: `other-${i}`,
      temporary_user_id: null,
      created_at: at,
      outcome: 'success',
      provider: 'gemini',
      model: 'test-model',
      input_tokens: 0,
      output_tokens: 0,
    });
  }
}

async function captureErrors(fn: () => Promise<void>): Promise<string[]> {
  const logged: string[] = [];
  const original = console.error;
  console.error = (...args: unknown[]) => {
    logged.push(args.map(String).join(' '));
  };
  try {
    await fn();
  } finally {
    console.error = original;
  }
  return logged;
}

Deno.test('parseDailyCap: unset, blank or invalid means no daily cap', () => {
  for (const raw of [undefined, '', '   ', 'abc', '0', '-5', '1.5', '60abc']) {
    assertEquals(parseDailyCap(raw), null, `raw=${raw}`);
  }
  assertEquals(parseDailyCap('60'), 60);
  assertEquals(parseDailyCap(' 60 '), 60);
});

Deno.test('dayStartUtc7 is 00:00 today in UTC+7', () => {
  assertEquals(dayStartUtc7(NOW).toISOString(), '2026-12-14T17:00:00.000Z');
  // 2026-12-14 17:30 UTC is already 2026-12-15 00:30 in UTC+7.
  assertEquals(
    dayStartUtc7(new Date('2026-12-14T17:30:00.000Z')).toISOString(),
    '2026-12-14T17:00:00.000Z',
  );
});

Deno.test('no daily cap configured: heavy usage today has no effect', async () => {
  const state = premiumTempState();
  seedOthers(state, 500);
  const res = await handlerFor(state, okProvider(), 10000, null)(post(scanBody()));
  assertEquals(res.status, 200);
});

Deno.test('daily cap 60: 59 successes today allows a scan', async () => {
  const state = premiumTempState();
  seedOthers(state, 59);
  const res = await handlerFor(state, okProvider(), 10000, 60)(post(scanBody()));
  assertEquals(res.status, 200);
});

Deno.test('daily cap 60: 60 successes today blocks with temporarily_unavailable and an ALERT', async () => {
  const state = premiumTempState();
  seedOthers(state, 60);
  const provider = okProvider();
  let res: Response | undefined;
  const logged = await captureErrors(async () => {
    res = await handlerFor(state, provider, 10000, 60)(post(scanBody()));
  });
  assertEquals(res!.status, 503);
  assertEquals((await res!.json()).error, 'temporarily_unavailable');
  assertEquals(provider.calls, 0);
  assert(
    logged.some((l) => l.includes('[scan-receipt] ALERT global daily cap reached: 60/60')),
    `logged: ${logged.join(' | ')}`,
  );
});

Deno.test('daily cap: successes before 00:00 UTC+7 today do not count', async () => {
  const state = premiumTempState();
  seedOthers(state, 60, new Date('2026-12-14T16:59:00.000Z'));
  const res = await handlerFor(state, okProvider(), 10000, 60)(post(scanBody()));
  assertEquals(res.status, 200);
});

Deno.test('status at the daily cap reports temporarily_unavailable', async () => {
  const state = premiumTempState();
  seedOthers(state, 60);
  let res: Response | undefined;
  await captureErrors(async () => {
    res = await handlerFor(state, okProvider(), 10000, 60)(
      post({ action: 'status', temporary_user_id: TEMP_ID }),
    );
  });
  assertEquals(res!.status, 200);
  const body = await res!.json();
  assertEquals(body.available, false);
  assertEquals(body.reason, 'temporarily_unavailable');
});

// ---------------------------------------------------------------------------
// Provider outcomes and usage recording
// ---------------------------------------------------------------------------

Deno.test('provider success records outcome success', async () => {
  const state = premiumTempState();
  const res = await handlerFor(state)(post(scanBody()));
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.success, true);
  assertEquals(body.data.store_name, 'Indomaret');
  assertEquals(body.data.items.length, 1);
  assertEquals(body.scans_left, 59);
  assertEquals(body.failed_left, 20);
  assertEquals(state.usage.length, 1);
  const row = state.usage[0];
  assertEquals(row.outcome, 'success');
  assertEquals(row.temporary_user_id, TEMP_ID);
  assertEquals(row.user_id, null);
  assertEquals(row.provider, 'gemini');
  assertEquals(row.model, 'test-model');
  assertEquals(row.input_tokens, 1200);
  assertEquals(row.output_tokens, 300);
});

Deno.test('invalid AI JSON records failed and returns unreadable', async () => {
  const state = premiumTempState();
  const res = await handlerFor(state, okProvider({ hello: 'world' }))(post(scanBody()));
  assertEquals(res.status, 422);
  assertEquals((await res.json()).error, 'unreadable');
  assertEquals(state.usage.length, 1);
  assertEquals(state.usage[0].outcome, 'failed');
  assertEquals(state.usage[0].input_tokens, 1200);
});

Deno.test('provider throws records failed and returns provider_error', async () => {
  const state = premiumTempState();
  const res = await handlerFor(state, throwingProvider())(post(scanBody()));
  assertEquals(res.status, 502);
  assertEquals((await res.json()).error, 'provider_error');
  assertEquals(state.usage.length, 1);
  assertEquals(state.usage[0].outcome, 'failed');
});

Deno.test('rejected-before-provider records nothing', async () => {
  const state = emptyState(); // not premium
  const provider = okProvider();
  await handlerFor(state, provider)(post(scanBody()));
  await handlerFor(state, provider)(post(scanBody({ temporary_user_id: undefined })));
  await handlerFor(state, provider)(post(scanBody({ image: '/9j/' + 'A'.repeat(2_200_000) })));
  assertEquals(state.usage.length, 0);
  assertEquals(provider.calls, 0);
});

Deno.test('usage is reserved before the provider call (fail closed if the insert fails)', async () => {
  const state = premiumTempState();
  const db = buildDb(state);
  db.insertUsage = () => Promise.reject(new Error('db down'));
  const provider = okProvider();
  const handler = makeHandler({
    db,
    provider,
    env: { providerLabel: 'Google Gemini', globalCap: 10000 },
    now: () => NOW,
  });
  const res = await handler(post(scanBody()));
  assertEquals(res.status, 503);
  assertEquals((await res.json()).error, 'temporarily_unavailable');
  assertEquals(provider.calls, 0);
});

Deno.test('database failure during premium check fails closed', async () => {
  const state = premiumTempState();
  const db = buildDb(state);
  db.appStoreReceipts = () => Promise.reject(new Error('db down'));
  const provider = okProvider();
  const res = await makeHandler({
    db,
    provider,
    env: { providerLabel: 'Google Gemini', globalCap: 10000 },
    now: () => NOW,
  })(post(scanBody()));
  assertEquals(res.status, 503);
  assertEquals(provider.calls, 0);
});

Deno.test('provider receives the prompt with categories and candidates', async () => {
  const state = premiumTempState();
  let seenPrompt = '';
  let seenImage = '';
  const provider: AiProvider = {
    name: 'gemini',
    model: 'test-model',
    extract(input) {
      seenPrompt = input.prompt;
      seenImage = input.imageB64;
      return Promise.resolve({ json: GOOD_AI_JSON, inputTokens: 1, outputTokens: 1 });
    },
  };
  await handlerFor(state, provider)(post(scanBody()));
  assertEquals(seenImage, JPEG_B64);
  assert(seenPrompt.includes('Groceries'));
  assert(seenPrompt.includes('Indomie Goreng'));
  assert(seenPrompt.includes('IDR'));
});

// ---------------------------------------------------------------------------
// schema.ts / prompt.ts
// ---------------------------------------------------------------------------

Deno.test('validateAiOutput accepts total-only output', () => {
  const out = validateAiOutput({ total: 15000, currency: 'IDR' });
  assert(out !== null);
  assertEquals(out!.items, []);
});

Deno.test('validateAiOutput drops malformed lines and rejects empty results', () => {
  const out = validateAiOutput({
    items: [null, 'x', { quantity: 1 }, { name: 'Teh Botol', line_total: '5.000' }],
  });
  assert(out !== null);
  assertEquals(out!.items.length, 1);
  assertEquals(out!.items[0].name, 'Teh Botol');
  assertEquals(validateAiOutput({ items: [] }), null);
  assertEquals(validateAiOutput(null), null);
  assertEquals(validateAiOutput([GOOD_AI_JSON]), null);
});

Deno.test('buildPrompt includes Indonesian number rule and locale', () => {
  const p = buildPrompt({
    locale: 'id',
    categories: [{ id: 7, name: 'Makan', parent: 'Food' }],
    recentTitles: ['Makan siang'],
    candidateItems: ['Aqua 600ml'],
    currencyHint: 'IDR',
  });
  assert(p.includes('28.900'));
  assert(p.includes('Aqua 600ml'));
  assert(p.includes('7'));
  assert(p.includes('Indonesian'));
});

// ---------------------------------------------------------------------------
// providers.ts — request shape against a stubbed fetch (no network)
// ---------------------------------------------------------------------------

Deno.test('geminiProvider sends the documented request and reads usage', async () => {
  let url = '';
  let init: RequestInit | undefined;
  const fakeFetch = (u: string | URL | Request, i?: RequestInit) => {
    url = String(u);
    init = i;
    return Promise.resolve(
      new Response(
        JSON.stringify({
          candidates: [{ content: { parts: [{ text: JSON.stringify(GOOD_AI_JSON) }] } }],
          usageMetadata: { promptTokenCount: 900, candidatesTokenCount: 120 },
        }),
        { status: 200 },
      ),
    );
  };
  const p = geminiProvider('KEY', 'model-x', fakeFetch);
  const out = await p.extract({ imageB64: JPEG_B64, prompt: 'P', schema: { type: 'OBJECT' } });
  assertEquals(
    url,
    'https://generativelanguage.googleapis.com/v1beta/models/model-x:generateContent',
  );
  assertEquals((init!.headers as Record<string, string>)['x-goog-api-key'], 'KEY');
  const sent = JSON.parse(init!.body as string);
  assertEquals(sent.contents[0].parts[0].inline_data, { mime_type: 'image/jpeg', data: JPEG_B64 });
  assertEquals(sent.contents[0].parts[1].text, 'P');
  assertEquals(sent.generationConfig.responseMimeType, 'application/json');
  assertEquals(sent.generationConfig.responseSchema, { type: 'OBJECT' });
  assert(init!.signal instanceof AbortSignal);
  assertEquals(out.inputTokens, 900);
  assertEquals(out.outputTokens, 120);
  assertEquals((out.json as { store_name: string }).store_name, 'Indomaret');
});

Deno.test('geminiProvider throws on HTTP error without echoing the body', async () => {
  const fakeFetch = () => Promise.resolve(new Response('secret receipt text', { status: 500 }));
  const p = geminiProvider('KEY', 'model-x', fakeFetch);
  let msg = '';
  try {
    await p.extract({ imageB64: JPEG_B64, prompt: 'P', schema: {} });
  } catch (e) {
    msg = (e as Error).message;
  }
  assert(msg.includes('500'));
  assert(!msg.includes('secret'));
});

Deno.test('geminiProvider returns null json for non-JSON text', async () => {
  const fakeFetch = () =>
    Promise.resolve(
      new Response(JSON.stringify({ candidates: [{ content: { parts: [{ text: 'sorry' }] } }] })),
    );
  const out = await geminiProvider('KEY', 'm', fakeFetch).extract({
    imageB64: 'x',
    prompt: 'p',
    schema: {},
  });
  assertEquals(out.json, null);
  assertEquals(out.inputTokens, 0);
});

Deno.test('openAiCompatibleProvider sends chat/completions with an image data URL', async () => {
  let url = '';
  let init: RequestInit | undefined;
  const fakeFetch = (u: string | URL | Request, i?: RequestInit) => {
    url = String(u);
    init = i;
    return Promise.resolve(
      new Response(
        JSON.stringify({
          choices: [{ message: { content: '```json\n' + JSON.stringify(GOOD_AI_JSON) + '\n```' } }],
          usage: { prompt_tokens: 50, completion_tokens: 20 },
        }),
      ),
    );
  };
  const p = openAiCompatibleProvider('https://api.example.com/v1/', 'KEY', 'm', fakeFetch);
  const out = await p.extract({ imageB64: JPEG_B64, prompt: 'P', schema: {} });
  assertEquals(url, 'https://api.example.com/v1/chat/completions');
  assertEquals((init!.headers as Record<string, string>)['Authorization'], 'Bearer KEY');
  const sent = JSON.parse(init!.body as string);
  assertEquals(sent.model, 'm');
  assertEquals(sent.response_format, { type: 'json_object' });
  const parts = sent.messages[0].content;
  assertEquals(parts[1].image_url.url, `data:image/jpeg;base64,${JPEG_B64}`);
  assertEquals(out.inputTokens, 50);
  assertEquals(out.outputTokens, 20);
  assertEquals((out.json as { total: number }).total, 28900);
});

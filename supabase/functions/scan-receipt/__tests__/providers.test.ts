// =============================================================================
// Tests: scan-receipt AI providers (OpenRouter adapter, schema conversion, env)
// =============================================================================
// Run with: deno test --allow-env --allow-net supabase/functions/scan-receipt/__tests__/
// No network: every provider gets a fake fetch.
// =============================================================================

import { assert, assertEquals, assertThrows } from 'https://deno.land/std@0.208.0/assert/mod.ts';

import { openRouterProvider, providerFromEnv, toJsonSchema } from '../providers.ts';
import { RESPONSE_SCHEMA } from '../schema.ts';

const JPEG_B64 = '/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAA==';

function envOf(vars: Record<string, string>): (k: string) => string | undefined {
  return (k) => vars[k];
}

// ---------------------------------------------------------------------------
// toJsonSchema
// ---------------------------------------------------------------------------

Deno.test('toJsonSchema lowercases types and turns nullable into a null union', () => {
  const out = toJsonSchema({
    type: 'OBJECT',
    properties: {
      a: { type: 'STRING', nullable: true, description: 'd' },
      b: { type: 'NUMBER' },
      c: { type: 'ARRAY', items: { type: 'OBJECT', properties: { x: { type: 'BOOLEAN' } }, required: ['x'] } },
    },
    required: ['b'],
  });
  assertEquals(out, {
    type: 'object',
    properties: {
      a: { type: ['string', 'null'], description: 'd' },
      b: { type: 'number' },
      c: {
        type: 'array',
        items: { type: 'object', properties: { x: { type: 'boolean' } }, required: ['x'] },
      },
    },
    required: ['b'],
  });
});

Deno.test('toJsonSchema converts the real receipt schema without Gemini-only keys', () => {
  const text = JSON.stringify(toJsonSchema(RESPONSE_SCHEMA));
  assert(!text.includes('nullable'));
  assert(!/"(OBJECT|STRING|NUMBER|BOOLEAN|ARRAY)"/.test(text));
});

// ---------------------------------------------------------------------------
// openRouterProvider
// ---------------------------------------------------------------------------

Deno.test('openRouterProvider sends a private, schema-bound request and reads usage', async () => {
  let url = '';
  let init: RequestInit | undefined;
  const fakeFetch = (u: string | URL | Request, i?: RequestInit) => {
    url = String(u);
    init = i;
    return Promise.resolve(
      new Response(
        JSON.stringify({
          choices: [{ message: { content: JSON.stringify({ total: 28900 }) } }],
          usage: { prompt_tokens: 1200, completion_tokens: 300 },
        }),
        { status: 200 },
      ),
    );
  };
  const p = openRouterProvider('KEY', 'google/gemini-flash-lite', fakeFetch);
  assertEquals(p.name, 'openrouter');
  const out = await p.extract({ imageB64: JPEG_B64, prompt: 'P', schema: { type: 'OBJECT' } });

  assertEquals(url, 'https://openrouter.ai/api/v1/chat/completions');
  assertEquals((init!.headers as Record<string, string>)['Authorization'], 'Bearer KEY');
  assert(init!.signal instanceof AbortSignal);
  const sent = JSON.parse(init!.body as string);
  assertEquals(sent.model, 'google/gemini-flash-lite');
  // Receipts are personal data: never route to a provider that stores or trains on it,
  // and never to one that would silently ignore the schema.
  assertEquals(sent.provider, { data_collection: 'deny', require_parameters: true });
  assertEquals(sent.response_format, {
    type: 'json_schema',
    json_schema: { name: 'receipt', strict: false, schema: { type: 'object' } },
  });
  assert(sent.max_tokens > 0);
  const parts = sent.messages[0].content;
  assertEquals(parts[0], { type: 'text', text: 'P' });
  assertEquals(parts[1].image_url.url, `data:image/jpeg;base64,${JPEG_B64}`);

  assertEquals(out.inputTokens, 1200);
  assertEquals(out.outputTokens, 300);
  assertEquals(out.json, { total: 28900 });
});

Deno.test('openRouterProvider throws on HTTP error without echoing the body', async () => {
  const fakeFetch = () => Promise.resolve(new Response('secret receipt text', { status: 402 }));
  let msg = '';
  try {
    await openRouterProvider('KEY', 'm', fakeFetch).extract({ imageB64: 'x', prompt: 'p', schema: {} });
  } catch (e) {
    msg = (e as Error).message;
  }
  assert(msg.includes('402'));
  assert(!msg.includes('secret'));
});

Deno.test('openRouterProvider treats an error object in a 200 reply as a failure', async () => {
  const fakeFetch = () =>
    Promise.resolve(
      new Response(JSON.stringify({ error: { code: 502, message: 'upstream said: secret' } }), {
        status: 200,
      }),
    );
  let msg = '';
  try {
    await openRouterProvider('KEY', 'm', fakeFetch).extract({ imageB64: 'x', prompt: 'p', schema: {} });
  } catch (e) {
    msg = (e as Error).message;
  }
  assert(msg.includes('502'));
  assert(!msg.includes('secret'));
});

Deno.test('openRouterProvider returns null json for non-JSON text', async () => {
  const fakeFetch = () =>
    Promise.resolve(new Response(JSON.stringify({ choices: [{ message: { content: 'sorry' } }] })));
  const out = await openRouterProvider('KEY', 'm', fakeFetch).extract({
    imageB64: 'x',
    prompt: 'p',
    schema: {},
  });
  assertEquals(out.json, null);
  assertEquals(out.inputTokens, 0);
});

// ---------------------------------------------------------------------------
// providerFromEnv
// ---------------------------------------------------------------------------

Deno.test('providerFromEnv builds OpenRouter with the given label', () => {
  const { provider, label } = providerFromEnv(envOf({
    AI_PROVIDER: 'openrouter',
    AI_MODEL: 'google/gemini-flash-lite',
    OPENROUTER_API_KEY: 'KEY',
    AI_PROVIDER_LABEL: 'OpenRouter (Google Gemini)',
  }));
  assertEquals(provider.name, 'openrouter');
  assertEquals(provider.model, 'google/gemini-flash-lite');
  assertEquals(label, 'OpenRouter (Google Gemini)');
});

Deno.test('providerFromEnv defaults the OpenRouter label to "OpenRouter"', () => {
  const { label } = providerFromEnv(envOf({
    AI_PROVIDER: 'openrouter',
    AI_MODEL: 'm',
    OPENROUTER_API_KEY: 'KEY',
  }));
  assertEquals(label, 'OpenRouter');
});

Deno.test('providerFromEnv refuses OpenRouter without a key', () => {
  assertThrows(
    () => providerFromEnv(envOf({ AI_PROVIDER: 'openrouter', AI_MODEL: 'm' })),
    Error,
    'OPENROUTER_API_KEY',
  );
});

Deno.test('providerFromEnv refuses an unknown provider and names openrouter as an option', () => {
  assertThrows(
    () => providerFromEnv(envOf({ AI_PROVIDER: 'nope', AI_MODEL: 'm' })),
    Error,
    'openrouter',
  );
});

Deno.test('providerFromEnv still builds Gemini (unchanged)', () => {
  const { provider, label } = providerFromEnv(envOf({
    AI_PROVIDER: 'gemini',
    AI_MODEL: 'm',
    GEMINI_API_KEY: 'K',
  }));
  assertEquals(provider.name, 'gemini');
  assertEquals(label, 'Google Gemini');
});

// ---------------------------------------------------------------------------
// Reasoning (thinking tokens eat the 30 s timeout and the output cap)
// ---------------------------------------------------------------------------

async function sentBody(extraEnv: Record<string, string>): Promise<Record<string, unknown>> {
  let sent: Record<string, unknown> = {};
  const fakeFetch = (_u: string | URL | Request, i?: RequestInit) => {
    sent = JSON.parse(i!.body as string);
    return Promise.resolve(new Response(JSON.stringify({ choices: [] })));
  };
  const { provider } = providerFromEnv(
    envOf({ AI_PROVIDER: 'openrouter', AI_MODEL: 'm', OPENROUTER_API_KEY: 'K', ...extraEnv }),
    fakeFetch,
  );
  await provider.extract({ imageB64: 'x', prompt: 'p', schema: {} });
  return sent;
}

Deno.test('OpenRouter reasoning is off by default', async () => {
  assertEquals((await sentBody({})).reasoning, { effort: 'none' });
});

Deno.test('AI_REASONING_EFFORT sets the effort', async () => {
  assertEquals((await sentBody({ AI_REASONING_EFFORT: 'low' })).reasoning, { effort: 'low' });
});

Deno.test('AI_REASONING_EFFORT=omit leaves the field out for models without reasoning', async () => {
  assert(!('reasoning' in (await sentBody({ AI_REASONING_EFFORT: 'omit' }))));
});

Deno.test('an unknown AI_REASONING_EFFORT refuses to start', () => {
  assertThrows(
    () =>
      providerFromEnv(envOf({
        AI_PROVIDER: 'openrouter',
        AI_MODEL: 'm',
        OPENROUTER_API_KEY: 'K',
        AI_REASONING_EFFORT: 'lots',
      })),
    Error,
    'AI_REASONING_EFFORT',
  );
});

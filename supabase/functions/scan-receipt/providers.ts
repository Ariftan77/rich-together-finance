// =============================================================================
// Swappable AI providers for scan-receipt.
// =============================================================================
// Errors thrown here carry only HTTP status / structural info — never the
// response body, which may echo receipt contents.
// =============================================================================

export interface AiProvider {
  name: string;
  model: string;
  extract(input: { imageB64: string; prompt: string; schema: object }): Promise<{
    json: unknown;
    inputTokens: number;
    outputTokens: number;
  }>;
}

type FetchFn = (input: string | URL | Request, init?: RequestInit) => Promise<Response>;

const TIMEOUT_MS = 30_000;

/** Parses model text as JSON; tolerates ```json fences. Null when not JSON. */
function parseModelJson(text: unknown): unknown {
  if (typeof text !== 'string') return null;
  const stripped = text.trim().replace(/^```(?:json)?\s*/i, '').replace(/\s*```$/, '');
  try {
    return JSON.parse(stripped);
  } catch {
    return null;
  }
}

function count(x: unknown): number {
  return typeof x === 'number' && Number.isFinite(x) ? x : 0;
}

export function geminiProvider(
  apiKey: string,
  model: string,
  fetchFn: FetchFn = fetch,
): AiProvider {
  return {
    name: 'gemini',
    model,
    async extract({ imageB64, prompt, schema }) {
      const res = await fetchFn(
        `https://generativelanguage.googleapis.com/v1beta/models/${
          encodeURIComponent(model)
        }:generateContent`,
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json', 'x-goog-api-key': apiKey },
          body: JSON.stringify({
            contents: [{
              role: 'user',
              parts: [
                { inline_data: { mime_type: 'image/jpeg', data: imageB64 } },
                { text: prompt },
              ],
            }],
            generationConfig: { responseMimeType: 'application/json', responseSchema: schema },
          }),
          signal: AbortSignal.timeout(TIMEOUT_MS),
        },
      );
      if (!res.ok) {
        await res.body?.cancel();
        throw new Error(`gemini HTTP ${res.status}`);
      }
      const data = await res.json();
      const text = data?.candidates?.[0]?.content?.parts?.[0]?.text;
      return {
        json: parseModelJson(text),
        inputTokens: count(data?.usageMetadata?.promptTokenCount),
        outputTokens: count(data?.usageMetadata?.candidatesTokenCount),
      };
    },
  };
}

export function openAiCompatibleProvider(
  baseUrl: string,
  apiKey: string,
  model: string,
  fetchFn: FetchFn = fetch,
): AiProvider {
  const url = `${baseUrl.replace(/\/+$/, '')}/chat/completions`;
  return {
    name: 'openai_compatible',
    model,
    async extract({ imageB64, prompt, schema }) {
      const res = await fetchFn(url, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'Authorization': `Bearer ${apiKey}` },
        body: JSON.stringify({
          model,
          response_format: { type: 'json_object' },
          messages: [{
            role: 'user',
            content: [
              {
                type: 'text',
                text: `${prompt}\n\nRespond with a single JSON object matching this schema:\n${
                  JSON.stringify(schema)
                }`,
              },
              { type: 'image_url', image_url: { url: `data:image/jpeg;base64,${imageB64}` } },
            ],
          }],
        }),
        signal: AbortSignal.timeout(TIMEOUT_MS),
      });
      if (!res.ok) {
        await res.body?.cancel();
        throw new Error(`openai_compatible HTTP ${res.status}`);
      }
      const data = await res.json();
      return {
        json: parseModelJson(data?.choices?.[0]?.message?.content),
        inputTokens: count(data?.usage?.prompt_tokens),
        outputTokens: count(data?.usage?.completion_tokens),
      };
    },
  };
}

/**
 * Converts Gemini's OpenAPI-subset schema (RESPONSE_SCHEMA) into standard JSON
 * Schema: lowercase types, and `nullable: true` becomes a `[type, "null"]` union.
 */
export function toJsonSchema(node: unknown): unknown {
  if (Array.isArray(node)) return node.map(toJsonSchema);
  if (node === null || typeof node !== 'object') return node;
  const src = node as Record<string, unknown>;
  const out: Record<string, unknown> = {};
  for (const [k, v] of Object.entries(src)) {
    if (k === 'nullable') continue;
    if (k === 'type' && typeof v === 'string') {
      const t = v.toLowerCase();
      out.type = src.nullable === true ? [t, 'null'] : t;
    } else if (k === 'properties' && v && typeof v === 'object') {
      out.properties = Object.fromEntries(
        Object.entries(v as Record<string, unknown>).map(([pk, pv]) => [pk, toJsonSchema(pv)]),
      );
    } else if (k === 'items') {
      out.items = toJsonSchema(v);
    } else {
      out[k] = v;
    }
  }
  return out;
}

const OPENROUTER_URL = 'https://openrouter.ai/api/v1/chat/completions';

// Bounds output spend per call; a 100-line receipt is well under this.
const OPENROUTER_MAX_TOKENS = 8192;

const REASONING_EFFORTS = ['none', 'low', 'medium', 'high', 'omit'] as const;

/**
 * Thinking tokens count against both the timeout and max_tokens, and some
 * models think at high effort unless told otherwise, so the default is 'none'.
 * 'omit' leaves the field out: with require_parameters, sending it to a model
 * without reasoning support would leave no route.
 */
type ReasoningEffort = typeof REASONING_EFFORTS[number];

function parseReasoningEffort(raw: string | undefined): ReasoningEffort {
  const value = raw?.trim() || 'none';
  const effort = REASONING_EFFORTS.find((e) => e === value);
  if (!effort) throw new Error(`AI_REASONING_EFFORT must be one of ${REASONING_EFFORTS.join(', ')}`);
  return effort;
}

/**
 * OpenRouter (OpenAI-style chat/completions). Routing is restricted to
 * upstream providers that neither store nor train on the request
 * (`data_collection: deny`) and that honour the JSON schema
 * (`require_parameters`); if no such route exists the call fails rather than
 * silently sending receipts somewhere less private.
 */
export function openRouterProvider(
  apiKey: string,
  model: string,
  fetchFn: FetchFn = fetch,
  reasoning: ReasoningEffort = 'none',
): AiProvider {
  return {
    name: 'openrouter',
    model,
    async extract({ imageB64, prompt, schema }) {
      const res = await fetchFn(OPENROUTER_URL, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'Authorization': `Bearer ${apiKey}` },
        body: JSON.stringify({
          model,
          max_tokens: OPENROUTER_MAX_TOKENS,
          ...(reasoning === 'omit' ? {} : { reasoning: { effort: reasoning } }),
          provider: { data_collection: 'deny', require_parameters: true },
          // strict:false — the schema has optional fields, which strict mode forbids.
          response_format: {
            type: 'json_schema',
            json_schema: { name: 'receipt', strict: false, schema: toJsonSchema(schema) },
          },
          messages: [{
            role: 'user',
            content: [
              { type: 'text', text: prompt },
              { type: 'image_url', image_url: { url: `data:image/jpeg;base64,${imageB64}` } },
            ],
          }],
        }),
        signal: AbortSignal.timeout(TIMEOUT_MS),
      });
      if (!res.ok) {
        await res.body?.cancel();
        throw new Error(`openrouter HTTP ${res.status}`);
      }
      const data = await res.json();
      // OpenRouter can report an upstream failure inside a 200 body.
      if (data?.error) {
        const code = typeof data.error.code === 'number' ? data.error.code : 'unknown';
        throw new Error(`openrouter error ${code}`);
      }
      return {
        json: parseModelJson(data?.choices?.[0]?.message?.content),
        inputTokens: count(data?.usage?.prompt_tokens),
        outputTokens: count(data?.usage?.completion_tokens),
      };
    },
  };
}

/**
 * Builds the provider from secrets. Throws when misconfigured so the function
 * refuses to serve instead of guessing a model or key.
 *   AI_PROVIDER = openrouter | gemini | openai_compatible
 *   AI_MODEL    (required, never hardcoded; for openrouter e.g. "google/<model>")
 *   openrouter:        OPENROUTER_API_KEY, AI_REASONING_EFFORT (optional)
 *   gemini:            GEMINI_API_KEY
 *   openai_compatible: AI_BASE_URL, AI_API_KEY
 *   AI_PROVIDER_LABEL  shown in the consent sheet (defaults: "OpenRouter", "Google Gemini";
 *                      required for openai_compatible)
 */
export function providerFromEnv(
  env: (k: string) => string | undefined = (k) => Deno.env.get(k),
  fetchFn: FetchFn = fetch,
): { provider: AiProvider; label: string } {
  const kind = env('AI_PROVIDER');
  const model = env('AI_MODEL');
  if (!model) throw new Error('AI_MODEL is not set');
  const label = env('AI_PROVIDER_LABEL');

  if (kind === 'openrouter') {
    const key = env('OPENROUTER_API_KEY');
    if (!key) throw new Error('OPENROUTER_API_KEY is not set');
    const reasoning = parseReasoningEffort(env('AI_REASONING_EFFORT'));
    return {
      provider: openRouterProvider(key, model, fetchFn, reasoning),
      label: label || 'OpenRouter',
    };
  }
  if (kind === 'gemini') {
    const key = env('GEMINI_API_KEY');
    if (!key) throw new Error('GEMINI_API_KEY is not set');
    return { provider: geminiProvider(key, model), label: label || 'Google Gemini' };
  }
  if (kind === 'openai_compatible') {
    const baseUrl = env('AI_BASE_URL');
    const key = env('AI_API_KEY');
    if (!baseUrl || !key) throw new Error('AI_BASE_URL / AI_API_KEY is not set');
    if (!label) throw new Error('AI_PROVIDER_LABEL is required for openai_compatible');
    return { provider: openAiCompatibleProvider(baseUrl, key, model), label };
  }
  throw new Error(`AI_PROVIDER must be "openrouter", "gemini" or "openai_compatible"`);
}

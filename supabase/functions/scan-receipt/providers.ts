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
 * Builds the provider from secrets. Throws when misconfigured so the function
 * refuses to serve instead of guessing a model or key.
 *   AI_PROVIDER = gemini | openai_compatible
 *   AI_MODEL    (required, never hardcoded)
 *   gemini:            GEMINI_API_KEY
 *   openai_compatible: AI_BASE_URL, AI_API_KEY
 *   AI_PROVIDER_LABEL  shown in the consent sheet (default "Google Gemini" for gemini; required otherwise)
 */
export function providerFromEnv(
  env: (k: string) => string | undefined = (k) => Deno.env.get(k),
): { provider: AiProvider; label: string } {
  const kind = env('AI_PROVIDER');
  const model = env('AI_MODEL');
  if (!model) throw new Error('AI_MODEL is not set');
  const label = env('AI_PROVIDER_LABEL');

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
  throw new Error(`AI_PROVIDER must be "gemini" or "openai_compatible"`);
}

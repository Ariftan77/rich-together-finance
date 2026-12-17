// =============================================================================
// AI output schema for scan-receipt (spec §8) and its server-side validation.
// =============================================================================
// RESPONSE_SCHEMA uses Gemini's OpenAPI-subset form. The app does the precise
// money parsing (receipt_parsing.dart handles "28.900" etc.); the server only
// rejects output that cannot possibly be a receipt and drops malformed lines.
// =============================================================================

export const RESPONSE_SCHEMA = {
  type: 'OBJECT',
  properties: {
    store_name: { type: 'STRING', nullable: true },
    date: { type: 'STRING', nullable: true, description: 'Receipt date, YYYY-MM-DD' },
    currency: { type: 'STRING', description: 'ISO 4217 code, e.g. IDR, SGD' },
    total: { type: 'NUMBER', nullable: true },
    subtotal: { type: 'NUMBER', nullable: true },
    tax: { type: 'NUMBER', nullable: true },
    discount_total: { type: 'NUMBER', nullable: true },
    title_suggestion: { type: 'STRING' },
    title_is_existing: { type: 'BOOLEAN' },
    category: {
      type: 'OBJECT',
      properties: {
        existing_id: { type: 'NUMBER', nullable: true },
        new_name: { type: 'STRING', nullable: true },
        new_parent_id: { type: 'NUMBER', nullable: true },
      },
    },
    items: {
      type: 'ARRAY',
      items: {
        type: 'OBJECT',
        properties: {
          raw_text: { type: 'STRING' },
          name: { type: 'STRING' },
          name_is_existing: { type: 'BOOLEAN' },
          quantity: { type: 'NUMBER' },
          unit: { type: 'STRING', nullable: true },
          unit_price: { type: 'NUMBER' },
          line_total: { type: 'NUMBER' },
        },
        required: ['raw_text', 'name', 'quantity', 'line_total'],
      },
    },
  },
  required: ['currency', 'total', 'title_suggestion', 'title_is_existing', 'category', 'items'],
} as const;

// Numbers may arrive as strings from OpenAI-compatible providers; the app
// parses them, so they pass through unchanged.
type Num = number | string;

export interface AiItem {
  raw_text?: string;
  name?: string;
  name_is_existing?: boolean;
  quantity?: Num;
  unit?: string | null;
  unit_price?: Num;
  line_total?: Num;
}

export interface AiOutput {
  store_name?: string | null;
  date?: string | null;
  currency?: string | null;
  total?: Num | null;
  subtotal?: Num | null;
  tax?: Num | null;
  discount_total?: Num | null;
  title_suggestion?: string | null;
  title_is_existing?: boolean;
  category?: { existing_id?: Num | null; new_name?: string | null; new_parent_id?: Num | null };
  items: AiItem[];
}

const MAX_ITEMS = 200;
const MAX_TEXT = 300;

function isObj(x: unknown): x is Record<string, unknown> {
  return typeof x === 'object' && x !== null && !Array.isArray(x);
}

function str(x: unknown): string | undefined {
  if (typeof x !== 'string') return undefined;
  const t = x.trim();
  return t.length === 0 ? undefined : t.slice(0, MAX_TEXT);
}

function num(x: unknown): Num | undefined {
  if (typeof x === 'number') return Number.isFinite(x) ? x : undefined;
  if (typeof x === 'string' && /\d/.test(x) && x.length <= 40) return x.trim();
  return undefined;
}

function bool(x: unknown): boolean | undefined {
  return typeof x === 'boolean' ? x : undefined;
}

function item(x: unknown): AiItem | null {
  if (!isObj(x)) return null;
  const name = str(x.name);
  const rawText = str(x.raw_text);
  if (!name && !rawText) return null;
  const lineTotal = num(x.line_total);
  const unitPrice = num(x.unit_price);
  if (lineTotal === undefined && unitPrice === undefined) return null;
  return {
    raw_text: rawText,
    name,
    name_is_existing: bool(x.name_is_existing),
    quantity: num(x.quantity),
    unit: str(x.unit) ?? null,
    unit_price: unitPrice,
    line_total: lineTotal,
  };
}

/**
 * Returns a cleaned copy holding only known fields, or null when the output
 * has neither a usable line nor a numeric total (→ `unreadable`).
 */
export function validateAiOutput(x: unknown): AiOutput | null {
  if (!isObj(x)) return null;
  const items = Array.isArray(x.items)
    ? x.items.slice(0, MAX_ITEMS).map(item).filter((i): i is AiItem => i !== null)
    : [];
  const total = num(x.total);
  if (items.length === 0 && total === undefined) return null;

  const cat = isObj(x.category) ? x.category : {};
  return {
    store_name: str(x.store_name) ?? null,
    date: str(x.date) ?? null,
    currency: str(x.currency) ?? null,
    total: total ?? null,
    subtotal: num(x.subtotal) ?? null,
    tax: num(x.tax) ?? null,
    discount_total: num(x.discount_total) ?? null,
    title_suggestion: str(x.title_suggestion) ?? null,
    title_is_existing: bool(x.title_is_existing) ?? false,
    category: {
      existing_id: num(cat.existing_id) ?? null,
      new_name: str(cat.new_name) ?? null,
      new_parent_id: num(cat.new_parent_id) ?? null,
    },
    items,
  };
}

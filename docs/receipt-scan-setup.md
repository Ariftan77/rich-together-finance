# Receipt scan: your to-do list

Do these in order. Tick each box as you go.

---

## Part 1: Set up (once)

### OpenRouter

- [ ] **1. Create a key.** openrouter.ai → **Keys** → **Create key**. Name it `scan-receipt`.
      Set a **credit limit** on the key (e.g. $10). This is your hard spend ceiling.
- [ ] **2. Check privacy.** openrouter.ai → **Settings → Privacy**: training on prompts must be **off**.
- [ ] **3. Pick the model.** openrouter.ai/models → filter **image input** + **structured outputs** →
      copy the id exactly (currently `deepseek/deepseek-v4.1-flash-1214`).

### Supabase

- [ ] **4. Create the table.** Dashboard → **SQL Editor** → paste and run
      `supabase/migrations/20261215_scan_usage.sql`.
      Run **only this file**. Don't use `supabase db push`.
- [ ] **5. Set the secrets.** Dashboard → Edge Functions → Secrets, or from the project folder:

  ```
  supabase secrets set AI_PROVIDER=openrouter
  supabase secrets set OPENROUTER_API_KEY=<key from step 1>
  supabase secrets set AI_MODEL=deepseek/deepseek-v4.1-flash-1214
  supabase secrets set AI_PROVIDER_LABEL="OpenRouter (DeepSeek)"
  supabase secrets set SCAN_GLOBAL_MONTHLY_CAP=3000
  supabase secrets set SCAN_GLOBAL_DAILY_CAP=300
  ```

  Optional: `AI_REASONING_EFFORT` (default `none`). Try `low` if items are misread; higher values
  risk timeouts on long receipts. For a model without reasoning support, set it to `omit`.

  The label is what users agree to in the consent sheet. If you change it later, everyone sees
  the consent sheet again.
- [ ] **6. Deploy.** `supabase functions deploy scan-receipt`

---

## Part 2: Test

- [ ] **7. Turn the feature on.** Firebase Console → Remote Config → `receipt_scan_enabled` = `true` → Publish.
      Safe now because no store build has this feature yet. After release, use a condition
      that matches only your device.
- [ ] **8. Use a real premium account.** A store purchase (sandbox / test track) or a redeemed voucher.
      Setting `premium_type` by hand does **not** work: the server ignores it.
- [ ] **9. Scan on a real phone** (one iPhone + one cheap Android):
  - [ ] a short receipt
  - [ ] a long supermarket receipt (30+ lines)
  - [ ] a receipt with discounts: the unit price must be what you paid
  - [ ] a blurry photo: should say it couldn't read it, not crash
  - [ ] a receipt in a different currency from the wallet: saving must be blocked
  - [ ] the same item on two different days: check the price chart
- [ ] **10. Check the server side.**
  - [ ] Supabase → Table editor → `scan_usage`: one row per scan, outcome `success`, tokens not zero
  - [ ] openrouter.ai → **Activity**: note the cost per scan
- [ ] **11. Check the look.** Consent sheet, review screen, items screen, in English + Indonesian,
      and Default / Dark / Light / System themes.

**If every scan says "try again later":** OpenRouter found no private route for that model.
If the model has no reasoning support, set `AI_REASONING_EFFORT=omit`. Otherwise pick another
model in step 3 and update `AI_MODEL`. Don't remove the privacy setting.

---

## Part 3: Before public release

- [ ] **12. Count paying users the server can't recognise.** These are users with premium only on the `users` row,
      with no store receipt or voucher. They would see an upsell instead of the scan button.
- [ ] **13. Update privacy disclosures.** Receipt photos now go to OpenRouter and the companies it routes to for hosting the DeepSeek model. Update:
  - [ ] privacy policy
  - [ ] App Store privacy labels
  - [ ] Play Store Data safety form
- [ ] **14. Release.** Ship the build with `receipt_scan_enabled` **off**, then turn it on.

---

## Later: switch AI provider

No app update needed. Change the secrets:

- **Another OpenRouter model:** change `AI_MODEL`.
- **Gemini directly:** `AI_PROVIDER=gemini` + `GEMINI_API_KEY`.
- **Any OpenAI-style API:** `AI_PROVIDER=openai_compatible` + `AI_BASE_URL` + `AI_API_KEY`.

Always update `AI_PROVIDER_LABEL` to match. Users see the consent sheet again.

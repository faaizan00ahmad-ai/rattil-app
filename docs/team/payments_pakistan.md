# Taking donations in Pakistan (PKR)

Written 23 Dec 2026 for the donations v2 work. It covers which Pakistani gateway Rattil uses, how payments are wired, and what the owner must do to go live.

## Why a second gateway

Stripe does not onboard merchants based in Pakistan and does not offer JazzCash, Easypaisa or Raast. A donor in Pakistan who wants to pay in rupees, with a local card, a wallet or a bank transfer, needs a Pakistani payment gateway. Stripe stays as it is for GBP, EUR, USD and CAD.

## How sure these facts are

This session could not open the providers' own documentation sites: the network blocked them. The facts below come from search-result snippets of the providers' public pages, their published plugins and SDKs, and news coverage.

- **Seen:** the fact appeared in the provider's own pages or official SDK listings, as shown in search results.
- **To confirm with the provider:** anything not seen there. That includes every fee, settlement time and onboarding document that was not published.

Ask the provider to confirm every row before signing.

## Options compared

| | Safepay | PayFast (APPS) | JazzCash Online Payment Gateway | Easypaisa (merchant gateway) | HBL / UBL (Cybersource) | Raast (State Bank of Pakistan) |
|---|---|---|---|---|---|---|
| What it is | Payment gateway / aggregator | Payment aggregator | Mobilink Microfinance Bank wallet with a merchant gateway | Telenor Microfinance Bank wallet with a merchant gateway | Bank card acquiring through Cybersource hosted pages | The national instant payment system. It is a rail, not a gateway: you reach it through a bank or an aggregator. |
| Cards (Visa / Mastercard / UnionPay) | Yes (seen) | Yes (seen) | Yes, through its gateway (to confirm) | To confirm | Yes (bank's core product) | No |
| JazzCash wallet | To confirm (an older help page lists Easypaisa and Abhi) | Yes (seen in aggregator listings) | Yes | No | No | Through Raast, wallets can pay (to confirm per bank) |
| Easypaisa wallet | Yes (seen, older help page) | Yes (seen) | No | Yes | No | As for JazzCash |
| Bank transfer / Raast | Raast: yes (seen: Safepay's Shopify app for Raast) | Raast QR: yes (seen: news, Dec 2026) | Raast QR: yes (seen: comparison page) | To confirm | No | Yes; it is Raast |
| Recurring / subscriptions | Has subscription plans (seen). Not confirmed for wallets or Raast, or for PKR donations. | To confirm | To confirm (wallets are usually one-off) | To confirm | Tokenised card recurring is possible through Cybersource (to confirm with the bank) | No (push payments only) |
| Settlement | To confirm | To confirm | To the merchant's account (timing to confirm) | To confirm | To the merchant's account at that bank | Instant between accounts |
| Fees | One third-party comparison says about 1.5% on wallets and Raast. Treat as to confirm. | To confirm | One third-party comparison says 0.25% including FED on Raast QR. Treat as to confirm. | To confirm | Bank negotiated (to confirm) | Set by the bank or aggregator |
| Onboarding | Pakistani business registration, NTN and a bank account in Pakistan are expected (to confirm the exact list) | As Safepay (to confirm) | As Safepay, plus a JazzCash merchant agreement (to confirm) | As JazzCash (to confirm) | A business account with the bank and its card-acquiring agreement | Through your bank |
| API style | REST: create a payment session ("tracker") on the server, send the donor to Safepay's hosted checkout, receive a signed webhook (X-SFPY-SIGNATURE). A status (reporter) API exists. Official Node, PHP and .NET SDKs. | Token, then a hosted checkout page posted as a form, then IPN (seen in community packages, not official docs) | Hosted page posted as an HTML form with a secure hash, then IPN (to confirm) | Hosted page posted as a form, then IPN (to confirm) | Cybersource Secure Acceptance: a form post with signed fields | No merchant API of its own |
| Sandbox | Yes: free sandbox, with separate sandbox and production dashboards and keys (seen) | Yes (to confirm access) | Yes (to confirm access) | Yes (to confirm access) | Test environment via the bank | Not applicable |

## Recommendation: Safepay

Safepay is the one that fits Rattil's backend best:

1. **API-first, with a redirect.** The server makes a payment session and gets back a URL to send the donor to. Supabase Edge Functions cannot serve the HTML forms that the form-post gateways (JazzCash, Easypaisa, Cybersource, PayFast) need: Supabase shows HTML from functions as plain text on its own domain. So those would need a separate web host.
2. **Signed webhooks plus a status API.** Rattil checks the signature and then asks Safepay again for the state and amount, so a forged or replayed call cannot mark a gift paid.
3. **Cards, Easypaisa and Raast in one checkout.** Wallets and bank transfer are what most Pakistani donors use.
4. **A free sandbox with its own keys,** so the whole flow can be tested before any real money moves.

If Safepay will not onboard the academy, PayFast is the fallback. It is widely used and has Raast QR, but it needs a small hosted page for its form post.

**Recurring:** Safepay's subscriptions are not confirmed for PKR donations by wallet or Raast. So **PKR gifts are one-off only** for now. The Donate page says "Monthly gifts in PKR are not available yet." The database refuses a monthly PKR gift, and so does the gateway code. Revisit once Safepay confirms subscriptions for donations.

## How it is built

- **One gateway per currency.** PKR goes to Safepay (`gateway = 'pk'`); GBP, EUR, USD and CAD go to Stripe. `start_donation` sets the gateway on the gift and checks that it is switched on, that the fund takes that currency and gateway, and the PKR limits (Rs 100 to Rs 1,000,000).
- **Routing by country.** By default, donors in Pakistan start in PKR with Safepay and everyone else starts with Stripe. In Admin → Donations → Settings → Routing by country, the Admin can send a country to the other gateway. For example, Pakistan can go to Stripe in USD while Safepay is not live yet. If a gateway is off, the page falls back to the other one.
- **Edge functions** (`supabase/functions`):
  - `_shared/payment_gateway.ts`: the gateway interface (make a checkout, verify a webhook) and the routing rules.
  - `_shared/gateways/stripe.ts`: Stripe's Checkout, unchanged. `stripe-webhook` is unchanged too.
  - `_shared/gateways/safepay.ts`: every Safepay-specific path, field and header, in one file.
  - `create-donation`: makes the gift as the caller, then opens the right gateway's checkout.
  - `pk-webhook`: checks the signature, asks Safepay for the tracker's state and amount, then records the result through `gateway_donation_result` (service role only). Repeats are ignored, and an amount different from the gift is never marked paid.
  - `payment-status`: shows the Admin whether each secret is set, never its value. It also runs "Test connection".
  - `stop-monthly-gift`: also lets the Admin stop any monthly gift.
- **Tests:**
  - Deno: `_shared/*_test.ts`, `_shared/gateways/*_test.ts`, `pk-webhook/handler_test.ts` and `payment-status/status_test.ts`. They cover signature checks for both gateways with fake payloads, routing, the hosted-checkout request, and not trusting the webhook body.
  - SQL: `supabase/tests/donations_v2_check.sql`.
- **Keys** are never in files, the database or the app. They are Supabase function secrets.

### Safepay details to confirm in the sandbox

These follow Safepay's public samples and SDK listings; check each one on the first sandbox run and change `_shared/gateways/safepay.ts` if Safepay differs:

1. Creating a payment: `POST {base}/order/v1/init` with `{ client, amount, currency: "PKR", environment }`. The amount is in rupees, not paisa. The tracker comes back in `data.token`.
2. The checkout URL: `{base}/components?env=…&beacon=<tracker>&source=custom&order_id=…&redirect_url=…&cancel_url=…`.
3. The webhook signature: header `X-SFPY-SIGNATURE`, an HMAC-SHA256 (hex) of the raw request body with the webhook shared secret. One older plugin signs the tracker only. If so, change `verifyWebhook` to sign the tracker instead.
4. The status check: `GET {base}/reporter/api/v1/payments/<tracker>` with the header `X-SFPY-MERCHANT-SECRET`. Check the state names; `mapSafepayStatus` lists the ones handled.
5. Sandbox base `https://sandbox.api.getsafepay.com`, production base `https://api.getsafepay.com`. They are chosen by the Admin's Test / Live switch.

## Owner checklist to go live

### 1. Supabase

- Authentication → Sign In / Providers → turn on **Anonymous sign-ins**. Guests need this to give without an account. Keep CAPTCHA or rate limits on, as Supabase suggests.
- Run the new migrations, or the rebuilt `dist/rattil_database.sql` for a new project.
- Deploy the functions:
  ```
  supabase functions deploy create-donation pk-webhook payment-status stop-monthly-gift
  ```
  `pk-webhook` is set to `verify_jwt = false` in `config.toml`, because Safepay calls it without a Supabase login and the function checks Safepay's signature instead.

### 2. Safepay merchant account

1. Sign up at Safepay and open the **sandbox** dashboard first.
2. In the production application, give the business details Safepay asks for. Expect business registration (SECP or a partnership or sole-proprietor registration), an NTN, the CNIC of the signatory, and a business bank account in Pakistan, where settlement goes. Safepay confirms the exact list.
3. Developer page: copy the **API key (public)**, the **secret key** and the **webhook shared secret**.
4. Register the webhook URL (the Admin's Payment settings page shows it too):
   ```
   https://<project-ref>.supabase.co/functions/v1/pk-webhook
   ```

### 3. Secrets

Set the sandbox values first. Never put them in a file:

```
supabase secrets set PK_GATEWAY_MERCHANT_ID=<Safepay API key>
supabase secrets set PK_GATEWAY_SECRET=<Safepay secret key>
supabase secrets set PK_GATEWAY_WEBHOOK_SECRET=<Safepay webhook shared secret>
```

Stripe already uses `STRIPE_SECRET_KEY` and `STRIPE_WEBHOOK_SECRET`. Do not upgrade the `stripe` package past 17.7.0 (B-095).

### 4. Test in the sandbox

1. Admin → Donations → Settings → Payment settings:
   - Safepay should show "Key set ✓".
   - Leave it on **Test**, turn it **on**, and press **Test connection**. It makes a Rs 1 test checkout that is never paid.
2. Open the Donate page with a Pakistani phone region, or route your own country to Safepay. Give Rs 100 with Safepay's sandbox card or wallet.
3. Check the result:
   - The thank-you page shows the receipt after **Check again**.
   - Admin → Donations → Gifts shows it as Paid through Safepay (Pakistan).
4. Check the five details in "Safepay details to confirm" above.

### 5. Go live

- Replace the three secrets with the production keys.
- Register the same webhook URL in the production dashboard.
- Switch Safepay to **Live** in Payment settings.
- Give one small real gift and refund it from the Safepay dashboard. Its refund shows as Refunded in Admin → Gifts.

## Left for later

- Monthly gifts in PKR, once Safepay confirms subscriptions for donations by wallet or Raast.
- Refunds are issued in the gateway's dashboard. The app only shows what the gateway reports.
- If Safepay is not available to the academy, add a `payfast.ts` gateway behind the same interface. It needs a small hosted page for the form post.

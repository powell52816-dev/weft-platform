# WEFTLINE commercial pilot

The public entry page is `/marketplace`; `/` redirects there. The former visual demo is kept separately as `previous-dashboard-demo.html` and is not the commercial entry point. The marketplace has Chinese, German and English controls and is a PWA.

## What this release supports

- A buyer or supplier can submit a company application with its own email and password.
- Supabase email verification runs before account review. New accounts remain pending until WEFTLINE activates the right role. This prevents a public signup from opening other companies' quote data.
- Approved buyers can publish demand, quantity, target date, specs and optional target price.
- Approved suppliers can publish products, MOQ, price range, capacity and production/reorder lead times. A supplier must upload a real product photo before publishing.
- Suppliers can answer open buyer demands. Buyers can create a shared trade request from a supplier response. The parties can update sampling, production and shipment milestones.
- AI matching ranks buyer/supplier opportunities and highlights MOQ, specification, delivery and reorder questions. It sends price bands and the relevant product/demand details only after the user checks the consent box. It does not send account names, contact details, email addresses or photos.

## Apply database changes

1. In `weft-staging` SQL Editor, keep the already applied first-supplier and multisupplier migrations in place.
2. Run `supabase-commercial-mvp.sql` once. It adds company applications, demand, supply, responses, trade records, role-based policies and a private photo bucket.
3. In Authentication settings, enable email signup and email confirmation. Add the deployed marketplace URL to the redirect URL allowlist. Use the same host users will open.

## Review and activate a company

Applications appear in `pilot_registration_applications`. Verify that the applicant represents the company, then use SQL Editor.

For a buyer, replace the application UUID:

```sql
update public.pilot_registration_applications
set application_status='approved',reviewed_at=now()
where id='APPLICATION_UUID';

update public.pilot_members
set active=true
where user_id=(select user_id from public.pilot_registration_applications where id='APPLICATION_UUID');
```

For a supplier, first choose a unique supplier code such as `SUP-0004`, create the supplier row, then activate the account:

```sql
insert into public.pilot_suppliers(supplier_code,company_name,legal_entity,profile_note,profile_claims,location_note)
select 'SUP-0004',company_name,company_name,'Company application submitted; details pending verification.','Self-reported; verification pending.',country
from public.pilot_registration_applications where id='APPLICATION_UUID'
on conflict(supplier_code) do nothing;

update public.pilot_members
set active=true,supplier_code='SUP-0004'
where user_id=(select user_id from public.pilot_registration_applications where id='APPLICATION_UUID');

update public.pilot_registration_applications
set application_status='approved',reviewed_at=now()
where id='APPLICATION_UUID';
```

The account can then sign in using the same address it registered with. Do not copy passwords or service-role credentials into the app or GitHub.

## Enable AI matching

The Edge Function is `supabase/functions/weft-assistant/index.ts` and keeps OpenAI credentials on the server. Add `OPENAI_API_KEY` under Supabase **Edge Function Secrets**, then deploy `weft-assistant` to project `ygffqdsbepnpjfhddplm`. Optionally set `WEFT_OPENAI_MODEL`; the code currently defaults to `gpt-6.3-astra`. The browser never receives the OpenAI key. AI use also needs an OpenAI API project with billing enabled.

## Go live with real companies

1. Deploy the site to Vercel and set the final HTTPS domain in Supabase Auth redirect URLs.
2. Apply the commercial database migration and deploy the AI function after its key is stored.
3. Register and approve the first buyer and supplier companies. Give each side the same marketplace URL; no account or password needs to be shared in chat.
4. Ask each supplier to upload only photos it owns or is authorized to use. The app does not generate or insert product photos.
5. Confirm the first quote, currency, MOQ, delivery term and compliance documents before the buyer starts a trade request.

The pilot records bilateral trade requests and milestones. It does not process payments or replace the parties' signed purchase order, invoice, bank/payment terms or customs/compliance documents.

## Configure platform pricing

Apply `supabase-platform-pricing.sql` after `supabase-commercial-mvp.sql`. The default markup and incentive are both 0%, so the buyer price stays equal to the supplier quote until a WEFTLINE administrator changes the rule.

Mark an approved WEFTLINE operator as an administrator in Supabase SQL Editor:

```sql
update public.pilot_members
set is_platform_admin = true
where contact_email = 'operator-company-email@example.com';
```

The operator then sees **Platform pricing and conversion incentive** in the marketplace. Base markup can be 0–30%; the deal incentive can return 0–100% of that markup to the buyer. For example, a €10 supplier quote, 12% markup and 25% incentive produces a €10.90 buyer price and €0.90 recorded platform fee per piece. The supplier retains the €10 quote. The rule is fixed into each new trade request; existing requests keep their original price. Fee summaries stay separated by currency. The dashboard records order-based projected fees; it does not collect money.


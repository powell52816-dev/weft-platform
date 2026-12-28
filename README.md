# WEFTLINE marketplace

WEFTLINE is a B2B apparel sourcing marketplace for European buyers and Chinese suppliers, designed around small first orders and fast repeat orders.

## Pages

- `/marketplace` — self-service company applications, approved buyer/supplier workspaces, demand/supply posts, real photo uploads, supplier responses, trade milestones and AI-assisted matching.
- `/pilot` — earlier invitation-only quote pilot.
- `/previous-dashboard-demo.html` — archived visual demonstration, not the commercial entry point.

## Stack

- Static PWA: HTML, CSS and browser JavaScript.
- Supabase Auth, Postgres RLS and private Storage for user-generated photos.
- Supabase Edge Function `weft-assistant` calls OpenAI Responses API server-side. The OpenAI API key must be stored as a Supabase secret.
- Vercel serves the static app.

## Configuration

The public Supabase project URL and publishable key are in `pilot-config.js`; the key is intended for browser use and database policies still enforce access. Never put a Supabase secret/service-role key or OpenAI key in any browser file.

Apply `supabase-commercial-mvp.sql` in the existing `weft-staging` project after the two current pilot migrations, then apply `supabase-platform-pricing.sql`. Follow `PILOT_SETUP.md` to enable email confirmation, approve company applications, configure the WEFTLINE pricing administrator, deploy the Edge Function and connect the live domain.

## Local preview

Run `node preview-server.js` and open `http://127.0.0.1:8765/marketplace`.

## Business data

Supplier quotes are commercially sensitive and remain in Supabase behind RLS. Quote-bearing SQL seed files are not part of this public app release. The AI matching function receives anonymized demand/supply details and price bands only after an in-app consent action; it excludes contact details, account email addresses and photos.


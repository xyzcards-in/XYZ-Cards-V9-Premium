# XYZ Cards V9 Premium

A QR-powered restaurant menu and direct-ordering platform. This package refreshes the complete frontend presentation while retaining the supplied Supabase-backed application workflows and database assets.

## What is included

- Premium public product landing page, authentication screens, restaurant workspace, super-admin workspace, customer QR menu, and print-ready QR management.
- Light and dark appearance with semantic color tokens and readable component states.
- Responsive navigation, dashboard cards, analytics presentation, forms, tables, dialogs, status indicators, and customer ordering components.
- Existing Supabase Authentication, PostgreSQL schema and migrations, RLS policies, Edge Functions, order lifecycle, waiter calls, realtime updates, QR tokens and dynamic destinations, and Pay at Counter flow.
- Existing source architecture and runtime dependencies; no new runtime dependencies were introduced.

## Project layout

- `src/` — React, TypeScript, and Vite application
- `src/App.tsx` — existing application routes and workflows
- `src/styles.css` — V9 Premium design system
- `src/lib/` — Supabase client and shared types
- `supabase/schema.sql` — base database schema
- `supabase/migrations/` — existing database migrations (preserved)
- `supabase/functions/` — existing Edge Functions (preserved)
- `public/notification.wav` — order and waiter notification sound
- `.env.example` — frontend-safe environment template
- `vercel.json` — SPA route rewrite

## Requirements

- Node.js 20+
- npm
- A Supabase project for production functionality
- Supabase CLI for database migrations and Edge Function deployment

## Run locally

```bash
cp .env.example .env
# Set VITE_SUPABASE_URL and VITE_SUPABASE_PUBLISHABLE_KEY in .env
npm install
npm run dev
```

Open the URL printed by Vite, normally `http://localhost:5173`.

Without Supabase credentials, the app uses local preview data. Preview data is stored in the browser and is not production authentication or secure multi-user storage. Preview Super Admin login: `superadmin@xyzcards.demo` / `Admin@123`. Never deploy preview mode or use these demo credentials in production.

## Supabase configuration

Create a Supabase project. In Project Settings → API, copy the Project URL and Publishable key (or legacy public anon key). Add them to `.env`:

```env
VITE_SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co
VITE_SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLIC_PUBLISHABLE_KEY
```

These are public browser credentials. Never put a service-role key, secret key, or privileged database credential in a `VITE_` variable or frontend source.

### Database

For a new Supabase project, run `supabase/schema.sql` and then apply the included migrations in timestamp order. For an existing project, first check which migrations have already been applied and apply only the missing ones. In particular, the dynamic QR destination migration must be present before using editable custom QR destinations.

CLI workflow:

```bash
supabase login
supabase link --project-ref YOUR_PROJECT_REF
supabase db push
```

### Edge Functions

Deploy the existing functions:

```bash
supabase functions deploy owner-signup
supabase functions deploy create-order
supabase functions deploy call-waiter
```

The Supabase Edge Function runtime receives its server-side environment. Do not copy the service-role key into the frontend `.env` file.

### Super Admin bootstrap

Create the intended admin user in Supabase Authentication, then run the project's existing `public.make_super_admin('YOUR_ADMIN_EMAIL')` bootstrap function in the SQL Editor. Only bootstrap an account you control.

### Auth and hosting

Configure Supabase Authentication URL settings with your local and production frontend origins. Enable email/password authentication. For Vercel, set `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_KEY`, use `npm run build`, and publish the `dist` directory. The included rewrite sends SPA routes to `index.html`.

## Termux (Android)

```bash
pkg update && pkg upgrade -y
pkg install nodejs-lts git unzip -y
termux-setup-storage
cd ~/storage/downloads
unzip XYZ-Cards-V9-Premium.zip
cd XYZ-Cards-V9-Premium
cp .env.example .env
nano .env
npm install
npm run dev -- --host 0.0.0.0
```

Open `http://127.0.0.1:5173` in the phone browser. Keep Termux running while using the development server.

## Preserved workflows

- Owner signup and password-based Supabase authentication
- Super Admin restaurant account overview and management
- Restaurant menu item creation, editing, availability and visibility controls
- Restaurant orders and permitted order status transitions
- Customer menu browsing, cart, checkout and Pay at Counter order submission
- Call Waiter requests and realtime owner notifications with sound
- Table QR token creation, printing, editing, unlinking and relinking
- Dynamic QR destination URL mapping without changing the printed token
- Daily, weekly and monthly analytics based on the existing order data

## Verification status

The uploaded source was inspected and the frontend styling and landing route were updated. Dependency installation timed out in the build environment. Consequently, TypeScript checking, production build, browser visual QA, mobile device testing, and live Supabase end-to-end tests were not completed. Backend source files and migrations were retained; live backend compatibility still needs verification against the target Supabase project.

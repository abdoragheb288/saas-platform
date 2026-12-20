# Saas Platform — multi-tenant ERP for restaurants, cafés and retail

An Arabic-first (RTL) multi-tenant business platform: one deployment, many tenants, each with its own
users, catalogue, stock and books. Built with Flutter for the web app and Supabase (Postgres + Row
Level Security) for the backend.

نظام إدارة أعمال متعدد المستأجرين (multi-tenant) بواجهة عربية من اليمين لليسار: مطاعم، كافيهات،
وتجزئة (ملابس، عطور، سوبر ماركت). كل مستأجر معزول على مستوى قاعدة البيانات.

> **Status: early / preview.** The schema, the authorisation tests and the app are built and run
> locally, but this is not production-hardened software. Plan prices and limits in the migrations
> are provisional test values. Read [Status and limitations](#status-and-limitations) before relying
> on it.

## What it does

**Tenancy and access**
- Tenants, plans and subscriptions; owner / staff roles with per-module permissions.
- Postgres Row Level Security on every tenant table, plus an immutable audit log.
- Owner bootstrap through `platform_config`, staff invitations through an Edge Function.
- Staff PIN sign-in for shared devices (till / counter).

**Selling**
- Orders with a fulfilment flow (new → preparing → ready → served / cancelled) and payment recorded
  separately from fulfilment. Payment **records** money taken outside the app (cash drawer, card
  terminal); nothing is charged by the software.
- Cashier session and a daily report; day boundaries fixed to Cairo time by the server.
- Client idempotency key on order creation, so a retry or double tap returns the first order.
- Price lists and promotions, variants, modifiers, bundles and exchanges, tips and tabs, credit
  accounts for customers.

**Stock and cost**
- Catalogue: categories → products → variants; raw materials in g/ml/piece with a stock ledger.
- Recipes per product, with deduction when an order starts preparation and a hard stop when a
  material is short.
- Purchases, transfers between branches, batches, stock counts, expenses, and per-product costing.

**Vertical packs**
- Restaurant, café, clothing, perfume and supermarket packs, each adding its own screens and rules on
  top of the core.

**Offline**
- A local write queue so a till keeps taking orders when the connection drops.

## Architecture

```
app/                     Flutter web app (Arabic RTL): owner console, POS, stock, reports
supabase/migrations/     SQL schema, RLS policies and RPCs, numbered up/down pairs
supabase/functions/      Edge Functions (staff invitations, staff admin)
tests/                   Node test harness: runs the migrations on a throwaway Postgres
                         and asserts authorisation and tenant isolation
scripts/setup.sh         One-shot local setup: deps, tests, analyse, widget tests
site/                    Static demo pages used for previews
docs/                    Architecture notes and verification runs
```

Data model and access rules live in SQL, not in the client: the app calls RPCs, and RLS decides what
each caller may see. Tenant isolation is tested from a real Postgres, not mocked.

## Getting started

Prerequisites: Flutter 3.50.1 (stable) and Node 22.

```bash
# installs dependencies, runs the authorisation tests on a throwaway Postgres,
# regenerates web icons, then runs flutter pub get / analyze / test
./scripts/setup.sh
```

Expected result from the test harness: `19 test groups passed`.

Then create a Supabase project and apply the migrations in order:

```bash
psql "$DATABASE_URL" -f supabase/migrations/0001_foundation.sql
# ... continue in numeric order
```

Set the owner, then sign up with that email (the app claims the owner role on first sign-in; any
other account is refused):

```sql
update public.platform_config set owner_email = 'you@example.com';
```

Run the web app against your project:

```bash
cd app
flutter run -d chrome \
  --dart-define=SUPABASE_URL=https://YOUR-PROJECT.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR-PUBLISHABLE-KEY
```

Without those defines the app refuses to start (fail closed). `--dart-define=DEMO=true` starts an
in-memory preview with an orange banner: it is a preview only and **not** a security boundary.

Build for release:

```bash
flutter build web --release \
  --dart-define=SUPABASE_URL=... \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=...
```

## Configuration

| Variable | Where | Notes |
| --- | --- | --- |
| `SUPABASE_URL` | `--dart-define` at build time | Project URL. Not a secret. |
| `SUPABASE_PUBLISHABLE_KEY` | `--dart-define` at build time | The anon/publishable key. Safe to ship to browsers **only** because RLS is enforced; never put a service-role key in the app. |
| `SUPABASE_SERVICE_ROLE_KEY` | Supabase Edge Function secrets | Server-side only. Read with `Deno.env.get(...)` inside `supabase/functions/*`. Never in the repo, never in the client. |
| `DATABASE_URL` | your shell | For applying migrations locally. Not committed. |

Copy `.env.example` if you prefer a file; `.env` is ignored by git.

## Status and limitations

- Early preview. Expect gaps; the schema is still moving (migrations are numbered and additive).
- Payments are recorded, not processed. Refunds are not implemented; a paid order cannot be cancelled.
- The staff invitation Edge Function is a draft and has not been run against a real Supabase project.
  Until it is deployed, an invite only stores the email address.
- Recipe deduction and stock rules are enforced server-side but have only been exercised by the test
  harness and local runs.
- Arabic only. No i18n layer yet.

## Contributing

Issues and pull requests are welcome.

- **Bug reports**: what you did, what you expected, what happened, and the migration number if the
  problem is in SQL.
- **Schema changes**: add a new numbered migration plus its `_rollback` pair, and add a case to
  `tests/` that proves the authorisation rule you are relying on.
- **App changes**: `flutter analyze` must stay clean and `flutter test` must pass; add a widget test
  for new screens with rules in them.
- **Before you open a PR**: run `./scripts/setup.sh`. It fails loudly if the authorisation tests,
  analysis or widget tests fail.
- Never commit credentials. Service-role keys belong in Edge Function secrets.

Good first contributions: English translation layer, an export for the daily report, receipt
templates, and more vertical packs.

## License

MIT — see [LICENSE](LICENSE).

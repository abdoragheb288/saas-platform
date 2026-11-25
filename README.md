# Platform foundation (first trial slice)

- `supabase/migrations/0001_foundation.sql`: schema + Row Level Security. Owner/staff permissions, tenants, plans, subscriptions, immutable audit log.
- `tests/run.mjs`: runs the migration on a real Postgres and tests authorization and tenant isolation (`npm i && node tests/run.mjs`).
- `app/`: Flutter web app (Arabic RTL). Owner console, team/roles, customers, plans, support, audit, tenant home.
  - Run with Supabase: `flutter run -d chrome --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_PUBLISHABLE_KEY=...`
  - Without those it runs in demo mode (in-memory, preview only, not a security boundary).
- After creating a Supabase project: run the migration, sign up, then call `claim_platform_owner()` once (first caller becomes the owner).
- Plan prices/limits are provisional test values.

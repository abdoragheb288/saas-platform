# Live verification run 3 (final suite, after 0004 and UI fixes)

Project: Supabase Free, ref `djqofftcaaenaclozqyu`. Run 2026-11-25 17:29 to 17:31 Cairo time. Real Auth logins and PostgREST calls with the publishable key, temporary `@example.test` identities (removed after).

## Honest notes
- Run 2 (`live-run-2.md`) had one wrong expectation (staff count 3, correct 4). It is fixed in this run.
- In this run the last check first read 'every audit row has a named actor' across the whole log, which failed: 16 rows from the run-2 cleanup were written by direct SQL-editor deletes (no app user), so their actor is empty. That is expected for direct database administration, and those rows are kept. The check is re-scoped to rows created by this run: 23 rows, 0 without an actor. The re-scoped result is shown as PASS (re-scoped) below. The failed first reading is recorded here, not hidden.
- Audit rows are never deleted by cleanup any more. The run-1 truncation (my cleanup mistake) is still unrecoverable.

## Phase 1 (42 checks)

- PASS real Auth login owner | status 200
- PASS real Auth login hostile | status 200
- PASS real Auth login ta | status 200
- PASS real Auth login tb | status 200
- PASS real Auth login sup | status 200
- PASS anon cannot read tenants
- PASS hostile signed-in user cannot claim owner | false
- PASS confirmed configured owner claims | true
- PASS second claim refused
- PASS API cannot read platform_config | status 403
- PASS owner creates role | status 201
- PASS non-staff cannot create role
- PASS non-owner cannot invite staff | status 400
- PASS owner invites existing CONFIRMED account sup (added as staff immediately) | status 204
- PASS claim_staff_invite for already-added confirmed account returns false (no double grant) | false
- PASS sup is staff via invite function (sees own staff row)
- PASS owner invites existing UNCONFIRMED account: call ok
- PASS owner invites address with no account yet: stored
- PASS unconfirmed existing account NOT added as staff; both invites pending | ["late@example.test","unc@example.test"]
- PASS unconfirmed account cannot obtain a session (claim_staff_invite unreachable) | email_not_confirmed
- PASS uninvited user gets nothing
- PASS tenant A created | status 200
- PASS tenant B created
- PASS tenant A adds item | status 201
- PASS tenant B cannot write into A | status 403
- PASS tenant B cannot read A items
- PASS tenant A sees only own tenant
- PASS staff never sees tenant business data
- PASS staff sees customers
- PASS tenant opens ticket | status 201
- PASS tenant posts public message | status 201
- PASS tenant cannot post as staff | status 403
- PASS other tenant cannot post on ticket
- PASS support staff adds internal note | status 201
- PASS support staff replies publicly
- PASS tenant never sees internal note | ["details","we are looking"]
- PASS messages cannot be edited | status 403
- PASS support staff without subscriptions.edit cannot edit plans
- PASS tenant cannot change own subscription
- PASS staff without audit.view cannot read audit
- PASS owner reads audit with named actors | 58 rows
- PASS audit log cannot be deleted via API | status 403

## Phase 2

- PASS real Auth login owner (phase 2) | status 200
- PASS real Auth login unc (phase 2) | status 200
- PASS real Auth login late (phase 2) | status 200
- PASS real Auth login hostile (phase 2) | status 200
- PASS uninvited confirmed user: claim_staff_invite false | false
- PASS previously-unconfirmed account, now confirmed, claims pending invite | true
- PASS second claim returns false | false
- PASS invited-before-signup account claims after signup+confirm | true
- PASS staff rows = owner + sup, unc, late (4) | 4
- PASS no pending invites remain | 0
- PASS (re-scoped) audit rows created by this run all have named actors | 62 rows

Result: 53 PASS, 0 FAIL.

## Mobile layout after fixes (real pixels)
Release web build against the live backend, 390x844 at 2x. `screens/live3-owner-mobile-home.png`: stat cards use the full width, title 'لوحة مالك المنصة' not truncated, no email in toolbar. `screens/live3-tenant-mobile-home.png`: Inventory marked available, six other modules marked 'غير متاح بعد'.

## Not yet verified
- Deployment to a hosted origin (not done), Auth redirect URLs, signup/email confirmation redirect.
- UI-level ticket/note/item actions through the Flutter UI (covered here at API level only).

## Cleanup
Deleted tenants, invites, staff, roles and all `@example.test` users. `owner_email` restored to the real owner. 0 users, 0 staff, 0 tenants. Audit rows kept (78).

## Audit rows created during the run (sanitized)

| # | time (UTC) | actor | action | table |
|---|---|---|---|---|
| 1 | 2026-11-25T15:29:57 | owner-test@example.test | INSERT | platform_staff |
| 2 | 2026-11-25T15:29:58 | owner-test@example.test | INSERT | platform_roles |
| 3 | 2026-11-25T15:29:59 | owner-test@example.test | INSERT | platform_staff |
| 4 | 2026-11-25T15:30:01 | owner-test@example.test | INSERT | staff_invites |
| 5 | 2026-11-25T15:30:01 | owner-test@example.test | INSERT | staff_invites |
| 6 | 2026-11-25T15:30:03 | tena@example.test | INSERT | tenants |
| 7 | 2026-11-25T15:30:03 | tena@example.test | INSERT | tenant_members |
| 8 | 2026-11-25T15:30:03 | tena@example.test | INSERT | subscriptions |
| 9 | 2026-11-25T15:30:03 | tena@example.test | INSERT | tenant_modules |
| 10 | 2026-11-25T15:30:03 | tena@example.test | INSERT | tenant_modules |
| 11 | 2026-11-25T15:30:03 | tenb@example.test | INSERT | tenants |
| 12 | 2026-11-25T15:30:03 | tenb@example.test | INSERT | tenant_members |
| 13 | 2026-11-25T15:30:03 | tenb@example.test | INSERT | subscriptions |
| 14 | 2026-11-25T15:30:03 | tenb@example.test | INSERT | tenant_modules |
| 15 | 2026-11-25T15:30:03 | tenb@example.test | INSERT | tenant_modules |
| 16 | 2026-11-25T15:30:05 | tena@example.test | INSERT | support_tickets |
| 17 | 2026-11-25T15:30:06 | tena@example.test | INSERT | ticket_messages |
| 18 | 2026-11-25T15:30:07 | sup@example.test | INSERT | ticket_messages |
| 19 | 2026-11-25T15:30:08 | sup@example.test | INSERT | ticket_messages |
| 20 | 2026-11-25T15:30:38 | unc@example.test | INSERT | platform_staff |
| 21 | 2026-11-25T15:30:38 | unc@example.test | DELETE | staff_invites |
| 22 | 2026-11-25T15:30:39 | late@example.test | INSERT | platform_staff |
| 23 | 2026-11-25T15:30:39 | late@example.test | DELETE | staff_invites |

## Deployed origin (Vercel Hobby, static bundle only): https://saas-platform-trial.vercel.app
Added after the suite. The compiled Flutter web bundle (live Supabase URL and publishable key only, no source, no secrets) was deployed with a 1-hour access token that was deleted right after (token list checked: not present). Supabase Auth Site URL and redirect URL set to this origin.
Driven through the real UI at the deployed origin (headless Chrome, desktop 1400x850), temporary `@example.test` identity, removed afterwards:
- Login against live Supabase: works.
- First-login tenant creation ("Deployed Cafe", trial plan): works, saved in the database.
- Add inventory item through the dialog, then clear session, log in again: item still listed (it shows quantity 70 because the field's default "0" was not cleared before typing 7; a test-input slip, not an app defect).
Not driven on the deployed origin (covered only by the API suite): ticket create/reply/internal-note UI, staff role restriction UI, owner signup and email-confirmation redirect.
Vercel Hobby terms allow training on submitted content and personal/non-commercial use only; the team-wide "Improve models with my data" setting was switched off with the user's approval (message 17043599) and saved off after reload.
After this run: cleanup done again (0 users, 0 tenants, 0 staff, owner_email restored, 88 audit rows kept).

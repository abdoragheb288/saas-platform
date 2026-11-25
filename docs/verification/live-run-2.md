# Live verification run 2 (after migration 0004)

Project: Supabase Free, ref `djqofftcaaenaclozqyu`, region Europe. Run 2026-11-25 ~17:09 to 17:10 Cairo time. Real Auth logins and PostgREST calls with the publishable key. Temporary `@example.test` identities, removed after the run.

## Honest notes
- The first live run (38 of 39 passed) found that `owner_invite_staff` made an unconfirmed existing account staff. Fixed in 0004.
- After run 1 I truncated the audit log (21 rows) as part of test cleanup. That was my cleanup mistake: the instruction was to preserve audit history. It cannot be restored and run 1 audit rows are gone. This file and later runs keep their evidence.
- Phase 2 check 'staff rows' first expected 3, the real and correct count is 4 (the claimed owner row plus 3 Support staff). It is recorded as a FAIL below because the expectation was wrong, not the database. Verified directly: 1 owner row (no role) and 3 rows with role Support.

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
- PASS owner reads audit with named actors | 19 rows
- PASS audit log cannot be deleted via API | status 403

## Phase 2 (after confirming the unconfirmed account and creating the late account)

- PASS real Auth login owner (phase 2) | status 200
- PASS real Auth login unc (phase 2) | status 200
- PASS real Auth login late (phase 2) | status 200
- PASS real Auth login hostile (phase 2) | status 200
- PASS uninvited confirmed user: claim_staff_invite false | false
- PASS previously-unconfirmed account, now confirmed, claims pending invite | true
- PASS second claim returns false | false
- PASS invited-before-signup account claims after signup+confirm | true
- FAIL staff rows = sup, unc, late | 4
- PASS no pending invites remain | 0
- PASS audit has named actors on every row | 23 rows

Result: 52 PASS, 1 FAIL (the one FAIL is the wrong expectation above).

## Audit rows read by the owner (sanitized: ids removed, row payloads omitted)

| # | time (UTC) | actor | action | table |
|---|---|---|---|---|
| 1 | 2026-11-25T15:09:23 | owner-test@example.test | INSERT | platform_staff |
| 2 | 2026-11-25T15:09:24 | owner-test@example.test | INSERT | platform_roles |
| 3 | 2026-11-25T15:09:25 | owner-test@example.test | INSERT | platform_staff |
| 4 | 2026-11-25T15:09:26 | owner-test@example.test | INSERT | staff_invites |
| 5 | 2026-11-25T15:09:27 | owner-test@example.test | INSERT | staff_invites |
| 6 | 2026-11-25T15:09:28 | tena@example.test | INSERT | tenants |
| 7 | 2026-11-25T15:09:28 | tena@example.test | INSERT | tenant_members |
| 8 | 2026-11-25T15:09:28 | tena@example.test | INSERT | subscriptions |
| 9 | 2026-11-25T15:09:28 | tena@example.test | INSERT | tenant_modules |
| 10 | 2026-11-25T15:09:28 | tena@example.test | INSERT | tenant_modules |
| 11 | 2026-11-25T15:09:28 | tenb@example.test | INSERT | tenants |
| 12 | 2026-11-25T15:09:28 | tenb@example.test | INSERT | tenant_members |
| 13 | 2026-11-25T15:09:28 | tenb@example.test | INSERT | subscriptions |
| 14 | 2026-11-25T15:09:28 | tenb@example.test | INSERT | tenant_modules |
| 15 | 2026-11-25T15:09:28 | tenb@example.test | INSERT | tenant_modules |
| 16 | 2026-11-25T15:09:30 | tena@example.test | INSERT | support_tickets |
| 17 | 2026-11-25T15:09:31 | tena@example.test | INSERT | ticket_messages |
| 18 | 2026-11-25T15:09:32 | sup@example.test | INSERT | ticket_messages |
| 19 | 2026-11-25T15:09:32 | sup@example.test | INSERT | ticket_messages |
| 20 | 2026-11-25T15:10:05 | unc@example.test | INSERT | platform_staff |
| 21 | 2026-11-25T15:10:05 | unc@example.test | DELETE | staff_invites |
| 22 | 2026-11-25T15:10:06 | late@example.test | INSERT | platform_staff |
| 23 | 2026-11-25T15:10:06 | late@example.test | DELETE | staff_invites |

## Flutter app against the live project
Release web build with the live URL and publishable key (no demo mode). Real login through the UI with test identities. Screenshots in `docs/verification/screens/`: owner console (desktop, mobile) and tenant dashboard (desktop, mobile), showing live data (2 tenants, 1 open ticket, Milk item).

## Cleanup after the run
Deleted tenants, invites, staff, roles and all `@example.test` users. `owner_email` restored to the real owner. Verified: 0 users, 0 staff, 0 tenants. The audit log was NOT truncated this time: 39 rows remain (the run's rows plus the cascade deletes from cleanup).

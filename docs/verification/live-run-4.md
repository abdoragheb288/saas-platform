# Live run 4: deployed-origin UI tests (trial, not production)

Origin: https://saas-platform-trial.vercel.app (Vercel Hobby). Backend: live Supabase project.
Driver: headless Chrome over CDP with Flutter semantics enabled, desktop 1400x850.
Fixtures: three confirmed temporary users (t9*@example.test) inserted directly in the database, so no email was sent. Removed afterwards, scoped by email pattern. Real user data was not touched.

| Check | Result |
|---|---|
| Tenant user: first-login tenant creation (T9 Cafe) | PASS |
| Tenant: create ticket, listed after create | PASS |
| Tenant: open ticket, send a reply | PASS |
| Support staff (support.view/edit only): sees only the Support section, opens the ticket, replies, adds an internal note | PASS |
| Tenant re-login: sees the staff reply, does NOT see the internal note | PASS |
| Read-only staff (customers.view only): no Support section, no audit section | PASS |
| Audit: ticket, ticket_messages and tenant inserts carry actor emails | PASS |

Not tested: email delivery and the confirmation redirect through the Supabase default sender were not driven by me. A real user then signed up, and the audit log shows the owner row inserted for the configured owner email.
Cleanup left 0 fixtures, 1 owner, 1 real tenant created by a real user, and all audit rows.
Screenshots: screens/d2-*.png

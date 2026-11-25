# Cross-tab session isolation (trial, not production)

Bug (user report): signing in as a customer in a second tab replaced the owner session in the first tab after reload.
Cause: session kept in shared localStorage and the auth library broadcasts sign-in/out events to every tab of the origin (BroadcastChannel "sb-<project>-auth-token"; name is derived from the project URL, no library option to disable).
Fix: per-tab sessionStorage (app/lib/data/tab_session*.dart), the "sb-" BroadcastChannel is a no-op (web/index.html, other channels untouched), sign-out uses local scope.

Before (production build before fix): two tabs, same profile. After B signed out and signed in as the tenant, A switched to the tenant account on reload; B's sign-out also dropped A.
After (deployed, https://saas-platform-trial.vercel.app): B opens fresh at login; A stays staff after B signs in, after A reload and after B sign-out; B stays tenant after reload.

Known limits:
- Closing a tab ends that tab's session (browser clears its sessionStorage). This is local clearing, not server revocation; the refresh token stays valid on the server until it expires or a global sign-out.
- window.open / duplicated tabs copy sessionStorage (verified: opener child is signed in as the same user). Two tabs may then share one refresh token.
- Token renewal in isolated tabs was not proven: forcing expiry by editing storage did not trigger a refresh in the test. Needs a session near its 1-hour expiry.
- Email-confirmation PKCE verifier still uses shared storage so confirmation links opened in a new tab keep working; two simultaneous signups in different tabs could overwrite each other's verifier.

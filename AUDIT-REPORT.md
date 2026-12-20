# ZMAPOS source audit — 2026-12-20 (v4.1.0)

## Verified in this workspace
- Inline JavaScript syntax checks pass.
- Static project checks pass for authentication, checkout idempotency, barcode handling, reports, local-storage recovery and build workflows.
- Electron main process, service worker and helper scripts pass Node syntax checks.
- Admin Edge Function source now prefers the Supabase platform-managed `SUPABASE_SERVICE_ROLE_KEY`; a custom `ZMAPOS_SERVICE_ROLE_KEY` is accepted only when it is a legacy JWT (`eyJ...`). A modern `sb_secret_*` key must not be used as a Bearer JWT.
- Android and Windows CI workflows run the static checks before attempting builds.

## Live Supabase checks performed
- Project status: `ACTIVE_HEALTHY`.
- Six ZMAPOS-related migrations are recorded in the live project.
- `admin-provision` is active at deployed version 6 with JWT verification enabled.
- Seventeen `zmapos_*` public tables were found; RLS is enabled on all seventeen, and each has at least one policy.

## Not verified / not production-ready
- The corrected Edge Function source in this package has **not** been deployed. The currently deployed version 6 was inspected and still prioritizes the custom `ZMAPOS_SERVICE_ROLE_KEY` over the platform-managed key. If that custom variable contains an `sb_secret_*` key, the admin client may fail. Deployment requires explicit approval and then a live invocation test.
- No real Superadmin owner creation, password reset, or license issue/revoke request has been executed.
- No Android APK or Windows installer was built in this environment. The workflows can attempt those builds in GitHub Actions once this source is pushed to a repository.
- Purchase and expense UI added in v4.1.0; purchases use a new atomic RPC but the migration is not live-applied/tested.
- Offline queue currently covers sales only; offline edits to products, customers and settings do not synchronize.
- Multi-line purchase cart, supplier/payables workflow, stock-restoring returns, credit collection, branch-level stock/transfer management, staff invitation/permission UI and searchable Superadmin shop management remain incomplete in the client UI.
- Printer-driver integration, device acceptance testing, independent RLS penetration testing and release signing are not complete.

**This is an audited source package, not a completed commercial release. Do not sell or advertise it as production-ready until the remaining workflows, deployment, device builds and security/acceptance tests are completed.**

# ZMAPOS v4.1.0

- Added Purchase entry for a selected product, quantity, unit cost and paid amount. Cloud purchase is an atomic Supabase RPC that records purchase header and item, increases stock, updates product cost, records stock movement and audit log.
- Added expense capture, category, amount, list and total in Cloud and Local modes.
- Added purchase and expense navigation sections; purchase/expense rows load into local cached app data.
- Added incremental migration `supabase/migrations/202612200001_zmapos_purchase_rpc.sql` for existing databases.
- Retained existing bilingual interface, theme toggle, auth/password recovery, barcode, checkout, reports, Superadmin source, and Android/Windows CI build files.

## Validation
Static JavaScript syntax and project checks pass. Database migration has not been applied to the live Supabase project; purchase/expense runtime, Android APK, Windows installer, full offline sync and commercial/security acceptance remain unverified. This ZIP is an improved source build, not a certified production release.

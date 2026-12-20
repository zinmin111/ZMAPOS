# ZMAPOS Consolidated Project

ZMAPOS v4.1.0 is a responsive Myanmar/English POS source project with Supabase cloud backend and Android/Windows packaging configuration.

## Included in this consolidated revision
- Supabase email/password login, owner signup, password change and recovery flow.
- Tenant-scoped shop, member, product, customer, sales and license tables with Row Level Security.
- **Atomic checkout RPC**: sale header, sale lines, stock decrement and audit event run in one PostgreSQL transaction; row locks prevent overselling. A client request UUID prevents duplicate checkout on retries.
- Payment method capture: Cash, KPay, WavePay, bank transfer and credit.
- Local Mode for device-only sales, JSON backup/restore and unfinished-cart persistence. Authenticated cloud shops cache product/customer data and queue offline sales for retry on reconnection; this queue currently covers sales only, not offline product/customer edits or conflict merging.
- Product barcode/SKU search, camera scan on supported BarcodeDetector browsers, Code 39 label printing, stock and cost/price fields; CSV sales export.
- Purchase entry (single product per transaction) via a server-side atomic RPC, with stock increase, purchase line, movement ledger and audit event.
- Expense recording with category and amount, cloud/local persistence.
- Daily, monthly, yearly and all-time sales report filters.
- Myanmar/English interface, responsive web layout, rotating ZMAPOS Smart Message banner (no dismiss control).
- Capacitor Android and Electron Windows packaging configuration.
- Additional database tables for expenses, suppliers, purchases, returns, credit payments, cashier shifts, stock movements, branches and purchase lines.

## Required Supabase setup
1. Open the Supabase project dashboard and run `supabase_schema.sql` in SQL Editor.
2. Enable Email authentication. Configure the hosted app URL under Authentication → URL Configuration → Redirect URLs for password recovery.
3. Configure the app with the project URL and publishable key only. Never place a service-role key in this project.
4. Sign up and create a shop. Sign in on other devices with the same account to access the cloud store.

The SQL migration creates secure tenant policies and a privileged atomic checkout RPC. Sales and sale-item writes are intentionally not available as direct client table writes. If you previously ran an older ZMAPOS schema, back up first and review the migration before applying it to a live database.

## Build
### Web
Serve this folder over HTTPS (or localhost for development). Supabase JS is loaded from a CDN.

### Android
Install Node.js, Java JDK and Android Studio. Run:

```bash
npm install
npx cap add android
npx cap sync android
cd android && ./gradlew assembleDebug
```

Build a signed APK/AAB in Android Studio. The application ID is `com.zma.pos`.

### Windows
On Windows, run:

```bash
npm install
npm run desktop:build:win
```

The installer and portable build are emitted under `release/`.

## Important deployment boundaries
This package is source code, not a signed APK or Windows installer. Actual device builds require Android SDK/JDK or Windows build tooling and signing credentials. The supplied Supabase SQL and Edge Function source are not automatically deployed to the Supabase project from this package. Discount/partial payment and CSV export were added in this revision; the new returns, credit repayment, shift, stock movement and branch tables are schema foundations and do not yet have complete user-interface workflows. Superadmin account issuance, commercial billing/license administration, full offline-to-cloud reconciliation, printer drivers, returns, shift closing, full purchasing workflows, a complete Superadmin dashboard and complete financial statements require further backend/UI integration and real-device acceptance tests. Camera scanning requires a supported browser/WebView; USB/Bluetooth scanners may enter SKU text as keyboard input. The license table deliberately has no client-side write policy; never simulate a paid license in the client.

## Security notes
- The app must use only the Supabase publishable/anon key.
- Superadmin status must be granted by a trusted server using protected server-side authorization, never by client-editable user metadata.
- RLS isolates tenant records. Test policies with separate shop accounts before production.
- Local/demo data is stored on that device only; it is not cloud-synced and can be lost if browser storage is cleared.

## v4.1.0 additions and update path
- Run the new migration `supabase/migrations/202612200001_zmapos_purchase_rpc.sql` on an existing Supabase project before using Cloud Purchase.
- Expenses use the existing `zmapos_expenses` table and owner/admin/manager policy.
- The purchase page records one product line per purchase; supplier/payables, multi-line purchase cart and full return workflows are not yet part of this release.
- `npm run check:all` runs the included static checks. GitHub Actions can attempt debug APK and Windows packages after source is pushed.

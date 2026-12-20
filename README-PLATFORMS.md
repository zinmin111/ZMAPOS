# ZMAPOS v4.0.1 — Platform Builds

One shared web application is packaged using Capacitor for Android and Electron for Windows.

- Web: host this directory on HTTPS.
- Android debug: Node.js 20+, JDK 17 and Android SDK are required. Run `npm install`, `npx cap add android` once, `npx cap sync android`, then `cd android && ./gradlew assembleDebug`.
- Windows: on Windows, run `npm install` then `npm run desktop:build:win`.
- GitHub Actions workflows are included for Android debug APK and Windows installer/portable build.

Android application ID: `com.zma.pos` · Product: `ZMAPOS` · App version: `4.0.1`.

The source ZIP is not itself an APK or Windows installer. The Android workflow produces a debug APK, not a Play Store signed release. A signed release APK requires a private signing keystore and passwords controlled by the owner.

Camera barcode scanning requires a supported browser/WebView with BarcodeDetector and camera permission. A USB/Bluetooth hardware scanner that types the SKU into the search field is the fallback. Barcode label output uses Code 39; supported characters are A-Z, 0-9, space and `. $ / + % -`.

## Known production limitations

This is an audited source patch, not a certified commercial release. Offline sync queues sales only; product/customer changes and general conflict resolution are not synchronized. Full purchase/payables, inventory-restoring returns, complete credit collection, branch-specific stock/transfers, staff-management UI, full Superadmin dashboard, printer integration and real-device/security acceptance tests remain incomplete. Live Edge Function deployment and acceptance testing are also pending.

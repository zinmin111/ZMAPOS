# ZMAPOS Supabase deployment (one-time project setup)

The source ZIP cannot deploy into a private Supabase project without an authorized project session. No service-role secret belongs in this ZIP or in the Android app.

1. Install Supabase CLI and sign in: `supabase login`.
2. Link the project: `supabase link --project-ref kwejysliapsuhycfboey`.
3. Apply the database migration: `supabase db push` (back up any existing production data first; review migration if an older schema exists).
4. Set `ZMAPOS_SUPERADMIN_EMAILS` to a comma-separated allowlist of trusted Superadmin email addresses. The deployed function uses Supabase's platform-provided `SUPABASE_SERVICE_ROLE_KEY` legacy JWT for its admin client. A modern `sb_secret_...` value saved as `ZMAPOS_SERVICE_ROLE_KEY` is not used by this function (it is not a JWT); it may remain stored but is unnecessary. Never paste either key into the app or chat. Do not put either secret in the app or share it in chat.
5. Deploy: `supabase functions deploy admin-provision`.
6. Configure Authentication email/redirect URLs and test with two separate shop accounts. Verify RLS isolation before using real sales.

The admin endpoint supports `create_owner` (creates an owner and shop membership), `reset_password`, and `set_license` (returns the generated license key once). The Superadmin email currently configured in this build is `zinminaung84@gmail.com`. It checks the caller's authenticated email against the server-side allowlist. License status `revoked` is used for disabled licenses because that is the schema's allowed status value.

## Android APK

The GitHub Actions workflow `.github/workflows/android-apk.yml` builds a **debug APK** and uploads it as an artifact. For Play Store or customer distribution, create and protect a signing keystore and configure a signed release build. Never commit the keystore or passwords. The debug APK is not a Play Store release.

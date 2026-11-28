# MedEd Conclave 2026 app
Companion app for MedEd Conclave 2026 (SET Facility, AIIMS New Delhi): programme, workshops,
speakers, registration/login, delegates, connections, QR codes, messages and social wall.

- Web app: `web/index.html` (deploy on Vercel with Root Directory = `web`)
- Android: built automatically by GitHub Actions → Releases → MedEd-Conclave.apk
- Live networking: create a free Supabase project, run `supabase/schema.sql`,
  then fill `CFG` at the top of `web/index.html`.

## Build using GitHub Actions

Extract the ZIP and upload its contents (including the hidden `.github` folder) to the root of a new GitHub repository. Use the main branch. Open Actions > Build MedEd Conclave app > Run workflow. The APK appears in the workflow artifact and, on main, in Releases if repository permissions permit.

Local build: JDK 17, Gradle 8.7, Android SDK 34, then run `gradle assembleDebug`. The web directory is included as Android assets automatically.

This is a debug/demo build. Do not use real personal data in demo mode. Live mode requires Supabase configuration, a hosted HTTPS web app (set LIVE_URL), and security/privacy review before real participant use. Permanent release signing is not configured. External images and QR scripts require internet access.

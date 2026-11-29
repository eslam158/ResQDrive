# 07 — Supabase Setup Guide (manual steps for Beshoy — no coding)
العربي: خطوات تعملها إنت على موقع Supabase قبل ما OpenCode يكتب كود الاتصال.

1. Go to supabase.com → **New project** (name `resqdrive`, region closest to Egypt such as Frankfurt / EU, strong database password — save it).
2. **Project Settings → API**: copy **Project URL** and the **anon (public) key**. Do **not** use or share the `service_role` key in the app.
3. **SQL Editor → New query**: paste the whole file `supabase/migrations/0001_init.sql` → **Run**. Check **Table Editor**: 6 tables exist and each shows **RLS enabled**.
4. **Authentication → Providers → Email**: enabled. For development turn **Confirm email = OFF** (or keep ON and use OTP; decide with the team).
5. Create `env.json` in the project root (never commit it; add it to `.gitignore`):
```json
{ "SUPABASE_URL": "https://YOUR-PROJECT.supabase.co", "SUPABASE_ANON_KEY": "YOUR-ANON-KEY" }
```
Run the app with: `flutter run --dart-define-from-file=env.json`
6. **Test RLS by hand** (SQL editor or the app): create two test users A and B; user A adds a contact; user B must see 0 rows.
7. Later (when OpenCode finishes the Edge Function): install the Supabase CLI, `supabase login`, `supabase link --project-ref YOUR-REF`, `supabase functions deploy delete-account`.
8. Free-tier note: projects pause after about a week of inactivity; open the dashboard to resume before the demo.

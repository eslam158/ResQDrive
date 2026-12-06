# Supabase backend (Phase 5)

Backend assets only. No Dart sync/auth code lives here yet (Phase 7).
The phone's Hive database stays the source of truth; Supabase is the per-user
backup/restore copy.

| Path | Purpose |
|---|---|
| `migrations/0001_init.sql` | Tables, triggers, RLS, grants. Run this once per project. |
| `migrations/0002_reference_code_not_null.sql` | Forward fix: `accidents.reference_code` is `not null` in the Dart model. Run after `0001`. |
| `functions/delete-account/index.ts` | Edge Function: verifies the caller's JWT and deletes only that auth user. |
| `../env.example.json` | Template for the local, git-ignored `env.json`. |
| `../docs/SUPABASE_MAPPING.md` | Dart model field → SQL column contract for the Phase 7 mapper. |
| `../docs/07_SUPABASE_SETUP_GUIDE.md` | Manual dashboard setup steps (start here). |
| `../docs/06_SUPABASE_CLOUD_SYNC.md` | Sync/restore rules and account lifecycle. |

## 1. Run the SQL

Follow `docs/07_SUPABASE_SETUP_GUIDE.md` §1–4 first (create the project,
enable Email auth).

Dashboard method (recommended for the first setup):

1. Supabase Dashboard → **SQL Editor** → **New query**.
2. Paste the entire contents of `supabase/migrations/0001_init.sql`.
3. **Run**.
4. **Table Editor**: confirm all 6 tables exist and each shows **RLS enabled**:
   `profiles`, `app_settings`, `emergency_contacts`, `trips`, `accidents`,
   `emergency_alerts`.
5. If the project already ran `0001` (the current live project already has),
   run `supabase/migrations/0002_reference_code_not_null.sql` in a new query.
   It only tightens `accidents.reference_code` to `not null`; it is safe for the
   existing mapped data because every insert sends a reference code.

CLI alternative (after `supabase link`, see below):

```bash
supabase db push
```

Never edit a migration after it has been applied to a shared or live project.
Add the next numbered `000N_*.sql` file instead. That is why the reference-code
fix is `0002`, not an edit of `0001`.

## 2. Local env file (`env.json`)

`env.json` holds the **public** project URL and **anon** key used by the app.
It is already ignored by git (`.gitignore` contains `env.json`).

Copy `env.example.json` to `env.json` in the repo root
(PowerShell: `Copy-Item env.example.json env.json`).

Fill in the real values from **Project Settings → API**:

```json
{
  "SUPABASE_URL": "https://YOUR-PROJECT-REF.supabase.co",
  "SUPABASE_ANON_KEY": "YOUR-ANON-PUBLIC-KEY"
}
```

Run the app with:

```bash
flutter run --dart-define-from-file=env.json
```

Verify the file is ignored and never appears in `git status`:

```bash
git check-ignore -v env.json
# .gitignore:46:env.json    env.json
```

Never put the `service_role` key in `env.json`, in any Dart file, or in git.

## 3. Deploy the `delete-account` function

Prerequisites: [Supabase CLI](https://supabase.com/docs/guides/cli) installed.

```bash
# once, if supabase/config.toml does not exist yet
supabase init
supabase login
supabase link --project-ref YOUR-PROJECT-REF
supabase functions deploy delete-account
```

Notes:

- Keep the default JWT verification enabled. Do **not** deploy with
  `--no-verify-jwt`; the function also verifies the token itself.
- The function accepts `POST` (and `DELETE`) plus the CORS `OPTIONS`
  preflight. `POST` is what `supabase.functions.invoke()` uses.
- It resolves the user id from the verified JWT, not from the request body, so
  a caller can only delete his own account.
- `auth.admin.deleteUser(user.id)` cascades to every public table through the
  `references auth.users (id) on delete cascade` constraints.
- It returns `200 { "ok": true }` on success, `401 { "error": "unauthorized" }`
  without a valid JWT, and generic JSON errors otherwise.

Manual check (replace placeholders, never commit real tokens):

```bash
# Unauthenticated → 401
curl -i -X POST "https://YOUR-PROJECT-REF.supabase.co/functions/v1/delete-account" \
  -H "apikey: YOUR-ANON-PUBLIC-KEY"

# Authenticated → 200 { "ok": true }
curl -i -X POST "https://YOUR-PROJECT-REF.supabase.co/functions/v1/delete-account" \
  -H "apikey: YOUR-ANON-PUBLIC-KEY" \
  -H "Authorization: Bearer YOUR-USER-ACCESS-TOKEN"
```

Use a disposable test account for this check: it really deletes the user.

## 4. Secrets

Hosted Supabase Edge Functions automatically receive these server-side
environment variables, so there is normally **nothing to set manually**:

| Variable | Used by | Exposed to the app? |
|---|---|---|
| `SUPABASE_URL` | function | no (public URL is also in env.json) |
| `SUPABASE_ANON_KEY` | function, to verify the caller JWT | no |
| `SUPABASE_SERVICE_ROLE_KEY` | function, admin delete only | **never** |

The service-role key is read only inside the function via `Deno.env.get(...)`
and is never returned or logged. If you run the function outside the hosted
platform (self-hosted/local), provide the same names through the function's
server environment, for example:

```bash
supabase secrets set SUPABASE_SERVICE_ROLE_KEY=YOUR-SERVICE-ROLE-KEY
```

Never run that with a key pasted into a committed file, and never add the
service-role key to `env.json` or `docs/`.

## 5. Pointers

- Manual project setup: `docs/07_SUPABASE_SETUP_GUIDE.md`
- Sync/restore/account rules: `docs/06_SUPABASE_CLOUD_SYNC.md`
- Field mapping for Phase 7: `docs/SUPABASE_MAPPING.md`
- RLS test with two users: `docs/05_TESTING_PLAN.md` (see docs/07 §6)

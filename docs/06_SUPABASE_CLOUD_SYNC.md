# 06 — Cloud Account & Sync (Supabase)
Requirement: the user creates an account and enters his data once. If he changes phone, he logs in and gets everything back. The app works **offline** except **Sign up / Log in** (and password reset).
العربي: المستخدم يعمل حساب ويدخل بياناته مرة واحدة. لو غيّر الموبايل يسجل دخول ويرجعله كل حاجة. التطبيق يشتغل Offline ما عدا التسجيل وتسجيل الدخول.

## 1. Analogy first
The phone is your **pocket notebook**: always with you, no network needed, it is what you use in an emergency. Supabase is a **locker in the cloud** that holds a copy. When you buy a new phone, you open the locker and copy everything back into the new notebook.
العربي: الموبايل = كشكول في جيبك بيشتغل من غير نت، وده اللي بنستخدمه وقت الطوارئ. Supabase = دولاب في السحابة فيه نسخة. لما تغيّر الموبايل بتفتح الدولاب وتنقل النسخة للكشكول الجديد.

**Golden rules**
1. **Hive on the phone is the source of truth at runtime.** Supabase is a backup/restore/sync copy.
2. **The emergency path never touches Supabase.** No auth, no network call, no waiting. (Requirement: detection and alerts are offline.)
3. **Sync runs later, in the background, at low priority**, and failure is silent + retried.
4. **Internet is needed only for:** sign up, log in, password reset, sync, restore on a new phone.

العربي: القواعد: (1) Hive هو المرجع وقت التشغيل. (2) مسار الطوارئ مايلمسش Supabase أبدًا. (3) المزامنة في الخلفية وبأولوية منخفضة. (4) النت مطلوب بس للتسجيل/الدخول/المزامنة/الاسترجاع.

## 2. Architecture
```
 UI ──► Repositories ──► Hive (source of truth)  ◄── Emergency path (offline, never waits)
             │                 ▲
             │ marks updatedAt │ applies pulled rows
             ▼                 │
        SyncService ──(push dirty rows / pull changes)──► SyncRemote (interface)
             │                                                │
   triggers: login, app start, internet back,           SupabaseRemote (supabase_flutter)
   trip end, accident resolved, settings/contacts          │
   changed (debounced 5–10 s)                          Supabase Auth + Postgres (RLS)
```
`SyncRemote` is an **interface** so tests use an in-memory fake and the Supabase code is isolated in one file.

## 3. What is synced
| Data | Synced? | Why |
|---|---|---|
| Profile (display name) | Yes | shown in SMS and account screen |
| App settings | Yes (except `debugLogging`) | restore preferences |
| Emergency contacts | **Yes — highest priority** | without them the app cannot alert |
| Trips | Yes | history on new phone |
| Accidents (crash/SOS and near-miss) | Yes | history |
| Emergency alerts | Yes | delivery history |
| Meta, logs, debug windows, native snapshot/outbox | **No** | device-specific |
Retention cleanup on the phone is **local only** (does not delete from the cloud). A user "Delete" is a soft delete (`deletedAt`) that **is** synced.

## 4. Changes to the local models (append-only)
Every synced model gets two new fields (new indexes at the end): `updatedAt` (int, epoch ms, set by the repository on every change) and `deletedAt` (int?, tombstone). `EmergencyContact` already has `updatedAt` (reuse). `AppSettings` gets `updatedAt` only.
Meta gets: `ownerUserId`, `lastPushAtMs` (per table), `lastPullCursor` (per table, a server timestamp string), `lastFullRestoreAt`, `lastSyncOkAt`.
Repositories must **hide** rows where `deletedAt != null`. Tombstones are hard-deleted locally after they have been pushed.

## 5. Sync algorithm (offline-first, idempotent)
**Push** (dirty = `updatedAt > lastPushAtMs[table]`):
1. Order: settings → contacts → accidents → alerts → trips.
2. Batch (≤ 100 rows) `upsert` on primary key `(user_id, id)`. IDs are client-generated, so retrying the same batch can never create duplicates.
3. On success advance `lastPushAtMs[table]` to the max `updatedAt` pushed. On failure keep it and retry with backoff (30 s → 60 s → … cap 15 min).
**Pull** (incremental):
1. `select * where server_updated_at > cursor order by server_updated_at limit 500`, repeat until empty. Cursor stored per table.
2. Apply each row locally **only if** `remote.updated_at_ms > local.updatedAt` (last-write-wins). Apply tombstones. Apply the **safety normalization** of section 6.
3. Apply retention filter (skip trips older than 180 days, near-miss older than 90 days).
**Conflicts:** last-write-wins by `updatedAt`. The server also enforces it (trigger `reject_older_write`). Normally only one phone is active, so conflicts are rare.
**Clock problem:** client clocks can be wrong. The pull cursor uses the **server** timestamp (`server_updated_at`, set by a trigger); the client clock is used only for LWW comparison.
**Triggers:** after login; app start (if online); connectivity regained (`connectivity_plus`); trip ended; accident resolved/cancelled; contacts/settings changed (debounced 5–10 s). Never while an accident is in `countdown` or has pending alerts (let the emergency finish first).

العربي: Push = نرفع السجلات اللي اتغيّرت (upsert بالـ ID فمفيش تكرار لو اتعاد). Pull = نجيب التغييرات الجديدة بمؤشر cursor من وقت السيرفر. التعارض بيتحل بآخر تعديل (last-write-wins). الحذف بيتعمل Soft delete علشان يتزامن.

## 6. Restore on a new phone (the main user story)
1. User logs in (online). `ownerUserId` is empty → local DB is empty.
2. If the cloud has data → **full pull**: settings + contacts first, then write `emergency_snapshot.json`, then accidents/alerts/trips in the background with a progress indicator. The app is **protective as soon as contacts + settings are restored**.
3. **Safety normalization (very important).** Restored data is *history only*. Never resend or resume anything:
   - alerts with status `queued/sending/failed` → `abandoned`, `errorCode = RESTORED_NOT_SENT`
   - accidents in `detected/countdown` → `expired`
   - trips `active` → `interrupted`
   Otherwise an old pending alert could be sent from the new phone.
4. Set `ownerUserId`, `lastFullRestoreAt`.
If offline on the new phone → cannot log in (accepted limitation); show a clear message.

## 7. Account lifecycle
| Event | Behavior |
|---|---|
| Sign up | Email + password (+ display name) via Supabase Auth (needs internet). Creates profile row via trigger. Then onboarding: add contacts. |
| Log in | Needs internet. Then restore (section 6) or normal sync. |
| Session | `supabase_flutter` stores the session locally. **App must keep working offline with an expired token**; refresh happens when online. A failed refresh offline must never log the user out or crash. |
| App start offline | Open Hive, run everything; sync is skipped. |
| Log out | Warn: "monitoring and emergency alerts will stop on this phone". Try a final push; if unsynced data remains and offline → warn about data loss and let the user cancel. Then stop monitoring, clear Hive user data + snapshot + `ownerUserId`. |
| Different user logs in on same phone | If `ownerUserId` ≠ new user: clear local user data first, then restore. |
| Password reset | Online only, Supabase email flow. |
| Delete account | Required by Google Play. Calls an Edge Function `delete-account` (service-role key lives only on the server) that deletes the auth user; `on delete cascade` removes all rows. Then wipe local data. |
| Email confirmation | Decision: for the project, either disable "Confirm email" in Supabase or use email OTP (no deep link needed). |

## 8. Security & privacy
- App uses only the **anon key** + the user's JWT. **Never** put the `service_role` key in the app or in git.
- URL/anon key come from `--dart-define-from-file=env.json` (git-ignored), not hard-coded.
- **RLS is enabled on every table**; policy `auth.uid() = user_id`. The `anon` role has no table privileges. Test with two users (doc 05).
- Phone numbers and locations are personal data: show a short consent/privacy text at sign-up; offer "Delete my account and data".
- Do not log tokens, phone numbers or coordinates.

## 9. Edge cases
| Case | Handling |
|---|---|
| Push fails halfway | Cursor only advances on success; re-push is idempotent. |
| Same contact edited on two phones | Last write wins. |
| Contact deleted in cloud, alert history references it | Alerts keep name/phone snapshot. |
| App killed during sync | Watermarks persisted after each batch; resume next time. |
| Large first push (user had offline history before login) | Batches of 100, background, resumable. |
| Supabase down / project paused (free tier pauses after inactivity) | Sync fails silently; the app works; UI shows "last synced at …". |
| User never logs in again | Nothing breaks; data stays on phone. |

## 10. Decisions to confirm
| # | Decision | My default |
|---|---|---|
| 1 | Account required before first use? | Yes (sign up once, online) |
| 2 | Auth method | Email + password; email confirmation OFF for development/demo |
| 3 | Social login (Google) | Later, not now |
| 4 | Sync alerts/trips or only contacts+settings+accidents | All (small data) |
| 5 | "Internet alert" channel via Supabase (e.g. Edge Function/push/email to contacts) | Out of scope for now; the schema does not block it |

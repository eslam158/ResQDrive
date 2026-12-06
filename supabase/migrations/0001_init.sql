-- ResQDrive cloud schema (Supabase / Postgres)
-- Purpose: per-user backup + restore on a new phone. The phone (Hive) stays the source of truth at runtime.
-- Rules: client-generated ids, times are epoch-ms bigint (same as Hive), NO foreign keys between synced
-- tables on purpose (offline pushes can arrive out of order), RLS on every table.

-- ---------- helper functions ----------
create or replace function public.set_server_updated_at()
returns trigger language plpgsql as $$
begin
  new.server_updated_at := clock_timestamp();
  return new;
end $$;

-- Last-write-wins guard: an older client write never overwrites a newer row.
create or replace function public.reject_older_write()
returns trigger language plpgsql as $$
begin
  if new.updated_at_ms < old.updated_at_ms then
    return null;            -- skip this update silently
  end if;
  return new;
end $$;

-- ---------- profiles ----------
create table public.profiles (
  user_id uuid primary key references auth.users (id) on delete cascade,
  display_name text,
  created_at timestamptz not null default now(),
  server_updated_at timestamptz not null default clock_timestamp()
);

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (user_id, display_name)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'display_name', ''));
  return new;
end $$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------- app_settings (one row per user) ----------
create table public.app_settings (
  user_id uuid primary key default auth.uid() references auth.users (id) on delete cascade,
  countdown_sec int not null default 10 check (countdown_sec between 5 and 30),
  sound_enabled boolean not null default true,
  vibration_enabled boolean not null default true,
  automatic_monitoring boolean not null default false,
  alert_policy smallint not null default 1,
  detection_threshold double precision not null default 0.70,
  immediate_alert_threshold double precision not null default 0.90,
  gps_fresh_fix_timeout_sec int not null default 5,
  max_retries int not null default 8,
  send_cancellation_update boolean not null default true,
  user_display_name text,
  is_dark_mode boolean not null default true,
  language_code text not null default 'ar',
  onboarding_completed boolean not null default false,
  updated_at_ms bigint not null,
  server_updated_at timestamptz not null default clock_timestamp()
);

-- ---------- emergency_contacts ----------
create table public.emergency_contacts (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  id uuid not null,
  name text not null,
  phone_e164 text not null,
  phone_display text not null,
  priority int not null,
  is_active boolean not null default true,
  relationship text,
  created_at_ms bigint not null,
  updated_at_ms bigint not null,
  deleted_at_ms bigint,
  server_updated_at timestamptz not null default clock_timestamp(),
  primary key (user_id, id)
);

-- ---------- trips ----------
create table public.trips (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  id uuid not null,
  started_at_ms bigint not null,
  ended_at_ms bigint,
  start_lat double precision, start_lng double precision,
  end_lat double precision, end_lng double precision,
  last_lat double precision, last_lng double precision,
  last_checkpoint_at_ms bigint,
  distance_m double precision not null default 0,
  max_speed_mps double precision not null default 0,
  accident_count int not null default 0,
  status smallint not null default 0,
  updated_at_ms bigint not null,
  deleted_at_ms bigint,
  server_updated_at timestamptz not null default clock_timestamp(),
  primary key (user_id, id)
);

-- ---------- accidents ----------
create table public.accidents (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  id uuid not null,
  trip_id uuid,
  detected_at_ms bigint not null,
  event_class smallint not null default 0,
  confidence double precision not null default 0,
  severity smallint not null default 0,
  model_name text, model_version text,
  detection_source smallint not null default 0,
  peak_accel_g double precision,
  lat double precision, lng double precision,
  location_accuracy_m double precision,
  location_timestamp_ms bigint,
  location_source smallint not null default 0,
  speed_mps double precision,
  status smallint not null default 0,
  trigger_reason smallint not null default 0,
  countdown_sec int,
  countdown_started_at_ms bigint,
  cancelled_at_ms bigint,
  alert_triggered_at_ms bigint,
  resolved_at_ms bigint,
  alert_summary smallint not null default 0,
  repeat_count int not null default 0,
  reference_code text,
  updated_at_ms bigint not null,
  deleted_at_ms bigint,
  server_updated_at timestamptz not null default clock_timestamp(),
  primary key (user_id, id)
);

-- ---------- emergency_alerts (id is the deterministic text key) ----------
create table public.emergency_alerts (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  id text not null,
  accident_id uuid not null,
  contact_id uuid not null,
  contact_name_snapshot text not null,
  phone_snapshot text not null,
  channel smallint not null default 0,
  kind smallint not null default 1,
  message text not null,
  status smallint not null default 0,
  retry_count int not null default 0,
  next_retry_at_ms bigint,
  created_at_ms bigint not null,
  last_attempt_at_ms bigint,
  sent_at_ms bigint,
  delivered_at_ms bigint,
  error_code text,
  error_message text,
  updated_at_ms bigint not null,
  deleted_at_ms bigint,
  server_updated_at timestamptz not null default clock_timestamp(),
  primary key (user_id, id)
);

-- ---------- indexes for incremental pull ----------
create index on public.app_settings (user_id, server_updated_at);
create index on public.emergency_contacts (user_id, server_updated_at);
create index on public.trips (user_id, server_updated_at);
create index on public.accidents (user_id, server_updated_at);
create index on public.emergency_alerts (user_id, server_updated_at);

-- ---------- triggers ----------
create trigger t_ts before insert or update on public.profiles
  for each row execute function public.set_server_updated_at();

create trigger t_ts before insert or update on public.app_settings
  for each row execute function public.set_server_updated_at();
create trigger t_lww before update on public.app_settings
  for each row execute function public.reject_older_write();

create trigger t_ts before insert or update on public.emergency_contacts
  for each row execute function public.set_server_updated_at();
create trigger t_lww before update on public.emergency_contacts
  for each row execute function public.reject_older_write();

create trigger t_ts before insert or update on public.trips
  for each row execute function public.set_server_updated_at();
create trigger t_lww before update on public.trips
  for each row execute function public.reject_older_write();

create trigger t_ts before insert or update on public.accidents
  for each row execute function public.set_server_updated_at();
create trigger t_lww before update on public.accidents
  for each row execute function public.reject_older_write();

create trigger t_ts before insert or update on public.emergency_alerts
  for each row execute function public.set_server_updated_at();
create trigger t_lww before update on public.emergency_alerts
  for each row execute function public.reject_older_write();

-- ---------- Row Level Security: each user sees only his rows ----------
alter table public.profiles            enable row level security;
alter table public.app_settings        enable row level security;
alter table public.emergency_contacts  enable row level security;
alter table public.trips               enable row level security;
alter table public.accidents           enable row level security;
alter table public.emergency_alerts    enable row level security;

create policy profiles_own on public.profiles for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy settings_own on public.app_settings for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy contacts_own on public.emergency_contacts for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy trips_own on public.trips for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy accidents_own on public.accidents for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy alerts_own on public.emergency_alerts for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

-- ---------- privileges: anonymous role gets nothing ----------
revoke all on public.profiles, public.app_settings, public.emergency_contacts,
              public.trips, public.accidents, public.emergency_alerts from anon;
grant select, insert, update, delete on public.profiles, public.app_settings,
              public.emergency_contacts, public.trips, public.accidents,
              public.emergency_alerts to authenticated;

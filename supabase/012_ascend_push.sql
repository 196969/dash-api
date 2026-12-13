-- Item 581 · Dash Ascend phone notifications (Web Push), 13 Dec 2026. Runs after 011_ascend_ms_verified.sql. Re-runnable.
-- 1. The server's own signing key pair (VAPID). The server makes it on first use and keeps it here. No person ever sees or pastes
--    the private half, and no browser can read this table: only DashRite's server, with the service key, reads it.
-- 2. The devices a person turned notifications on for. Written and read only by DashRite's server after it has checked the
--    signed-in person; a browser cannot list, read or change anyone's devices.
-- Notifications carry the same nudges as the reminder emails (check-in, survey, review due) and follow the same switches:
-- the company's email setting and the person's own reminders setting.

create table if not exists public.ascend_push_keys (
  id int primary key default 1 check (id = 1),
  public_key text not null,
  private_key text not null,
  created_at timestamptz not null default now()
);
alter table public.ascend_push_keys enable row level security;
revoke all on public.ascend_push_keys from anon, authenticated, public;

create table if not exists public.ascend_push_subs (
  endpoint text primary key check (endpoint ~ '^https://'),
  company_id uuid not null references public.ascend_companies(id) on delete cascade,
  person_id uuid not null references public.ascend_people(id) on delete cascade,
  p256dh text not null,
  auth text not null,
  label text check (label is null or char_length(label) <= 80),
  created_at timestamptz not null default now(),
  last_ok timestamptz
);
create index if not exists ascend_push_subs_person on public.ascend_push_subs (person_id);
alter table public.ascend_push_subs enable row level security;
revoke all on public.ascend_push_subs from anon, authenticated, public;

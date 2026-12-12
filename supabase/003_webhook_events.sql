-- Item 560 · the event store for /api/hooks. Runs after 002, in the Supabase SQL editor. Written only by the backend's service role;
-- nobody reads it from the browser directly.
create table if not exists public.webhook_events (
  id          bigserial primary key,
  received_at timestamptz not null default now(),
  source      text not null check (source in ('qbo')),
  realm       text, entity text, entity_id text, operation text, changed_at text
);
alter table public.webhook_events enable row level security;
create index if not exists webhook_events_received on public.webhook_events (received_at desc);

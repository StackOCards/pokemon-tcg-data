-- PocketBoo initial schema
-- Two-person relationships, provider-independent statuses, opt-in sharing,
-- and RLS on every user table. OAuth credentials live in a table no client
-- role can read; only Edge Functions (service role) touch them.

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text check (char_length(display_name) <= 40),
  character_id text not null check (character_id in ('bun', 'bloop', 'mochi', 'boo', 'pip', 'sprout')),
  character_name text check (char_length(character_name) <= 24),
  character_color text not null default 'vanilla'
    check (character_color in ('vanilla', 'rose', 'peach', 'butter', 'mint', 'sky', 'lilac', 'peony', 'lily')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.relationships (
  id uuid primary key default gen_random_uuid(),
  user_a uuid not null references public.profiles (id) on delete cascade,   -- inviter
  user_b uuid references public.profiles (id) on delete cascade,            -- accepter
  invite_code text unique,
  status text not null default 'pending' check (status in ('pending', 'active', 'ended')),
  created_at timestamptz not null default now(),
  accepted_at timestamptz,
  ended_at timestamptz,
  check (user_a <> user_b),
  check (status <> 'active' or user_b is not null)
);

-- One open invite / active relationship per person (MVP: exactly two people).
create unique index relationships_one_open_per_inviter
  on public.relationships (user_a) where status in ('pending', 'active');
create unique index relationships_one_active_per_accepter
  on public.relationships (user_b) where status = 'active';

create table public.wearable_connections (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  provider text not null check (provider in ('whoop', 'oura')),
  connected boolean not null default false,
  status text not null default 'disconnected' check (status in ('connected', 'error', 'disconnected')),
  last_synced_at timestamptz,
  last_error text,
  created_at timestamptz not null default now(),
  unique (user_id, provider)
);

-- Encrypted OAuth tokens (AES-GCM, key held only by Edge Functions).
-- RLS enabled with NO policies + privileges revoked => invisible to clients.
create table public.wearable_credentials (
  user_id uuid not null references public.profiles (id) on delete cascade,
  provider text not null check (provider in ('whoop', 'oura')),
  access_token_enc text not null,
  refresh_token_enc text,
  expires_at timestamptz,
  scope text,
  provider_user_id text,
  updated_at timestamptz not null default now(),
  primary key (user_id, provider)
);

-- Short-lived OAuth state for CSRF protection. Service role only.
create table public.oauth_states (
  state text primary key,
  user_id uuid not null references public.profiles (id) on delete cascade,
  provider text not null check (provider in ('whoop', 'oura')),
  created_at timestamptz not null default now()
);

create table public.partner_statuses (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  status text not null default 'unknown'
    check (status in ('sleeping', 'awake', 'exercising', 'stressed', 'recovering', 'unknown')),
  confidence numeric check (confidence is null or (confidence >= 0 and confidence <= 1)),
  source text check (source is null or source in ('whoop', 'oura', 'simulated')),
  observed_at timestamptz,
  updated_at timestamptz not null default now()
);

create table public.sharing_preferences (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  sharing_enabled boolean not null default false,
  share_sleep boolean not null default true,
  share_activity boolean not null default true,
  share_recovery boolean not null default false,
  share_stress boolean not null default false,
  updated_at timestamptz not null default now()
);

create table public.partner_interactions (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references public.profiles (id) on delete cascade,
  receiver_id uuid not null references public.profiles (id) on delete cascade,
  interaction_type text not null check (interaction_type in ('hug', 'heart')),
  created_at timestamptz not null default now(),
  read_at timestamptz,
  check (sender_id <> receiver_id)
);
create index partner_interactions_receiver_unread
  on public.partner_interactions (receiver_id, created_at desc) where read_at is null;

-- ---------------------------------------------------------------------------
-- Helpers (security definer, fixed search_path)
-- ---------------------------------------------------------------------------

-- The active partner of `uid`, or null.
create or replace function public.partner_of(uid uuid)
returns uuid
language sql stable security definer set search_path = public
as $$
  select case when r.user_a = uid then r.user_b else r.user_a end
  from public.relationships r
  where r.status = 'active' and (r.user_a = uid or r.user_b = uid)
  limit 1
$$;

create or replace function public.is_active_partner(other uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select auth.uid() is not null and other is not null and public.partner_of(auth.uid()) = other
$$;

-- Whether the caller may see `owner`'s status right now: must be the active
-- partner, owner must have sharing on, and the status category must be shared.
create or replace function public.can_view_status(owner uuid, st text)
returns boolean
language sql stable security definer set search_path = public
as $$
  select public.is_active_partner(owner) and exists (
    select 1 from public.sharing_preferences sp
    where sp.user_id = owner
      and sp.sharing_enabled
      and case st
            when 'sleeping'   then sp.share_sleep
            when 'awake'      then sp.share_sleep or sp.share_activity
            when 'exercising' then sp.share_activity
            when 'recovering' then sp.share_recovery
            when 'stressed'   then sp.share_stress
            else true
          end
  )
$$;

-- Guard: nobody can be in two active relationships via either column.
create or replace function public.enforce_single_active_relationship()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  if new.status = 'active' then
    if exists (
      select 1 from public.relationships r
      where r.id <> new.id and r.status = 'active'
        and (r.user_a in (new.user_a, new.user_b) or r.user_b in (new.user_a, new.user_b))
    ) then
      raise exception 'One of you is already paired with someone else.' using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;

create trigger relationships_single_active
  before insert or update on public.relationships
  for each row execute function public.enforce_single_active_relationship();

-- New profile => default sharing prefs (OFF) + unknown status row.
create or replace function public.handle_new_profile()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  insert into public.sharing_preferences (user_id) values (new.id) on conflict do nothing;
  insert into public.partner_statuses (user_id) values (new.id) on conflict do nothing;
  return new;
end;
$$;

create trigger profiles_after_insert
  after insert on public.profiles
  for each row execute function public.handle_new_profile();

create or replace function public.touch_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create trigger profiles_touch before update on public.profiles
  for each row execute function public.touch_updated_at();
create trigger sharing_touch before update on public.sharing_preferences
  for each row execute function public.touch_updated_at();

-- ---------------------------------------------------------------------------
-- Row Level Security
-- ---------------------------------------------------------------------------

alter table public.profiles enable row level security;
alter table public.relationships enable row level security;
alter table public.wearable_connections enable row level security;
alter table public.wearable_credentials enable row level security;
alter table public.oauth_states enable row level security;
alter table public.partner_statuses enable row level security;
alter table public.sharing_preferences enable row level security;
alter table public.partner_interactions enable row level security;

-- profiles: own row read/write; active partner can read.
create policy profiles_select on public.profiles for select to authenticated
  using (id = auth.uid() or public.is_active_partner(id));
create policy profiles_insert on public.profiles for insert to authenticated
  with check (id = auth.uid());
create policy profiles_update on public.profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

-- relationships: members can read; all writes go through RPCs below.
create policy relationships_select on public.relationships for select to authenticated
  using (auth.uid() in (user_a, user_b));

-- wearable_connections: own metadata only. Writes happen in Edge Functions
-- so connection state can't drift from the stored credentials.
create policy wearable_connections_select on public.wearable_connections for select to authenticated
  using (user_id = auth.uid());

-- wearable_credentials / oauth_states: no policies at all (service role only).
revoke all on public.wearable_credentials from anon, authenticated;
revoke all on public.oauth_states from anon, authenticated;

-- partner_statuses: own row, or partner's row if they share that category.
-- No client writes (backend sync + set_simulated_status RPC only).
create policy partner_statuses_select on public.partner_statuses for select to authenticated
  using (user_id = auth.uid() or public.can_view_status(user_id, status));

-- sharing_preferences: own row read/write; partner may read (to show "paused").
create policy sharing_select on public.sharing_preferences for select to authenticated
  using (user_id = auth.uid() or public.is_active_partner(user_id));
create policy sharing_insert on public.sharing_preferences for insert to authenticated
  with check (user_id = auth.uid());
create policy sharing_update on public.sharing_preferences for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- partner_interactions: read what you sent or received; send only to your
-- active partner; receivers mark read via RPC.
create policy interactions_select on public.partner_interactions for select to authenticated
  using (auth.uid() in (sender_id, receiver_id));
create policy interactions_insert on public.partner_interactions for insert to authenticated
  with check (sender_id = auth.uid() and public.is_active_partner(receiver_id));

-- Belt and braces: anon gets nothing anywhere.
revoke all on all tables in schema public from anon;

-- ---------------------------------------------------------------------------
-- RPCs (security definer; every one keys off auth.uid())
-- ---------------------------------------------------------------------------

create or replace function public.require_user()
returns uuid language plpgsql stable as $$
begin
  if auth.uid() is null then
    raise exception 'Not signed in.' using errcode = '28000';
  end if;
  return auth.uid();
end;
$$;

-- Create (or return the existing) invite code for the caller.
create or replace function public.create_invite()
returns text
language plpgsql security definer set search_path = public
as $$
declare
  me uuid := public.require_user();
  existing public.relationships;
  code text;
  alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; -- no 0/O/1/I
  i int;
begin
  if not exists (select 1 from public.profiles where id = me) then
    raise exception 'Create your creature first.' using errcode = 'P0001';
  end if;
  if public.partner_of(me) is not null then
    raise exception 'You''re already paired.' using errcode = 'P0001';
  end if;
  select * into existing from public.relationships where user_a = me and status = 'pending';
  if found then
    return existing.invite_code;
  end if;
  loop
    code := '';
    for i in 1..6 loop
      code := code || substr(alphabet, 1 + (get_byte(gen_random_bytes(1), 0) % length(alphabet)), 1);
    end loop;
    begin
      insert into public.relationships (user_a, invite_code) values (me, code);
      return code;
    exception when unique_violation then
      -- extremely unlikely collision; try again
    end;
  end loop;
end;
$$;

-- Accept an invite as the caller. The caller can only ever add *themselves*.
create or replace function public.accept_invite(invite_code text)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  me uuid := public.require_user();
  rel public.relationships;
  cleaned text := upper(regexp_replace(coalesce(invite_code, ''), '[^A-Za-z0-9]', '', 'g'));
begin
  if not exists (select 1 from public.profiles where id = me) then
    raise exception 'Create your creature first.' using errcode = 'P0001';
  end if;
  select * into rel from public.relationships r
    where r.invite_code = cleaned and r.status = 'pending'
    for update;
  if not found then
    raise exception 'That invite code isn''t valid anymore.' using errcode = 'P0001';
  end if;
  if rel.user_a = me then
    raise exception 'That''s your own invite — share it with your person.' using errcode = 'P0001';
  end if;
  if public.partner_of(me) is not null or public.partner_of(rel.user_a) is not null then
    raise exception 'One of you is already paired with someone else.' using errcode = 'P0001';
  end if;
  -- My own outstanding invite is no longer needed.
  update public.relationships set status = 'ended', ended_at = now(), invite_code = null
    where user_a = me and status = 'pending';
  update public.relationships
    set user_b = me, status = 'active', accepted_at = now(), invite_code = null
    where id = rel.id;
  return rel.id;
end;
$$;

-- End the caller's active relationship or cancel their pending invite.
create or replace function public.unlink_partner()
returns void
language plpgsql security definer set search_path = public
as $$
declare
  me uuid := public.require_user();
begin
  update public.relationships
    set status = 'ended', ended_at = now(), invite_code = null
    where status in ('pending', 'active') and (user_a = me or user_b = me);
end;
$$;

create or replace function public.send_interaction(kind text)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  me uuid := public.require_user();
  partner uuid := public.partner_of(me);
  new_id uuid;
begin
  if partner is null then
    raise exception 'Pair with your Boo first.' using errcode = 'P0001';
  end if;
  if kind not in ('hug', 'heart') then
    raise exception 'Unknown interaction.' using errcode = 'P0001';
  end if;
  -- Gentle rate limit: 30 per hour.
  if (select count(*) from public.partner_interactions
      where sender_id = me and created_at > now() - interval '1 hour') >= 30 then
    raise exception 'That''s a lot of love! Try again in a bit.' using errcode = 'P0001';
  end if;
  insert into public.partner_interactions (sender_id, receiver_id, interaction_type)
    values (me, partner, kind) returning id into new_id;
  return new_id;
end;
$$;

create or replace function public.mark_interactions_read()
returns void
language plpgsql security definer set search_path = public
as $$
begin
  update public.partner_interactions set read_at = now()
    where receiver_id = public.require_user() and read_at is null;
end;
$$;

-- Explicit, labelled test status for people without a wearable. Refused
-- while a real wearable is connected so fake data never masks real data.
create or replace function public.set_simulated_status(new_status text)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  me uuid := public.require_user();
begin
  if new_status not in ('sleeping', 'awake', 'exercising', 'stressed', 'recovering', 'unknown') then
    raise exception 'Unknown status.' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.wearable_connections where user_id = me and connected) then
    raise exception 'Disconnect your wearable to use a simulated status.' using errcode = 'P0001';
  end if;
  insert into public.partner_statuses (user_id, status, confidence, source, observed_at, updated_at)
    values (me, new_status, null, 'simulated', now(), now())
  on conflict (user_id) do update
    set status = excluded.status, confidence = null, source = 'simulated',
        observed_at = now(), updated_at = now();
end;
$$;

-- Everything the app needs in one round trip. SECURITY INVOKER: every read
-- below goes through the RLS policies above.
create or replace function public.get_dashboard()
returns jsonb
language plpgsql stable security invoker set search_path = public
as $$
declare
  me uuid := public.require_user();
  rel public.relationships;
  partner uuid;
  result jsonb;
begin
  select * into rel from public.relationships r
    where r.status in ('active', 'pending') and (r.user_a = me or r.user_b = me)
    order by (r.status = 'active') desc, r.created_at desc
    limit 1;
  if found and rel.status = 'active' then
    partner := case when rel.user_a = me then rel.user_b else rel.user_a end;
  end if;

  select jsonb_build_object(
    'me', (select to_jsonb(p) - 'created_at' - 'updated_at' from public.profiles p where p.id = me),
    'sharing', (select to_jsonb(s) - 'user_id' - 'updated_at' from public.sharing_preferences s where s.user_id = me),
    'my_status', (select to_jsonb(ps) from public.partner_statuses ps where ps.user_id = me),
    'wearables', coalesce((select jsonb_agg(jsonb_build_object(
        'provider', w.provider, 'status', w.status,
        'last_synced_at', w.last_synced_at, 'last_error', w.last_error))
      from public.wearable_connections w where w.user_id = me), '[]'::jsonb),
    'relationship', case when rel.id is null then null else jsonb_build_object(
        'id', rel.id, 'status', rel.status,
        'invite_code', case when rel.user_a = me then rel.invite_code end,
        'is_inviter', rel.user_a = me) end,
    'partner', case when partner is null then null else (
      select jsonb_build_object(
        'id', p.id, 'display_name', p.display_name, 'character_id', p.character_id,
        'character_name', p.character_name, 'character_color', p.character_color,
        'sharing_enabled', coalesce((select s.sharing_enabled from public.sharing_preferences s where s.user_id = p.id), false),
        -- RLS returns no row if the partner isn't sharing this category.
        'status', (select to_jsonb(ps) from public.partner_statuses ps where ps.user_id = p.id))
      from public.profiles p where p.id = partner) end,
    'unread_interactions', coalesce((select jsonb_agg(jsonb_build_object(
        'id', i.id, 'interaction_type', i.interaction_type, 'created_at', i.created_at)
        order by i.created_at desc)
      from public.partner_interactions i
      where i.receiver_id = me and i.read_at is null), '[]'::jsonb)
  ) into result;
  return result;
end;
$$;

-- Lock down function execution: authenticated users only.
revoke execute on function public.create_invite(), public.accept_invite(text), public.unlink_partner(),
  public.send_interaction(text), public.mark_interactions_read(), public.set_simulated_status(text),
  public.get_dashboard() from public, anon;
grant execute on function public.create_invite(), public.accept_invite(text), public.unlink_partner(),
  public.send_interaction(text), public.mark_interactions_read(), public.set_simulated_status(text),
  public.get_dashboard() to authenticated;

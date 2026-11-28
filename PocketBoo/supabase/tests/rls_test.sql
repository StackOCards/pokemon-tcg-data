-- RLS / authorization tests with three accounts:
--   A and B pair up; C is an unrelated third party who must see nothing.
-- Run via tools/db/run_rls_tests.sh (plain Postgres + Supabase shim).

\set A '00000000-0000-0000-0000-00000000000a'
\set B '00000000-0000-0000-0000-00000000000b'
\set C '00000000-0000-0000-0000-00000000000c'

-- Helper: assert a boolean, with a message.
create or replace function pg_temp.check(ok boolean, msg text) returns void language plpgsql as $$
begin
  if not coalesce(ok, false) then raise exception 'ASSERTION FAILED: %', msg; end if;
  raise notice 'ok - %', msg;
end $$;

-- Helper: assert that a statement fails.
create or replace function pg_temp.fails(stmt text, msg text) returns void language plpgsql as $$
begin
  begin
    execute stmt;
  exception when others then
    raise notice 'ok - % (%)', msg, sqlerrm;
    return;
  end;
  raise exception 'ASSERTION FAILED (no error): %', msg;
end $$;
grant execute on all functions in schema pg_temp to public;

insert into auth.users (id, email) values (:'A', 'a@test'), (:'B', 'b@test'), (:'C', 'c@test');

-- Each user creates their own profile -----------------------------------------
set role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', :'A')::text, false);
insert into profiles (id, display_name, character_id, character_name, character_color) values (:'A', 'Alex', 'bun', 'Bunny', 'rose');
select pg_temp.fails(format('insert into profiles (id, character_id) values (%L, ''pip'')', :'B'), 'A cannot create a profile for B');

select set_config('request.jwt.claims', json_build_object('sub', :'B')::text, false);
insert into profiles (id, display_name, character_id) values (:'B', 'Blair', 'boo');
select set_config('request.jwt.claims', json_build_object('sub', :'C')::text, false);
insert into profiles (id, display_name, character_id) values (:'C', 'Casey', 'pip');

-- Defaults: sharing is OFF.
select pg_temp.check((select not sharing_enabled from sharing_preferences where user_id = :'C'), 'sharing defaults to off');

-- Pairing ----------------------------------------------------------------------
select set_config('request.jwt.claims', json_build_object('sub', :'A')::text, false);
select create_invite() as code \gset
select pg_temp.check(length(:'code') = 6, 'invite code has 6 chars');
select pg_temp.check(create_invite() = :'code', 'create_invite is idempotent while pending');
select pg_temp.fails(format('select accept_invite(%L)', :'code'), 'cannot accept your own invite');

select set_config('request.jwt.claims', json_build_object('sub', :'C')::text, false);
select pg_temp.check((select count(*) = 0 from relationships), 'C cannot see A''s pending relationship');
select pg_temp.check((select count(*) = 0 from profiles where id = :'A'), 'C cannot read A''s profile');

select set_config('request.jwt.claims', json_build_object('sub', :'B')::text, false);
select pg_temp.check((select count(*) = 0 from profiles where id = :'A'), 'B cannot read A''s profile before pairing');
select pg_temp.fails('select accept_invite(''ZZZZZZ'')', 'bogus code rejected');
select accept_invite(lower(:'code')) is not null as accepted;  -- case-insensitive
select pg_temp.check((select count(*) = 1 from profiles where id = :'A'), 'B can read A''s profile after pairing');
select pg_temp.check((select count(*) = 1 from relationships where status = 'active'), 'B sees the active relationship');

select set_config('request.jwt.claims', json_build_object('sub', :'C')::text, false);
select pg_temp.fails(format('select accept_invite(%L)', :'code'), 'used code cannot be reused by C');
select create_invite() as c_code \gset
select set_config('request.jwt.claims', json_build_object('sub', :'B')::text, false);
select pg_temp.fails(format('select accept_invite(%L)', :'c_code'), 'B cannot join a second relationship');

-- Status visibility ----------------------------------------------------------------
reset role;
-- backend sync (service role) writes A's status
set role service_role;
update partner_statuses set status = 'sleeping', source = 'whoop', confidence = 0.9, observed_at = now(), updated_at = now()
  where user_id = :'A';
set role authenticated;

select set_config('request.jwt.claims', json_build_object('sub', :'B')::text, false);
select pg_temp.check((select count(*) = 0 from partner_statuses where user_id = :'A'), 'B cannot see A''s status while A''s sharing is off');
-- No UPDATE policy: a direct update silently matches 0 rows (verified below).
update partner_statuses set status = 'awake' where user_id = :'B';
reset role;
select pg_temp.check((select status = 'unknown' from partner_statuses where user_id = :'B'), 'B''s direct status update had no effect');
set role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', :'B')::text, false);
select pg_temp.fails(format('insert into partner_statuses (user_id, status) values (%L, ''awake'')', :'C'), 'B cannot insert statuses');
update sharing_preferences set sharing_enabled = true where user_id = :'A';
select set_config('request.jwt.claims', json_build_object('sub', :'A')::text, false);
select pg_temp.check((select not sharing_enabled from sharing_preferences where user_id = :'A'), 'B cannot change A''s sharing preferences');

-- A opts in
update sharing_preferences set sharing_enabled = true where user_id = :'A';
select set_config('request.jwt.claims', json_build_object('sub', :'B')::text, false);
select pg_temp.check((select status = 'sleeping' from partner_statuses where user_id = :'A'), 'B sees A sleeping once A shares');
select pg_temp.check((get_dashboard()->'partner'->'status'->>'status') = 'sleeping', 'dashboard shows partner status');
select pg_temp.check((get_dashboard()->'partner'->>'display_name') = 'Alex', 'dashboard shows partner profile');

select set_config('request.jwt.claims', json_build_object('sub', :'C')::text, false);
select pg_temp.check((select count(*) = 0 from partner_statuses where user_id = :'A'), 'C never sees A''s status');
select pg_temp.check((get_dashboard()->'partner') = 'null'::jsonb, 'C''s dashboard has no partner');

-- Category controls: A hides sleep
select set_config('request.jwt.claims', json_build_object('sub', :'A')::text, false);
update sharing_preferences set share_sleep = false where user_id = :'A';
select set_config('request.jwt.claims', json_build_object('sub', :'B')::text, false);
select pg_temp.check((select count(*) = 0 from partner_statuses where user_id = :'A'), 'hidden category (sleep) is not visible');
select pg_temp.check((get_dashboard()->'partner'->'status') = 'null'::jsonb, 'dashboard hides the hidden category');

-- Stress is off by default
reset role;
update partner_statuses set status = 'stressed', confidence = 0.35 where user_id = :'A';
set role authenticated;
select pg_temp.check((select count(*) = 0 from partner_statuses where user_id = :'A'), 'stress hidden by default');

-- Pause sharing hides everything
select set_config('request.jwt.claims', json_build_object('sub', :'A')::text, false);
update sharing_preferences set share_sleep = true, share_stress = true where user_id = :'A';
select set_config('request.jwt.claims', json_build_object('sub', :'B')::text, false);
select pg_temp.check((select count(*) = 1 from partner_statuses where user_id = :'A'), 'stress visible once opted in');
select set_config('request.jwt.claims', json_build_object('sub', :'A')::text, false);
update sharing_preferences set sharing_enabled = false where user_id = :'A';
select set_config('request.jwt.claims', json_build_object('sub', :'B')::text, false);
select pg_temp.check((select count(*) = 0 from partner_statuses where user_id = :'A'), 'pausing sharing hides status');
select pg_temp.check((get_dashboard()->'partner'->>'sharing_enabled')::boolean = false, 'partner sees "paused"');

-- Credentials are invisible to clients ------------------------------------------------
reset role;
insert into wearable_credentials (user_id, provider, access_token_enc) values (:'A', 'whoop', 'ciphertext');
insert into wearable_connections (user_id, provider, connected, status) values (:'A', 'whoop', true, 'connected');
set role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', :'A')::text, false);
select pg_temp.fails('select * from wearable_credentials', 'even the owner cannot read their own tokens');
select pg_temp.fails('select * from oauth_states', 'oauth_states not readable');
select pg_temp.check((select count(*) = 1 from wearable_connections), 'owner sees own connection metadata');
select pg_temp.fails('select set_simulated_status(''awake'')', 'simulated status refused while a wearable is connected');
select set_config('request.jwt.claims', json_build_object('sub', :'B')::text, false);
select pg_temp.check((select count(*) = 0 from wearable_connections), 'partner cannot see connection metadata');

-- Simulated status (B has no wearable) ------------------------------------------------
select set_simulated_status('exercising');
select pg_temp.check((select source = 'simulated' from partner_statuses where user_id = :'B'), 'simulated status is labelled');

-- Interactions --------------------------------------------------------------------------
select send_interaction('hug') is not null as sent;
select pg_temp.fails('select send_interaction(''slap'')', 'unknown interaction type rejected');
select pg_temp.fails(format('insert into partner_interactions (sender_id, receiver_id, interaction_type) values (%L, %L, ''hug'')', :'A', :'B'),
  'cannot forge an interaction from someone else');
select set_config('request.jwt.claims', json_build_object('sub', :'C')::text, false);
select pg_temp.fails('select send_interaction(''hug'')', 'unpaired C cannot send hugs');
select pg_temp.fails(format('insert into partner_interactions (sender_id, receiver_id, interaction_type) values (%L, %L, ''hug'')', :'C', :'A'),
  'C cannot insert a hug to A directly');
select pg_temp.check((select count(*) = 0 from partner_interactions), 'C sees no interactions');
select set_config('request.jwt.claims', json_build_object('sub', :'A')::text, false);
select pg_temp.check(jsonb_array_length(get_dashboard()->'unread_interactions') = 1, 'A has one unread hug');
select mark_interactions_read();
select pg_temp.check(jsonb_array_length(get_dashboard()->'unread_interactions') = 0, 'hug marked read');

-- Unlink ------------------------------------------------------------------------------
select unlink_partner();
select set_config('request.jwt.claims', json_build_object('sub', :'B')::text, false);
select pg_temp.check((select count(*) = 0 from profiles where id = :'A'), 'after unlink B cannot read A''s profile');
select pg_temp.check((get_dashboard()->'partner') = 'null'::jsonb, 'after unlink dashboard has no partner');
select pg_temp.fails('select send_interaction(''hug'')', 'cannot hug after unlinking');

-- Anonymous access -----------------------------------------------------------------------
reset role;
set role anon;
select pg_temp.fails('select * from profiles', 'anon cannot read profiles');
select pg_temp.fails('select get_dashboard()', 'anon cannot call get_dashboard');
reset role;

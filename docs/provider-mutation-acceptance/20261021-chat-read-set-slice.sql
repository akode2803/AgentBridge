-- Production slice of the "Chat read checks once per statement" section for
-- eakewaaqbilmtswbbxix, 2026-10-21. Apply behind `set local lock_timeout = '5s'`.
-- Copied from the end of docs/supabase_schema.sql with ONE difference:
-- production's ab_can_read_chat predates D-018 (a deleted room is readable
-- by its whole tenure; final_members is not consulted), and
-- ab_readable_chats must say exactly what the deployed ab_can_read_chat
-- says, so this copy carries production's tenure-only clause. When D-018
-- reaches production, apply the schema file's version of this section with
-- it. Same rows, same room ids: only the cost changes (one set per
-- statement instead of two definer calls and a meta lookup per row).

-- ---------------------------------------------------------------------------
-- Chat read checks once per statement (2026-10-21). Idempotent; paste and Run.
--
-- ab_docs_member_select called ab_root_ok and ab_can_read_chat for every
-- row a query touched, and ab_chat_ids called them for every candidate
-- chat. Definer functions are never inlined, so each row paid two calls
-- and a meta.json lookup. On production (4.8k docs, 136 rooms) a member's
-- read of one room's 29 docs took 4.7 s and ab_chat_ids 7.1 s; with five
-- processes reading, queries queued and messages took 10-14 s to arrive.
--
-- ab_member_roots and ab_readable_chats give the same answers as a set:
-- the caller's roots, and every (root, chat) whose meta.json lets the
-- caller read it. An uncorrelated IN (subquery) is computed once per
-- statement and then probed per row. ab_readable_chats applies
-- ab_can_read_chat's rule to all metas at once, so the two must say the
-- same thing (tests/test_supabase_admin.py compares them). Both run as the
-- definer for ab_member's reason: they read the tables whose policies call
-- them. They return only what the caller can already read. The insert,
-- update and delete policies, ab_logs and the other ab_can_read_chat
-- callers keep the per-row form.
create or replace function public.ab_member_roots()
returns setof text
language sql stable security definer set search_path = pg_catalog as $$
  select u.root from public.ab_members u
  where u.uid = (select auth.uid()) and u.revoked_at is null
    and u.username <> ''
$$;
revoke all on function public.ab_member_roots()
  from public, anon, authenticated;
grant execute on function public.ab_member_roots() to authenticated;

create or replace function public.ab_readable_chats()
returns table (root text, chat_id text)
language sql stable security definer set search_path = pg_catalog as $$
  select m.root, pg_catalog.split_part(m.path, '/', 2)
  from public.ab_members u
  join public.ab_docs m on m.root = u.root
  where u.uid = (select auth.uid()) and u.revoked_at is null
    and u.username <> ''
    and m.path like 'chats/%/meta.json'
    and m.path = 'chats/' || pg_catalog.split_part(m.path, '/', 2) || '/meta.json'
    and (
      m.data->'members' ? u.username
      or (
        m.data @> '{"deleted": true}'::jsonb
        and m.data->'tenure' ? u.username
      )
    )
$$;
revoke all on function public.ab_readable_chats()
  from public, anon, authenticated;
grant execute on function public.ab_readable_chats() to authenticated;

drop policy if exists ab_docs_member_select on public.ab_docs;
create policy ab_docs_member_select on public.ab_docs
for select to authenticated using (
  root in (select public.ab_member_roots())
  and (
    path not like 'chats/%'
    or (root, public.ab_chat_of(path)) in (
      select r.root, r.chat_id from public.ab_readable_chats() r)
  )
);

create or replace function public.ab_chat_ids(p_root text)
returns table (chat_id text)
language sql stable security definer set search_path = pg_catalog as $$
  with candidates as (
    select distinct l.chat_id
    from public.ab_logs l
    where l.root = p_root
    union
    select distinct pg_catalog.split_part(d.path, '/', 2)
    from public.ab_docs d
    where d.root = p_root and d.path like 'chats/%' and not d.deleted
  )
  select c.chat_id
  from candidates c
  where c.chat_id <> ''
    and (
      auth.role() = 'service_role'
      or c.chat_id in (
        select r.chat_id from public.ab_readable_chats() r
        where r.root = p_root)
    )
$$;
revoke all on function public.ab_chat_ids(text)
  from public, anon, authenticated;
grant execute on function public.ab_chat_ids(text)
  to authenticated, service_role;

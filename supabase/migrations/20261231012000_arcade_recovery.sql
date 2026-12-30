-- 짱가오락실 공용 계정. 운영자만 본인 확인 후 SQL Editor에서
-- select arcade_private.issue_code('아이디'); 로 15분짜리 코드를 발급한다.
begin;
create schema if not exists arcade_private;
revoke all on schema arcade_private from public, anon, authenticated, service_role;

create table if not exists arcade_private.recovery (
  uid uuid not null references public.yut_users(id) on delete cascade,
  backup boolean not null,
  selector text not null,
  code_hash bytea not null,
  expires_at timestamptz not null,
  attempts integer not null default 0,
  last_try timestamptz,
  primary key (uid, backup)
);
alter table arcade_private.recovery enable row level security;
revoke all on arcade_private.recovery from public, anon, authenticated, service_role;

create or replace function arcade_private.issue_code(p_name text, p_backup boolean default false)
returns text language plpgsql set search_path = '' as $$
declare
  u uuid;
  c text := encode(extensions.gen_random_bytes(16),'hex');
begin
  select id into strict u from public.yut_users where lower(username)=lower(btrim(p_name)) for update;
  insert into arcade_private.recovery(uid,backup,selector,code_hash,expires_at)
  values(u,p_backup,left(c,8),extensions.digest(c,'sha256'),
    clock_timestamp() + case when p_backup then interval '1 year' else interval '15 minutes' end)
  on conflict (uid,backup) do update set selector=excluded.selector, code_hash=excluded.code_hash,
    expires_at=excluded.expires_at, attempts=0, last_try=null;
  return upper(concat_ws('-',left(c,8),substr(c,9,8),substr(c,17,8),right(c,8)));
end $$;
revoke all on function arcade_private.issue_code(text,boolean) from public, anon, authenticated, service_role;

-- Serialize login with redemption so a concurrent login cannot issue a stale session.
create or replace function public.yut_login(p_name text, p_pw text) returns json
language plpgsql security definer set search_path = '' as $$
declare u public.yut_users;
begin
  select * into u from public.yut_users where lower(username)=lower(btrim(coalesce(p_name,''))) for update;
  if u.id is null then perform pg_sleep(0.4); return json_build_object('error','bad_login'); end if;
  if u.fails>=5 and u.fail_at>clock_timestamp()-interval '1 minute' then
    return json_build_object('error','too_many');
  end if;
  if u.pw_hash is distinct from extensions.crypt(coalesce(p_pw,''),u.pw_hash) then
    update public.yut_users set fails=case when fail_at>clock_timestamp()-interval '1 minute'
      then fails+1 else 1 end,fail_at=clock_timestamp() where id=u.id;
    perform pg_sleep(0.4);
    return json_build_object('error','bad_login');
  end if;
  update public.yut_users set fails=0 where id=u.id;
  return json_build_object('token',public.yut_new_session(u.id),'id',u.id,'name',u.username,'coins',u.coins);
end $$;

-- Recheck the password against the same locked account. A session alone cannot issue a backup.
create or replace function public.arcade_backup_code(p_token text, p_pw text)
returns json language plpgsql security definer set search_path = '' as $$
declare u public.yut_users;
begin
  select * into strict u from public.yut_users where id=public.yut_uid(p_token) for update;
  if public.yut_uid(p_token) is distinct from u.id then raise exception 'no_session'; end if;
  if u.fails>=5 and u.fail_at>clock_timestamp()-interval '1 minute' then
    return json_build_object('error','too_many');
  end if;
  if p_pw is null or length(p_pw) not between 4 and 64 or u.pw_hash is distinct from extensions.crypt(p_pw,u.pw_hash) then
    update public.yut_users set fails=case when fail_at>clock_timestamp()-interval '1 minute'
      then fails+1 else 1 end, fail_at=clock_timestamp() where id=u.id;
    return json_build_object('error','bad_login');
  end if;
  update public.yut_users set fails=0,fail_at=null where id=u.id;
  return json_build_object('code',arcade_private.issue_code(u.username,true));
end $$;
revoke all on function public.arcade_backup_code(text,text) from public, anon, authenticated;
grant execute on function public.arcade_backup_code(text,text) to anon, authenticated;

create or replace function public.arcade_reset_password(p_name text, p_code text, p_new_pw text)
returns json language plpgsql security definer set search_path = '' as $$
declare
  u uuid;
  r arcade_private.recovery;
  c text := lower(regexp_replace(coalesce(p_code,''), '[-[:space:]]', '', 'g'));
  invalid_code json := json_build_object('error','invalid_code');
begin
  if p_new_pw is null or length(p_new_pw) not between 8 and 64 or octet_length(p_new_pw)>72
    or btrim(p_new_pw)='' then return json_build_object('error','new_pw'); end if;
  if c !~ '^[0-9a-f]{32}$' or p_name is null or length(btrim(p_name)) not between 2 and 12 then
    return invalid_code;
  end if;
  -- Check the public prefix first. Knowing a username alone cannot lock out its owner.
  select a.id into u from public.yut_users a where lower(a.username)=lower(btrim(p_name))
    and exists (select 1 from arcade_private.recovery k where k.uid=a.id and k.selector=left(c,8))
    for update;
  if not found then return invalid_code; end if;
  select * into r from arcade_private.recovery where uid=u and selector=left(c,8)
    and expires_at>clock_timestamp() order by (code_hash=extensions.digest(c,'sha256')) desc limit 1 for update;
  if not found then return invalid_code; end if;
  if r.attempts>=5 and r.last_try>clock_timestamp()-interval '1 minute' then
    return json_build_object('error','too_many');
  end if;
  if r.code_hash<>extensions.digest(c,'sha256') then
    update arcade_private.recovery set attempts=case when last_try>clock_timestamp()-interval '1 minute'
      then attempts+1 else 1 end,last_try=clock_timestamp() where uid=u and backup=r.backup;
    return invalid_code;
  end if;
  update public.yut_users set pw_hash=extensions.crypt(p_new_pw,extensions.gen_salt('bf',10)),
    fails=0, fail_at=null where id=u;
  delete from arcade_private.recovery where uid=u;
  delete from public.yut_sessions where user_id=u;
  return json_build_object('ok',true);
end $$;
revoke all on function public.arcade_reset_password(text,text,text) from public, anon, authenticated;
grant execute on function public.arcade_reset_password(text,text,text) to anon, authenticated;
notify pgrst, 'reload schema';
commit;

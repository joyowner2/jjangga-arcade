begin;
create or replace function public.arcade_reset_password(p_name text, p_code text, p_new_pw text)
returns json language plpgsql security definer set search_path = '' as $$
declare
  u uuid;
  r arcade_private.recovery;
  c text := lower(regexp_replace(coalesce(p_code,''), '[-[:space:]]', '', 'g'));
  invalid_code json := json_build_object('error','invalid_code');
begin
  if p_new_pw is null or length(p_new_pw) not between 4 and 64 or octet_length(p_new_pw)>72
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

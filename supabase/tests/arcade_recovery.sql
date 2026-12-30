-- Run in SQL Editor as postgres. All random fixtures are rolled back, even on success.
do $test$
declare
  n text := 'r'||encode(extensions.gen_random_bytes(5),'hex');
  oldpw text := gen_random_uuid()::text;
  newpw text := left(gen_random_uuid()::text,4);
  acc json;
  uid1 uuid;
  sess text;
  other_acct json;
  backup text;
  c text;
  bad text;
  role_name text;
begin
  foreach role_name in array array['anon','authenticated'] loop
    if has_schema_privilege(role_name,'arcade_private','usage')
       or has_table_privilege(role_name,'arcade_private.recovery','select,insert,update,delete')
       or has_function_privilege(role_name,'arcade_private.issue_code(text,boolean)','execute')
       or not has_function_privilege(role_name,'public.arcade_reset_password(text,text,text)','execute')
       or not has_function_privilege(role_name,'public.arcade_backup_code(text,text)','execute')
       or not has_function_privilege(role_name,'public.yut_login(text,text)','execute') then
      raise exception 'bad grants';
    end if;
  end loop;
  acc:=public.yut_signup(n,oldpw);
  uid1:=(acc->>'id')::uuid;
  sess:=acc->>'token';
  other_acct:=public.yut_signup(n||'b',gen_random_uuid()::text);
  perform public.arcade_submit_best(sess,'toast',42);
  update public.yut_users set coins=7321 where id=uid1;
  if public.arcade_backup_code(sess,newpw)->>'error' is distinct from 'bad_login' then raise exception 'reauth'; end if;
  backup:=public.arcade_backup_code(sess,oldpw)->>'code';
  c:=arcade_private.issue_code(n);
  if length(backup) is distinct from 35 or length(c) is distinct from 35 then raise exception 'issuance'; end if;
  if public.arcade_reset_password(n||'b',c,newpw)->>'error' is distinct from 'invalid_code' then raise exception 'wrong account'; end if;
  update arcade_private.recovery as k set expires_at=now()-interval '1 minute' where k.uid=uid1 and not k.backup;
  if public.arcade_reset_password(n,c,newpw)->>'error' is distinct from 'invalid_code' then raise exception 'expired'; end if;
  c:=arcade_private.issue_code(n);
  bad:=left(c,34)||case when right(c,1)='0' then '1' else '0' end;
  for i in 1..5 loop
    if public.arcade_reset_password(n,bad,newpw)->>'error' is distinct from 'invalid_code' then raise exception 'wrong code'; end if;
  end loop;
  if public.arcade_reset_password(n,c,newpw)->>'error' is distinct from 'too_many' then raise exception 'rate'; end if;
  bad:=c;
  c:=arcade_private.issue_code(n);
  if public.arcade_reset_password(n,bad,newpw)->>'error' is distinct from 'invalid_code' then raise exception 'rotation'; end if;
  if public.arcade_reset_password(n,c,left(newpw,3))->>'error' is distinct from 'new_pw' then raise exception 'too short'; end if;
  if public.arcade_reset_password(n,c,repeat('가',25))->>'error' is distinct from 'new_pw' then raise exception 'length'; end if;
  if public.yut_uid(sess) is distinct from uid1 then raise exception 'premature logout'; end if;
  if public.arcade_reset_password(upper(n),lower(c),newpw)->>'ok' is distinct from 'true' then raise exception 'redeem'; end if;
  if exists(select 1 from public.yut_sessions where user_id=uid1)
    or public.yut_uid(other_acct->>'token') is distinct from (other_acct->>'id')::uuid then raise exception 'session scope'; end if;
  if public.arcade_reset_password(n,c,oldpw)->>'error' is distinct from 'invalid_code'
    or public.arcade_reset_password(n,backup,oldpw)->>'error' is distinct from 'invalid_code' then raise exception 'replay'; end if;
  if public.yut_login(n,oldpw)->>'error' is distinct from 'bad_login' then raise exception 'old password'; end if;
  acc:=public.yut_login(n,newpw);
  if (acc->>'id')::uuid is distinct from uid1 or acc->>'coins' is distinct from '7321'
     or not exists(select 1 from public.arcade_highscores where uid=uid1 and game='toast' and score=42) then raise exception 'preservation'; end if;
  backup:=public.arcade_backup_code(acc->>'token',newpw)->>'code';
  if public.arcade_reset_password(n,replace(backup,'-',''),oldpw)->>'ok' is distinct from 'true' then raise exception 'backup'; end if;
  raise exception using errcode='Z1001',message='rollback fixtures';
exception when sqlstate 'Z1001' then null;
end $test$;
select 'recovery checks passed' as tests;

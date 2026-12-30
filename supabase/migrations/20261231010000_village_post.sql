-- Requires the existing arcade account schema (yut_users and yut_uid).
begin;
create schema village_post_private;
revoke all on schema village_post_private from public,anon,authenticated;
create table village_post_private.letters (
  id text primary key check(id ~ '^[a-zA-Z0-9-]{9,48}$'),
  sender uuid not null references public.yut_users(id) on delete cascade,
  recipient uuid not null references public.yut_users(id) on delete cascade,
  body text not null check(length(body)<=180),
  item int not null check(item=0 or item between 2 and 34),
  qty int not null check(qty between 0 and 99),
  sent_at timestamptz not null default clock_timestamp(),
  claimed_by text,
  check(sender<>recipient and ((item=0 and qty=0 and btrim(body)<>'') or (item>0 and qty>0)))
);
create index village_mail_inbox on village_post_private.letters(recipient,sent_at desc);
create index village_mail_sender on village_post_private.letters(sender,sent_at desc);
alter table village_post_private.letters enable row level security;
revoke all on village_post_private.letters from public,anon,authenticated;

create function village_post_private.post(p_token text,p_action text,p_data jsonb)
returns jsonb language plpgsql security definer set search_path = pg_catalog,pg_temp as $$
declare
  me uuid:=public.yut_uid(p_token);
  dest uuid;
  msg_id text:=p_data->>'id';
  ticket text:=p_data->>'ticket';
  m village_post_private.letters%rowtype;
  rows_json jsonb;
begin
  if me is null then raise exception 'no_session'; end if;
  if p_action='list' then
    select coalesce(jsonb_agg(line order by stamp desc),'[]'::jsonb) into rows_json from (
      select v.sent_at as stamp,jsonb_build_object('id',v.id,'name',u.username,'msg',v.body,'item',v.item,'n',v.qty,
       'time',floor(extract(epoch from v.sent_at)*1000)::bigint, 'claimed',v.claimed_by is not null) as line
       from village_post_private.letters v join public.yut_users u on u.id=v.sender
       where v.recipient=me order by v.sent_at desc limit 1000
    ) as rows_to_deliver;
    return jsonb_build_object('letters',rows_json);
  end if;
  if msg_id is null or msg_id !~ '^[a-zA-Z0-9-]{9,48}$' then raise exception 'invalid_post'; end if;
  if p_action='send' then
    perform pg_advisory_xact_lock(72910,hashtext(me::text));
    select * into m from village_post_private.letters where id=msg_id;
    if found then
      if m.sender=me then return jsonb_build_object('sent',true); end if;
      return jsonb_build_object('rejected','conflict');
    end if;
    select u.id into dest from public.yut_users u where u.username=btrim(p_data->>'name');
    if dest is null or dest=me then return jsonb_build_object('rejected','unknown'); end if;
    perform pg_advisory_xact_lock(72911,hashtext(dest::text));
    if (select count(*) from village_post_private.letters where sender=me and sent_at>now()-interval '1 minute')>=20
     or (select count(*) from village_post_private.letters where recipient=dest)>=1000 then
      return jsonb_build_object('rejected','full');
    end if;
    insert into village_post_private.letters(id,sender,recipient,body,item,qty)
      values(msg_id,me,dest,p_data->>'msg',(p_data->>'item')::int,(p_data->>'n')::int);
    return jsonb_build_object('sent',true);
  elsif p_action='claim' then
    if ticket is null or ticket !~ '^[a-zA-Z0-9-]{9,48}$' then raise exception 'invalid_ticket'; end if;
    update village_post_private.letters set claimed_by=ticket where recipient=me and id=msg_id and qty>0
      and (claimed_by is null or claimed_by=ticket) returning * into m;
    if not found then return jsonb_build_object('taken',true); end if;
    return jsonb_build_object('item',m.item,'n',m.qty);
  end if;
  raise exception 'invalid_action';
end
$$;
revoke all on function village_post_private.post(text,text,jsonb) from public,anon,authenticated;
grant usage on schema village_post_private to anon,authenticated;
grant execute on function village_post_private.post(text,text,jsonb) to anon,authenticated;
create function public.arcade_village_post(p_token text,p_action text,p_data jsonb)
returns jsonb language sql volatile security invoker set search_path = pg_catalog,pg_temp
as $$ select village_post_private.post(p_token,p_action,p_data) $$;
revoke all on function public.arcade_village_post(text,text,jsonb) from public,anon,authenticated;
grant execute on function public.arcade_village_post(text,text,jsonb) to anon,authenticated;
notify pgrst,'reload schema';
commit;

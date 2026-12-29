begin;
create table public.arcade_highscores (
  game text not null check (game in ('whale_infinite','whale_merge','toast')),
  uid uuid not null references public.yut_users(id) on delete cascade,
  score integer not null check (score > 0),
  achieved_at timestamptz not null default clock_timestamp(),
  primary key (game,uid)
);
alter table public.arcade_highscores enable row level security;
revoke all on public.arcade_highscores from public,anon,authenticated;
create index arcade_highscores_top on public.arcade_highscores(game,score desc,achieved_at,uid);

create function public.arcade_submit_best(p_token text,p_game text,p_score integer)
returns jsonb language plpgsql security definer set search_path = pg_catalog,pg_temp as $$
declare
  player uuid := public.yut_uid(p_token);
  best integer;
  improved boolean;
begin
  if player is null then raise exception 'no_session'; end if;
  if p_game is null or p_game not in ('whale_infinite','whale_merge','toast')
    or p_score is null or p_score <= 0 then raise exception 'invalid_score'; end if;
  insert into public.arcade_highscores as s (game,uid,score)
    values (p_game,player,p_score)
    on conflict (game,uid) do update
      set score=excluded.score,achieved_at=clock_timestamp()
      where s.score < excluded.score
    returning score into best;
  improved := found;
  if not improved then
    select score into best from public.arcade_highscores where game=p_game and uid=player;
  end if;
  return jsonb_build_object('best',best,'improved',improved);
end
$$;

create function public.arcade_leaderboard(p_game text,p_token text default null)
returns jsonb language plpgsql security definer set search_path = pg_catalog,pg_temp as $$
declare player uuid;
begin
  if p_game is null or p_game not in ('whale_infinite','whale_merge','toast')
    then raise exception 'invalid_game'; end if;
  if p_token is not null then player := public.yut_uid(p_token); end if;
  return (
    with ranked as (
      select s.uid,u.username as name,s.score,s.achieved_at,
        rank() over (order by s.score desc) as place
      from public.arcade_highscores s join public.yut_users u on u.id=s.uid
      where s.game=p_game
    ), entries as (
      select uid,place,achieved_at,jsonb_build_object(
        'name',name,'score',score,'place',place,'me',coalesce(uid=player,false)
      ) as item from ranked
    )
    select jsonb_build_object(
      'top',coalesce((select jsonb_agg(item order by place,achieved_at,uid)
        from entries where place<=10),'[]'::jsonb),
      'me',(select item from entries where uid=player)
    )
  );
end
$$;
revoke all on function public.arcade_submit_best(text,text,integer) from public,anon,authenticated;
revoke all on function public.arcade_leaderboard(text,text) from public,anon,authenticated;
grant execute on function public.arcade_submit_best(text,text,integer) to anon,authenticated;
grant execute on function public.arcade_leaderboard(text,text) to anon,authenticated;
notify pgrst, 'reload schema';
commit;

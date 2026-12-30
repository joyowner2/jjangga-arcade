-- 짱가 코인클럽. One locked, revisioned round per account.
begin;
create schema if not exists jg_club;
revoke all on schema jg_club from public,anon,authenticated;
create table if not exists jg_club.player (
  uid uuid primary key references public.yut_users(id) on delete cascade,
  rev bigint not null default 0, game int, active boolean not null default false,
  hand jsonb not null default '{}', history jsonb not null default '[]',
  plays bigint not null default 0, best int not null default 0,
  outcome int, message text, started timestamptz, touched timestamptz
);
alter table jg_club.player enable row level security;
revoke all on table jg_club.player from public,anon,authenticated;

create or replace function jg_club.points(cards int[]) returns int
language sql immutable set search_path=pg_catalog,pg_temp as $f$
 with v as (select sum(least(c%13+1,10))::int n,bool_or(c%13=0) ace from unnest(cards) c)
 select n + case when ace and n<=11 then 10 else 0 end from v
$f$;

create or replace function jg_club.poker(cards int[]) returns int
language sql immutable set search_path=pg_catalog,pg_temp as $f$
 with a as (select (c+12)%13+2 rankval,c/13 suit from unnest(cards) c),
 b as (select rankval,count(*) qty from a group by rankval),
 v as (select count(*)=5 and (max(rankval)-min(rankval)=4 or
   array_agg(rankval order by rankval)=array[2,3,4,5,14]) st,
   (select count(distinct suit)=1 from a) fl,min(rankval) lo,max(qty) mx,
   count(*) filter(where qty=2) pairs,max(rankval) filter(where qty=2) pairval from b)
 select case when st and fl then case when lo=10 then 250 else 50 end
 when mx=4 then 25 when mx=3 and pairs=1 then 9 when fl then 6 when st then 4
 when mx=3 then 3 when pairs=2 then 2 when pairval>=11 then 1 else 0 end from v
$f$;

create or replace function public.arcade_club(p_token text,p_action text,p_rev bigint,p_args jsonb)
returns jsonb language plpgsql security definer set search_path=pg_catalog,pg_temp as $f$
declare
  u uuid := public.yut_uid(p_token);
  p jg_club.player%rowtype;
  bal int; h jsonb; g int; i int; j int; k int; x int; y int; n int; b int;
  me int[]; dealer int[]; deck int[]; keep int[]; value int; side int;
  stake int; cost int:=0; pay int; msg text; mult numeric;
  code text; guess text; choice text; win boolean; red boolean;
  elapsed int; newtime timestamptz; seed float8; t float8; dx float8; dy float8; d float8;
  pub jsonb; stale boolean:=false; acts text:=p_action;
begin
  if u is null then raise exception 'no_session'; end if;
  if p_args is null or jsonb_typeof(p_args)<>'object' or octet_length(p_args::text)>768 or p_action is null then raise exception 'bad_input'; end if;
  select coins into strict bal from public.yut_users where id=u for update;
  insert into jg_club.player(uid) values(u) on conflict do nothing;
  select * into strict p from jg_club.player where uid=u for update;
  if acts<>'state' and p.rev is distinct from p_rev then stale:=true; acts:='state'; end if;
  if acts<>'state' then
    newtime:=clock_timestamp();
    if acts='start' then
      if p.active then raise exception 'in_progress'; end if;
      g:=(p_args->>'game')::int;
      if g is null or g not between 0 and 11 then raise exception 'bad_game'; end if;
      stake:=case when g in (5,9,11) then 0 else (p_args->>'bet')::int end;
      if g not in (5,9,11) and (stake is null or stake not in (10,50,100,200,500)) then raise exception 'bad_stake'; end if;
      cost:=stake;
      if cost>bal then raise exception 'no_money'; end if;
      p.game:=g; p.active:=true; p.started:=newtime; p.outcome:=null; p.message:=null;
      h:=jsonb_build_object('stake',stake,'base',stake);
      if g in (0,8) then
        select array_agg(a order by random()) into deck from generate_series(0,51) a;
        if g=0 then
          me:=deck[1:2]; dealer:=deck[3:4]; deck:=deck[5:52];
          h:=h||jsonb_build_object('me',me,'dealer',dealer,'deck',deck);
          if jg_club.points(me)=21 or jg_club.points(dealer)=21 then acts:='stand'; end if;
        else
          h:=h||jsonb_build_object('me',deck[1:5],'deck',deck[6:52],'keep','[]'::jsonb);
        end if;
      elsif g=1 then
        h:=h||jsonb_build_object('count',0,'mult',1,'cards',jsonb_build_array(floor(random()*52)::int));
      elsif g=2 then
        select array_agg(1+floor(random()*6)::int),array_agg(1+floor(random()*6)::int) filter(where a>0) into me,dealer from generate_series(1,3) a;
        h:=h||jsonb_build_object('me',me,'dealer',dealer,'keep','[]'::jsonb);
      elsif g=3 then
        choice:=p_args->>'wheel'; i:=(p_args->>'num')::int;
        if choice is null or choice not in ('num','red','black','odd','even') or i is null or i not between 0 and 36 then raise exception 'bad_pick'; end if;
        n:=floor(random()*37)::int;
        red:=n=any(array[1,3,5,7,9,12,14,16,18,19,21,23,25,27,30,32,34,36]);
        win:=case when choice='num' then i=n when n=0 then false when choice='red' then red when choice='black' then not red when choice='even' then n%2=0 else n%2=1 end;
        pay:=case when not win then 0 when choice='num' then stake*36 else stake*2 end;
        msg:=n||case when win then '번 적중!' else '번' end;
        h:=h||jsonb_build_object('number',n,'choice',choice,'num',i);
      elsif g in (4,10) then
        n:=case when g=4 then 25 else 12 end;
        b:=case when g=4 then (p_args->>'bomb')::int else 1 end;
        if b is null or b not in (1,3,5,10) then raise exception 'bad_pick'; end if;
        select array_agg(a order by random()) into deck from generate_series(0,n-1) a;
        h:=h||jsonb_build_object('bad',deck[1:b],'bomb',b,'found','[]'::jsonb);
      elsif g=5 then
        i:=(p_args->>'speed')::int;
        if i is null or i not between 0 and 2 then raise exception 'bad_pick'; end if;
        h:=h||jsonb_build_object('ball',floor(random()*3)::int,'speed',i,'order',array[0,1,2]);
      elsif g=6 then
        i:=(p_args->>'horse')::int;
        if i is null or i not between 0 and 6 then raise exception 'bad_pick'; end if;
        n:=floor(random()*1000)::int;
        k:=case when n<174 then 0 when n<346 then 1 when n<470 then 2 when n<620 then 3 when n<790 then 4 when n<960 then 5 else 6 end;
        pay:=case when i=k then stake*(array[6,6,8,7,6,6,25])[k+1] else 0 end;
        msg:='우승 · '||(array['토끼','거북이','돼지','고양이','강아지','말','달팽이'])[k+1]||case when i=k then ' 적중!' else '' end;
        h:=h||jsonb_build_object('horse',i,'winner',k);
      elsif g=7 then
        h:=h||jsonb_build_object('stack','[]'::jsonb);
      elsif g=9 then
        select string_agg(a::text,'' order by random()) into code from generate_series(0,9) a;
        h:=h||jsonb_build_object('secret',left(code,3),'tries','[]'::jsonb,'input','');
      elsif g=11 then
        h:=h||jsonb_build_object('shots','[]'::jsonb,'seed',random()*12);
      end if;
    else
      if not p.active then raise exception 'no_round'; end if;
      g:=p.game; h:=p.hand; stake:=(h->>'stake')::int;
    end if;

    if acts<>'start' then
      i:=coalesce((p_args->>'i')::int,-1);
      if acts='quit' then pay:=0; msg:='중도 종료';
      elsif acts='cash' and g in (1,4,7,10) and (h->>'pot')::int>0 then
        pay:=(h->>'pot')::int; msg:='정산 완료';
      elsif g=0 and acts in ('hit','stand','double') then
        me:=array(select jsonb_array_elements_text(h->'me')::int);
        dealer:=array(select jsonb_array_elements_text(h->'dealer')::int);
        deck:=array(select jsonb_array_elements_text(h->'deck')::int);
        if acts='double' then
          if cardinality(me)<>2 or stake>bal then raise exception 'no_money'; end if;
          cost:=stake; stake:=stake*2;
        end if;
        if acts<>'stand' then me:=me||deck[1]; deck:=deck[2:52]; end if;
        x:=jg_club.points(me); y:=jg_club.points(dealer);
        if acts<>'hit' or x>=21 then
          while x<=21 and not (x=21 and cardinality(me)=2) and y<17 loop
            dealer:=dealer||deck[1]; deck:=deck[2:52]; y:=jg_club.points(dealer);
          end loop;
          if x=21 and cardinality(me)=2 and not(y=21 and cardinality(dealer)=2) then pay:=stake*5/2; msg:='블랙잭!';
          elsif x>21 then pay:=0; msg:='21 초과!';
          elsif x=y then pay:=stake; msg:='무승부';
          elsif x>y or y>21 then pay:=stake*2; msg:='승리!';
          else pay:=0; msg:='딜러 승리'; end if;
        end if;
        h:=h||jsonb_build_object('me',me,'dealer',dealer,'deck',deck,'stake',stake);
      elsif g=1 and acts='hi' and i in (0,1) then
        n:=(h->'cards'->>-1)::int%13;
        b:=case when i=1 then 12-n else n end;
        if b=0 then raise exception 'bad_pick'; end if;
        k:=floor(random()*52)::int;
        h:=h||jsonb_build_object('cards',(h->'cards')||to_jsonb(k),'tie',k%13=n);
        if k%13<>n then
          if (k%13>n)<>(i=1) then pay:=0; msg:='예측 실패';
          else
            mult:=least(100,(h->>'mult')::numeric*12/b); j:=(h->>'count')::int+1;
            h:=h||jsonb_build_object('count',j,'mult',mult,'pot',round(stake*mult));
            if j=10 or mult=100 then pay:=round(stake*mult); msg:='도전 성공!'; end if;
          end if;
        end if;
      elsif (g=2 and acts in ('roll','settle')) or (g=8 and acts='draw') then
        keep:=array(select distinct jsonb_array_elements_text(p_args->'keep')::int);
        me:=array(select jsonb_array_elements_text(h->'me')::int);
        if exists(select from unnest(keep) a where a is null or a<0 or a>=cardinality(me)) then raise exception 'bad_pick'; end if;
        if g=2 then
          dealer:=array(select jsonb_array_elements_text(h->'dealer')::int);
          x:=0; y:=0;
          for j in 1..3 loop
            if acts='roll' and not(j-1=any(keep)) then me[j]:=1+floor(random()*6)::int; end if;
            if dealer[j]<4 then dealer[j]:=1+floor(random()*6)::int; end if;
            x:=x+me[j]; y:=y+dealer[j];
          end loop;
          h:=h||jsonb_build_object('dealer',dealer);
          pay:=case when x>y then stake*2 when x=y then stake else 0 end;
          msg:=case when x>y then '승리!' when x=y then '무승부' else '딜러 승리' end;
        else
          deck:=array(select jsonb_array_elements_text(h->'deck')::int);
          for j in 1..5 loop
            if not(j-1=any(keep)) then me[j]:=deck[j]; end if;
          end loop;
          pay:=stake*jg_club.poker(me); msg:='패 공개';
        end if;
        h:=h||jsonb_build_object('keep',keep,'me',me);
      elsif g in (4,10) and acts='find' then
        n:=case when g=4 then 25 else 12 end; b:=(h->>'bomb')::int;
        if i not between 0 and n-1 or (h->'found')@>jsonb_build_array(i) then raise exception 'bad_pick'; end if;
        if (h->'bad')@>jsonb_build_array(i) then
          pay:=0; msg:=case when g=4 then '지뢰 폭발!' else '아야! 악어가 깼어요' end;
          h:=h||jsonb_build_object('explode',i);
        else
          k:=jsonb_array_length(h->'found')+1; mult:=1;
          for j in 0..k-1 loop mult:=least(100,mult*(n-j)/(n-j-b)); end loop;
          h:=h||jsonb_build_object('pot',round(stake*mult),'found',(h->'found')||to_jsonb(i));
          if k=n-b or mult=100 then pay:=round(stake*mult); msg:='대성공!'; end if;
        end if;
      elsif g=5 and acts='cup' and i between 0 and 2 then
        j:=(h->>'speed')::int;
        if newtime-p.started < (array[4.6,4.6,4.4])[j+1]*interval '1 second' then raise exception 'too_fast'; end if;
        -- The client labels each physical cup with its initial index.
        win:=i=(h->>'ball')::int;
        pay:=case when win then (array[30,50,80])[j+1] else 0 end;
        msg:=case when win then '찾았다!' else '아쉬워요!' end;
        h:=h||jsonb_build_object('guess',i,'mixed',true);
      elsif g=7 and acts='side' and i in (0,1) then
        side:=floor(random()*2)::int; h:=h||jsonb_build_object('last',side);
        if side<>i then pay:=0; msg:='실패';
        else
          k:=1+jsonb_array_length(h->'stack'); value:=stake*(1<<k);
          h:=h||jsonb_build_object('stack',(h->'stack')||to_jsonb(side),'pot',value);
          if k=7 then pay:=value; msg:='7층 완성!'; end if;
        end if;
      elsif g=9 and acts='guess' then
        code:=h->>'secret'; guess:=p_args->>'guess';
        if guess is null or guess !~ '^[0-9]{3}$' or (select count(distinct a) from unnest(string_to_array(guess,null)) a)<>3 then raise exception 'bad_pick'; end if;
        x:=0; y:=0;
        for j in 1..3 loop
          if substr(code,j,1)=substr(guess,j,1) then x:=x+1;
          elsif strpos(code,substr(guess,j,1))>0 then y:=y+1; end if;
        end loop;
        h:=h||jsonb_build_object('tries',(h->'tries')||jsonb_build_array(jsonb_build_array(guess,x,y)));
        k:=jsonb_array_length(h->'tries');
        if x=3 then pay:=40+(8-k)*10; msg:='금고 열림!';
        elsif k>=8 then pay:=0; msg:='정답은 '||code; end if;
      elsif g=11 and acts='throw' then
        elapsed:=(p_args->>'ms')::int;
        if elapsed is null or elapsed<0 or elapsed>extract(epoch from newtime-p.touched)*1000+100 then raise exception 'bad_time'; end if;
        seed:=(h->>'seed')::float8; t:=elapsed/1000.0;
        dx:=65*sin(t*2.66+seed); dy:=60*sin(t*3.58+seed*.9); d:=sqrt(dx*dx+dy*dy);
        value:=case when d<=13 then 30 when d<=28 then 20 when d<=43 then 10 when d<=58 then 5 when d<=74 then 2 else 0 end;
        h:=h||jsonb_build_object('seed',random()*12,'shots',(h->'shots')||jsonb_build_array(jsonb_build_object('x',dx,'y',dy,'v',value)));
        if jsonb_array_length(h->'shots')=3 then
          select sum((a->>'v')::int) into pay from jsonb_array_elements(h->'shots') a;
          msg:='세 발 합계 '||pay||'점';
        end if;
      else raise exception 'bad_action'; end if;
    end if;
    if cost>bal then raise exception 'no_money'; end if;
    if pay is not null then
      if pay<0 or pay>125000 then raise exception 'bad_reward'; end if;
      p.active:=false; p.outcome:=pay-stake; p.message:=msg;
      p.plays:=p.plays+1; p.best:=greatest(p.best,p.outcome);
      p.history:=jsonb_build_array(jsonb_build_array(g,p.outcome,stake))||p.history;
      if jsonb_array_length(p.history)>30 then p.history:=p.history-30; end if;
    end if;
    if cost<>coalesce(pay,0) then
      update public.yut_users set coins=coins-cost+coalesce(pay,0) where id=u and coins>=cost returning coins into strict bal;
    end if;
    p.hand:=h; p.rev:=p.rev+1;
    update jg_club.player set game=p.game,hand=h,active=p.active,history=p.history,
      plays=p.plays,best=p.best,outcome=p.outcome,message=p.message,rev=p.rev,started=p.started,touched=newtime where uid=u;
  end if;
  pub:=p.hand-'deck';
  if p.active then
    pub:=pub-'secret'-'bad';
    if p.game=0 then pub:=pub||jsonb_build_object('dealer',jsonb_build_array(pub->'dealer'->0,-1)); end if;
  end if;
  return jsonb_build_object('rev',p.rev,'uid',u,'money',bal,'plays',p.plays,'best',p.best,'log',p.history,
    'g',p.game,'r',pub,'active',p.active,'stale',stale,'outcome',p.outcome,'info',p.message);
end
$f$;
revoke all on function jg_club.points(int[]),jg_club.poker(int[]),public.arcade_club(text,text,bigint,jsonb) from public,anon,authenticated;
grant execute on function public.arcade_club(text,text,bigint,jsonb) to anon,authenticated;
notify pgrst,'reload schema';
commit;

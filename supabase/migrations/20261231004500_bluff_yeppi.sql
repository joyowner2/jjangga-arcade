-- 예삐의 캐릭터 번호 6 허용. 현재 배포된 게임 로직, 함수 권한, 계정 및 방 데이터 유지.
do $yeppi$
declare
  f regprocedure := 'public.bluff_play(text,text,jsonb)'::regprocedure;
  ddl text := pg_get_functiondef(f);
  old_check constant text := 'av not between 0 and 5';
  new_check constant text := 'av not between 0 and 6';
begin
  if strpos(ddl, new_check) > 0 and strpos(ddl, old_check) = 0 then
    return;
  end if;
  if array_length(string_to_array(ddl, old_check), 1) is distinct from 2
     or strpos(ddl, new_check) > 0 then
    raise exception 'Unexpected bluff_play avatar check. No changes applied.';
  end if;
  execute replace(ddl, old_check, new_check);
  if strpos(pg_get_functiondef(f), new_check) = 0 then
    raise exception 'Avatar update failed';
  end if;
end;
$yeppi$;
